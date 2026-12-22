import SwiftUI
import UIKit

// What the laptop deck is made of. The plate is anodised aluminium in the look's finish (DeckTones: the theme's water, or
// a finish of its own), bead-blasted, lit from above; the keys stand in a dark well cut into it, with a light under them
// if the person wants one; the trackpad is a shallow inset in the same metal.
//
// The caps look like the app's glass and are drawn, not `glassEffect`. Sixty pieces of system glass would each ask the
// compositor to blur and bend what is behind them, beside a video that already changes sixty times a second, and what is
// behind these never moves: a dark well. So each cap is a picture, made once per size and state and kept, and a key going
// down costs one layer's contents and no drawing on most frames.

enum DeckPaint {
    /// The look of one cap at one moment.
    struct CapState: Hashable {
        var pressed = false
        /// A modifier under a finger or latched for the next key: lit.
        var lit = false
        /// Locked until it is tapped again: the cap itself is the light.
        var locked = false
        /// Caps lock's lamp; nil on every other key.
        var lamp: Bool? = nil
        /// fn is on: the key says what it does with it, and a key with nothing to do steps back.
        var fn = false
        /// Shift is on: of a pair, the upper character is the one that comes.
        var shift = false
        /// Increase Contrast.
        var contrast = false
    }

    /// Room round a cap's rect in its picture, for the shadow it stands on.
    static let bleed: CGFloat = 4

    /// A cap's picture. `light`: how high on the keyboard it is, 1 at the hinge to 0 at the front, so the whole keyboard is
    /// under one light rather than each key under its own. `modifierWords`: the size of "control", "option" and "command".
    /// `glow`: the backlight at this key, which comes up round the cap and through a dark cap's words.
    static func cap(_ key: DeckKey, size: CGSize, state: CapState, light: CGFloat, modifierWords: CGFloat, scale: CGFloat,
                    tones: DeckTones, glow: UIColor? = nil) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let canvas = CGSize(width: size.width + 2 * bleed, height: size.height + 2 * bleed)
        return UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            let c = context.cgContext
            let rect = CGRect(x: bleed, y: bleed, width: size.width, height: size.height)
            let radius = min(LaptopDeckLayout.capRadius, size.height * 0.32)
            let shape = UIBezierPath(roundedRect: rect, cornerRadius: radius)
            let space = CGColorSpaceCreateDeviceRGB()

            // The light under it, spilling out all the way round, less when the cap is down on it.
            if let glow {
                c.saveGState()
                c.setShadow(offset: .zero, blur: state.pressed ? 2.5 : 3.6, color: glow.withAlphaComponent(state.pressed ? 0.6 : 0.95).cgColor)
                glow.setFill()
                shape.fill()
                c.restoreGState()
            }

