import CryptoKit
import Foundation

// The live lane (docs/iphone-mic-camera-plan.md §2): one UDP flow beside the paired connection, inside Tailscale, for the
// camera's pictures. The Mac makes a key for each lane and sends it over the paired connection; every packet is sealed with it.
//
//   packet   type (0xC1 device → host, 0xC2 host → device), lane u32, counter u64: 13 bytes, read by both, sealed by neither
//            and proven by the tag; then ChaCha20-Poly1305 of what follows, and its 16-byte tag. Big-endian throughout.
//   picture  sent u32 (tenths of a ms, the device's clock), captured u32 (the same clock), frame u32, flags u8, index u16, count u16, bytes
//   report   see `LaneReport`
//
// A frame is one HEVC access unit as VideoToolbox gives it (4-byte lengths), behind its parameter sets when it is a key one.

public enum CameraLane {
    public struct Address: Codable, Equatable, Sendable {
        public var id: UInt32
        public var port: Int
        public var key: Data
        public init(id: UInt32, port: Int, key: Data) { self.id = id; self.port = port; self.key = key }
        public var isValid: Bool { key.count == 32 && (1...65_535).contains(port) }
    }

    public static let fromDevice: UInt8 = 0xC1, fromHost: UInt8 = 0xC2
    static let header = 13, tag = 16
    /// Whole, as UDP carries it: under a tailnet's 1,280 with room for its own.
    public static let maxPacket = 1_200
    static let pictureHeader = 17
    public static let maxPart = maxPacket - header - tag - pictureHeader
    /// No frame is larger; a reader takes none that says so.
    public static let maxParts = 256

    /// The clock both `sent` and `captured` are in.
    public static func ticks(_ seconds: Double) -> UInt32 { UInt32(truncatingIfNeeded: Int64(seconds * 10_000)) }
    /// `a` − `b` in seconds, across the clock's end.
    public static func seconds(_ a: UInt32, minus b: UInt32) -> Double { Double(Int32(bitPattern: a &- b)) / 10_000 }
}

extension Data {
    /// The next number at `at`, which moves past it; nil at the end.
    fileprivate func take<T: FixedWidthInteger>(_ type: T.Type, _ at: inout Int) -> T? {
        guard count - at >= MemoryLayout<T>.size else { return nil }
        defer { at += MemoryLayout<T>.size }
        return readBigEndian(type, at: at)
    }
}

/// One side of a lane: seals what goes, opens what comes. A counter is used once and taken once, so a packet sent again by
/// anybody else is nothing. Not thread-safe.
public struct LaneSeal {
    private let key: SymmetricKey
    private let lane: UInt32
    private let mine: UInt8, theirs: UInt8
    private var next: UInt64 = 1
    private var newest: UInt64 = 0
    private var seen: (UInt64, UInt64) = (0, 0)

    public init(_ a: CameraLane.Address, host: Bool) {
        key = SymmetricKey(data: a.key); lane = a.id
        mine = host ? CameraLane.fromHost : CameraLane.fromDevice
        theirs = host ? CameraLane.fromDevice : CameraLane.fromHost
    }

    private static func nonce(_ header: Data) -> ChaChaPoly.Nonce? {
        // Which way it goes is in the nonce, so both ways may count from one.
        try? ChaChaPoly.Nonce(data: Data([header[header.startIndex], 0, 0, 0]) + header.suffix(8))
    }

    public mutating func seal(_ plain: Data) -> Data? {
        var h = Data([mine]); h.appendBigEndian(lane); h.appendBigEndian(next)
        guard let n = Self.nonce(h), let box = try? ChaChaPoly.seal(plain, using: key, nonce: n, authenticating: h) else { return nil }
        next += 1
        return h + box.ciphertext + box.tag
    }

