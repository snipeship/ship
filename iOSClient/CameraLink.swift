import CoreMedia
import CoreVideo
import Foundation
import StreamProtocol

/// The camera's pictures on their way to the Mac: encoded only when the link takes one, cut, sealed and sent over UDP in
/// their time, with the Mac's reports deciding how fast (CameraRate, CameraPacer, CameraRefresh). One for each lane the Mac
/// opens. All of it on `queue`. Foundation and VideoToolbox only: Scripts/camera-check runs it against a real test host.
final class CameraLink {
    enum State: Equatable {
        case starting, flowing
        /// Nothing ever came back: UDP does not get through.
        case blocked
        /// Not even the smallest picture fits, or nothing has come back for a while.
        case weak
    }

    let address: CameraLane.Address
    let queue: DispatchQueue
    /// On `queue`.
    var onState: ((State) -> Void)?
    private(set) var state = State.starting { didSet { if state != oldValue { onState?(state) } } }

    private let software: Bool
    private var seal: LaneSeal
    private var rate = CameraRate(), pacer = CameraPacer(), needs = CameraRefresh()
    private var socket: Int32 = -1
    private var source: DispatchSourceRead?, timer: DispatchSourceTimer?, clock: DispatchSourceTimer?
    private var encoder: CameraEncoder?, rung = 0, busy = false, making = false
    /// Where encoders are made and given pictures: the first ones take a tenth of a second or more, and the lane goes on.
    private static let maker = DispatchQueue(label: "sill.camera.encoder", qos: .userInteractive)
    private var frame: UInt32 = 0, lastKey: UInt32?, sent: UInt64 = 0
    private var began = 0.0, heardAt: Double?, greetedAt = 0.0, takenAt = 0.0
    private var over = false
    /// For a check's and the log's sake.
    /// `skipped` for the link's sake, `late` because the encoder still had the one before.
    private(set) var encoded = 0, skipped = 0, late = 0, bytes = 0
    var bitrate: Int { rate.bitrate }
    var roundTrip: Double { rate.roundTrip }

    init(address: CameraLane.Address, queue: DispatchQueue, software: Bool = false) {
        self.address = address; self.queue = queue; self.software = software
        seal = LaneSeal(address, host: false)
    }
    deinit { source?.cancel(); timer?.cancel(); clock?.cancel() }

    /// Sends to `host`, an address in figures, at `port`, from now on; over `given`, a socket already bound, when a relay takes only that one's port.
    func start(host: String, port: Int, socket given: Int32? = nil) {
        guard !over else { given.map { _ = close($0) }; return }
        // Again, over another way: the old one's socket goes, the lane's numbers go on.
        source?.cancel(); source = nil
        socket = -1
        guard let s = given ?? Self.open(host) else { state = .blocked; return }
        guard Self.connect(s, host, port) else { close(s); state = .blocked; return }
        socket = s
        if heardAt == nil { began = now }
        rate.started(at: now)
        let r = DispatchSource.makeReadSource(fileDescriptor: s, queue: queue)
        r.setEventHandler { [weak self] in self?.read() }
        r.setCancelHandler { close(s) }
        r.resume()
        source = r
        guard clock == nil else { return }
        let c = DispatchSource.makeTimerSource(queue: queue)
        c.schedule(deadline: .now(), repeating: 0.25, leeway: .milliseconds(20))
        c.setEventHandler { [weak self] in self?.look() }
        c.resume()
        clock = c
        make(0)               // before the first picture is there
    }

    private func make(_ next: Int) {
        making = true
        let r = CameraFormat.ladder[next], software = software
        Self.maker.async { [weak self] in
            let e = CameraEncoder(width: r.width, height: r.height, fps: r.fps, software: software)
            self?.queue.async {
                guard let self, !self.over else { return }
                self.making = false
                self.rung = next
                self.encoder = e
                self.needs.again()
            }
        }
    }

    func stop() {
        over = true
        source?.cancel(); source = nil
        timer?.cancel(); timer = nil
        clock?.cancel(); clock = nil
        encoder = nil
        pacer.clear()
        onState = nil
    }

    /// A picture from the camera: taken when the link has room for it and the encoder is free, else let go.
    func offer(_ image: CVPixelBuffer, at pts: CMTime) {
        let t = now
        guard !busy else { late += 1; return }
        guard !over, socket >= 0, pacer.takes(pace: rate.pace), !rate.waits(at: t), !rate.silent(at: t) else { skipped += 1; return }
        let next = CameraFormat.rung(for: rate.bitrate, from: rung)
        let r = CameraFormat.ladder[next]
        if r.fps < CameraFormat.fps, t - takenAt < 0.8 / Double(r.fps) { return }
        // The old size goes on until the new one's encoder is there.
        if !making, next != rung || encoder == nil { make(next) }
        guard let encoder else { late += 1; return }
        let whole = needs.take(at: t)
        let captured = CameraLane.ticks(pts.seconds)
        busy = true
        takenAt = t
        let bitrate = rate.bitrate, keyBytes = rate.keyBytes
        Self.maker.async { [weak self] in
            encoder.set(bitrate: bitrate, keyBytes: keyBytes)
            let ok = encoder.encode(image, at: pts, whole: whole) { [weak self] o in
                self?.queue.async { self?.encoded(o, whole: whole, captured: captured) }
            }
            if !ok { self?.queue.async { self?.busy = false; self?.encoder = nil } }
        }
    }

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    private func encoded(_ o: CameraEncoder.Output?, whole: Bool, captured: UInt32) {
        busy = false
        guard !over else { return }
        guard let o else { if whole { needs.again() }; return }
        let parts = LanePart.cut(CameraPicture.pack(sets: o.sets, unit: o.unit), frame: frame, captured: captured, flags: o.key ? LanePart.key : 0)
        guard !parts.isEmpty else { needs.again(); return }         // too big for a lane: a whole one in its place
        if o.key { lastKey = frame }
        frame &+= 1
        encoded += 1
        pacer.add(parts)
        pump()
    }

