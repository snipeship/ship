import AuthenticationServices
import Combine
import Network
import UIKit

/// The phone's own place on the tailnet (TailnetPolicy says what it is, TailnetLibrary has the code). One per app.
/// CONTRACT for the screens: read `state`, `macs`, `path` and `isAvailable`; call `connect()`, `signOut()`, `retry()`.
/// The node shows Tailscale's sign-in page by itself when it needs one and the person asked to connect.
///
/// The library is polled: the part of it that would report changes is left out of the build. What it says becomes `state` by TailnetPolicy's rules.
@MainActor final class TailnetNode: NSObject, ObservableObject {
    static let shared = TailnetNode()

    @Published private(set) var state: TailnetState = .off
    /// The Macs on the tailnet, online first, by name.
    @Published private(set) var macs: [TailnetMac] = []
    /// How the running session's packets reach the Mac: unknown without a session through this node.
    @Published private(set) var path: TailnetPath = .unknown

    /// Whether this build has Tailscale's library in it. Without it no screen offers it.
    static var isAvailable: Bool { TailnetLibrary.isLinked || standsIn }

    /// The Mac the running session reaches through this node, by the address dialed (StreamClient.session).
    var sessionHost: String? { didSet { if sessionHost != oldValue { path = .unknown; look() } } }

    /// This device was on the tailnet, so opening Ship puts it there again.
    private static let joinedKey = "Sill.tailnetJoined"

    private let library = TailnetLibrary.shared
    private var loop: Task<Void, Never>?
    /// The person asked to connect and has not left the page: only then does the page open by itself.
    private var asked = false
    /// A new page was asked for after the key ran out.
    private var askedForPage = false
    private var steppedAt = 0.0
    private var page: ASWebAuthenticationSession?
    /// The node is ending after the person closed the page of a first sign-in.
    private var leaving: Task<Void, Never>?
    /// The person finished the sign-in just before closing the page: until the library has heard, it connects.
    private var finishing = false

    private let monitor = NWPathMonitor()
    private var network: (up: Bool, interface: String)?
    /// Back in the foreground with no network: the look at the node waits for one.
    private var owesResume = false

    private override init() {
        super.init()
        #if DEBUG
        // `-SillTailnet off|starting|signin|again|approval|connected|relayed|failed`: a stand-in for the harness's photos.
        if let raw = UserDefaults.standard.string(forKey: "SillTailnet") { standIn(raw) }
        #endif
    }

    // MARK: What the person does

    func connect() { begin(asked: true) }
    func retry() { begin(asked: true) }

    func signOut() {
        guard !Self.standsIn else { return }
        UserDefaults.standard.removeObject(forKey: Self.joinedKey)
        end(forget: true)
    }

    // MARK: Its life

    /// As the app starts (SillAppDelegate): a device that was on the tailnet goes there again, with no page and no word when that cannot be.
    func launch() {
        guard UserDefaults.standard.bool(forKey: Self.joinedKey) else { return }
        begin(asked: false)
    }

    private func begin(asked: Bool) {
        guard TailnetLibrary.isLinked, !Self.standsIn else { return }
        leaving?.cancel(); leaving = nil
        self.asked = self.asked || asked
        askedForPage = false
        finishing = false
        steppedAt = Self.now
        switch state {
        case .off, .failed: state = .starting
        default: break
        }
        if loop == nil {
            library.expect()
            loop = Task { await run() }
        } else { look() }
    }

    private func end(forget: Bool) {
        leaving?.cancel(); leaving = nil
        loop?.cancel(); loop = nil
        asked = false
        finishing = false
        closePage()
        state = .off
        macs = []
        path = .unknown
        library.stop(forget: forget)
    }

