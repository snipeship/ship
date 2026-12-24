import Foundation
import SillHostCore
import StreamProtocol

/// Everything the status item and its menu say, as plain values. Made by `StatusText.present` from the host's
/// snapshot, so the same words appear in the menu, the tooltip, the log's "Status:" lines and the previews. Frame ages
/// and round trips are not here: they are in the log, once a second.
struct StatusPresentation: Equatable {
    /// Something that needs the person, shown in the menu under its first line.
    struct Attention: Equatable, Identifiable {
        enum Action: Equatable {
            case allowScreenRecording, allowAccessibility
            /// Settings › Devices, whose first lines say why devices can't connect and what to do.
            case showDevices
            /// Settings › Streaming, where the encoder's trouble is told in full.
            case showStreaming
            /// "‹device› Wants to Pair": its window forward while it shows the code (`showing`), else
            /// a window opened on the Mac, asked by that device (its paired-style name).
            case pairingRequest(name: String, showing: Bool)
        }
        var title: String
        var subtitle: String
        var action: Action
        var id: String { title }
    }

    var glyph: GlyphState
    /// The menu's first line.
    var state: StateLine
    var reach: MacReach
    var attention: [Attention]
    /// How many devices are connected: the menu's Disconnect.
    var devices: Int
    /// Pair a Device… can open a pairing window (this Mac can be reached, and has a key).
    var canPair: Bool

    var tooltip: String { "Ship — \(state.title)" }
    var accessibilityLabel: String { "Ship, \(state.title)" }
}

/// Whether Sill holds its two permissions, as last read.
struct PermissionState: Equatable {
    var screenRecording: Bool
    var accessibility: Bool
    var both: Bool { screenRecording && accessibility }
}

/// The status copy. Title case in a menu's commands, sentence case in what tells the state, typographic quotes.
enum StatusText {
    /// How long the menu says an iPhone or iPad needs Sill updated after the home door refused one
    /// of its plain connections (docs/home-pairing-plan.md §6.4).
    static let olderDeviceShownFor: TimeInterval = 600

    /// `now`: the clock the menu's items that last a while are judged by (fixed in the previews).
    static func present(snapshot s: HostStatusSnapshot, permissions: PermissionState, startupError: String?,
                        hasCoordinator: Bool, now: Date = Date()) -> StatusPresentation {
        let reach = reach(s, hasCoordinator: hasCoordinator)
        // The test pattern needs no permission.
        let seesWindows = permissions.screenRecording || s.synthetic
        var facts = StateLine.Facts(startupError: startupError, reach: reach, screenRecording: seesWindows)
        facts.devices = s.devices.map { StateLine.Device(name: $0.pairedName ?? $0.name) }
        facts.showing = showing(s)
        facts.paired = s.remote?.paired.map(\.name) ?? []
        facts.note = note(s)

        var attention: [StatusPresentation.Attention] = []
        if !permissions.screenRecording {
            attention.append(.init(title: "Allow Screen Recording…", subtitle: "Ship needs it to show your windows",
                                   action: .allowScreenRecording))
        }
        if !permissions.accessibility {
            attention.append(.init(title: "Allow Accessibility…", subtitle: "Ship needs it to click and type for you",
                                   action: .allowAccessibility))
        }
        let request = pairingRequest(s.remote, now: now)
        if let request { attention.append(request) }
        // With nothing connected the first line says it (StateLine.needsPerson).
        if reach.isBroken, !s.devices.isEmpty {
            attention.append(.init(title: "Fix the Connection…", subtitle: reach.title, action: .showDevices))
        }
        // Kept to one line no wider than the rest of the menu: a menu item's subtitle does not wrap.
        if s.softwareEncoder {
            attention.append(.init(title: s.hardwareEncoderStuck ? "Video Encoder Stuck" : "Video Encoder Busy",
                                   subtitle: s.hardwareEncoderStuck ? "Restart this Mac for a sharper stream" : "Streaming at Standard, up to 60 fps",
                                   action: .showStreaming))
        }
        if let at = s.remote?.olderDeviceAt, now.timeIntervalSince(at) < olderDeviceShownFor {
            attention.append(.init(title: "A Device Needs an Update", subtitle: "Update Ship on it, then connect again",
                                   action: .showDevices))
        }

        // The attention glyph means "Ship needs you": a permission, a device waiting to pair, no way in that nobody
        // chose. An encoder's trouble and an older device are only news.
        let needsPerson = startupError != nil || request != nil || (!s.synthetic && !permissions.both)
        return StatusPresentation(glyph: GlyphState.judge(reach: reach, needsPerson: needsPerson, devices: s.devices.count),
                                  state: StateLine.make(facts), reach: reach, attention: attention,
                                  devices: s.devices.count, canPair: canPair(s, reach))
    }

    /// Whether this Mac can be reached, from the host's remote status and the firewall's verdict.
    static func reach(_ s: HostStatusSnapshot, hasCoordinator: Bool) -> MacReach {
        guard let r = s.remote else { return .starting }
        var f = MacReach.Facts(started: hasCoordinator, identityProblem: r.identityProblem, on: r.remoteAccess,
                               address: r.addresses.first?.host, firewall: s.firewall.flatMap(FirewallRule.Copy.menuSubtitle))
        if f.identityProblem == nil, case .unavailable(let why) = r.homeDoor { f.identityProblem = why }
        switch r.listener {
        case .listening: break
        case .off: f.listening = false
        case .portInUse(let port): f.portTaken = port
        case .failed(let why): f.failure = withoutFullStop(why)
        }
        return .judge(f)
    }

