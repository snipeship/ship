import Foundation

/// Who is Ship Camera, when a camera films, and every word said of it (docs/iphone-mic-camera-plan.md §3). A camera is on
/// only while its device's switch is on, an app on the Mac watches, this is the chosen device, the Mac is unlocked, and
/// the Mac said all that in the last ten seconds. Pure; `Tests/checks/camera-policy`.
public enum CameraPolicy {
    // MARK: The Mac

    public struct Host: Sendable {
        public struct Session: Sendable {
            public var key: String?
            public var name: String
            public var paired: Bool
            public var offer: CameraOffer?
            var order = 0
        }
        public var switchOn = false
        /// Ship Camera is there and its feeder found it.
        public var ready = false
        public var unlocked = false
        public private(set) var sessions: [Int: Session] = [:]
        /// The session whose camera it is, whether or not an app watches.
        public private(set) var holder: Int?
        private var lastKey: String?
        private var order = 0
        private var apps: [String]?
        private var goneAt: Double?

        /// An app that closes the camera and opens it again at once (a call's preview, then the call) keeps it.
        public static let linger = 0.7

        public init() {}

        public mutating func joined(_ id: Int, key: String?, name: String, paired: Bool) {
            sessions[id] = Session(key: key, name: name, paired: paired)
        }
        public mutating func left(_ id: Int) {
            sessions[id] = nil
            choose()
        }
        public mutating func paired(_ id: Int, _ on: Bool) {
            guard sessions[id] != nil else { return }
            sessions[id]!.paired = on
            // A device taken off the list offers again from nothing.
            if !on { sessions[id]!.offer = nil }
            choose()
        }
        public mutating func offered(_ id: Int, _ o: CameraOffer) {
            guard let s = sessions[id], s.paired else { return }
            order += 1
            let first = s.offer?.on != true && o.on
            sessions[id]!.offer = o
            if first || o.claim == true { sessions[id]!.order = order }
            if o.on, o.claim == true || (first && s.key != nil && s.key == lastKey) { holder = id; lastKey = s.key }
            choose()
        }

        /// The apps that watch now; nil: none.
        public mutating func watched(by now: [String]?, at t: Double) {
            if now != nil { apps = now; goneAt = nil } else if apps != nil, goneAt == nil { goneAt = t }
        }
        public func isWatched(at t: Double) -> Bool { apps != nil && goneAt.map { t - $0 < Self.linger } ?? true }
        public func app(at t: Double) -> String? { isWatched(at: t) ? apps?.first : nil }

        private mutating func choose() {
            let can = sessions.filter { $0.value.paired && $0.value.offer?.on == true }
            if let h = holder, can[h] != nil { return }
            let next = can.filter { $0.value.key != nil && $0.value.key == lastKey }.max { $0.value.order < $1.value.order }
                ?? can.max { $0.value.order < $1.value.order }
            holder = next?.key
            if let next { lastKey = next.value.key }
        }

        /// The session to film now.
        public func films(at t: Double) -> Int? { switchOn && ready && unlocked && isWatched(at: t) ? holder : nil }

        /// What session `id` hears, its lane left for the receiver to add.
        public func word(for id: Int, at t: Double) -> CameraWord {
            guard switchOn else { return .init(state: CameraWord.off) }
            guard ready else { return .init(state: CameraWord.notReady) }
            guard let s = sessions[id], s.paired else { return .init(state: CameraWord.unpaired) }
            guard unlocked else { return .init(state: CameraWord.idle) }
            if let h = holder, h != id { return .init(state: CameraWord.another, device: sessions[h]?.name) }
            guard films(at: t) == id else { return .init(state: CameraWord.idle) }
            return .init(state: CameraWord.wanted, app: app(at: t))
        }

        /// What the apps see instead of a picture, and why. People on a call may see it too: it says nothing of them.
        public func card(picturesAgo: Double?, wantedFor: Double) -> Card? {
            guard switchOn, unlocked else { return .off }
            guard let h = holder, let o = sessions[h]?.offer else { return .open }
            switch o.knownPause {
            case CameraOffer.hidden?: return .off
            case CameraOffer.background?: return .open
            case CameraOffer.busy?, CameraOffer.hot?, CameraOffer.unavailable?: return .paused
            case CameraOffer.link?: return .weak
            default: break
            }
            // The last picture stands for a moment before anything is said; at the start, nothing is.
            if let ago = picturesAgo { return ago > 3 ? .weak : nil }
            return wantedFor > 5 ? .weak : .starting
        }
    }

    public enum Card: String, Sendable, CaseIterable {
        case starting, open, off, paused, weak
        public var words: String {
            switch self {
            case .starting: return ""
            case .open: return "Open Ship on your iPhone"
            case .off: return "Camera is off"
            case .paused: return "Camera is paused"
            case .weak: return "Weak connection"
            }
        }
    }

    // MARK: The device

    public enum Permission: Sendable { case undetermined, granted, denied }

    public struct Device: Equatable, Sendable {
        public var switchOn = false
        public var permission = Permission.undetermined
        public var connected = false
        public var locked = false
        public var word: CameraWord?
        public var wordAt = 0.0
        public var foreground = false
        /// This window is the one of Ship's windows whose camera goes.
        public var chosen = false
        /// The person's Camera Off, for this call.
        public var hidden = false
        /// Another app or a call has the camera.
        public var busy = false
        public var hot = false
        public var unavailable = false
        public init() {}

