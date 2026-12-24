import Foundation
import Network
import Security
import StreamProtocol

/// The Mac's side of the devices' cameras (kind 46 and the live lane; docs/iphone-mic-camera-plan.md): CameraPolicy decides whose
/// it is, a lane is opened for that device alone while an app here watches, its pictures go to the feeder. All of it on
/// `queue`, `sill.camera`; the main actor hears only of changes.
final class CameraReceiver: @unchecked Sendable {
    let queue: DispatchQueue
    private var policy = CameraPolicy.Host()
    private let feeder: CameraFeeder
    private let gate: LockGate
    private let testLog: Bool
    private let versions: () -> (installed: Int?, bundled: Int?)
    private var unlocked = false
    private var ids: [ObjectIdentifier: Int] = [:]
    private var connections: [Int: NWConnection] = [:]
    private var said: [Int: (word: CameraWord, at: Double)] = [:]
    private var nextID = 1, seconds = 0
    private var lane: Lane?
    private var ticker: DispatchSourceTimer?, second: DispatchSourceTimer?
    private var setup: CameraSetup.State?
    private var inUse: ObjectIdentifier??

    private final class Lane {
        let session: Int
        let address: CameraLane.Address
        let socket: CameraLaneSocket
        let since: Double
        var seal: LaneSeal
        var receiver = LaneReceiver()
        var pictureAt: Double?
        var shown = 0, bytes = 0, lastLost = 0
        init(session: Int, address: CameraLane.Address, socket: CameraLaneSocket, since: Double) {
            self.session = session; self.address = address; self.socket = socket; self.since = since
            seal = LaneSeal(address, host: true)
        }
    }

    var send: ((CameraWord, NWConnection) -> Void)?
    var onSetup: ((CameraSetup.State) -> Void)?
    /// The connection whose camera an app here sees (nil: none).
    var onInUse: ((ObjectIdentifier?) -> Void)?

    init(queue: DispatchQueue, feeder: CameraFeeder, gate: LockGate, testLog: Bool, versions: @escaping () -> (installed: Int?, bundled: Int?)) {
        self.queue = queue; self.feeder = feeder; self.gate = gate; self.testLog = testLog; self.versions = versions
    }

    func start(switchOn: Bool) {
        let open = gate.reading == .unlocked
        queue.async { [self] in
            unlocked = open
            feeder.onFound = { [weak self] in self?.look() }
            feeder.onApps = { [weak self] apps in
                guard let self else { return }
                policy.watched(by: apps, at: now)
                if apps == nil { queue.asyncAfter(deadline: .now() + CameraPolicy.Host.linger + 0.01) { [weak self] in self?.update() } }
                update()
            }
            feeder.onBad = { [weak self] in guard let self else { return }; lane?.receiver.undecodable(at: now) }
            policy.switchOn = switchOn
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
            t.setEventHandler { [weak self] in self?.everySecond() }
            t.resume()
            second = t
            look()
        }
    }

    // MARK: From the coordinator (the main actor)

    /// A device whose hello says it has a camera for this Mac.
    func joined(_ c: NWConnection, key: Data?, paired: Bool, name: String) {
        queue.async { [self] in
            guard ids[ObjectIdentifier(c)] == nil else { return }
            let id = nextID
            nextID += 1
            ids[ObjectIdentifier(c)] = id
            connections[id] = c
            policy.joined(id, key: key.map { Base64URL.encode($0) }, name: name, paired: paired)
            update()
        }
    }
    func left(_ c: NWConnection) {
        queue.async { [self] in
            guard let id = ids.removeValue(forKey: ObjectIdentifier(c)) else { return }
            connections[id] = nil
            said[id] = nil
            policy.left(id)
            update()
        }
    }
    func syncPaired(_ now: [ObjectIdentifier: Bool]) {
        queue.async { [self] in
            var changed = false
            for (oid, on) in now {
                guard let id = ids[oid], policy.sessions[id]?.paired != on else { continue }
                policy.paired(id, on)
                changed = true
            }
            if changed { update() }
        }
    }
    func revoked(_ c: NWConnection) { syncPaired([ObjectIdentifier(c): false]) }
    func setSwitch(_ on: Bool) {
        queue.async { [self] in
            guard policy.switchOn != on else { return }
            policy.switchOn = on
            look()
        }
    }
    func setUnlocked(_ on: Bool) { queue.async { [self] in unlocked = on; update() } }
    /// The person sets it up now, or removed it.
    func setupChanged() { queue.async { [self] in feeder.soon(now: now); look() } }
    func received(_ payload: Data, from c: NWConnection) {
        guard payload.count <= 1024, let o = Wire.decode(CameraOffer.self, from: payload) else { return }
        queue.async { [self] in
            guard let id = ids[ObjectIdentifier(c)] else { return }
            policy.offered(id, o)
            if testLog { print("Test camera: \(policy.sessions[id]?.name ?? "?") offers \(o.on ? "on" : "off")\(o.claim == true ? ", claims" : "")\(o.pause.map { ", paused: \($0)" } ?? "")") }
            update()
        }
    }

