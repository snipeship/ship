import Foundation
import Network
import StreamProtocol

/// One dial of a Mac through the remote door (docs/remote-access-plan.md §7.5): its addresses in
/// RemoteDialPolicy's order, TLS 1.3 from RemoteTLS with this device's certificate, and the first
/// attempt to reach `.ready` as the winner. The others are cancelled at once, so the Mac never
/// serves a second catalog.
///
/// - A session dial (`.session`): attempts start `stagger` apart, or at once when the one before
///   fails; each connect gives up after RemoteTLS.dialTimeout; the whole dial after `wholeDial`.
///   Pinned to the saved Mac's key.
/// - A pairing dial (`.pairing`): one address at a time (pairing is single-use: two attempts
///   reaching the Mac would spend two of its tries), each with the connect timeout. The QR path is
///   pinned to the link's key, so a relay is refused before a byte is sent; the typed path takes
///   any P-256 key and binds the one it saw into its proof.
///
/// Each address is tried by each road there is (RemoteDialPolicy.steps): the Tailscale app's tunnel, and Ship's own place on the tailnet (TailnetLibrary). By the second the
/// connection is one to 127.0.0.1, which the library carries on inside the tailnet: TLS runs from here to the Mac through both, so neither the library nor any relay reads
/// or changes it, and the pin is checked exactly as on the first road.
///
/// `.waiting(e)` ends an attempt at once (Network.framework would wait for a better path; a dial
/// with other addresses to try should not). Every callback arrives on `queue`, the client's
/// network queue, which the winner keeps.
final class RemoteConnector {
    enum Mode {
        case session(pin: Data)
        case pairing(pin: Data?)
    }

    struct Winner {
        let connection: NWConnection
        let candidate: RemoteDialPolicy.Candidate
        /// The Mac's key as this connection saw it (the pin, or on the typed path whatever it was).
        let fingerprint: Data
        /// The path went through a tunnel interface (a VPN), or through Ship's own node.
        let usedTunnel: Bool
        let road: RemoteDialPolicy.Road
    }

    /// Every attempt failed (or the dial ran out of time): the most telling failure, with the
    /// address it came from.
    struct Failed {
        let failure: RemoteDialPolicy.Failure
        let candidate: RemoteDialPolicy.Candidate?
    }

    private final class Attempt {
        let step: RemoteDialPolicy.Step
        /// Nil while the library still reaches the Mac.
        var connection: NWConnection?
        var ended = false
        /// The library's number for its part of it, while no connection of ours is up.
        var dial: Int32?
        init(_ step: RemoteDialPolicy.Step) { self.step = step }
        var candidate: RemoteDialPolicy.Candidate { step.candidate }
        /// Over, for whatever reason: nothing of it stays open.
        func stop() {
            ended = true
            connection?.cancel()
            if let dial { TailnetLibrary.shared.cancel(dial) }
            dial = nil
        }
        var usedTunnel: Bool? { step.road == .node ? true : connection?.currentPath.map { $0.usesInterfaceType(.other) } }
    }

    private let queue: DispatchQueue
    private let candidates: [RemoteDialPolicy.Candidate]
    private let mode: Mode
    private let identity: RemoteIdentity
    /// A session dial's other keys by candidate (`Candidate.key`): saved Macs whose key may answer
    /// at that address in the pin's place (RemoteDialPolicy.successors). The winner's `fingerprint`
    /// says which key it met.
    private let successors: [String: [Data]]
    // On `queue`.
    private var steps: [RemoteDialPolicy.Step] = []
    private var attempts: [Attempt] = []
    private var next = 0
    private var results: [(RemoteDialPolicy.Failure, RemoteDialPolicy.Candidate)] = []
    private var finished = false
    private var staggerItem: DispatchWorkItem?
    private var wholeItem: DispatchWorkItem?

    /// On `queue`. The winner's state handler is the caller's to replace.
    var onWinner: ((Winner) -> Void)?
    /// On `queue`, once, when no attempt won.
    var onFailed: ((Failed) -> Void)?

