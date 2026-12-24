import Foundation
import Network

/// One lane's UDP socket on this Mac, on the address the device's own connection came to, so what listens is as reachable as
/// that and no more. It answers only where a packet that proved itself came from.
final class CameraLaneSocket {
    let port: Int
    private let fd: Int32
    private let source: DispatchSourceRead
    private var peer: (sockaddr_storage, socklen_t)?

    /// `take` opens a packet; true makes its sender the one answered.
    init?(local: NWEndpoint?, queue: DispatchQueue, take: @escaping (Data) -> Bool) {
        guard var address = Self.address(local) else { return nil }
        let size = address.ss_family == sa_family_t(AF_INET6) ? MemoryLayout<sockaddr_in6>.size : MemoryLayout<sockaddr_in>.size
        let s = socket(Int32(address.ss_family), SOCK_DGRAM, 0)
        guard s >= 0 else { return nil }
        var room = Int32(1 << 20)
        setsockopt(s, SOL_SOCKET, SO_RCVBUF, &room, 4)
        _ = fcntl(s, F_SETFL, O_NONBLOCK)
        let bound = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(size)) } }
        var got = sockaddr_storage(), n = socklen_t(MemoryLayout<sockaddr_storage>.size)
        guard bound == 0, withUnsafeMutablePointer(to: &got, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &n) } }) == 0 else { close(s); return nil }
        fd = s
        // The port lies at the same place in both kinds of address.
        port = withUnsafeBytes(of: &got) { Int($0[2]) << 8 | Int($0[3]) }
        source = DispatchSource.makeReadSource(fileDescriptor: s, queue: queue)
        source.setEventHandler { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 2048)
            for _ in 0..<256 {
                var from = sockaddr_storage(), size = socklen_t(MemoryLayout<sockaddr_storage>.size)
                let k = withUnsafeMutablePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(s, &buffer, buffer.count, 0, $0, &size) } }
                guard k >= 0, let self else { return }
                if take(Data(buffer[0..<k])) { self.peer = (from, size) }
            }
        }
        source.setCancelHandler { close(s) }
        source.resume()
    }

    func answer(_ d: Data) {
        guard var p = peer else { return }
        _ = d.withUnsafeBytes { b in withUnsafePointer(to: &p.0) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, b.baseAddress, b.count, 0, $0, p.1) } } }
    }

    func stop() { source.cancel() }
    deinit { source.cancel() }

    private static func address(_ e: NWEndpoint?) -> sockaddr_storage? {
        guard case .hostPort(let host, _)? = e else { return nil }
        var s = sockaddr_storage()
        func v4(_ raw: Data) {
            withUnsafeMutablePointer(to: &s) { $0.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { a in
                a.pointee.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.pointee.sin_family = sa_family_t(AF_INET)
                withUnsafeMutableBytes(of: &a.pointee.sin_addr) { _ = raw.copyBytes(to: $0) }
            } }
        }
        switch host {
        case .ipv4(let a): v4(a.rawValue)
        case .ipv6(let a):
            if let mapped = a.asIPv4 { v4(mapped.rawValue); break }
            withUnsafeMutablePointer(to: &s) { $0.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { x in
                x.pointee.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size); x.pointee.sin6_family = sa_family_t(AF_INET6)
                x.pointee.sin6_scope_id = UInt32(a.interface?.index ?? 0)
                withUnsafeMutableBytes(of: &x.pointee.sin6_addr) { _ = a.rawValue.copyBytes(to: $0) }
            } }
        default: return nil
        }
        return s
    }
}