        public var pause: String? {
            if !foreground { return CameraOffer.background }
            if hidden { return CameraOffer.hidden }
            if unavailable { return CameraOffer.unavailable }
            if busy { return CameraOffer.busy }
            return hot ? CameraOffer.hot : nil
        }
        /// What this window tells the Mac; nil: nothing yet (a Mac that said no word takes no camera).
        public var offer: CameraOffer? {
            guard connected, word != nil else { return nil }
            let on = switchOn && permission == .granted && chosen
            return CameraOffer(on: on, pause: on ? pause : nil)
        }
        /// The camera may run and send now.
        public func films(at now: Double) -> Bool {
            switchOn && permission == .granted && connected && !locked && chosen && pause == nil && holds(at: now)
        }
        /// An app on the Mac watches this device's camera, on or paused: the button is there.
        public func holds(at now: Double) -> Bool { word?.isWanted == true && now - wordAt < CameraWord.lease }
    }

    public enum Row: Equatable, Sendable { case hidden, shown(enabled: Bool, footnote: String) }

    public static func row(_ d: Device, mac: String, device: String, otherWindow: Bool, now: Double) -> Row {
        guard d.connected, !d.locked, let w = d.word else { return .hidden }
        if d.permission == .denied { return .shown(enabled: true, footnote: Copy.denied) }
        switch w.state {
        case CameraWord.off: return .shown(enabled: false, footnote: Copy.macOff(mac: mac))
        case CameraWord.notReady: return .shown(enabled: false, footnote: Copy.notReady(mac: mac))
        case CameraWord.unpaired: return .shown(enabled: false, footnote: Copy.unpaired(mac: mac, device: device))
        default: break
        }
        let other = w.state == CameraWord.another ? (w.device ?? "another device") : nil
        guard d.switchOn else {
            return .shown(enabled: true, footnote: other.map { Copy.anotherOff(mac: mac, other: $0, device: device) } ?? Copy.ready(mac: mac, device: device))
        }
        if otherWindow { return .shown(enabled: true, footnote: Copy.otherWindow) }
        if d.unavailable { return .shown(enabled: true, footnote: Copy.noCamera(device: device)) }
        if d.busy { return .shown(enabled: true, footnote: Copy.busy) }
        if d.hot { return .shown(enabled: true, footnote: Copy.hot(device: device)) }
        if let other { return .shown(enabled: true, footnote: Copy.another(mac: mac, other: other)) }
        if d.holds(at: now) { return .shown(enabled: true, footnote: Copy.inUse(app: w.app, mac: mac, device: device)) }
        return .shown(enabled: true, footnote: Copy.waiting(mac: mac))
    }

    public enum Copy {
        public static let rowTitle = "Share Camera"
        public static func rowSpoken(mac: String, device: String) -> String { "Send this \(device)’s camera to \(mac)" }
        public static func ready(mac: String, device: String) -> String {
            "Turn this on to use this \(device)’s camera on \(mac): choose Ship Camera there, in a call or a recording. The camera is on only while an app there watches."
        }
        public static func waiting(mac: String) -> String { "Ready: the camera turns on once an app on \(mac) uses Ship Camera." }
        public static func inUse(app: String?, mac: String, device: String) -> String {
            "\(app ?? "An app") on \(mac) sees this \(device)’s camera as Ship Camera."
        }
        public static func another(mac: String, other: String) -> String {
            "\(mac) is using \(other)’s camera. Turn this off and on again to use this one instead."
        }
        public static func anotherOff(mac: String, other: String, device: String) -> String {
            "\(mac) is using \(other)’s camera. Turn this on to use this \(device)’s instead."
        }
        public static func macOff(mac: String) -> String { "Turn on Use iPhone and iPad cameras in Ship’s settings on \(mac) to use this." }
        public static func notReady(mac: String) -> String { "Set up Ship Camera in Ship’s settings on \(mac) to use this." }
        public static func unpaired(mac: String, device: String) -> String { "Pair this \(device) with \(mac) to use its camera there." }
        public static let denied = "Ship isn’t allowed to use the camera. You can allow it in Settings."
        public static let busy = "Another app or a call is using the camera. It comes back by itself."
        public static func hot(device: String) -> String { "This \(device) is too hot for the camera. It comes back once it cools." }
        public static func noCamera(device: String) -> String { "This \(device) has no camera to use right now." }
        public static let otherWindow = "Your other Ship window sends the camera."
        /// The button while an app on the Mac watches, and what is behind it.
        public static func using(app: String?, microphone: Bool) -> String {
            "\(app ?? "An app on your Mac") is using the \(microphone ? "microphone and camera" : "camera")"
        }
        public static let off = "Turn Camera Off"
        public static let on = "Turn Camera On"
        public static let flip = "Flip Camera"
        public static let mute = "Mute"
        public static let unmute = "Unmute"
        public static let button = "Camera"
        public static let buttonHint = "Shows what your Mac sees, and turns the camera off"
        public static let isOff = "Camera is off"
        public static let turnAround = "Can’t see you? Turn your iPhone around, or flip the camera."
        public static let blocked = "Your Mac hears this iPhone but no picture gets through. Check that your tailnet’s rules allow UDP."
        public static let weak = "The connection is too weak for a picture."
    }
}

/// The name a person knows for the program that watches the camera.
public enum CameraAppName {
    public static func of(path: String) -> String {
        // These two let a helper of the system's watch for them.
        if path.contains("/WebKit.framework/") { return "Safari" }
        if path.hasSuffix("/avconferenced") { return "FaceTime" }
        let parts = path.split(separator: "/")
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return SafeText.label(String(app.dropLast(4))) }
        return parts.last.map { SafeText.label(String($0)) } ?? "An app"
    }
}