            // The shadow it stands on; pressed, it is down in the well and has none.
            if !state.pressed, glow == nil {
                c.saveGState()
                c.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 2.5, color: UIColor.black.withAlphaComponent(0.75).cgColor)
                UIColor.black.setFill()
                shape.fill()
                c.restoreGState()
            }

            // The body.
            let side = key.isSide
            var top = mix(side ? tones.sideTop : tones.capTop, light)
            var foot = mix(side ? tones.sideFoot : tones.capFoot, light)
            if state.locked {
                (top, foot) = (UIColor(hex: tones.lockTop), UIColor(hex: tones.lockFoot))
            } else if state.lit {
                (top, foot) = (UIColor(hex: tones.litTop), UIColor(hex: tones.litFoot))
            }
            if state.pressed {
                let soft = state.locked || tones.lightCaps
                (top, foot) = (top.scaled(soft ? 0.86 : 0.66), foot.scaled(soft ? 0.93 : 0.8))
            }
            c.saveGState()
            shape.addClip()
            c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [top.cgColor, foot.cgColor] as CFArray, locations: [0, 1])!,
                                 start: rect.origin, end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
            // A sheen over the upper half and light gathering at the foot, as in a thick piece of glass lit from above.
            if !state.pressed {
                let sheen = [UIColor.white.withAlphaComponent(0.09).cgColor, UIColor.white.withAlphaComponent(0).cgColor]
                c.drawLinearGradient(CGGradient(colorsSpace: space, colors: sheen as CFArray, locations: [0, 1])!,
                                     start: rect.origin, end: CGPoint(x: rect.minX, y: rect.midY), options: [])
                let glow = [UIColor.white.withAlphaComponent(0).cgColor, UIColor.white.withAlphaComponent(state.locked ? 0.22 : 0.07).cgColor]
                c.drawLinearGradient(CGGradient(colorsSpace: space, colors: glow as CFArray, locations: [0, 1])!,
                                     start: CGPoint(x: rect.minX, y: rect.maxY - 12), end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
            } else {
                let shade = [UIColor.black.withAlphaComponent(0.35).cgColor, UIColor.black.withAlphaComponent(0).cgColor]
                c.drawLinearGradient(CGGradient(colorsSpace: space, colors: shade as CFArray, locations: [0, 1])!,
                                     start: rect.origin, end: CGPoint(x: rect.minX, y: rect.minY + 9), options: [])
            }
            c.restoreGState()

            // The rim: one hairline of light all the way round, brightest along the top edge.
            let hairline: CGFloat = 1
            let rim = UIBezierPath(roundedRect: rect.insetBy(dx: hairline / 2, dy: hairline / 2), cornerRadius: radius - hairline / 2)
            c.saveGState()
            c.addPath(rim.cgPath)
            c.setLineWidth(hairline)
            c.replacePathWithStrokedPath()
            c.clip()
            let bright: CGFloat = state.pressed ? 0.10 : (0.36 + 0.10 * light + (state.contrast ? 0.3 : 0))
            let dim: CGFloat = state.pressed ? 0.12 : (0.08 + (state.contrast ? 0.4 : 0))
            let edge = [bright, dim, dim * 0.8, dim * 1.7].map { UIColor.white.withAlphaComponent($0).cgColor }
            c.drawLinearGradient(CGGradient(colorsSpace: space, colors: edge as CFArray, locations: [0, 0.3, 0.75, 1])!,
                                 start: rect.origin, end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
            c.restoreGState()

            c.saveGState()
            if let glow, !tones.lightCaps, !state.locked, !state.lit { c.setShadow(offset: .zero, blur: 3, color: glow.withAlphaComponent(0.75).cgColor) }
            legend(key, in: rect, state: state, modifierWords: modifierWords, tones: tones, glow: glow)
            c.restoreGState()
        }
    }

    // MARK: Legends

    private static func legend(_ key: DeckKey, in rect: CGRect, state: CapState, modifierWords: CGFloat, tones: DeckTones, glow: UIColor?) {
        let ink: UIColor = state.locked ? UIColor(hex: tones.lockInk) : state.lit ? .white : tones.lightCaps ? UIColor(hex: tones.ink) : glow ?? UIColor(hex: tones.ink)
        var strong = ink
        var soft = state.locked ? ink : ink.withAlphaComponent(state.contrast || state.lit ? 1 : 0.86)
        var said = key.legend
        if state.fn {
            if let other = key.fnLegend { said = other; strong = state.lit || state.locked ? ink : UIColor(hex: tones.fnInk); soft = strong }
            else if !key.isModifier, !key.isButton { strong = ink.withAlphaComponent(0.34); soft = strong }
        }
        switch said {
        case .blank:
            break
        case .letter(let text):
            draw(text, font: .systemFont(ofSize: text.count > 1 ? 12.5 : 17, weight: .regular), color: strong, center: CGPoint(x: rect.midX, y: rect.midY))
            // The two bars a finger finds home by.
            if key.id == "F" || key.id == "J", !state.fn {
                let bar = CGRect(x: rect.midX - 5, y: rect.maxY - 5, width: 10, height: 1.5)
                strong.withAlphaComponent(0.55).setFill()
                UIBezierPath(roundedRect: bar, cornerRadius: 0.75).fill()
            }
        case .pair(let shifted, let plain):
            let offset = min(9, rect.height * 0.225)
            let size = min(14.5, rect.height * 0.39)
            let quiet = strong.withAlphaComponent(state.fn ? 0.34 : 0.45)
            mark(shifted, size: size - 0.5, color: state.shift || state.fn ? strong : soft, center: CGPoint(x: rect.midX, y: rect.midY - offset))
            mark(plain, size: size, color: state.shift ? quiet : strong, center: CGPoint(x: rect.midX, y: rect.midY + offset))
        case .word(let text, let trailing):
            word(text, size: 10.5, trailing: trailing, color: soft, in: rect.insetBy(dx: inset, dy: 0))
        case .modifier(let text, let symbol, let trailing):
            // The symbol in the upper corner on the outer side of the space bar, the word along the foot.
            let box = rect.insetBy(dx: modifierInset, dy: 0)
            word(text, size: modifierWords, trailing: !trailing, color: soft, in: box)
            if let image = glyph(symbol, size: 11, weight: .medium, color: strong) {
                image.draw(at: CGPoint(x: trailing ? box.minX : box.maxX - image.size.width, y: box.minY + 12 - image.size.height / 2))
            }
        case .symbol(let name):
            let arrow = name.hasPrefix("arrowtriangle")
            let size: CGFloat = arrow ? 7.5 : rect.height < 24 ? 10 : 17
            if let image = glyph(name, size: size, weight: arrow ? .regular : .medium, color: strong) {
                image.draw(at: CGPoint(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2))
            }
        }

        if let lamp = state.lamp {
            let dot = CGRect(x: rect.minX + inset + 0.5, y: rect.minY + 7, width: 4.5, height: 4.5)
            let c = UIGraphicsGetCurrentContext()
            c?.saveGState()
            if lamp { c?.setShadow(offset: .zero, blur: 5, color: UIColor(Palette.good).cgColor) }
            (lamp ? UIColor(Palette.good) : UIColor.black.withAlphaComponent(0.42)).setFill()
            UIBezierPath(ovalIn: dot).fill()
            c?.restoreGState()
        }
        if state.locked, let image = glyph("lock.fill", size: 7.5, weight: .bold, color: ink) {
            // In the corner the symbol leaves free.
            var trailing = false
            if case .modifier(_, _, let t) = key.legend { trailing = t }
            if case .word(_, let t) = key.legend { trailing = t }
            image.draw(at: CGPoint(x: trailing ? rect.maxX - inset - image.size.width : rect.minX + inset, y: rect.minY + 6))
        }
    }

    /// Every word on the keyboard stands on a line this far over its cap's foot.
    private static let wordLine: CGFloat = 8

    /// Words keep this far from their cap's sides, the modifiers' longer ones a little less.
    private static let inset: CGFloat = 5.5
    private static let modifierInset: CGFloat = 4.25

    private static func written(_ text: String, size: CGFloat, color: UIColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color, .kern: -0.22])
    }

    private static func word(_ text: String, size: CGFloat, trailing: Bool, color: UIColor, in box: CGRect) {
        let line = written(text, size: size, color: color)
        let ascender = UIFont.systemFont(ofSize: size, weight: .medium).ascender
        line.draw(at: CGPoint(x: trailing ? box.maxX - line.size().width : box.minX, y: box.maxY - wordLine - ascender))
    }

    /// The largest size at which the modifiers' words fit their caps, one size for all three: "control" is the tight one,
    /// on a cap one key wide (`narrowest`).
    static func modifierWords(narrowest: CGFloat) -> CGFloat {
        var size: CGFloat = 10
        while size > 7, written("control", size: size, color: .white).size().width > narrowest - 2 * modifierInset { size -= 0.25 }
        return size
    }

    /// One of a cap's two characters, centred by its ink and not its line: a comma, a quote and a hyphen sit in the middle
    /// of their half as a digit does. The underscore keeps low, or it would be another hyphen.
    private static func mark(_ text: String, size: CGFloat, color: UIColor, center: CGPoint) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let small = [",", ".", "'", "`", ";", ":", "\"", "~"].contains(text)
        let font = UIFont.systemFont(ofSize: small ? size + 2 : size, weight: small ? .medium : .regular)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        c.saveGState()
        c.textMatrix = .identity
        c.translateBy(x: center.x - ink.midX, y: center.y + ink.midY + (text == "_" ? 3 : 0))
        c.scaleBy(x: 1, y: -1)
        c.textPosition = .zero
        CTLineDraw(line, c)
        c.restoreGState()
    }

    private static func draw(_ text: String, font: UIFont, color: UIColor, center: CGPoint) {
        let line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let used = line.size()
        line.draw(at: CGPoint(x: center.x - used.width / 2, y: center.y - used.height / 2))
    }

    private static func glyph(_ name: String, size: CGFloat, weight: UIImage.SymbolWeight, color: UIColor) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: weight))?
            .withTintColor(color, renderingMode: .alwaysOriginal)
    }

    private static func mix(_ ends: (UInt32, UInt32), _ t: CGFloat) -> UIColor { UIColor(hex: Tone.mix(ends.0, ends.1, Double(min(max(t, 0), 1)))) }

    // MARK: The metal

    /// Bead-blasted aluminium: a small square of faint grain, tiled.
    static let grain: UIImage = {
        let side = 128
        var state: UInt64 = 0x5111_9E37_79B9_7F4A
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<(side * side) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let v = Double(state >> 40 & 0xFFFF) / 65535        // light and dark grains, a few in a hundred of either
            let alpha = UInt8((abs(v - 0.5) * 2) * 13)
            let white = v > 0.5
            pixels[i * 4] = white ? alpha : 0
            pixels[i * 4 + 1] = white ? alpha : 0
            pixels[i * 4 + 2] = white ? alpha : 0
            pixels[i * 4 + 3] = alpha
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return UIImage() }
        return UIImage(cgImage: image, scale: 2, orientation: .up)
    }()
}

