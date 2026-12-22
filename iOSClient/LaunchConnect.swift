import Foundation

/// Opening Ship goes straight to the Mac it last showed. On unless the person turned it off (Settings, and the
/// home screen's Settings). Pure: Foundation only.
///
/// CONTRACT: `StreamClient` asks `target` once per cold launch and dials it as a tap on its row would; any tap, a pairing
/// link or a card opened first cancels it. A failed try leaves the home screen with the reason, and never tries again
/// by itself beyond what a tap does.
enum LaunchConnect {
    static let key = "Sill.connectAtLaunch"

    /// The saved Mac a session last ran with.
    static let lastMacKey = "Sill.lastMac"

    static func isOn(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) == nil ? true : defaults.bool(forKey: key)
    }

    /// The saved Mac to go to: the one a session last ran with, and only if it is still saved.
    static func target(on: Bool, lastMac: String?, saved: [String], openedByLink: Bool) -> String? {
        guard on, !openedByLink, let lastMac, saved.contains(lastMac) else { return nil }
        return lastMac
    }
}