    private func run() async {
        watchNetwork()
        // The library ties its sockets to the network's interface, whose name comes with the first path: a moment after the monitor starts.
        for _ in 0..<15 where network == nil { try? await Task.sleep(for: .milliseconds(20)) }
        guard !Task.isCancelled else { return }
        let hostname = UIDevice.current.userInterfaceIdiom == .pad ? "ship-ipad" : "ship-iphone"
        let outcome = await library.start(hostname: hostname, interface: network?.interface ?? "", ifNew: asked)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .started: break
        case .noKey:
            UserDefaults.standard.removeObject(forKey: Self.joinedKey)
            loop = nil
            // A tap that came while the Keychain was read wants a first sign-in after all.
            if asked { begin(asked: true) } else { state = .off }
            return
        case .keychainFailed, .failed:
            loop = nil
            state = .failed(outcome == .failed ? TailnetPolicy.unreachable : TailnetPolicy.noKeychain)
            return
        }
        while !Task.isCancelled {
            if let r = await library.report(), !Task.isCancelled { take(r) }
            try? await Task.sleep(for: .seconds(TailnetPolicy.pollInterval(state)))
        }
    }

    /// Asks now, beside the loop.
    private func look() {
        guard loop != nil else { return }
        Task { if let r = await library.report(), loop != nil { take(r) } }
    }

    private func take(_ r: TailnetReport) {
        if leaving != nil {
            guard TailnetPolicy.finishedAfterAll(r) else { return }
            leaving?.cancel(); leaving = nil
            finishing = true
            state = .starting
            steppedAt = Self.now
        }
        if finishing, r.state == "NeedsLogin", Self.now - steppedAt < TailnetPolicy.swapGrace { return }
        finishing = false
        let next = TailnetPolicy.state(r, was: state, waited: Self.now - steppedAt)
        if next != state { state = next }
        if TailnetPolicy.settled(next), !(next.isConnected && r.state != "Running") { steppedAt = Self.now }
        let list = next.isConnected ? TailnetPolicy.macs(r.peers ?? []) : []
        if list != macs { macs = list }
        let road = TailnetPolicy.path(r.peers ?? [], to: sessionHost)
        if road != path { path = road }
        switch next {
        case .connected, .needsApproval:
            asked = false
            askedForPage = false
            closePage()
            UserDefaults.standard.set(true, forKey: Self.joinedKey)
        case .needsSignIn:
            if let url = TailnetPolicy.page(r, asked: asked) { open(url) } else if asked, r.haveKey, !askedForPage {
                askedForPage = true
                Task { await library.login(); look() }
            }
        case .off, .starting, .failed: break
        }
    }

    // MARK: Tailscale's page

    /// In the system's own browser sheet, with the person's Safari session, so that an account signed in there needs no password here. Nothing comes back through the sheet:
    /// the library hears from Tailscale that the sign-in is done, and that closes it. It stays open while the person fetches a code in another app.
    private func open(_ url: URL) {
        guard page == nil, UIApplication.shared.applicationState == .active else { return }
        var mine: ASWebAuthenticationSession?
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: nil) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, let mine, self.page === mine else { return }     // closed by us: no choice of the person's
                self.page = nil
                self.pageClosed()
            }
        }
        mine = session
        session.prefersEphemeralWebBrowserSession = false
        session.presentationContextProvider = self
        page = session
        // One page a request: a sign-in just finished still reads as wanting one for a moment, and asking then would undo it.
        if session.start() { askedForPage = true } else { page = nil }
    }

    private func closePage() {
        let session = page
        page = nil
        session?.cancel()
    }

    /// The person closed the page. A key that ran out stays as it was, with the word to sign in again. A first sign-in is off at once, and the node goes, unless the sign-in
    /// had been finished just before the page was closed: the library hears of it a moment later.
    private func pageClosed() {
        asked = false
        guard state == .needsSignIn(again: false) else { return }
        state = .off
        leaving = Task {
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                look()
            }
            guard !Task.isCancelled else { return }
            leaving = nil
            end(forget: true)
        }
    }

    // MARK: The network, and the app coming back

    private var watching = false

    private func watchNetwork() {
        guard !watching else { return }
        watching = true
        monitor.pathUpdateHandler = { [weak self] path in
            // The interface the system would use: the first that is a network of its own (a tunnel's or loopback's name would tie the library to the wrong one).
            let real = path.availableInterfaces.first { [.wifi, .cellular, .wiredEthernet].contains($0.type) } ?? path.availableInterfaces.first
            let now = (up: path.status == .satisfied, interface: real?.name ?? "")
            Task { @MainActor in self?.networkIs(now) }
        }
        monitor.start(queue: DispatchQueue(label: "com.sill.tailnet.path"))
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.cameForward() }
        }
    }

    private func networkIs(_ now: (up: Bool, interface: String)) {
        let was = network
        network = now
        guard loop != nil, let was, was != now else { return }
        library.networkChanged(interface: now.interface)
        if now.up, !was.up { steppedAt = Self.now }
        if now.up, owesResume { resume() }
    }

    /// iOS closes a suspended app's sockets, and the library does not always notice. The look at it takes up to two seconds; a dial made meanwhile waits for
    /// whichever node comes out of it.
    private func cameForward() {
        guard loop != nil else {
            // It could not start (the Keychain was locked): now it may.
            if case .failed = state, UserDefaults.standard.bool(forKey: Self.joinedKey) { begin(asked: false) }
            return
        }
        steppedAt = Self.now
        if network?.up == true { resume() } else { owesResume = true }
    }

    private func resume() {
        owesResume = false
        let interface = network?.interface ?? ""
        Task {
            let fresh = await library.resume(interface: interface, silence: 2)
            #if DEBUG
            print("tailnet: back in the foreground: \(fresh ? "a fresh node took over" : "the node goes on")")
            #endif
            _ = fresh
            look()
        }
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    // MARK: The harness's stand-in

    private static var standsIn: Bool {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "SillTailnet") != nil
        #else
        return false
        #endif
    }

    #if DEBUG
    private func standIn(_ raw: String) {
        let sample = [TailnetMac(name: "MacBook Pro", address: "100.101.24.7", online: true),
                      TailnetMac(name: "Mac mini", address: "100.88.12.40", online: false)]
        switch raw {
        case "starting": state = .starting
        case "signin": state = .needsSignIn(again: false)
        case "again": state = .needsSignIn(again: true)
        case "approval": state = .needsApproval
        case "connected": state = .connected(name: "ship-iphone", address: "100.77.3.9"); macs = sample; path = .direct
        case "relayed": state = .connected(name: "ship-iphone", address: "100.77.3.9"); macs = sample; path = .relayed("São Paulo")
        case "failed": state = .failed("Ship couldn’t reach Tailscale. Check this device’s connection, then try again.")
        default: state = .off
        }
    }
    #endif
}

extension TailnetNode: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let front = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            return front?.keyWindow ?? front.map(UIWindow.init(windowScene:)) ?? UIWindow()
        }
    }
}