    private func pump() {
        guard socket >= 0 else { return }
        let t = now
        let d = pacer.due(at: t, pace: rate.pace)
        for p in d.parts {
            guard let counter = put(p.serialized(sent: CameraLane.ticks(t))) else { continue }
            if p.frame == lastKey, p.flags & LanePart.again == 0, p.index + 1 == p.count { needs.went(counter: counter, at: t) }
        }
        timer?.cancel()
        timer = nil
        guard let next = d.next else { return }
        let w = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        w.schedule(deadline: .now() + max(0.0003, next - now), leeway: .microseconds(200))
        w.setEventHandler { [weak self] in self?.pump() }
        w.resume()
        timer = w
    }

    /// A packet, sealed: its counter, or nil when it did not go.
    private func put(_ plain: Data) -> UInt64? {
        guard let p = seal.seal(plain) else { return nil }
        sent += 1                       // as LaneSeal counts: from one
        let counter = sent
        bytes += p.count
        _ = p.withUnsafeBytes { send(socket, $0.baseAddress, $0.count, 0) }      // a full buffer or a lost way: as lost on the way
        return counter
    }

    private func look() {
        let t = now
        if rate.silent(at: t) || heardAt == nil {
            // A small sign now and then, so the Mac's word finds its way back; what comes after stands by itself.
            if t - greetedAt >= 0.24 { greetedAt = t; _ = put(Data()) }
            if rate.silent(at: t) { pacer.clear(); needs.again() }
        }
        if let h = heardAt { state = t - h > 3 || rate.tooWeak ? .weak : .flowing } else if t - began > 4 { state = .blocked }
    }

    private func read() {
        var b = [UInt8](repeating: 0, count: 2048)
        while true {
            let n = recv(socket, &b, b.count, 0)
            guard n > 0 else { return }
            guard let o = seal.open(Data(b[0..<n])), let r = LaneReport.parse(o.plain) else { continue }
            let t = now
            heardAt = t
            rate.heard(r, at: t)
            needs.heard(r, roundTrip: rate.roundTrip, at: t)
            pacer.asked(r.missing)
            if !r.missing.isEmpty { pump() }
            if state != .weak { state = .flowing }
        }
    }

    // MARK: The socket

    /// A socket that can reach `host`; its own port on 127.0.0.1 is known before anything is sent (`port(of:)`), as a relay asks.
    static func open(_ host: String) -> Int32? {
        let v6 = host.contains(":")
        let s = Darwin.socket(v6 ? AF_INET6 : AF_INET, SOCK_DGRAM, 0)
        guard s >= 0 else { return nil }
        _ = fcntl(s, F_SETFL, O_NONBLOCK)
        var room = Int32(256 << 10), video = Int32(NET_SERVICE_TYPE_VI), one = Int32(1)
        setsockopt(s, SOL_SOCKET, SO_SNDBUF, &room, 4)
        setsockopt(s, SOL_SOCKET, SO_NET_SERVICE_TYPE, &video, 4)
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
        return s
    }
    /// Binds `s` to 127.0.0.1 and says its port.
    static func loopbackPort(_ s: Int32) -> UInt16? {
        var a = sockaddr_in(), n = socklen_t(MemoryLayout<sockaddr_in>.size)
        a.sin_len = UInt8(n); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        let ok = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, n) == 0 && getsockname(s, $0, &n) == 0 } }
        return ok ? UInt16(bigEndian: a.sin_port) : nil
    }
    /// Figures only: nothing here asks a name server.
    private static func connect(_ s: Int32, _ host: String, _ port: Int) -> Bool {
        let p = UInt16(clamping: port).bigEndian, zone = host.split(separator: "%", maxSplits: 1)
        var four = sockaddr_in(), six = sockaddr_in6()
        if let first = zone.first, inet_pton(AF_INET, String(first), &four.sin_addr) == 1 {      // "100.64.0.1%utun4" too
            four.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); four.sin_family = sa_family_t(AF_INET); four.sin_port = p
            return withUnsafePointer(to: &four) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } } == 0
        }
        guard let first = zone.first, inet_pton(AF_INET6, String(first), &six.sin6_addr) == 1 else { return false }
        six.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size); six.sin6_family = sa_family_t(AF_INET6); six.sin6_port = p
        if zone.count == 2 { six.sin6_scope_id = if_nametoindex(String(zone[1])) }
        return withUnsafePointer(to: &six) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) } } == 0
    }
}