    init(candidates: [RemoteDialPolicy.Candidate], mode: Mode, identity: RemoteIdentity, queue: DispatchQueue,
         successors: [String: [Data]] = [:]) {
        self.candidates = candidates.filter { RemoteDialPolicy.nodeReaches($0.host) && (1...65535).contains($0.port) }
        self.successors = successors
        self.mode = mode
        self.identity = identity
        self.queue = queue
    }

    private var sequential: Bool { if case .pairing = mode { return true }; return false }

    func start() {
        queue.async { [self] in
            guard !finished else { return }
            if candidates.isEmpty { finish(); return }
            let node = TailnetLibrary.shared.forDial
            steps = RemoteDialPolicy.steps(candidates, tunnel: Tailscale.localTunnel() != nil, node: node)
            guard !steps.isEmpty else {
                results.append((RemoteDialPolicy.noRoad(node), candidates[0]))
                finish()
                return
            }
            if !sequential {
                let item = DispatchWorkItem { [weak self] in self?.outOfTime() }
                wholeItem = item
                queue.asyncAfter(deadline: .now() + RemoteDialPolicy.wholeDial, execute: item)
            }
            startNext()
        }
    }

    /// Stops every attempt; nothing is called back afterwards. Any thread.
    func cancel() {
        queue.async { [self] in
            guard !finished else { return }
            finished = true
            staggerItem?.cancel(); wholeItem?.cancel()
            for a in attempts where !a.ended { a.stop() }
        }
    }

    // MARK: On `queue`

    private func startNext() {
        guard !finished else { return }
        staggerItem?.cancel(); staggerItem = nil
        guard next < steps.count else {
            if attempts.allSatisfy(\.ended) { finish() }
            return
        }
        let step = steps[next]
        next += 1
        let attempt = Attempt(step)
        attempts.append(attempt)
        switch step.road {
        case .system:
            // Bind to the current tunnel for every attempt, including reconnects.
            // A literal destination prevents name resolution and search-domain fallbacks.
            guard let tunnel = Tailscale.localTunnel(), let source = IPv4Address(tunnel.address),
                  let destination = IPv4Address(step.candidate.host),
                  let port = NWEndpoint.Port(rawValue: UInt16(step.candidate.port)) else {
                attempt.ended = true
                results.append((.vpnOff, step.candidate))
                startNext()
                return
            }
            connect(attempt, to: destination, port: port, from: .hostPort(host: .ipv4(source), port: .any))
        case .node:
            attempt.dial = TailnetLibrary.shared.dial(host: step.candidate.host, port: step.candidate.port, timeout: Double(RemoteTLS.dialTimeout), on: queue) { [weak self] answer in
                guard let self, !attempt.ended, !self.finished else { return }     // called off (Attempt.stop)
                switch answer {
                case .failure(let e): self.end(attempt, .tailnet(e.end))
                case .success(let relay):
                    guard let port = NWEndpoint.Port(rawValue: relay.port), let from = NWEndpoint.Port(rawValue: relay.from) else {
                        self.end(attempt, .tailnet(.other))
                        return
                    }
                    self.connect(attempt, to: .loopback, port: port, from: .hostPort(host: .ipv4(.loopback), port: from))
                }
            }
        }
        if !sequential {
            let item = DispatchWorkItem { [weak self] in self?.startNext() }
            staggerItem = item
            queue.asyncAfter(deadline: .now() + RemoteDialPolicy.stagger, execute: item)
        }
    }