    // MARK: On `queue`

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    private func everySecond() {
        feeder.look(now: now)
        seconds += 1
        if policy.switchOn || seconds % 10 == 0 { look() }
        if let l = lane, testLog {
            print("Test camera: \(l.shown) pictures, \(l.bytes * 8 / 1000) kbit/s, \(l.receiver.lost - l.lastLost) given up")
        }
        if let l = lane {
            Stats.shared.bump("cam.pictures", by: l.shown)
            Stats.shared.bump("cam.lost", by: l.receiver.lost - l.lastLost)
            (l.shown, l.bytes, l.lastLost) = (0, 0, l.receiver.lost)
        }
    }

    /// The setup's state, and whether the feeder runs.
    private func look() {
        let v = versions()
        feeder.want(policy.switchOn && v.installed != nil)
        let s = CameraSetup.state(installed: v.installed, bundled: v.bundled, found: feeder.found)
        if s != setup { setup = s; onSetup?(s) }
        update()
    }

    private func update() {
        let t = now
        policy.ready = feeder.found == true
        // Never on the coordinator's word alone: the gate knows of a lock first.
        policy.unlocked = unlocked && gate.reading == .unlocked
        let films = policy.films(at: t)
        if let l = lane, l.session != films { close(l) }
        if lane == nil, let id = films { open(id, t) }
        for (id, c) in connections {
            var w = policy.word(for: id, at: t)
            if w.state == CameraWord.wanted {
                guard let l = lane, l.session == id else { continue }
                w.lane = l.address
            }
            if let s = said[id], s.word == w, w.state != CameraWord.wanted || t - s.at < CameraWord.repeats { continue }
            said[id] = (w, t)
            send?(w, c)
        }
        let user = lane.flatMap { l in connections[l.session].map { ObjectIdentifier($0) } }
        if inUse == nil || inUse! != user { inUse = .some(user); onInUse?(user) }
        card(t)
    }

    private func card(_ t: Double) {
        feeder.show(policy.card(picturesAgo: lane?.pictureAt.map { t - $0 }, wantedFor: lane.map { t - $0.since } ?? 0))
    }

    private func open(_ id: Int, _ t: Double) {
        guard let c = connections[id] else { return }
        var key = Data(count: 32), number: UInt32 = 0
        guard key.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }) == 0,
              withUnsafeMutableBytes(of: &number, { SecRandomCopyBytes(kSecRandomDefault, 4, $0.baseAddress!) }) == 0 else { return }
        guard let socket = CameraLaneSocket(local: c.currentPath?.localEndpoint, queue: queue, take: { [weak self] d in self?.packet(d) ?? false }) else {
            print("Camera: no way in for \(policy.sessions[id]?.name ?? "a device")’s pictures.")
            return
        }
        let l = Lane(session: id, address: .init(id: number, port: socket.port, key: key), socket: socket, since: t)
        lane = l
        print("Camera: \(policy.sessions[id]?.name ?? "a device") is Ship Camera now\(policy.app(at: t).map { ", for \($0)" } ?? "").")
        let k = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        k.schedule(deadline: .now() + 0.004, repeating: 0.004, leeway: .nanoseconds(0))
        k.setEventHandler { [weak self] in self?.tick() }
        k.resume()
        ticker = k
    }

    private func close(_ l: Lane) {
        l.socket.stop()
        lane = nil
        ticker?.cancel()
        ticker = nil
        print("Camera: \(policy.sessions[l.session]?.name ?? "a device") stopped.")
    }

    private func packet(_ d: Data) -> Bool {
        guard let l = lane, let o = l.seal.open(d) else { return false }
        l.bytes += d.count
        guard let p = LanePart.parse(o.plain) else { l.receiver.greeted(); return true }
        show(l.receiver.received(p, counter: o.counter, size: d.count, at: now), l)
        return true
    }

    private func tick() {
        guard let l = lane else { return }
        let k = l.receiver.tick(at: now)
        show(k.pictures, l)
        if let r = k.report, let s = l.seal.seal(r.serialized()) { l.socket.answer(s) }
    }

    private func show(_ pictures: [LaneReceiver.Picture], _ l: Lane) {
        guard !pictures.isEmpty else { return }
        l.pictureAt = now
        l.shown += pictures.count
        card(now)
        pictures.forEach(feeder.picture)
    }
}