    /// The port to give a device is known and a window can open. A firewall in the way does not stop the window: the
    /// code is right, and the Devices pane says what blocks it.
    static func canPair(_ s: HostStatusSnapshot, _ reach: MacReach) -> Bool {
        switch reach {
        case .ready, .firewall:
            if case .listening = s.remote?.listener { return true }
            return false
        default: return false
        }
    }

    /// What the devices see.
    private static func showing(_ s: HostStatusSnapshot) -> StateLine.Showing {
        guard let stream = s.stream else { return .nothing }
        switch stream.kind {
        case .window: return .app(StateLine.app(inTitle: stream.title))
        case .desktop where stream.title == "Locked": return .lockScreen
        case .desktop: return stream.onSillDisplay ? .ownDisplay : .desktop
        case .testPattern: return .testPattern
        }
    }

    /// Under the first line while devices are connected, the most pressing first: a device records the stream (#284:
    /// shown, never forbidden), its link cannot carry the quality (nothing lowers it by itself, so the Mac says so),
    /// another user is on the screen, or what a capture macOS stopped waits for.
    static func note(_ s: HostStatusSnapshot) -> String? {
        if let recording = recordingLine(s) { return recording }
        if let sensors = sensorsLine(s) { return sensors }
        if let link = s.devices.compactMap(\.link).first { return linkLine(link) }
        if s.offConsoleView { return "Another user is on this Mac’s screen, so it can only look" }
        return s.stream == nil ? s.captureNote : nil
    }

    /// "It’s recording the stream" with one device, else how many are.
    static func recordingLine(_ s: HostStatusSnapshot) -> String? {
        let count = s.devices.filter(\.recording).count
        if count == 0 { return nil }
        if s.devices.count == 1 { return "It’s recording the stream" }
        return count == 1 ? "One of them is recording the stream" : "\(count) of them are recording the stream"
    }

    /// While an app here hears a device's microphone or sees its camera (`Device.microphone`, `.camera`): the person at this Mac
    /// sees that, and whose.
    static func sensorsLine(_ s: HostStatusSnapshot) -> String? {
        guard let device = s.devices.first(where: \.camera) ?? s.devices.first(where: \.microphone) else { return nil }
        let what = device.camera ? (device.microphone ? "microphone and camera" : "camera") : "microphone"
        if s.devices.count == 1 { return "An app here is using its \(what)" }
        return "An app here is using the \(what) of \(device.pairedName ?? device.name ?? "one of them")"
    }

    /// A link that does not keep up (docs/remote-bundle-plan.md §6.6).
    static func linkLine(_ link: HostStatusSnapshot.LinkStatus) -> String {
        switch link.state {
        case .stalled: return "Nothing is getting through right now"
        case .behind: return "The connection can’t keep up with \(QualityPreset.name(forBitrate: link.bitrate)). Try a lower quality."
        }
    }

    /// "iPad Wants to Pair", for 5 minutes after a device's ask (the host ends it sooner: when the
    /// window showing its code closes, and when that device pairs): "A code is showing." while that
    /// window is up, "Click to show a code." when the ask limits kept one from opening, the unlock
    /// line when this Mac was locked. Sentences with a full stop, as every attention subtitle is.
    /// Never for an ask from this Mac itself (the host sets none).
    private static func pairingRequest(_ r: RemoteStatus?, now: Date) -> StatusPresentation.Attention? {
        guard let request = r?.pairingRequest, now.timeIntervalSince(request.at) < RemoteStatus.PairingRequest.shownFor else { return nil }
        let short = StateLine.shortName(request.name)
        let subtitle: String
        switch request.reason {
        case "showing": subtitle = "Its code is showing"
        case "locked": subtitle = "Unlock this Mac, then try again on the \(short)"
        default: subtitle = "Click to show a code"
        }
        return .init(title: "\(short) Wants to Pair", subtitle: subtitle,
                     action: .pairingRequest(name: request.name, showing: request.reason == "showing"))
    }

    /// Settings › Streaming's "A Mac with no screen" footnote, under its switch (PR #200; HostConfig.headlessDisplay):
    /// made when a device shows the Desktop, and kept, devices or not, until a real screen has worked two seconds
    /// (HeadlessDesktopPolicy.Watch.release), the switch is turned off or Sill quits. Off console it goes too, and comes
    /// back with the session: too rare for the footnote.
    static let noScreenFootnote = "When this Mac has no working screen, such as a MacBook with its lid closed and nothing attached, Ship gives it a display of its own when a device shows the Desktop, the size of that device, so you can see the login screen and type your password. The display stays after the device disconnects, until a screen works again, you turn this off, or you quit Ship."

    /// Settings › Streaming's status while the guard for #380 holds (DisplayMakeGuard), with Try Again.
    static let displayGuardHeld = "Ship quit twice while making its display, so it makes none by itself now."

    /// Settings › Streaming's "Sill’s display" row while it exists: "1218 × 800 for iPad (iPad14,1), streaming now"
    /// while the Desktop streams on it (`showing`: HostStatusSnapshot.Stream.onSillDisplay), else "…, kept until a screen
    /// works": it stays with no device connected, or one streaming a window (Watch.release keeps it while no real screen
    /// works). Made before any device said its size: "1920 × 1080 (no device’s size known), …". Nil while there is none.
    static func sillDisplayLine(_ d: HostStatusSnapshot.SillDisplay?, showing: Bool) -> String? {
        guard let d else { return nil }
        let size = "\(d.widthPt) × \(d.heightPt)" + (d.device.map { " for \($0)" } ?? " (no device’s size known)")
        return size + (showing ? ", streaming now" : ", kept until a screen works")
    }
}
