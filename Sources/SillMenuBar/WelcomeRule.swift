import Foundation

/// What opens by itself as Sill.app starts. Pure (Tests/checks/mac-app).
enum WelcomeRule {
    enum Opens: Equatable {
        case nothing
        /// The welcome window: once, for whoever has not set Ship up yet. It comes back at the next launch until the
        /// person closes it or finishes, since allowing Screen Recording needs that launch.
        case welcome
        /// Settings › Privacy: a Mac that was set up has lost a permission, until the person closes Settings on it.
        case privacy
    }

    /// `seen`: the welcome window was closed. `dismissed`: Settings was closed on a missing permission, by this version or
    /// an earlier one. A Mac from before the welcome window that has both permissions and a paired device, or whose person
    /// already closed the older onboarding, is set up: it is never shown.
    static func opens(synthetic: Bool, seen: Bool, dismissed: Bool, permissions: Bool, paired: Bool) -> Opens {
        guard !synthetic else { return .nothing }
        if !seen, !dismissed, !(permissions && paired) { return .welcome }
        return permissions || dismissed ? .nothing : .privacy
    }
}
