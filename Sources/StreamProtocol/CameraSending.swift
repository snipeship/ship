import Foundation

/// How fast the camera may send, and when (docs/iphone-mic-camera-plan.md §2, "The live lane"): typing first, the camera in what
/// is left. The Mac's reports say how long packets stand in line on the way; a line that stands means the link is full, and
/// the camera gives way before a key would feel it. Pure, on the device; `Tests/checks/camera-lane` runs it over narrow links.
public struct CameraRate: Sendable {
    public private(set) var bitrate = CameraFormat.startBitrate
    /// How fast a picture's packets follow each other: twice the bitrate, or what the link was seen to carry.
    public private(set) var pace = CameraFormat.startBitrate * 2
    /// Seconds, smoothed.
    public private(set) var roundTrip = 0.05
    /// Nothing heard for a second: the pictures stop, but for a small sign now and then.
    public func silent(at now: Double) -> Bool { heardAt.map { now - $0 > 1 } ?? (startedAt.map { now - $0 > 1.5 } ?? false) }
    /// The line is let run out first: no new picture now.
    public func waits(at now: Double) -> Bool { now < waitsUntil }
    /// Not even the smallest picture fits, for a while: the person is told.
    public private(set) var tooWeak = false

    /// A line this long is the link's, not the radio's.
    static let stands = 0.012
    static let fills = 0.75
    static let grow = 1.07, growEvery = 0.2
    private var heardAt: Double?, startedAt: Double?
    private var waitsUntil = 0.0
    private var pacedAt = 0.0, narrowAt = -10.0
    private var heldUntil = 0.0, grownAt = 0.0, floorSince: Double?
    private var marks: [(at: Double, packets: UInt32, bytes: UInt32, counter: UInt32)] = []

    public init() {}

    public mutating func started(at now: Double) { startedAt = now }

    public mutating func heard(_ r: LaneReport, at now: Double) {
        heardAt = now
        let trip = CameraLane.seconds(CameraLane.ticks(now), minus: r.echo) - Double(r.held) / 10_000
        if trip > 0, trip < 5 { roundTrip += (trip - roundTrip) / 8 }
        marks.append((now, r.packets, r.bytes, r.counter))
        marks.removeAll { now - $0.at > 1 }
        guard let first = marks.first, now - first.at > 0.1 else { return }
        let came = Double(r.bytes &- first.bytes) * 8 / (now - first.at)
        let sent = Double(r.counter &- first.counter), got = Double(r.packets &- first.packets)
        let loss = sent > 20 ? max(0, 1 - got / sent) : 0
        let line = Double(r.queued) / 10_000
        // A picture that comes slower than it went stood in line behind itself, and a key would have stood behind it.
        if now >= pacedAt {
            let stretch = Double(r.stretched) / 1000
            if stretch > 0.04 {
                pace = max(CameraFormat.minBitrate * 5 / 4, Int(Double(pace) / (1 + stretch) * 0.92))
                // What is said next must be of pictures sent at the new pace.
                pacedAt = now + LaneReceiver.spanWindow + roundTrip
                narrowAt = now
            } else if narrowAt >= 0, now - narrowAt > 6 { pace = Int(Double(pace) * 1.01); pacedAt = now + 0.25 }
        }
        // The pictures fill at most three quarters of it: the gaps between them are the keys'.
        if Double(bitrate) > Double(pace) * Self.fills { set(Double(pace) * Self.fills); grownAt = now }
        if now >= heldUntil, line > Self.stands || loss > 0.1 {
            // To a little under what gets through, so the line empties; never more than a half at once.
            let target = line > Self.stands ? min(Double(bitrate) * 0.85, came * (line > 0.05 ? 0.7 : 0.85)) : Double(bitrate) * 0.85
            set(max(Double(bitrate) / 2, target))
            heldUntil = now + 0.15 + min(0.5, roundTrip * 1.5)
            // A long line: nothing more goes into it until it is through.
            if line > 0.04 { waitsUntil = now + min(0.4, line) }
            grownAt = now + 0.8
        } else if line < Self.stands / 2, loss < 0.03, now - grownAt >= Self.growEvery, came > Double(bitrate) * 0.4 {
            set(Double(bitrate) * Self.grow)
            grownAt = now
        }
        if bitrate <= CameraFormat.minBitrate, line > Self.stands * 3 || loss > 0.3 {
            if floorSince == nil { floorSince = now }
            if let f = floorSince, now - f > 4 { tooWeak = true }
        } else if line < Self.stands { floorSince = nil; tooWeak = false }
    }