private extension DeckKey {
    /// Not a character: the keys a two-coloured keyboard has in its second colour.
    var isSide: Bool {
        switch legend {
        case .letter, .pair, .blank: return false
        case .word, .modifier, .symbol: return true
        }
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

private extension UIColor {
    func scaled(_ by: CGFloat) -> UIColor {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * by, green: g * by, blue: b * by, alpha: a)
    }
}

/// The metal the keyboard and the trackpad are cut into. LaptopDeck lays its own under itself; the stream screen may lay
/// one under the whole lower half instead, so that the window bar sits on the same piece of metal (`plateAbove`).
struct LaptopDeckPlate: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: Look.shared.deck.plateTop), Color(hex: Look.shared.deck.plateLow)], startPoint: .top, endPoint: .bottom)
            .overlay { Image(uiImage: DeckPaint.grain).resizable(resizingMode: .tile) }
            .overlay(alignment: .top) {
                // The edge at the hinge catches the light.
                Rectangle().fill(.white.opacity(0.22)).frame(height: 1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A cut into the metal: dark at its upper edge, where the metal's thickness shades it, with a lit lip along the lower.
struct DeckInset<Fill: ShapeStyle>: View {
    let radius: CGFloat
    let fill: Fill
    var shade: Double = 0.5
    var lip: Double = 0.2

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(fill.shadow(.inner(color: .black.opacity(shade), radius: 2.5, y: 1.5)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.2)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            // The lip is just outside the cut, on the metal.
            .background(shape.fill(LinearGradient(stops: [.init(color: .clear, location: 0.6), .init(color: .white.opacity(lip), location: 1)],
                                                  startPoint: .top, endPoint: .bottom)).offset(y: 1))
    }
}