    /// The counter it came with and what was in it; nil for anything that is not this lane's, was changed, or came before.
    public mutating func open(_ packet: Data) -> (counter: UInt64, plain: Data)? {
        guard packet.count >= CameraLane.header + CameraLane.tag, packet.count <= CameraLane.maxPacket, packet.first == theirs else { return nil }
        let p = Data(packet), h = p.prefix(CameraLane.header)
        var at = 1
        guard p.take(UInt32.self, &at) == lane, let counter = p.take(UInt64.self, &at), !wasSeen(counter),
              let n = Self.nonce(Data(h)),
              let box = try? ChaChaPoly.SealedBox(nonce: n, ciphertext: p.dropFirst(CameraLane.header).dropLast(CameraLane.tag), tag: p.suffix(CameraLane.tag)),
              let plain = try? ChaChaPoly.open(box, using: key, authenticating: h) else { return nil }
        take(counter)
        return (counter, plain)
    }

    private func wasSeen(_ c: UInt64) -> Bool {
        guard c > 0 else { return true }
        if c > newest { return false }
        let back = newest - c
        if back >= 128 { return true }
        return back < 64 ? seen.0 & (1 << back) != 0 : seen.1 & (1 << (back - 64)) != 0
    }

    private mutating func take(_ c: UInt64) {
        if c > newest {
            let by = c - newest
            if by >= 128 { seen = (0, 0) } else if by >= 64 { seen = (0, seen.0 << (by - 64)) } else {
                seen = (seen.0 << by, seen.1 << by | seen.0 >> (64 - by))
            }
            seen.0 |= 1
            newest = c
        } else {
            let back = newest - c
            if back < 64 { seen.0 |= 1 << back } else { seen.1 |= 1 << (back - 64) }
        }
    }
}

/// A part of one picture.
public struct LanePart: Equatable, Sendable {
    public var sent: UInt32 = 0
    public var captured: UInt32
    public var frame: UInt32
    public var flags: UInt8
    public var index: UInt16
    public var count: UInt16
    public var bytes: Data

    /// Whole by itself: its parameter sets are in front.
    public static let key: UInt8 = 1
    /// Drawn from a picture the Mac said it has, whatever went missing since.
    public static let refresh: UInt8 = 2
    /// Sent again because the Mac asked: how long that took is a round trip, where one only overtaken says nothing.
    public static let again: UInt8 = 4

    /// `frame` cut into parts; none for a frame past what the lane carries.
    public static func cut(_ data: Data, frame: UInt32, captured: UInt32, flags: UInt8) -> [LanePart] {
        let count = (data.count + CameraLane.maxPart - 1) / CameraLane.maxPart
        guard count > 0, count <= CameraLane.maxParts else { return [] }
        // All of one size: the time between them then says how fast the link is.
        let size = (data.count + count - 1) / count
        return (0..<count).map { i in
            let from = data.startIndex + i * size
            return LanePart(captured: captured, frame: frame, flags: flags, index: UInt16(i), count: UInt16(count),
                            bytes: Data(data[from..<min(from + size, data.endIndex)]))
        }
    }

    public func serialized(sent: UInt32) -> Data {
        var d = Data(capacity: CameraLane.pictureHeader + bytes.count)
        d.appendBigEndian(sent); d.appendBigEndian(captured); d.appendBigEndian(frame); d.append(flags); d.appendBigEndian(index); d.appendBigEndian(count)
        d.append(bytes)
        return d
    }

    public static func parse(_ d: Data) -> LanePart? {
        var at = 0
        guard let sent = d.take(UInt32.self, &at), let captured = d.take(UInt32.self, &at),
              let frame = d.take(UInt32.self, &at), let flags = d.take(UInt8.self, &at),
              let index = d.take(UInt16.self, &at), let count = d.take(UInt16.self, &at),
              count > 0, count <= CameraLane.maxParts, index < count, d.count > at,
              d.count - at <= CameraLane.maxPart else { return nil }
        return LanePart(sent: sent, captured: captured, frame: frame, flags: flags, index: index, count: count, bytes: Data(d.dropFirst(at)))
    }
}

/// What the Mac says back: some 40 times a second while pictures come, and at once when something is missing.
public struct LaneReport: Equatable, Sendable {
    /// `sent` of the newest part that came, and how long ago it came (tenths of a ms): the round trip, without the wait.
    public var echo: UInt32 = 0
    public var held: UInt16 = 0
    /// How long parts wait on the way beyond the least they ever did, now (tenths of a ms).
    public var queued: UInt16 = 0
    /// How much longer the last pictures' parts took to come than to go, in thousandths, at the least it can be with a radio's
    /// own unevenness taken off: above none, they go faster than the link carries, by that much.
    public var stretched: UInt16 = 0
    /// All that came on this lane so far, and the newest counter.
    public var packets: UInt32 = 0
    public var bytes: UInt32 = 0
    public var counter: UInt32 = 0
    /// The newest frame given to the camera whole, 0 none: what a refresh may be drawn from.
    public var whole: UInt32 = 0
    /// What was lost cannot be waited for: a picture that needs none of it.
    public var refresh = false
    public var missing: [Missing] = []

