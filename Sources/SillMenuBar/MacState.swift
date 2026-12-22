import Foundation

// What Ship says about itself in words: whether devices can reach this Mac, the menu's first line, and which of the
// four glyphs the menu bar shows. Pure (Foundation alone: plain values in, words out), so the menu, Settings, the
// welcome window, the log's "Status:" line and the previews say the same thing, and Tests/checks/mac-app holds every
// sentence. StatusText turns the host's snapshot into these values.

/// Whether a paired device can reach this Mac, from anywhere. The first thing in the way wins: each has one thing the
/// person can do about it.
enum MacReach: Equatable {
    /// The host is not up yet.
    case starting
    /// The keychain did not give Ship its key, so nothing can connect.
    case noKey(String)
    /// Let devices connect is off, by choice.
    case off
    /// This Mac has no Tailscale address: Tailscale is not installed, not signed in or turned off.
    case noTailscale
    case portTaken(Int)
    case failed(String)
    /// The macOS firewall keeps devices out: what it blocks, in the firewall rule's own words.
    case firewall(String)
    /// An address, and the listener not up yet.
    case opening
    case ready(address: String)

    struct Facts: Equatable {
        var started = true
        var identityProblem: String?
        var on = true
        var address: String?
        var portTaken: Int?
        var failure: String?
        var listening = true
        var firewall: String?
    }

    static func judge(_ f: Facts) -> MacReach {
        guard f.started else { return .starting }
        if let problem = f.identityProblem { return .noKey(problem) }
        guard f.on else { return .off }
        guard let address = f.address else { return .noTailscale }
        if let port = f.portTaken { return .portTaken(port) }
        if let failure = f.failure { return .failed(failure) }
        if let firewall = f.firewall { return .firewall(firewall) }
        return f.listening ? .ready(address: address) : .opening
    }

    var isReady: Bool { if case .ready = self { return true }; return false }

    /// Nothing is wrong: the person turned it off, or Tailscale is not on. Quiet in the menu bar.
    var isOff: Bool {
        switch self {
        case .starting, .off, .noTailscale, .opening: return true
        case .noKey, .portTaken, .failed, .firewall, .ready: return false
        }
    }

    /// Something keeps devices out that nobody chose.
    var isBroken: Bool { !isReady && !isOff }

    /// Settings › Devices' first line, and the welcome window's: whether this Mac can be reached from away.
    var title: String {
        switch self {
        case .starting, .opening: return "Getting ready"
        case .ready: return "Reachable from anywhere"
        case .off: return "Devices can’t connect"
        case .noTailscale: return "Tailscale isn’t connected"
        case .noKey: return "Ship can’t use its key"
        case .portTaken(let port): return "Another app uses port \(port)"
        case .failed: return "Ship couldn’t start listening"
        case .firewall: return "The firewall keeps devices out"
        }
    }

    /// …and what to do when it can't.
    var advice: String {
        switch self {
        case .starting, .opening: return "This takes a moment."
        case .ready: return "Your paired devices reach this Mac through Tailscale while it’s awake."
        case .off: return "Turn this on to use this Mac from your iPhone."
        case .noTailscale: return "Open Tailscale on this Mac and connect. Ship notices by itself."
        case .noKey: return "Quit Ship and open it again. If the keychain asks, choose Always Allow."
        case .portTaken: return "Quit that app, or choose another port below."
        case .failed(let why): return "It tries again every 30 seconds (\(why))."
        case .firewall(let what): return what
        }
    }
}

/// The menu's first line.
struct StateLine: Equatable {
    var title: String
    /// Under the title: what is happening or what to do, in one line (no full stop after a single sentence, as every
    /// line in a menu). Nil when the title says it all.
    var detail: String?
    var symbol: String
    /// Devices can't connect and nobody chose that: the line itself says what is wrong, and a click on it goes there.
    var needsPerson = false

    struct Device: Equatable {
        /// As its owner named it here, else as it names itself: "Studio iPhone", "iPhone (iPhone19,1)".
        var name: String?
    }

    /// What the devices see.
    enum Showing: Equatable { case nothing, app(String), desktop, ownDisplay, lockScreen, testPattern }

    struct Facts: Equatable {
        var startupError: String?
        var reach = MacReach.ready(address: "")
        var screenRecording = true
        var devices: [Device] = []
        var showing = Showing.nothing
        /// The paired devices' names.
        var paired: [String] = []
        /// What a connected device's session has to say, the most pressing first (it records, its link is slow, another
        /// user is on the screen, what a stopped capture waits for).
        var note: String?
    }

