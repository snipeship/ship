import Foundation
import SystemConfiguration
import StreamProtocol

/// Watch local network configuration for Tailscale connecting or changing addresses.
final class Reachability: @unchecked Sendable {
    struct Snapshot: Equatable, Sendable {
        let tunnel: Tailscale.Tunnel?
        var serviceNames: [String: String] {
            guard let tunnel else { return [:] }
            return [tunnel.name: "Tailscale"]
        }
    }

    private let queue = DispatchQueue(label: "sill.reachability", qos: .utility)
    private let onChange: @MainActor (Snapshot) -> Void
    private var store: SCDynamicStore?
    private var readScheduled = false
    private var stopped = false

    static let coalesce: TimeInterval = 0.5

    init(onChange: @escaping @MainActor (Snapshot) -> Void) {
        self.onChange = onChange
    }

    /// Starts watching and delivers a first snapshot.
    func start() {
        queue.async { [self] in
            guard store == nil, !stopped else { return }
            var context = SCDynamicStoreContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                                retain: nil, release: nil, copyDescription: nil)
            guard let s = SCDynamicStoreCreate(nil, "Sill remote access" as CFString, { _, _, info in
                guard let info else { return }
                Unmanaged<Reachability>.fromOpaque(info).takeUnretainedValue().changed()
            }, &context) else { return }
            let patterns = ["State:/Network/Service/[^/]+/IPv4", "State:/Network/Interface/[^/]+/IPv4",
                            "State:/Network/Global/IPv4", "Setup:/Network/Service/[^/]+(/Interface)?"]
            SCDynamicStoreSetNotificationKeys(s, nil, patterns as CFArray)
            SCDynamicStoreSetDispatchQueue(s, queue)
            store = s
            changed()
        }
    }

    /// Stops watching. Nothing is delivered afterwards.
    func stop() {
        queue.async { [self] in
            stopped = true
            if let s = store { SCDynamicStoreSetDispatchQueue(s, nil) }
            store = nil
        }
    }

    /// On `queue`: one read after the burst settles.
    private func changed() {
        guard !readScheduled, !stopped else { return }
        readScheduled = true
        queue.asyncAfter(deadline: .now() + Self.coalesce) { [self] in
            readScheduled = false
            guard !stopped else { return }
            InterfaceSnapshot.shared.invalidate()
            let snapshot = Self.read()
            let deliver = onChange
            Task { @MainActor in deliver(snapshot) }
        }
    }

    static func read() -> Snapshot {
        Snapshot(tunnel: Tailscale.localTunnel())
    }
}

package enum ReachabilityReport {
    package static func lines() -> [String] {
        guard let tunnel = Tailscale.localTunnel() else { return ["No Tailscale IPv4 tunnel is active."] }
        return ["Tailscale  \(tunnel.address)  (\(tunnel.name))"]
    }
}
