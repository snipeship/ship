import SwiftUI

// Ship's look in one place: the colours, the glass its controls are made of, and the type of its few titles.
//
// The rule of the whole design: glass is for controls, and the Mac's picture never sits under it for longer than
// a moment (a chip, the Apps list, a menu). Glass needs something behind it to bend, so every screen that has
// glass also has a backdrop: the sea (SeaScene) before a Mac is connected, a still blur of the streamed window
// (AmbientBackdrop) while one is. Content (rows in Settings, previews, text fields, the QR code) stays solid.

// MARK: - Palette

extension Color {
    /// 0xRRGGBB, the way the design boards write colours.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// The look's colours (Look, SeaThemes): deep water in the theme's hue, and one light over it. Read in a view's body, each
/// redraws that view when the look changes; never keep one in a `static let`. Every text colour here reads at 4.5:1 or
/// better on every surface here, in every theme and with any accent (Tests/checks/themes).
enum Palette {
    private static func ink(_ path: KeyPath<Tones, UInt32>) -> Color { Color(hex: Look.shared.tones[keyPath: path]) }
    static var bar: Color { ink(\.bar) }                    // solid chrome where there is no glass
    static var control: Color { ink(\.control) }            // a solid control: rows, fields, a tile
    static var controlOpen: Color { ink(\.controlOpen) }    // a control whose thing is showing, a latched key
    static var accent: Color { ink(\.accent) }              // links, the lit thing, the shown window's ring
    static var text: Color { ink(\.text) }
    static var barLabel: Color { ink(\.barLabel) }          // the 11pt labels under the bar icons
    static var muted: Color { ink(\.muted) }                // section headers, window counts, placeholder
    static var panel: Color { ink(\.panel) }                // behind the video while there is none, Settings' ground
    static var trackpad: Color { ink(\.trackpad) }          // the portrait trackpad's well
    static var thumbBody: Color { ink(\.thumbBody) }        // thumbnail placeholder
    static var thumbTitleBar: Color { ink(\.thumbTitleBar) }
    static var iconFallback: Color { ink(\.iconFallback) }  // two-letter app badge
    static var deep: Color { ink(\.deep) }                  // the darkest water, behind everything
    static var groundTop: Color { ink(\.groundTop) }        // Settings' ground, its rows, a switch that is on
    static var groundLow: Color { ink(\.groundLow) }
    static var row: Color { ink(\.row) }
    static var on: Color { ink(\.on) }
    static var veilTop: Color { ink(\.veilTop) }            // over the streamed window's soft picture
    static var veilLow: Color { ink(\.veilLow) }
    // The same in every theme, since each means something.
    static let signal = Color(hex: 0xFFD21F)       // the one yellow: something needs you
    static let good = Color(hex: 0x4ED08A)         // connected, ready
    static let danger = Color(hex: 0xFF9C93)       // sign out, disconnect, an error's words
    /// Assets' LaunchBackground, which iOS shows before any code runs: the splash starts from it in every theme.
    static let launch = Color(hex: 0x04141D)
}

// MARK: - Glass

/// What a control is made of. One place, so that the whole app changes together. The system gives glass its own
/// look under Reduce Transparency and Increase Contrast, so nothing here reads either.
enum ShipGlass {
    /// The person's choice: frosted, clear with a breath of dark so white words hold, or in the accent.
    private static var base: Glass {
        switch Look.shared.glass {
        case .frosted: return .regular
        case .clear: return .clear.tint(Palette.deep.opacity(0.3))
        case .tinted: return .regular.tint(Palette.controlOpen.opacity(0.42))
        }
    }
    /// A control at rest.
    static var control: Glass { base.interactive() }
    /// A control whose thing is showing (a drawer, a keyboard, a latched key).
    static var open: Glass { .regular.tint(Palette.controlOpen.opacity(0.85)).interactive() }
    /// A piece that only holds others or shows words: no reaction to touch.
    static var plate: Glass { base }
    /// Over the Mac's picture, which is often a white page: a darker plate, so white words stay readable.
    static var overPicture: Glass { .regular.tint(Palette.bar.opacity(0.55)) }
}

extension View {
    /// Glass in `shape`, lit while `open`. Paint only: the frame, the hit area and the button style stay the caller's
    /// (a held key and the Aa ruler depend on theirs, so no stock glass button style is ever used for them).
    func shipGlass<S: Shape>(_ shape: S, open: Bool = false) -> some View {
        glassEffect(open ? ShipGlass.open : ShipGlass.control, in: shape)
    }

    /// Glass that holds things and takes no touch of its own.
    func shipPlate<S: Shape>(_ shape: S, overPicture: Bool = false) -> some View {
        glassEffect(overPicture ? ShipGlass.overPicture : ShipGlass.plate, in: shape)
    }
}

// MARK: - Type

/// SF Pro throughout. The few big titles are tight and heavy; everything else is the system's own text styles, so
/// Dynamic Type sizes it.
extension View {
    /// A screen's one title: "Ship", "Choose your Mac".
    func shipTitle() -> some View {
        font(.system(.largeTitle, design: .default, weight: .bold))
            .tracking(-0.6)
            .foregroundStyle(Palette.text)
    }
}

// MARK: - Buttons

/// The one thing to do on a screen: a solid white capsule. There is never more than one in view.
struct ShipPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Palette.deep)
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.horizontal, 20)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.8 : 1)))
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

/// Anything else: the same capsule in glass.
struct ShipSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Palette.text)
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.horizontal, 20)
            .shipGlass(Capsule())
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == ShipPrimaryButtonStyle { static var shipPrimary: ShipPrimaryButtonStyle { .init() } }
extension ButtonStyle where Self == ShipSecondaryButtonStyle { static var shipSecondary: ShipSecondaryButtonStyle { .init() } }

/// A round glass button with one symbol: Add a Mac, Settings, Done.
struct ShipRoundButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 48
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(Palette.text)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .shipGlass(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