    static func make(_ f: Facts) -> StateLine {
        if let error = f.startupError { return StateLine(title: "Ship couldn’t start", detail: error, symbol: "exclamationmark.triangle", needsPerson: true) }
        if !f.devices.isEmpty { return connected(f) }
        switch f.reach {
        case .starting, .opening:
            return StateLine(title: "Getting ready…", detail: nil, symbol: "circle.dotted")
        case .off:
            return StateLine(title: "Ship is off", detail: "No device can connect. Turn it on in Settings.", symbol: "pause.circle")
        case .noTailscale:
            return StateLine(title: "Waiting for Tailscale", detail: "Connect Tailscale on this Mac, and Ship is ready", symbol: "network.slash")
        case .noKey, .portTaken, .failed, .firewall:
            return StateLine(title: "Devices can’t connect", detail: f.reach.title, symbol: "exclamationmark.triangle", needsPerson: true)
        case .ready:
            guard f.screenRecording else {
                return StateLine(title: "Ship can’t see your windows yet", detail: nil, symbol: "eye.slash")
            }
            if f.paired.isEmpty { return StateLine(title: "Ready to pair", detail: "Choose Pair a Device, then scan the code", symbol: "iphone") }
            return StateLine(title: "Ready for \(whose(f.paired))", detail: nil, symbol: symbol(for: f.paired))
        }
    }

    private static func connected(_ f: Facts) -> StateLine {
        let names = f.devices.map { $0.name ?? "" }
        let who = f.devices.count == 1 ? sentenceStart(whose(names, unknown: "a device")) + " is connected"
                                       : "\(f.devices.count) devices are connected"
        let what: String?
        switch f.showing {
        case .nothing: what = nil
        case .app(let app): what = app
        case .desktop: what = "the desktop"
        case .ownDisplay: what = "its own desktop"
        case .lockScreen: what = "the lock screen"
        case .testPattern: what = "the test pattern"
        }
        var detail = f.note
        if detail == nil, what == nil { detail = f.screenRecording ? "Pick a window on it to start" : "It can’t see your windows yet" }
        return StateLine(title: who + (what.map { ", showing \($0)" } ?? ""), detail: detail, symbol: symbol(for: names))
    }

    /// "iPhone" from "iPhone (iPhone19,1)".
    static func shortName(_ device: String) -> String {
        let name = device.components(separatedBy: " (").first ?? device
        return name.isEmpty ? device : name
    }

    /// A paired device's name in the list: without its model, "iPad", unless another device would then read the same.
    static func title(_ name: String, among all: [String]) -> String {
        let short = shortName(name)
        return all.filter { shortName($0) == short }.count > 1 ? name : short
    }

    /// "your iPhone", "Studio iPhone" (a name its owner gave it), "your devices".
    static func whose(_ names: [String], unknown: String = "your devices") -> String {
        let kinds = Set(names.map(shortName))
        guard kinds.count == 1, let name = kinds.first, !name.isEmpty else { return unknown }
        guard ["iPhone", "iPad"].contains(name) else { return names.count == 1 ? name : unknown }
        return "your \(name)" + (names.count == 1 ? "" : "s")
    }

    private static func sentenceStart(_ words: String) -> String {
        for lower in ["your ", "a "] where words.hasPrefix(lower) { return words.prefix(1).uppercased() + words.dropFirst() }
        return words
    }

    private static func symbol(for names: [String]) -> String {
        !names.isEmpty && names.allSatisfy { $0.localizedCaseInsensitiveContains("ipad") } ? "ipad" : "iphone"
    }

    /// The app in a window's title as the host writes it: "Safari" from "Safari — Apple Developer".
    static func app(inTitle title: String) -> String {
        let app = title.components(separatedBy: " — ").first ?? title
        guard app.count > 28 else { return app }
        return app.prefix(27).trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// Which of the four glyphs the menu bar shows. What needs the person wins over a device that is connected, since
/// Ship has no other way to call them.
enum GlyphState: String, CaseIterable {
    /// Ready, nothing connected.
    case idle
    case connected
    case attention
    /// Nothing can connect and nothing is wrong: turned off, or no Tailscale.
    case off

    static func judge(reach: MacReach, needsPerson: Bool, devices: Int) -> GlyphState {
        if needsPerson || reach.isBroken { return .attention }
        if devices > 0 { return .connected }
        return reach.isOff ? .off : .idle
    }
}
