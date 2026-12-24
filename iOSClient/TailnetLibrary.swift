import Foundation
import Security
#if canImport(CShipTailscale)
import CShipTailscale
#endif

/// Tailscale's own library (Tailscale/, Go), behind plain Swift values. Without it in the build (Scripts/build-tailscale.sh has not run) every call
/// does nothing and `isLinked` is false.
///
/// Its calls wait on the network or on the library's own locks, so none is ever made on the main thread: starting, stopping and what must keep its order go
/// through `control`; asking for the status, dialing and the look on the return to the foreground through `concurrent`, since a dial must not wait for those.
final class TailnetLibrary: @unchecked Sendable {
    static let shared = TailnetLibrary()

    static var isLinked: Bool {
        #if canImport(CShipTailscale)
        return true
        #else
        return false
        #endif
    }

    /// The way in to a Mac: for one connection to 127.0.0.1 `port`, made from 127.0.0.1 `from` within a few seconds. The library turns any other away.
    struct Relay { let port: UInt16, from: UInt16 }

    enum Start: Equatable {
        case started
        /// Nothing in the Keychain and nobody asked to connect: a node that was signed out, or a device restored from another's backup.
        case noKey
        case keychainFailed
        case failed
    }

    private let control = DispatchQueue(label: "com.sill.tailnet.control", qos: .userInitiated)
    private let concurrent = DispatchQueue(label: "com.sill.tailnet", qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()
    // Under `lock`.
    private var last: TailnetReport?
    private var expected = false
    private var pending = false
    private var lastDial: Int32 = 0
    /// The dials under way, and those of them that nobody wants any more.
    private var dialing: Set<Int32> = [], calledOff: Set<Int32> = []
    /// Kept until the key is gone: a sign-out that the app did not live to finish is finished before the next start.
    private static let signingOutKey = "Sill.tailnetSigningOut"
    /// Entered while a start is under way, which a dial waits for.
    private let starting = DispatchGroup()

    private init() {}

    /// The node, as a dial needs to know it. Any thread.
    var forDial: RemoteDialPolicy.Node {
        lock.lock(); defer { lock.unlock() }
        return TailnetPolicy.forDial(last, expected: expected)
    }

    /// A start is coming: from now on a dial counts on the node and waits for it, though it still has to read its key and learn the network.
    func expect() {
        lock.lock(); defer { lock.unlock() }
        expected = true
        if !pending { pending = true; starting.enter() }
    }

    private func arrived(_ on: Bool) {
        lock.lock(); defer { lock.unlock() }
        if !on { expected = false; last = nil }
        if pending { pending = false; starting.leave() }
    }

    /// Starts the node, or does nothing when it runs. `ifNew`: go on without a key, for a first sign-in.
    func start(hostname: String, interface: String, ifNew: Bool) async -> Start {
        expect()
        return await withCheckedContinuation { done in
            control.async { [self] in
                let outcome = startNow(hostname: hostname, interface: interface, ifNew: ifNew)
                arrived(outcome == .started)
                done.resume(returning: outcome)
            }
        }
    }

    private func startNow(hostname: String, interface: String, ifNew: Bool) -> Start {
        #if canImport(CShipTailscale)
        if UserDefaults.standard.bool(forKey: Self.signingOutKey), !Self.forget() { return .keychainFailed }
        let state: Data
        switch TailnetKeychain.read() {
        case .success(let kept?): state = kept
        case .success(nil):
            guard ifNew else { return .noKey }
            state = Data()
        // Starting with nothing would make this a new device and write over the key that could not be read.
        case .failure: return .keychainFailed
        }
        guard let folder = try? Self.folder(create: true) else { return .failed }
        let failure = state.withUnsafeBytes { bytes in
            Self.with(folder.path, hostname, interface) { path, name, ifName in
                ship_ts_start(path, name, ifName, UnsafeMutableRawPointer(mutating: bytes.baseAddress), Int32(bytes.count)) { bytes, count in
                    guard let bytes, count > 0 else { return TailnetKeychain.delete() ? 0 : 1 }
                    return TailnetKeychain.write(Data(bytes: bytes, count: Int(count))) ? 0 : 1
                }
            }
        }
        guard let words = Self.take(failure) else { return .started }
        #if DEBUG
        print("tailnet: did not start: \(words)")
        #endif
        _ = words
        return .failed
        #else
        return .failed
        #endif
    }

    /// What the library says of itself now.
    func report() async -> TailnetReport? {
        #if canImport(CShipTailscale)
        return await on(concurrent) { [self] in
            guard let json = Self.take(ship_ts_status()), let r = try? JSONDecoder().decode(TailnetReport.self, from: Data(json.utf8)) else { return nil }
            lock.lock(); defer { lock.unlock() }
            if expected { last = r }
            return r
        }
        #else
        return nil
        #endif
    }

    /// Asks for a new sign-in page: the library asks by itself only as it starts.
    func login() async {
        #if canImport(CShipTailscale)
        await on(concurrent) { _ = Self.take(ship_ts_login()) }
        #endif
    }

    func networkChanged(interface: String) {
        #if canImport(CShipTailscale)
        control.async { interface.withCString { ship_ts_network_changed(UnsafeMutablePointer(mutating: $0)) } }
        #endif
    }

    /// The return to the foreground: a node that hears nothing for `silence` seconds gives way to a fresh one with the same key. True when it did.
    @discardableResult
    func resume(interface: String, silence: Double) async -> Bool {
        #if canImport(CShipTailscale)
        return await on(concurrent) {
            interface.withCString { ship_ts_resume(UnsafeMutablePointer(mutating: $0), Int32(silence * 1000)) } == 1
        }
        #else
        return false
        #endif
    }

    /// Ends the node; `forget` signs this device out first and deletes its key and its files, whether or not Tailscale could be told.
    /// In order with `start`: one asked for next begins after this has ended.
    func stop(forget: Bool) {
        arrived(false)
        #if canImport(CShipTailscale)
        if forget { UserDefaults.standard.set(true, forKey: Self.signingOutKey) }
        control.async {
            if forget { _ = Self.take(ship_ts_logout()) }
            _ = ship_ts_stop(5000)
            if forget { _ = Self.forget() }
        }
        #endif
    }

    #if canImport(CShipTailscale)
    /// This device's key and the library's files, gone. False when the Keychain would not: tried again before the next start.
    private static func forget() -> Bool {
        guard TailnetKeychain.delete() else { return false }
        if let folder = try? folder(create: false) { try? FileManager.default.removeItem(at: folder) }
        UserDefaults.standard.removeObject(forKey: signingOutKey)
        return true
    }
    #endif

    /// Reaches `host`:`port` over the tailnet, within `timeout` seconds, a node still coming up included. Calls back on `queue`.
    /// The number it returns calls the dial off (`cancel`).
    @discardableResult
    func dial(host: String, port: Int, timeout: Double, on queue: DispatchQueue, done: @escaping (Result<Relay, TailnetDialError>) -> Void) -> Int32 {
        lock.lock()
        lastDial += 1
        let id = lastDial
        dialing.insert(id)
        lock.unlock()
        #if canImport(CShipTailscale)
        concurrent.async { [self] in
            let began = DispatchTime.now()
            _ = starting.wait(timeout: began + timeout)
            guard !isCalledOff(id, over: false) else {
                _ = isCalledOff(id, over: true)
                queue.async { done(.failure(TailnetDialError(end: .other))) }
                return
            }
            let left = timeout - Double(DispatchTime.now().uptimeNanoseconds - began.uptimeNanoseconds) / 1e9
            var from: Int32 = 0
            let answer = host.withCString { ship_ts_dial(id, UnsafeMutablePointer(mutating: $0), Int32(port), Int32(max(0.1, left) * 1000), &from) }
            if isCalledOff(id, over: true) { ship_ts_cancel(id) }      // between the two looks: the library had not heard of it yet
            let result: Result<Relay, TailnetDialError>
            if let p = UInt16(exactly: answer), let f = UInt16(exactly: from), p > 0, f > 0 { result = .success(Relay(port: p, from: f)) } else {
                result = .failure(TailnetDialError(code: answer))
            }
            queue.async { done(result) }
        }
        #else
        _ = isCalledOff(id, over: true)
        queue.async { done(.failure(TailnetDialError(end: .notRunning))) }
        #endif
        return id
    }

    /// A way for the camera's datagrams to `host`:`port`: the 127.0.0.1 port that carries them, for the app's own port `from` alone; nil when there is
    /// none. Calls back on `queue`; `cancel` closes it.
    func lane(host: String, port: Int, from: UInt16, on queue: DispatchQueue, done: @escaping (UInt16?) -> Void) -> Int32 {
        lock.lock()
        lastDial += 1
        let id = lastDial
        dialing.insert(id)
        lock.unlock()
        #if canImport(CShipTailscale)
        concurrent.async { [self] in
            let answer = isCalledOff(id, over: false) ? -5 : host.withCString { ship_ts_lane(id, UnsafeMutablePointer(mutating: $0), Int32(port), Int32(from), 4000) }
            if isCalledOff(id, over: true) { ship_ts_cancel(id) }
            queue.async { done(answer > 0 ? UInt16(exactly: answer) : nil) }
        }
        #else
        _ = isCalledOff(id, over: true)
        queue.async { done(nil) }
        #endif
        return id
    }

    /// Nobody wants that dial any more: it ends, or the way in it opened closes. Left alone, each would hold one of the Mac's two places for this device.
    func cancel(_ id: Int32) {
        lock.lock()
        if dialing.contains(id) { calledOff.insert(id) }
        lock.unlock()
        #if canImport(CShipTailscale)
        concurrent.async { ship_ts_cancel(id) }
        #endif
    }

    private func isCalledOff(_ id: Int32, over: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard over else { return calledOff.contains(id) }
        dialing.remove(id)
        return calledOff.remove(id) != nil
    }

    // MARK: Small things

    private func on<T>(_ queue: DispatchQueue, _ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { done in queue.async { done.resume(returning: work()) } }
    }

    /// The library's folder: what it caches, never its keys. Not in a backup: it says which devices the tailnet has, and a restored one would be stale.
    private static func folder(create: Bool) throws -> URL {
        var url = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: create)
            .appendingPathComponent("Tailscale", isDirectory: true)
        guard create else { return url }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        return url
    }

