import Foundation

/// The Settings window's four sections, in the toolbar's order. Foundation alone, so Tests/checks/mac-app reads every
/// tab an earlier Sill saved.
enum SettingsTab: String, CaseIterable {
    case general, devices, streaming, privacy

    /// The tab saved in the defaults: this version's, or one of the six from before, by where its settings are now.
    init?(saved: String) {
        switch saved {
        case "virtualDisplay": self = .streaming
        case "permissions": self = .privacy
        case "remoteAccess": self = .devices
        default: self.init(rawValue: saved)
        }
    }

    var title: String {
        switch self {
        case .general: "General"
        case .devices: "Devices"
        case .streaming: "Streaming"
        case .privacy: "Privacy"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .devices: "macbook.and.iphone"
        case .streaming: "play.rectangle"
        case .privacy: "hand.raised"
        }
    }
}
