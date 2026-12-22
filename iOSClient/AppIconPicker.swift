import SwiftUI
import UIKit

/// The app icons under Look and feel (AppIconChoice; docs/app-icons-plan.md): each one's picture over its word, the one
/// the Home Screen shows marked with a ring and a check. Each picture is its document as the system draws it in its
/// Default look (Scripts/app-icon-previews.sh). A tap asks iOS for that icon (`UIApplication.setAlternateIconName`), and
/// iOS confirms the change with its own alert; nothing else changes it. The first is the way back.
///
/// DEBUG `-SillAppIcon <choice>|<name>` (a choice's raw value: original, midnight, redSky, …):
/// the harness's stand-in for iOS's alternate icon name (an unknown name too, as iOS could hand one back), so a
/// photo shows each mark without a change; a tap then moves the stand-in alone. `-SillAppIconFailed 1`: the
/// refusal's line, as though iOS had said no. `-SillAppIconSet <choice>`: a second after the group appears, the
/// real call a tap makes, so a photo of the harness's own simulator shows iOS's alert, and a later launch the
/// icon iOS kept; never with `-SillAppIcon`, whose stand-in it would move instead.
struct AppIconPicker: View {
    /// iOS's alternate icon name (nil: the primary icon), read when the group appears and when Ship comes back to
    /// the front (a change made while Settings was open elsewhere).
    @State private var name: String? = AppIconPicker.currentName()
    /// A change iOS has not answered yet: the pictures wait for it.
    @State private var changing = false
    /// iOS did not change the icon: the line under the icons, until the next tap.
    @State private var failed = AppIconPicker.startsFailed
    /// The picture's side: 60 pt at the standard text size, growing with it to 96 pt (the previews' 288 pixels
    /// at 3x), so at the accessibility sizes the words grow and the pictures stay whole.
    @ScaledMetric(relativeTo: .body) private var scaledSide: CGFloat = 60
    private var side: CGFloat { min(scaledSide, 96) }
    /// A picture's column: room for its word at the footnote's size, and never narrower than the picture and its ring.
    @ScaledMetric(relativeTo: .footnote) private var scaledColumn: CGFloat = 78
    private var column: CGFloat { max(scaledColumn, side + 20) }

    /// Whether Settings shows the group: where iOS can change this app's icon.
    static var offered: Bool {
        #if DEBUG
        if standIn != nil { return true }       // the harness's pictures, also where the system cannot change an icon
        #endif
        return AppIconChoice.offered(supportsAlternateIcons: UIApplication.shared.supportsAlternateIcons)
    }

    var body: some View {
        let current = AppIconChoice.current(alternateIconName: name)
        VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: column), spacing: 8, alignment: .top)], spacing: 14) {
                ForEach(AppIconChoice.allCases) { tile($0, selected: $0 == current) }
            }
            .padding(12)
            if failed {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                    Text(AppIconChoice.Copy.failed)
                }
                .font(.footnote)
                .foregroundStyle(Palette.signal)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            name = Self.currentName()
        }
        #if DEBUG
        .onAppear {
            print("app icon: \(current.rawValue) shown (\(name.map { "alternate \($0)" } ?? "the primary icon"))")
        }
        .task {
            guard let word = UserDefaults.standard.string(forKey: "SillAppIconSet"), let choice = AppIconChoice(rawValue: word) else { return }
            try? await Task.sleep(for: .seconds(1))
            print("app icon: asking iOS for \(choice.rawValue), as a tap does (-SillAppIconSet)")
            choose(choice)
        }
        #endif
    }

    /// One icon: its picture, ringed and checked when it is Ship's icon now, over its word; one
    /// VoiceOver button, selected when it is the one.
    private func tile(_ choice: AppIconChoice, selected: Bool) -> some View {
        Button { choose(choice) } label: {
            VStack(spacing: 7) {
                Image(choice.previewImageName)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: side, height: side)
                    .padding(5)
                    .overlay {
                        // The icon's own shape, a little larger: its corners are about a quarter of its side.
                        RoundedRectangle(cornerRadius: side * 0.25 + 5, style: .continuous)
                            .strokeBorder(Palette.accent, lineWidth: 2.5)
                            .opacity(selected ? 1 : 0)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(Palette.control, Palette.accent)
                                .font(.system(size: side * 0.3, weight: .semibold))
                                .background(Circle().fill(Palette.control).padding(-2.5))
                                .offset(x: 3, y: 3)
                        }
                    }
                Text(choice.title)
                    .font(.footnote.weight(selected ? .semibold : .regular))
                    .foregroundStyle(Palette.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(changing)
        // The button is one element already; its words replace what its picture and lines would say (the
        // picture's asset name among them).
        .accessibilityLabel(choice.spoken)
        .accessibilityHint(AppIconChoice.Copy.hint(selected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// A tap: what AppIconChoice says to ask of iOS, if anything, then iOS's own name again once it answers.
    private func choose(_ choice: AppIconChoice) {
        failed = false
        guard case .set(let target) = AppIconChoice.request(choice, from: name) else { return }
        #if DEBUG
        if Self.standIn != nil {
            Self.standIn = .some(target)
            name = target
            print("app icon: the stand-in now \(target ?? "the primary icon") (no change asked of iOS)")
            return
        }
        #endif
        changing = true
        Task { @MainActor in
            do {
                try await UIApplication.shared.setAlternateIconName(target)
                #if DEBUG
                print("app icon: iOS shows \(UIApplication.shared.alternateIconName.map { "the alternate \($0)" } ?? "the primary icon") now")
                #endif
            } catch {
                failed = true
                #if DEBUG
                print("app icon: iOS did not change it to \(target ?? "the primary icon"): \(error)")
                #endif
            }
            changing = false
            name = Self.currentName()
        }
    }

    /// iOS's alternate icon name, or the harness's stand-in for it.
    private static func currentName() -> String? {
        #if DEBUG
        if let standIn { return standIn }
        #endif
        return UIApplication.shared.alternateIconName
    }

    #if DEBUG
    /// `-SillAppIcon`'s stand-in: none without it; `original` the primary icon (nil), another choice's raw value
    /// its alternate, any other word that name.
    private static var standIn: String?? = {
        guard let word = UserDefaults.standard.string(forKey: "SillAppIcon") else { return nil }
        return .some(AppIconChoice(rawValue: word).map(\.alternateIconName) ?? word)
    }()
    private static let startsFailed = UserDefaults.standard.bool(forKey: "SillAppIconFailed")
    #else
    private static let startsFailed = false
    #endif
}
