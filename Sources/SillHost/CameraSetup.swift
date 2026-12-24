import Foundation

/// Ship Camera's setup on this Mac (docs/iphone-mic-camera-plan.md §3): where Ship carries it, what state it is in, and every
/// word Ship for Mac says of it. Pure but for `read`; `Tests/checks/camera-setup`.
package enum CameraSetup {
    package static let bundledSubpath = "Contents/Library/Camera/Ship Camera.app"
    package static let feederSubpath = "Contents/Helpers/ShipCameraFeeder"
    package static let installedPath = "/Applications/Ship Camera.app"
    package static let bundleID = "local.snipeship.sill.camera"

    package enum State: String, Equatable, Sendable, CaseIterable {
        /// This copy of Ship carries no camera.
        case unavailable
        case missing
        /// There, but macOS has not let it in yet: the switch in System Settings.
        case waiting
        /// It works, and this Ship carries a newer one.
        case old
        case setUp
    }

    /// `found`: whether the feeder found the camera in macOS's list; nil while it has not looked, which alarms nobody.
    package static func state(installed: Int?, bundled: Int?, found: Bool?) -> State {
        guard let bundled else { return .unavailable }
        guard let installed else { return .missing }
        if found == false { return .waiting }
        return installed < bundled ? .old : .setUp
    }
    package static func ready(_ s: State) -> Bool { s == .old || s == .setUp }

    /// The version of the camera app at `path`, nil for anything else there.
    package static func version(at path: String) -> Int? {
        guard let i = NSDictionary(contentsOfFile: path + "/Contents/Info.plist"), i["CFBundleIdentifier"] as? String == bundleID else { return nil }
        return MicrophoneSetup.buildNumber(i["CFBundleVersion"])
    }

    package enum Action: String, Sendable { case install, remove, allow }

    /// What macOS said through Ship Camera.app, a line at a time.
    package enum Answer: Equatable, Sendable {
        case asked, approval, done, restart, failed(String)
        package static func last(_ text: String) -> Answer? {
            guard let l = text.split(separator: "\n").last.map(String.init) else { return nil }
            switch l {
            case "asked": return .asked
            case "approval": return .approval
            case "done": return .done
            case "restart": return .restart
            default: return l.hasPrefix("failed ") ? .failed(String(l.dropFirst(7).prefix(200))) : nil
            }
        }
    }

    package enum Copy {
        package static let switchTitle = "Use iPhone and iPad cameras (beta)"
        package static let footnote = "Beta. An iPhone or iPad with Share Camera on in its Ship settings can be this Mac’s camera: choose “Ship Camera” in the app you use. The camera is on only while an app here watches. Nothing is recorded or saved."
        package static let continuity = "If your iPhone is listed twice, turn off Continuity Camera on it: Settings › General › AirPlay & Continuity."
        package static func line(_ s: State) -> String? {
            switch s {
            case .unavailable: return "This copy of Ship has no Ship Camera inside."
            case .missing: return "Ship Camera isn’t set up yet. macOS asks you to allow it once, in System Settings."
            case .waiting: return "Turn on Ship Camera in System Settings › General › Login Items & Extensions › Camera Extensions."
            case .old: return "Ship Camera works, and an update for this version of Ship is ready."
            case .setUp: return nil
            }
        }
        package static func button(_ s: State) -> String? {
            switch s {
            case .unavailable, .setUp: return nil
            case .missing: return "Set Up Ship Camera…"
            case .waiting: return "Open System Settings…"
            case .old: return "Update Ship Camera"
            }
        }
        package static func action(_ s: State) -> Action { s == .waiting ? .allow : .install }
        package static let remove = "Remove Ship Camera…"
        package static func removable(_ s: State) -> Bool { s == .waiting || s == .old || s == .setUp }
        package static let rowTitle = "Ship Camera"
        package static let rowExplanation = "A camera Ship adds once, so apps on this Mac can use an iPhone’s or iPad’s camera."
        package static func rowShown(switchOn: Bool, _ s: State) -> Bool { s != .unavailable && (switchOn || removable(s)) }
        package static func rowButton(_ s: State) -> String {
            switch s {
            case .missing, .unavailable: return "Set Up…"
            case .waiting, .setUp: return "Open System Settings…"
            case .old: return "Update"
            }
        }
        package static let restart = "Restart this Mac to finish."
        package static func failed(_ a: Action, detail: String?) -> String {
            let head = a == .remove ? "Ship Camera wasn’t removed." : "Ship Camera wasn’t set up."
            guard let detail, !detail.isEmpty else { return head }
            return head + " " + String(detail.prefix(200))
        }
    }
}
