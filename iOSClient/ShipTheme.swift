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

/// Deep water, and one light over it. Every text colour here reads at 4.5:1 or better on every surface here.
enum Palette {
    static let bar = Color(hex: 0x04202F)          // solid chrome where there is no glass
    static let control = Color(hex: 0x123647)      // a solid control: rows, fields, a tile
    static let controlOpen = Color(hex: 0x17597A)  // a control whose thing is showing, a latched key
    static let accent = Color(hex: 0x8AD8F7)       // links, the lit thing, the shown window's ring
    static let text = Color(hex: 0xF2F8FA)
    static let barLabel = Color(hex: 0xD3E2E9)     // the 11pt labels under the bar icons
    static let muted = Color(hex: 0xA9C0CB)        // section headers, window counts, placeholder
    static let panel = Color(hex: 0x062332)        // behind the video while there is none, Settings' ground
    static let trackpad = Color(hex: 0x07293A)     // the portrait trackpad's well
    static let thumbBody = Color(hex: 0x173A4B)    // thumbnail placeholder
    static let thumbTitleBar = Color(hex: 0x245068)
    static let iconFallback = Color(hex: 0x2B566C) // two-letter app badge
    static let deep = Color(hex: 0x04141D)         // the darkest water: the launch screen, behind everything
    static let signal = Color(hex: 0xFFD21F)       // the one yellow: something needs you
    static let good = Color(hex: 0x4ED08A)         // connected, ready
    static let danger = Color(hex: 0xFF9C93)       // sign out, disconnect, an error's words
}

// MARK: - Glass

/// What a control is made of. One place, so that the whole app changes together. The system gives glass its own
/// look under Reduce Transparency and Increase Contrast, so nothing here reads either.
enum ShipGlass {
    /// A control at rest.
    static let control = Glass.regular.interactive()
    /// A control whose thing is showing (a drawer, a keyboard, a latched key).
    static let open = Glass.regular.tint(Palette.controlOpen.opacity(0.85)).interactive()
    /// A piece that only holds others or shows words: no reaction to touch.
    static let plate = Glass.regular
    /// Over the Mac's picture, which is often a white page: a darker plate, so white words stay readable.
    static let overPicture = Glass.regular.tint(Palette.bar.opacity(0.55))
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