    #if canImport(CShipTailscale)
    /// A text the library made: copied, and given back to it.
    private static func take(_ p: UnsafeMutablePointer<CChar>?) -> String? {
        guard let p else { return nil }
        defer { ship_ts_free(p) }
        return String(cString: p)
    }

    /// Three texts as cgo's header wants them: not const, though the library only reads them.
    private static func with<R>(_ a: String, _ b: String, _ c: String,
                                _ body: (UnsafeMutablePointer<CChar>, UnsafeMutablePointer<CChar>, UnsafeMutablePointer<CChar>) -> R) -> R {
        a.withCString { a in b.withCString { b in c.withCString { c in
            body(UnsafeMutablePointer(mutating: a), UnsafeMutablePointer(mutating: b), UnsafeMutablePointer(mutating: c))
        } } }
    }
    #endif
}

struct TailnetDialError: Error {
    let end: RemoteDialPolicy.TailnetEnd
    init(end: RemoteDialPolicy.TailnetEnd) { self.end = end }
    /// tsbridge's codes (Tailscale/tsbridge/bridge.go), never renumbered on one side alone.
    init(code: Int32) {
        switch code {
        case -1: end = .notRunning
        case -2: end = .unknownDevice
        case -3: end = .refused
        case -4: end = .timeout
        case -6: end = .offline
        case -7: end = .blocked
        case -8: end = .needsSignIn
        case -9: end = .needsApproval
        default: end = .other
        }
    }
}

/// The node's keys, as one blob the library makes and reads: whoever has it is this device on the tailnet. On this device only, never in a backup or in iCloud
/// Keychain, and readable while the device is locked, once it was unlocked after a restart: a session goes on behind the lock screen (Picture in Picture).
private enum TailnetKeychain {
    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.sill.tailnet", kSecAttrAccount: "node"]
    }

    static func read() -> Result<Data?, TailnetDialError> {
        var q = item
        q[kSecReturnData] = true
        q[kSecMatchLimit] = kSecMatchLimitOne
        var out: CFTypeRef?
        switch SecItemCopyMatching(q as CFDictionary, &out) {
        case errSecSuccess: return .success(out as? Data)
        case errSecItemNotFound: return .success(nil)
        default: return .failure(TailnetDialError(end: .other))
        }
    }

    static func write(_ data: Data) -> Bool {
        let value: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(item as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(item.merging(value) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func delete() -> Bool {
        let status = SecItemDelete(item as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
