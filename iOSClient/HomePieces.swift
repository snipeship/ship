import SwiftUI

// What the screens before a Mac is on screen are built from (ConnectScreen, TailscaleScreens, AddMacCard, HomeSettings):
// the sea behind them, a panel, the Mac's picture, its row and its tile. HomeLayout says where each goes.

extension HomeLayout {
    /// The layout of the screen `geo` measures, with the Duo's fold where there is one.
    init(_ geo: GeometryProxy, _ environment: DuoEnvironment) {
        let posture = DuoPosture.read(geo, environment)
        let i = geo.safeAreaInsets
        self.init(size: geo.size, insets: Insets(top: i.top, leading: i.leading, bottom: i.bottom, trailing: i.trailing),
                  fold: posture.info(in: geo.size))
    }
}

extension View {
    /// Puts a view in `rect` of the safe area. Padding rather than an offset, so a right-to-left screen mirrors it.
    func place(in rect: CGRect, alignment: Alignment = .topLeading) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height), alignment: alignment)
            .padding(.leading, max(0, rect.minX))
            .padding(.top, max(0, rect.minY))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The sea behind every screen here, from edge to edge.
struct HomeSea: View {
    let layout: HomeLayout
    var body: some View {
        SeaScene(horizon: layout.horizon, sun: layout.sun)
            .frame(width: layout.full.width, height: layout.full.height)
            .offset(x: -layout.insets.leading, y: -layout.insets.top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A solid panel with a title and a way out: Settings, Add a Mac. Its rows and its viewfinder are content, so it is not
/// glass; the round button is.
struct HomeSheet<Content: View>: View {
    let title: String
    var symbol = "xmark"
    var closeLabel = "Cancel"
    let close: () -> Void
    @ViewBuilder let content: Content
    /// The panel is as tall as what is in it, up to the room it has; then it scrolls.
    @State private var contentHeight: CGFloat = .infinity
    @AccessibilityFocusState private var titleFocused: Bool

    static var radius: CGFloat { 40 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(title)
                    .font(.title2.weight(.bold))
                    .tracking(-0.3)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
                Spacer(minLength: 8)
                SheetRoundButton(symbol: symbol, label: closeLabel, action: close)
            }
            .padding(.leading, 24)
            .padding(.trailing, 14)
            .padding(.top, 14)
            .padding(.bottom, 8)
            ScrollView(.vertical) {
                content
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: contentHeight)
        }
        .background(RoundedRectangle(cornerRadius: Self.radius, style: .continuous).fill(Palette.panel))
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Self.radius, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1).allowsHitTesting(false))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .background(EscapeKey(action: close))
        .onAppear { titleFocused = true }
    }
}

extension HomeLayout {
    /// Where a panel stands when it is shorter than its room: at the foot of a column, under the thumb; at the top where
    /// a keyboard comes up from below, and on the Duo's lower half; beside the picture, in the middle.
    func sheetAnchor(typing: Bool = false) -> Alignment {
        if typing || shape == .lid { return .top }
        return shape == .column ? .bottom : .center
    }
}

/// A round button on a panel. Glass over one flat colour is only grey, so it is a solid control.
struct SheetRoundButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.text)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.control))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .keyboardShortcut(.cancelAction)
    }
}

/// The second thing to do on a panel: the primary's capsule in the panel's own control colour.
struct SheetButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Palette.text)
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.horizontal, 20)
            .background(Capsule().fill(configuration.isPressed ? Palette.controlOpen : Palette.control))
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

/// Open, on the Mac's own card: the white capsule at a card's size.
struct OpenButtonStyle: ButtonStyle {
    var large = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Palette.deep)
            .lineLimit(1)
            .frame(minHeight: large ? 54 : 46)
            .padding(.horizontal, large ? 38 : 24)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.8 : 1)))
            .contentShape(Capsule())
    }
}

/// Cancel in the same place, while the Mac is being opened.
struct QuietCapsuleStyle: ButtonStyle {
    var large = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Palette.text)
            .lineLimit(1)
            .frame(minHeight: large ? 54 : 46)
            .padding(.horizontal, large ? 32 : 20)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.3 : 0.18)))
            .contentShape(Capsule())
    }
}

/// The dot before a state, never the only thing that says it.
struct StateDot: View {
    let tone: MacPresence.Tone
    var body: some View {
        Circle()
            .fill(tone == .good ? Palette.good : tone == .needsYou ? Palette.signal : Palette.muted)
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}

/// "● Online through Tailscale".
struct StateLine: View {
    let presence: MacPresence
    var font: Font = .subheadline
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            StateDot(tone: presence.tone).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 }
            Text(presence.words())
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(font)
        .foregroundStyle(Palette.barLabel)
    }
}

/// The Mac as it was last seen: solid, never under glass. Without a picture (never opened, or the list, which keeps
/// none), a quiet drawing of the machine.
struct MacPicture: View {
    let image: UIImage?
    let name: String
    var radius: CGFloat = 26

    /// The picture's own shape, within reason: an ultrawide display or a tall window still makes a card.
    static func aspect(_ image: UIImage?) -> CGFloat {
        guard let image, image.size.height > 0 else { return 1.6 }
        return min(max(image.size.width / image.size.height, 1.33), 1.9)
    }

    /// By its name, as people name them: a laptop, a mini, a Studio, else a display.
    static func symbol(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("book") { return "laptopcomputer" }
        if n.contains("mini") { return "macmini.fill" }
        if n.contains("studio") { return "macstudio.fill" }
        return "desktopcomputer"
    }

    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [Palette.thumbTitleBar, Palette.control], startPoint: .top, endPoint: .bottom))
            .overlay {
                // An overlay never sizes its base: a picture wider than its cell cannot widen the card.
                if let image {
                    Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
                } else {
                    GeometryReader { geo in
                        Image(systemName: Self.symbol(name))
                            .font(.system(size: min(geo.size.width, geo.size.height) * 0.34, weight: .thin))
                            .foregroundStyle(.white.opacity(0.62))
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The glass a Mac's card and the lists stand on. A little darker than the system's own, so white words keep their
/// contrast where the plate crosses a bright horizon.
struct HomePlate: ViewModifier {
    var radius: CGFloat = 34
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // A shade over the glass, not in its tint, which the system softens: Red Sky's horizon is a sunset's orange.
        content.background(Palette.bar.opacity(0.42), in: shape).shipPlate(shape, overPicture: true)
    }
}

/// One line about what just happened (why a Mac did not open, what a forgotten Mac still lists), or what waits (a file
/// shared into Ship), with at most one thing to do about it.
struct HomeNote: View {
    var symbol = "info.circle"
    var tint: Color = Palette.accent
    let text: String
    var action: (title: String, label: String, run: () -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(action.title, action: action.run)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                    .buttonStyle(.plain)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel(action.label)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, action == nil ? 13 : 4)
        .modifier(HomePlate(radius: 24))
    }
}