    private mutating func set(_ b: Double) {
        let most = narrowAt < 0 ? CameraFormat.maxBitrate : min(CameraFormat.maxBitrate, Int(Double(pace) * Self.fills))
        bitrate = max(CameraFormat.minBitrate, min(most, Int(b)))
        // Not narrow: always twice. Narrow: as seen, and never more than twice.
        pace = narrowAt < 0 ? bitrate * 2 : max(bitrate * 5 / 4, min(bitrate * 2, pace))
    }

    /// The most a whole picture may weigh: 40 ms of twice the going rate, never past what 5 Mbit/s carries in that time.
    public var keyBytes: Int { max(6_000, min(25_000, bitrate / 100)) }
}

/// The device's packets on their way: each picture's spread over a part of its time rather than sent in one heap, what the
/// Mac asks for again first. Nothing waits behind a picture that is late: the next is not taken (`takes`).
public struct CameraPacer {
    private var line: [LanePart] = []
    private var again: [LanePart] = []
    private var kept: [UInt32: [LanePart]] = [:]
    private var order: [UInt32] = []
    private var credit = 0.0, at: Double?
    static let keeps = 24

    public init() {}

    /// Whether the next picture may be encoded: the last one is nearly out.
    public func takes(pace: Int) -> Bool {
        Double(line.reduce(0) { $0 + $1.bytes.count }) * 8 / Double(pace) < 0.02
    }
    public var waiting: Int { line.count + again.count }

    public mutating func add(_ parts: [LanePart]) {
        guard let f = parts.first?.frame else { return }
        // What a whole picture makes needless is not sent.
        if parts[0].flags & LanePart.key != 0 { line = []; again = [] }
        line += parts
        kept[f] = parts
        order.append(f)
        while order.count > Self.keeps { kept[order.removeFirst()] = nil }
    }

    public mutating func asked(_ missing: [LaneReport.Missing]) {
        for m in missing {
            guard let parts = kept[m.frame] else { continue }
            let want = m.index == LaneReport.Missing.all ? parts : parts.filter { $0.index == m.index }
            for var p in want where !line.contains(where: { $0.frame == p.frame && $0.index == p.index }) {
                p.flags |= LanePart.again
                if !again.contains(p) { again.append(p) }
            }
        }
    }

    /// The parts to send now, and when to look again (nil: nothing waits).
    public mutating func due(at now: Double, pace: Int) -> (parts: [LanePart], next: Double?) {
        let rate = Double(pace) / 8
        // Never a heap, whatever time went by: one, then the next in its time.
        credit = min(credit + (now - (at ?? now)) * rate, 1)
        if at == nil { credit = 1 }
        at = now
        var out: [LanePart] = []
        while credit > 0, !(again.isEmpty && line.isEmpty) {
            let p = again.isEmpty ? line.removeFirst() : again.removeFirst()
            credit -= Double(p.bytes.count + 106)      // its own headers, UDP's and the tunnel's
            out.append(p)
        }
        return (out, waiting == 0 ? nil : now + max(0.0005, -credit / rate))
    }

    public mutating func clear() { line = []; again = []; kept = [:]; order = [] }
}

/// Which picture must be drawn without what was lost. The Mac says `refresh` in every report until one is there, so only a
/// report from after the last such picture asks for the next: one begun over another would never arrive whole.
public struct CameraRefresh {
    private var wanted = true
    private var sent: (counter: UInt32, at: Double)?

    public init() {}

    public mutating func heard(_ r: LaneReport, roundTrip: Double, at now: Double) {
        guard r.refresh else { return }
        if let s = sent, inFlight || Int32(bitPattern: r.counter &- s.counter) < 0, now - s.at < 0.3 + 2 * roundTrip { return }
        wanted = true
    }

    /// Whether the picture encoded now is one; asked once for each.
    public mutating func take(at now: Double) -> Bool {
        guard wanted else { return false }
        wanted = false
        sent = (0, now)
        inFlight = true
        return true
    }
    private var inFlight = false

    /// Its last part went, as packet `counter`.
    public mutating func went(counter: UInt64, at now: Double) {
        guard inFlight else { return }
        inFlight = false
        sent = (UInt32(truncatingIfNeeded: counter), now)
    }

    /// The encoder failed or began again.
    public mutating func again() { wanted = true; sent = nil; inFlight = false }
}
