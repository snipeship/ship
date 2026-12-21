import Foundation
import Darwin

/// The two apps use literal IPv4 addresses only. A tunnel and address range
/// constrain routing, while pairing and pinned TLS authenticate the peer.
public enum Tailscale {
    public struct Tunnel: Equatable, Sendable {
        public let name: String
        public let address: String
    }

    /// Tailscale device pool, excluding its internal services and ChromeOS range.
    public static func isDevice(_ host: String) -> Bool {
        let octets = host.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4, octets[0] == "100",
              let second = UInt8(octets[1]), (64...127).contains(second),
              let third = UInt8(octets[2]), let fourth = UInt8(octets[3]),
              host == "100.\(second).\(third).\(fourth)" else { return false }
        switch (second, third) {
        case (100, 0), (100, 100), (115, 92...93): return false
        default: return true
        }
    }

    /// Read the OS tunnel addresses without DNS or a request to a Tailscale daemon.
    /// Fail closed if more than one tunnel could be the tailnet.
    public static func localTunnel() -> Tunnel? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(first) }
        var result: Tunnel?
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let iface = entry.pointee
            guard let sa = iface.ifa_addr, Int32(sa.pointee.sa_family) == AF_INET,
                  iface.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            let name = String(cString: iface.ifa_name)
            guard name.hasPrefix("utun") else { continue }
            var ip = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &ip, &buffer, socklen_t(buffer.count)) != nil else { continue }
            let address = String(cString: buffer)
            guard isDevice(address) else { continue }
            guard result == nil else { return nil }
            result = Tunnel(name: name, address: address)
        }
        return result
    }
}
