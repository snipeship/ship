import Foundation

/// The Home Screen icon of Ship for iPhone and iPad, the person's choice under Look and feel (docs/app-icons-plan.md).
/// Every icon is compiled into the app, an Icon Composer document in Packaging/ that the system draws in Liquid Glass:
/// iOS changes an app's icon only to one its bundle declares (`UIApplication.setAlternateIconName`), so a choice is one
/// of these cases, never a picture from anywhere else.
///
/// All of them are the porthole, and each shows one theme's sea (SeaTheme): `original` is Open Sea's,
/// `Packaging/AppIcon.icon`, the app's primary icon and Ship for Mac's; the others come from design/theme-icons.py.
/// Choosing a theme never changes the icon by itself, since iOS puts up an alert each time.
///
/// Each is an alternate icon (ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES lists them in this order) but the first. A
/// later icon is one more case, its document, its preview (Scripts/app-icon-previews.sh) and its name in the project's
/// alternates; Tests/checks/app-icon says which of them is missing.
///
/// iOS keeps the alternate's name across launches and updates (`UIApplication.alternateIconName`). A name this
/// build does not ship (Sill's icons, which were here until 2026-12-22) reads as the porthole, which iOS shows then, and
/// choosing the porthole clears it.
///
/// Pure: Foundation only, checked in Tests/checks/app-icon.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case original
    case midnight
    case northernLights
    case redSky
    case lagoon
    case fog
    case violetHour
    case lighthouse

    var id: String { rawValue }

    /// What a new install shows, and what a name this build does not know reads as: the primary icon.
    static let standard = AppIconChoice.original

    /// The icon's name in the build, its document's in Packaging (`<iconName>.icon`) and the name iOS knows it by.
    var iconName: String {
        switch self {
        case .original: return "AppIcon"
        case .midnight: return "AppIconMidnight"
        case .northernLights: return "AppIconNorthernLights"
        case .redSky: return "AppIconRedSky"
        case .lagoon: return "AppIconLagoon"
        case .fog: return "AppIconFog"
        case .violetHour: return "AppIconVioletHour"
        case .lighthouse: return "AppIconLighthouse"
        }
    }

    /// What `UIApplication.setAlternateIconName` takes for it: nil for the primary icon, the icon's name for an alternate.
    var alternateIconName: String? { self == Self.standard ? nil : iconName }

    /// The alternates, in Settings' order: exactly what the project's ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES
    /// lists (Tests/checks/app-icon reads it), so each one can be set and none ships unseen.
    static var alternateIconNames: [String] { allCases.compactMap(\.alternateIconName) }

    /// The image set in Assets.xcassets that Settings shows it with: its document as the system draws it in its
    /// Default look, rendered by Scripts/app-icon-previews.sh.
    var previewImageName: String { iconName + "Preview" }

    /// Settings' word for it, under its picture: its theme's.
    var title: String {
        switch self {
        case .original: return "Open Sea"
        case .midnight: return "Midnight"
        case .northernLights: return "Northern Lights"
        case .redSky: return "Red Sky"
        case .lagoon: return "Lagoon"
        case .fog: return "Harbor Fog"
        case .violetHour: return "Violet Hour"
        case .lighthouse: return "Lighthouse"
        }
    }

    /// VoiceOver's words for it: "Midnight icon".
    var spoken: String { "\(title) icon" }

    // MARK: Which icon shows, and what a tap asks of iOS

    /// The choice the Home Screen shows, from iOS's alternate icon name (nil: the primary). A name none of these
    /// choices has (an icon a later build added and this one lacks, or a test build's) reads as the porthole:
    /// iOS shows the primary icon when the alternate is not in the bundle.
    static func current(alternateIconName name: String?) -> AppIconChoice {
        guard let name else { return standard }
        return allCases.first { $0.alternateIconName == name } ?? standard
    }

    /// What a tap on a choice asks of iOS.
    enum Request: Equatable {
        /// Nothing: that icon is set already (no call, no alert).
        case none
        /// `setAlternateIconName` with this name (nil: the primary icon).
        case set(String?)
    }

    /// What a tap on `choice` asks of iOS while its alternate icon name is `name`: nothing when that very icon is
    /// set, else its name. Judged against the name itself, not the choice it reads as, so Porthole clears a name
    /// this build does not ship.
    static func request(_ choice: AppIconChoice, from name: String?) -> Request {
        choice.alternateIconName == name ? .none : .set(choice.alternateIconName)
    }

    /// Whether Settings shows the App Icon group: only where iOS can change this app's icon
    /// (`UIApplication.supportsAlternateIcons`, false when the bundle declares no alternate) and there is more
    /// than one icon to choose from.
    static func offered(supportsAlternateIcons: Bool) -> Bool {
        supportsAlternateIcons && allCases.count > 1
    }

    // MARK: Words

    enum Copy {
        /// A tile's hint for VoiceOver: what choosing it does, or that it shows already.
        static func hint(selected: Bool) -> String {
            selected ? "Ship’s icon now." : "Changes Ship’s icon on the Home Screen to this one."
        }

        /// Under the icons, yellow, when iOS did not change the icon.
        static let failed = "Ship’s icon didn’t change. Try again in a moment."
    }
}