    public struct Missing: Hashable, Sendable {
        public var frame: UInt32
        /// `all`: nothing of the frame came.
        public var index: UInt16
        public static let all: UInt16 = 0xFFFF
        public init(frame: UInt32, index: UInt16) { self.frame = frame; self.index = index }
    }
    public static let maxMissing = 64

    public init() {}

    public func serialized() -> Data {
        var d = Data()
        d.appendBigEndian(echo); d.appendBigEndian(held); d.appendBigEndian(queued); d.appendBigEndian(stretched); d.appendBigEndian(packets); d.appendBigEndian(bytes)
        d.appendBigEndian(counter); d.appendBigEndian(whole); d.append(refresh ? 1 : 0)
        let m = missing.prefix(Self.maxMissing)
        d.append(UInt8(m.count))
        for x in m { d.appendBigEndian(x.frame); d.appendBigEndian(x.index) }
        return d
    }

    public static func parse(_ d: Data) -> LaneReport? {
        var at = 0, r = LaneReport()
        guard let echo = d.take(UInt32.self, &at), let held = d.take(UInt16.self, &at), let queued = d.take(UInt16.self, &at),
              let stretched = d.take(UInt16.self, &at),
              let packets = d.take(UInt32.self, &at), let bytes = d.take(UInt32.self, &at), let counter = d.take(UInt32.self, &at),
              let whole = d.take(UInt32.self, &at), let flags = d.take(UInt8.self, &at), let n = d.take(UInt8.self, &at),
              n <= maxMissing else { return nil }
        (r.echo, r.held, r.queued, r.stretched) = (echo, held, queued, stretched)
        (r.packets, r.bytes, r.counter, r.whole, r.refresh) = (packets, bytes, counter, whole, flags & 1 != 0)
        for _ in 0..<n {
            guard let f = d.take(UInt32.self, &at), let i = d.take(UInt16.self, &at) else { return nil }
            r.missing.append(Missing(frame: f, index: i))
        }
        return r        // a later device's more at the end is skipped
    }
}

/// The Mac's side of a lane, pure: parts in, whole pictures out in order, and what to say back. A missing part is asked for
/// once; what does not come in time is given up, and nothing drawn from it is shown: the next key picture or refresh is.
public struct LaneReceiver {
    public struct Picture: Equatable {
        public var frame: UInt32
        public var key: Bool
        public var data: Data
        public var captured: UInt32
    }

    private struct Frame { var parts: [Data?]; var have = 0; var flags: UInt8; var captured: UInt32; var since: Double
        /// Its first and last part, as sent and as they came.
        var first: (sent: UInt32, at: Double), last: (sent: UInt32, at: Double) }
    private var frames: [UInt32: Frame] = [:]
    /// The next frame to give out, nil before the first.
    private var next: UInt32?
    private var newestFrame: UInt32 = 0
    /// Given up: only a key picture or a refresh starts again.
    public private(set) var broken = true
    private var asked: [LaneReport.Missing: Double] = [:]
    private var report = LaneReport()
    private var newestAt = 0.0
    private var says = false
    private var saidAt = 0.0, refreshSaidAt = -1.0
    /// The least a part took on the way, clocks and all, in two halves of a window that forgets.
    private var least: (now: Double, before: Double, since: Double)?
    /// The waits of the last moment; the least of them is a queue that stands, the rest is the radio's.
    private var waits: [(at: Double, wait: Double)] = []
    /// About a round trip, from the device's answers to what was asked.
    public private(set) var answersIn = 0.06
    public private(set) var lost = 0
    private var spans: [(at: Double, went: Double, came: Double)] = []

