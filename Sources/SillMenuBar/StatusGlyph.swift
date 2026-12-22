import AppKit

/// The menu bar's glyph: Ship's porthole, a ring with the sea in its lower half. Four states (GlyphState): the sea
/// alone (ready), a sun over it (a device is connected), an exclamation mark in its place (Ship needs you), and a
/// slash through the empty ring (off, or no Tailscale).
///
/// Drawn in code for the pixels it lands on, so there is no asset to keep in sync: 18 pt square, the ring's edges and the
/// horizon on whole points, so a 1x display shows them as sharp as a 2x one. A template, so the menu bar tints it for
/// light and dark bars and turns it over while the menu is open.
enum StatusGlyph {
    static let size = NSSize(width: 18, height: 18)

    static func image(_ state: GlyphState) -> NSImage {
        let image = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            draw(state, in: ctx)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ship"
        return image
    }

    private static let center = CGPoint(x: 9, y: 9)
    /// The ring's outer edge is 1 pt inside the image all round, as the system's own round items are.
    private static let radius: CGFloat = 8
    private static let ring: CGFloat = 1.5

    private static func circle(_ c: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r) }

    private static func draw(_ state: GlyphState, in ctx: CGContext) {
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setLineWidth(ring)
        ctx.strokeEllipse(in: circle(center, radius - ring / 2))

        if state == .idle || state == .connected {
            // The sea, from the horizon down: one long swell, its crest on a whole point.
            ctx.saveGState()
            ctx.addEllipse(in: circle(center, radius - ring / 2))
            ctx.clip()
            let sea = CGMutablePath()
            sea.move(to: CGPoint(x: 0, y: 10))
            sea.addCurve(to: CGPoint(x: 9, y: 10), control1: CGPoint(x: 3, y: 8.6), control2: CGPoint(x: 6, y: 8.6))
            sea.addCurve(to: CGPoint(x: 18, y: 10), control1: CGPoint(x: 12, y: 11.4), control2: CGPoint(x: 15, y: 11.4))
            sea.addLine(to: CGPoint(x: 18, y: 18))
            sea.addLine(to: CGPoint(x: 0, y: 18))
            sea.closeSubpath()
            ctx.addPath(sea)
            ctx.fillPath()
            ctx.restoreGState()
        }

        switch state {
        case .idle: break
        case .connected:
            ctx.fillEllipse(in: circle(CGPoint(x: 11, y: 6), 2))
        case .attention:
            // Two points wide on whole points, so it is as sharp at 1x as the ring is.
            ctx.addPath(CGPath(roundedRect: CGRect(x: 8, y: 4, width: 2, height: 6), cornerWidth: 0.75, cornerHeight: 0.75, transform: nil))
            ctx.fillPath()
            ctx.fill(CGRect(x: 8, y: 12, width: 2, height: 2))
        case .off:
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: 4.4, y: 4.4))
            ctx.addLine(to: CGPoint(x: 13.6, y: 13.6))
            ctx.strokePath()
        }
    }
}