    private func connect(_ attempt: Attempt, to destination: IPv4Address, port: NWEndpoint.Port, from source: NWEndpoint) {
        let alpn = sequential ? RemoteTLS.pairingALPN : RemoteTLS.sessionALPN
        let pin: Data? = { switch mode { case .session(let p): return p; case .pairing(let p): return p } }()
        // The whole of trust: the pin, or on the typed pairing path any P-256 key (nil is no P-256).
        // The one TLS builder every connection to a Mac goes through (DeviceTLS).
        let others: [Data] = { if case .session = mode { return successors[attempt.candidate.key] ?? [] }; return [] }()
        let tls = DeviceTLS.options(identity: identity, alpn: alpn, pin: pin, queue: queue, alsoAccept: others)
        let params = RemoteTLS.parameters(tls: tls, dialing: true)
        params.requiredLocalEndpoint = source
        if attempt.step.road == .node { params.requiredInterfaceType = .loopback }
        params.preferNoProxies = true
        let connection = NWConnection(host: .ipv4(destination), port: port, using: params)
        attempt.connection = connection
        connection.stateUpdateHandler = { [weak self, weak attempt] state in
            guard let self, let attempt else { return }
            self.stateChanged(attempt, state)
        }
        connection.start(queue: queue)
    }

    private func stateChanged(_ attempt: Attempt, _ state: NWConnection.State) {
        guard !attempt.ended else { return }
        switch state {
        case .ready:
            guard let c = attempt.connection else { return }
            guard !finished else { attempt.ended = true; c.cancel(); return }
            finished = true
            attempt.ended = true
            attempt.dial = nil
            staggerItem?.cancel(); wholeItem?.cancel()
            for other in attempts where other !== attempt && !other.ended {
                other.stop()
            }
            c.stateUpdateHandler = nil
            let fp: Data? = RemoteTLS.peerFingerprint(c) ?? { if case .session(let p) = mode { return p }; return nil }()
            guard let fp else { c.cancel(); onFailed?(Failed(failure: .notSill, candidate: attempt.candidate)); return }
            onWinner?(Winner(connection: c, candidate: attempt.candidate, fingerprint: fp,
                             usedTunnel: attempt.usedTunnel ?? false, road: attempt.step.road))
        case .waiting(let error), .failed(let error):
            let how = Self.end(of: error)
            // By the node the Mac had answered before there was a way in; a refusal now is that way's own, on this device.
            end(attempt, attempt.step.road == .node && how == .posix(ECONNREFUSED) ? .tailnet(.other) : how)
        case .cancelled:
            end(attempt, nil)
        default:
            break
        }
    }

    /// An attempt is over: its failure counts (unless it does not, a stranger at a LAN address),
    /// and the next address starts at once.
    private func end(_ attempt: Attempt, _ how: RemoteDialPolicy.End?) {
        let usedTunnel = attempt.usedTunnel
        attempt.stop()
        if let how, let failure = RemoteDialPolicy.classify(how, candidate: attempt.candidate, usedTunnel: usedTunnel) {
            results.append((failure, attempt.candidate))
        }
        #if DEBUG
        print("remote dial: \(attempt.candidate.host):\(attempt.candidate.port) by \(attempt.step.road) ended \(how.map { "\($0)" } ?? "cancelled")")
        #endif
        guard !finished else { return }
        // The other road to the same address, right behind this one: skipped when it could only hear the same answer.
        if next < steps.count, steps[next].candidate == attempt.candidate, let how, !RemoteDialPolicy.otherRoadHelps(after: how) { next += 1 }
        startNext()
    }

    private func outOfTime() {
        guard !finished else { return }
        for a in attempts where !a.ended {
            let usedTunnel = a.usedTunnel
            a.stop()
            results.append((RemoteDialPolicy.classify(.timeout, candidate: a.candidate, usedTunnel: usedTunnel) ?? .noAnswer, a.candidate))
        }
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        staggerItem?.cancel(); wholeItem?.cancel()
        let outcome = RemoteDialPolicy.failed(results, candidates: candidates)
        onFailed?(Failed(failure: outcome.failure, candidate: outcome.candidate))
    }

    /// Network.framework's error as the policy reads it.
    static func end(of error: NWError) -> RemoteDialPolicy.End {
        switch error {
        case .posix(let code): return code == .ETIMEDOUT ? .timeout : .posix(code.rawValue)
        case .dns(let code): return .dns(code)
        case .tls(let status): return .tls(status)
        default: return .notSill
        }
    }
}