    static let window = 15.0
    public static let spanWindow = 0.4
    static let reportEvery = 0.025
    /// Parts may overtake each other by this much before one is missed.
    static let patience = 0.006
    static let refreshEvery = 0.15

    public init() {}

    private func after(_ a: UInt32, _ b: UInt32) -> Bool { Int32(bitPattern: a &- b) > 0 }

    public mutating func received(_ p: LanePart, counter: UInt64, size: Int, at now: Double) -> [Picture] {
        report.packets &+= 1
        report.bytes &+= UInt32(size)
        if UInt32(truncatingIfNeeded: counter) &- report.counter < 1 << 31 {
            report.counter = UInt32(truncatingIfNeeded: counter); report.echo = p.sent; newestAt = now
        }
        waited(p, now)
        if let t = asked.removeValue(forKey: .init(frame: p.frame, index: p.index)) ?? asked[.init(frame: p.frame, index: LaneReport.Missing.all)],
           p.flags & LanePart.again != 0 {
            answersIn += (min(0.4, max(0.005, now - t)) - answersIn) / 4
        }
        if let next, !after(p.frame, next &- 1) { return [] }          // given out or given up already
        // One far ahead of all: this device began again.
        if next != nil, after(p.frame, newestFrame &+ 300) { frames = [:]; asked = [:]; broken = true; self.next = nil }
        if next == nil { next = p.frame; newestFrame = p.frame }
        if after(p.frame, newestFrame) { newestFrame = p.frame }
        var f = frames[p.frame] ?? Frame(parts: .init(repeating: nil, count: Int(p.count)), flags: p.flags, captured: p.captured, since: now, first: (p.sent, now), last: (p.sent, now))
        guard f.parts.count == Int(p.count) else { return [] }
        if f.parts[Int(p.index)] == nil { f.parts[Int(p.index)] = p.bytes; f.have += 1 }
        if CameraLane.seconds(p.sent, minus: f.first.sent) < 0 { f.first = (p.sent, now) }
        if CameraLane.seconds(p.sent, minus: f.last.sent) >= 0 { f.last = (p.sent, now) }
        if f.have == f.parts.count { stretch(f, now) }
        frames[p.frame] = f
        return give(now)
    }

    private mutating func stretch(_ f: Frame, _ now: Double) {
        let went = CameraLane.seconds(f.last.sent, minus: f.first.sent)
        // One of its parts was asked for again: its time says nothing of the link's.
        guard f.parts.count > 1, went > 0.0005, went < 0.1 else { return }
        spans.append((now, went, f.last.at - f.first.at))
        spans.removeAll { now - $0.at > Self.spanWindow }
        guard spans.count > 3 else { report.stretched = 0; return }
        let n = Double(spans.count), more = spans.map { $0.came - $0.went }, mean = more.reduce(0, +) / n
        let spread = (more.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / (n - 1) / n).squareRoot()
        let least = max(0, mean - 2 * spread) / (spans.reduce(0) { $0 + $1.went } / n)
        report.stretched = UInt16(min(65_535, least * 1000))
    }

    private mutating func waited(_ p: LanePart, _ now: Double) {
        let took = CameraLane.seconds(CameraLane.ticks(now), minus: p.sent)
        if var l = least {
            if now - l.since > Self.window / 2 { l = (took, l.now, now) }
            l.now = min(l.now, took)
            least = l
        } else { least = (took, took, now) }
        guard let l = least else { return }
        waits.append((now, took - min(l.now, l.before)))
        waits.removeAll { now - $0.at > 0.12 }
        report.queued = UInt16(min(65_535, max(0, (waits.map(\.wait).min() ?? 0) * 10_000)))
    }

    /// Every whole frame at the front, and past a hole the first that needs nothing before it.
    private mutating func give(_ now: Double) -> [Picture] {
        var out: [Picture] = []
        while let n = next {
            if let f = frames[n], f.have == f.parts.count, !broken || f.flags & (LanePart.key | LanePart.refresh) != 0 {
                out.append(Picture(frame: n, key: f.flags & LanePart.key != 0, data: f.parts.reduce(into: Data()) { $0.append($1!) }, captured: f.captured))
                broken = false
                report.whole = n
                drop(through: n)
                continue
            }
            if broken, let f = frames[n], f.have == f.parts.count { drop(through: n); continue }     // drawn from what was lost
            // A whole one further on that stands by itself ends the wait at once.
            guard let ahead = frames.filter({ after($0.key, n) && $0.value.have == $0.value.parts.count && $0.value.flags & (LanePart.key | LanePart.refresh) != 0 })
                .keys.max(by: { after($1, $0) }) else { return out }
            lost += 1
            broken = true
            drop(through: ahead &- 1)
        }
        return out
    }

