import Foundation
import StreamProtocol

/// Ship's hold on the feeder, the small program that hands pictures to Ship Camera (Sources/SillCameraFeeder): started while
/// the switch is on and the camera is installed, started again when it ends or goes quiet. A feeder that hangs costs the
/// camera two seconds and the stream nothing. Every call and callback on `queue`.
final class CameraFeeder {
    private let queue: DispatchQueue
    private let program: URL
    private let arguments: [String]
    private var wanted = false
    private var process: Process?
    private var input: FileHandle?
    private var writer: DispatchSourceWrite?, writing = false
    private var waiting = Data()
    private var said = Data()
    private var heardAt = 0.0, startedAt = 0.0, eagerUntil = 0.0
    private var failures = 0
    private var again: DispatchWorkItem?
    private var card: String?

    /// `found` changed.
    var onFound: (() -> Void)?
    var onApps: (([String]?) -> Void)?
    /// A picture could not be shown, or was never written.
    var onBad: (() -> Void)?
    /// Whether the camera is there; nil while nothing has said (the switch off, the first moment). It stands through a
    /// feeder that ends and is started again, so the device films on.
    private(set) var found: Bool? { didSet { if found != oldValue { onFound?() } } }

    /// More than this unwritten and the feeder is not reading: pictures are dropped.
    static let most = 2 << 20
    static let quiet = 5.0

    init(queue: DispatchQueue, program: URL, arguments: [String] = []) {
        self.queue = queue; self.program = program; self.arguments = arguments
    }

    func want(_ on: Bool) {
        guard on != wanted else { return }
        wanted = on
        failures = 0
        if on { start() } else { again?.cancel(); end() }
    }

    /// Setup is under way: the camera may be there any moment.
    func soon(now: Double) {
        eagerUntil = now + 300
        guard wanted, process == nil else { return }
        again?.cancel()
        start()
    }

    func picture(_ p: LaneReceiver.Picture) {
        guard process != nil else { return }
        guard waiting.count < Self.most else { onBad?(); return }
        write(p.key ? 1 : 2, p.data)
    }
    func show(_ c: CameraPolicy.Card?) {
        let name = c?.rawValue ?? ""
        guard name != card else { return }
        card = name
        write(3, Data(name.utf8))
    }

    /// Once a second.
    func look(now: Double) {
        guard let p = process, now - heardAt > Self.quiet else { return }
        print("Camera: the feeder went quiet; starting it again.")
        kill(p.processIdentifier, SIGKILL)
        heardAt = now
    }

    private func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private func start() {
        guard wanted, process == nil else { return }
        let p = Process(), stdin = Pipe(), stdout = Pipe()
        p.executableURL = program
        p.arguments = arguments
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        p.qualityOfService = .userInteractive
        let id = ObjectIdentifier(p)
        stdout.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            self?.queue.async { self?.heard(d, id) }
        }
        p.terminationHandler = { [weak self] p in
            let code = p.terminationStatus
            self?.queue.async { self?.ended(id, code) }
        }
        do { try p.run() } catch {
            print("Camera: the feeder did not start: \(error.localizedDescription)")
            retry(30)
            return
        }
        let fd = stdin.fileHandleForWriting.fileDescriptor
        // Never a signal to Ship when the feeder goes, never a wait for it while it stays.
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        process = p
        input = stdin.fileHandleForWriting
        startedAt = now(); heardAt = startedAt
        waiting = Data(); said = Data()
        let w = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: queue)
        w.setEventHandler { [weak self] in self?.flush() }
        writer = w
        if let c = card { card = nil; show(CameraPolicy.Card(rawValue: c)) }
    }

    private func write(_ type: UInt8, _ d: Data) {
        guard input != nil else { return }
        waiting.append(type)
        withUnsafeBytes(of: UInt32(d.count).bigEndian) { waiting.append(contentsOf: $0) }
        waiting.append(d)
        flush()
    }

    private func flush() {
        guard let input else { return }
        while !waiting.isEmpty {
            let n = waiting.withUnsafeBytes { Darwin.write(input.fileDescriptor, $0.baseAddress, $0.count) }
            if n > 0 { waiting = Data(waiting.dropFirst(n)) } else if errno == EINTR { continue } else { break }
        }
        let more = !waiting.isEmpty
        if more != writing, let writer { writing = more; if more { writer.resume() } else { writer.suspend() } }
    }

    private func heard(_ d: Data, _ id: ObjectIdentifier) {
        guard let p = process, ObjectIdentifier(p) == id else { return }
        said.append(d)
        while let end = said.firstIndex(of: 10) {
            let line = said[said.startIndex..<end]
            said = Data(said[(end + 1)...])
            guard let j = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            heardAt = now()
            found = true
            if let a = j["apps"] as? [String] { onApps?(a.isEmpty ? nil : a.map { SafeText.label($0) }) }
            if j["bad"] != nil { onBad?() }
        }
        if said.count > 1 << 16 { said = Data() }
    }

    private func ended(_ id: ObjectIdentifier, _ code: Int32) {
        guard let p = process, ObjectIdentifier(p) == id else { return }
        let lived = now() - startedAt
        drop()
        onApps?(nil)
        guard wanted else { return }
        // 3: no camera on this Mac. Another end: at once, then ever later.
        if code == 3 { found = false; retry(now() < eagerUntil ? 1.5 : 60); return }
        failures = lived > 60 ? 1 : failures + 1
        if failures > 4 { found = false }
        print("Camera: the feeder ended (\(code)); starting it again.")
        retry(min(30, 0.3 * pow(2, Double(failures - 1))))
    }

    private func retry(_ after: Double) {
        again?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.start() }
        again = w
        queue.asyncAfter(deadline: .now() + after, execute: w)
    }

    private func drop() {
        if let writer { if !writing { writer.resume() }; writer.cancel() }
        writer = nil; writing = false
        try? input?.close()
        input = nil
        process = nil
    }

    /// Its input closed: it stops the camera and ends.
    private func end() {
        drop()
        found = nil
        onApps?(nil)
    }
}