    private mutating func drop(through n: UInt32) {
        frames = frames.filter { after($0.key, n) }
        asked = asked.filter { after($0.key.frame, n) }
        next = n &+ 1
    }

    /// The device asks whether anybody is here (an empty packet): the next report says so.
    public mutating func greeted() { says = true }

    /// A picture the camera could not show (its decoder's word): what is drawn from it is no good either.
    public mutating func undecodable(at now: Double) { broken = true; refreshSaidAt = -1; says = true }

    /// Called every few milliseconds: the pictures a hole given up lets through, and the report, when one is due.
    public mutating func tick(at now: Double) -> (pictures: [Picture], report: LaneReport?) {
        var pictures: [Picture] = []
        var ask: [LaneReport.Missing] = []
        if let n = next, !broken {
            var f = n
            while !after(f, newestFrame) {
                if let have = frames[f] {
                    // Missed once a later part, or a later frame, is here.
                    let last = f == newestFrame ? (have.parts.lastIndex { $0 != nil } ?? 0) : have.parts.count
                    if have.have < have.parts.count, now - have.since > Self.patience {
                        for i in 0..<last where have.parts[i] == nil { ask.append(.init(frame: f, index: UInt16(i))) }
                    }
                } else if after(newestFrame, f) { ask.append(.init(frame: f, index: LaneReport.Missing.all)) }
                f &+= 1
            }
            // The oldest hole has had its time: nothing drawn from it will be shown.
            let limit = min(0.2, answersIn * 1.6 + 0.02)
            if asked.contains(where: { $0.key.frame == n && now - $0.value > limit }) || (frames[n].map { now - $0.since > 0.3 } ?? false) {
                broken = true
                lost += 1
                drop(through: n)
                pictures = give(now)
            }
        }
        if broken, next != nil {
            // Frames that need what is lost are not kept waiting for.
            while let n = next, let f = frames[n], f.flags & (LanePart.key | LanePart.refresh) == 0, after(newestFrame, n) { drop(through: n) }
            pictures += give(now)
        }
        ask = broken ? [] : ask.filter { asked[$0] == nil }
        for m in ask { asked[m] = now }
        let wantsRefresh = broken && report.packets > 0 && now - refreshSaidAt > max(Self.refreshEvery, answersIn * 1.5)
        guard !ask.isEmpty || wantsRefresh || says || (report.packets > 0 && now - saidAt >= (now - newestAt < 0.2 ? Self.reportEvery : 0.25)) else { return (pictures, nil) }
        var r = report
        r.held = UInt16(min(65_535, max(0, (now - newestAt) * 10_000)))
        r.refresh = broken
        r.missing = Array(ask.prefix(LaneReport.maxMissing))
        if broken { refreshSaidAt = now }
        saidAt = now
        says = false
        return (pictures, r)
    }
}

/// A picture's bytes on the lane: the parameter sets (a key picture's, each behind its length), then the access unit as
/// VideoToolbox has it.
public enum CameraPicture {
    public static func pack(sets: [Data], unit: Data) -> Data {
        var d = Data([UInt8(sets.count)])
        for s in sets { d.appendBigEndian(UInt16(s.count)); d.append(s) }
        d.append(unit)
        return d
    }
    public static func unpack(_ d: Data) -> (sets: [Data], unit: Data)? {
        let d = Data(d)
        guard let n = d.first, n <= 8 else { return nil }
        var at = 1, sets: [Data] = []
        for _ in 0..<n {
            guard let k = d.take(UInt16.self, &at), k > 0, d.count - at >= Int(k) else { return nil }
            sets.append(Data(d[at..<at + Int(k)]))
            at += Int(k)
        }
        guard d.count > at else { return nil }
        return (sets, Data(d[at...]))
    }
}
