import SwiftUI

/// The view through the porthole: a sky, a sun low over it, and the sea with the sun's path on it. A still picture,
/// drawn once per size and never animated by itself, so the glass over it costs nothing after its first frame.
struct SeaScene: View {
    /// nil: the look that is on.
    var scenery: Scenery? = nil
    /// Where the horizon is, as a part of the height, and where the sun stands, as a part of the width (HomeLayout has
    /// both for a whole screen, so that neither the sun nor the porthole over it lands on the Duo's fold).
    var horizon: CGFloat = 0.44
    var sun: CGFloat = 0.66
    /// Points of the same sky and water past each edge, outside its frame: for the splash, which tilts it.
    var bleed: CGFloat = 0

    var body: some View {
        let view = scenery ?? Look.shared.scenery
        let c = view.colors
        Canvas(opaque: true, rendersAsynchronously: false) { g, whole in
            let b = bleed
            let size = CGSize(width: whole.width - 2 * b, height: whole.height - 2 * b)
            g.translateBy(x: b, y: b)
            let line = (size.height * horizon).rounded()
            // Everything in the picture is drawn to one unit, so a phone, a Duo and the 200 pt lens show the same scene.
            let unit = min(size.width, size.height) / 390
            let sun = CGPoint(x: size.width * self.sun, y: line - 18 * unit)
            g.fill(Path(CGRect(x: -b, y: -b, width: whole.width, height: b + line + 1)),
                   with: .linearGradient(Gradient(colors: [c.skyTop, c.skyLow]), startPoint: .zero, endPoint: CGPoint(x: 0, y: line)))
            SeaSights.sky(view, in: g, size: size, line: line, unit: unit, at: sun, bleed: b)
            let sea = CGRect(x: -b, y: line, width: whole.width, height: size.height - line + b)
            g.fill(Path(sea), with: .linearGradient(Gradient(colors: [c.waterTop, c.waterDeep]), startPoint: CGPoint(x: 0, y: line), endPoint: CGPoint(x: 0, y: size.height)))
            // Two long swells: each a slightly darker sheet with a curved edge.
            for (at, lift) in [(70.0, 12.0), (180.0, -16.0)] {
                let y = line + at * unit
                guard y < size.height else { continue }
                var p = Path()
                p.move(to: CGPoint(x: -b, y: y + lift * unit)); p.addLine(to: CGPoint(x: 0, y: y + lift * unit))
                p.addQuadCurve(to: CGPoint(x: size.width, y: y + lift * unit), control: CGPoint(x: size.width / 2, y: y - lift * 1.6 * unit))
                for corner in [CGPoint(x: size.width + b, y: y + lift * unit), CGPoint(x: size.width + b, y: size.height + b), CGPoint(x: -b, y: size.height + b)] { p.addLine(to: corner) }
                p.closeSubpath()
                g.fill(p, with: .color(c.waterDeep.opacity(0.28)))
            }
            if view.sight == .aurora { SeaSights.reflection(in: g, size: size, line: line, unit: unit) }
            // The light's path: short bars, wider apart and fainter as they come nearer.
            let faint = view.light == .none ? 0.6 : view.sight == .fog ? 0.35 : 1
            for (y, w, dx) in [(3.0, 74.0, 0.0), (12, 124, -6), (22, 58, 10), (34, 100, -14), (48, 154, 4), (64, 64, -26), (82, 116, 12), (104, 48, -20), (128, 88, 8), (158, 40, -10)] {
                let r = CGRect(x: sun.x + (dx - w / 2) * unit, y: line + y * unit, width: w * unit, height: 2.6 * unit)
                g.fill(Path(roundedRect: r, cornerRadius: r.height / 2), with: .color(c.glint.opacity(faint * max(0.12, 0.92 - y / 175))))
            }
            SeaSights.front(view, in: g, size: size, line: line, unit: unit, at: sun, bleed: b)
        }
        .padding(-bleed)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The porthole: a round pane with the sea behind it and a bright metal rim. The app's icon, its splash and its home
/// screen are this one shape.
struct Porthole: View {
    var diameter: CGFloat
    /// The horizon's tilt, for the splash: the ship finds its level.
    var tilt: Angle = .zero

    var body: some View {
        SeaScene(horizon: 0.5)
            .frame(width: diameter * 1.5, height: diameter * 1.5)
            .rotationEffect(tilt)
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .overlay { PortholeRim(diameter: diameter) }
            .accessibilityHidden(true)
    }
}

/// The rim alone, over whatever the pane shows, in the look's metal.
struct PortholeRim: View {
    var diameter: CGFloat
    var body: some View {
        let width = max(2, diameter * 0.055)
        Circle()
            .strokeBorder(AngularGradient(colors: metal, center: .center, angle: .degrees(-120)), lineWidth: width)
            .overlay { Circle().inset(by: width).stroke(Color.black.opacity(0.28), lineWidth: max(1, width * 0.18)) }
            .padding(-width * 0.6)
            .shadow(color: .black.opacity(0.35), radius: diameter * 0.08, y: diameter * 0.05)
            .allowsHitTesting(false)
    }

    private var metal: [Color] {
        switch Look.shared.scenery.rim {
        case .silver: return [0xFFFFFF, 0x9FB6C1, 0xEAF3F6, 0x7F9AA7, 0xFFFFFF].map { Color(hex: $0) }
        case .brass: return [0xFFF0C9, 0xB98A3E, 0xF3D48E, 0x94682A, 0xFFF0C9].map { Color(hex: $0) }
        case .black: return [0x8C98A1, 0x23292E, 0x59646C, 0x14181B, 0x8C98A1].map { Color(hex: $0) }
        }
    }
}

extension Scenery {
    var colors: (skyTop: Color, skyLow: Color, waterTop: Color, waterDeep: Color, glint: Color) {
        (Color(hex: skyTop), Color(hex: skyLow), Color(hex: waterTop), Color(hex: waterDeep), Color(hex: glint))
    }
}

/// What stands in the sky and on the water: the sun or a moon, the stars, and each theme's own sight. All of it is drawn
/// once, to the scene's one unit, and stays still.
enum SeaSights {
    static func sky(_ v: Scenery, in g: GraphicsContext, size: CGSize, line: CGFloat, unit: CGFloat, at sun: CGPoint, bleed b: CGFloat) {
        let whole = CGRect(x: -b, y: -b, width: size.width + 2 * b, height: b + line)
        let light = Color(hex: v.sun)
        if v.stars > 0 { stars(v.stars, in: g, whole: whole, unit: unit) }
        if v.sight == .aurora { aurora(in: g, whole: whole, line: line, unit: unit) }
        func glow(_ at: CGPoint, _ inner: CGFloat, _ outer: CGFloat, _ strength: Double) {
            g.fill(Path(whole), with: .radialGradient(Gradient(colors: [light.opacity(strength), light.opacity(0)]), center: at, startRadius: inner * unit, endRadius: outer * unit))
        }
        func disc(_ at: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: at.x - r * unit, y: at.y - r * unit, width: 2 * r * unit, height: 2 * r * unit)) }
        switch v.light {
        case .sun:
            // A soft light round the sun, then the sun, sunk a third under the horizon.
            glow(sun, 30, 210, 0.5)
            g.fill(disc(sun, 52), with: .color(light.opacity(v.sight == .fog ? 0.55 : 1)))
        case .moon:
            let at = CGPoint(x: sun.x, y: line - 78 * unit)
            glow(at, 20, 150, 0.28)
            g.fill(disc(at, 27), with: .color(light))
            for (x, y, r) in [(-9.0, -6.0, 6.5), (8, 4, 4.5), (-3, 11, 3.5)] {
                g.fill(disc(CGPoint(x: at.x + x * unit, y: at.y + y * unit), r), with: .color(Color(hex: v.skyLow).opacity(0.16)))
            }
        case .crescent:
            let at = CGPoint(x: sun.x, y: line - 80 * unit)
            glow(at, 14, 130, 0.35)
            g.fill(disc(at, 27).subtracting(disc(CGPoint(x: at.x - 12 * unit, y: at.y - 7 * unit), 25)), with: .color(light))
        case .none:
            break
        }
        if v.sight == .island {
            // Two low hills far out, left of the sun.
            let green = Color(hex: Tone.mix(v.waterDeep, v.waterTop, 0.35))
            for (x, w, h, o) in [(-168.0, 190.0, 34.0, 0.75), (-222, 150, 52, 1)] {
                var p = Path()
                p.move(to: CGPoint(x: sun.x + x * unit, y: line + 1))
                p.addCurve(to: CGPoint(x: sun.x + (x + w) * unit, y: line + 1), control1: CGPoint(x: sun.x + (x + w * 0.3) * unit, y: line - h * 1.35 * unit),
                           control2: CGPoint(x: sun.x + (x + w * 0.62) * unit, y: line - h * 0.9 * unit))
                p.closeSubpath()
                g.fill(p, with: .color(green.opacity(o)))
            }
        }
    }

    /// What stands before the water: the fog on it, and the lighthouse with its beam.
    static func front(_ v: Scenery, in g: GraphicsContext, size: CGSize, line: CGFloat, unit: CGFloat, at sun: CGPoint, bleed b: CGFloat) {
        switch v.sight {
        case .fog:
            let white = Color(hex: v.skyLow)
            for (y, h, o) in [(-64.0, 74.0, 0.5), (-16, 60, 0.85), (44, 46, 0.4), (108, 60, 0.26)] {
                let r = CGRect(x: -b, y: line + y * unit, width: size.width + 2 * b, height: h * unit)
                g.fill(Path(r), with: .linearGradient(Gradient(colors: [white.opacity(0), white.opacity(o), white.opacity(0)]),
                                                      startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY)))
            }
        case .lighthouse:
            let lamp = CGPoint(x: sun.x, y: line - 92 * unit), light = Color(hex: v.sun)
            let reach = size.width + b
            // The beam, both ways, wider and fainter as it goes.
            // In nested cones, so it has no hard edge.
            for (way, rise) in [(-1.0, -0.20), (1.0, 0.07)] { for (spread, strength) in [(0.15, 0.22), (0.115, 0.26), (0.08, 0.3), (0.045, 0.36)] {
                var p = Path()
                p.move(to: CGPoint(x: lamp.x, y: lamp.y - 3 * unit))
                p.addLine(to: CGPoint(x: lamp.x + way * reach, y: lamp.y + (rise - spread) * reach))
                p.addLine(to: CGPoint(x: lamp.x + way * reach, y: lamp.y + (rise + spread) * reach))
                p.addLine(to: CGPoint(x: lamp.x, y: lamp.y + 3 * unit))
                p.closeSubpath()
                g.fill(p, with: .linearGradient(Gradient(stops: [.init(color: light.opacity(strength), location: 0), .init(color: light.opacity(strength * 0.3), location: 0.45), .init(color: light.opacity(0), location: 1)]),
                                                startPoint: lamp, endPoint: CGPoint(x: lamp.x + way * min(reach, 420 * unit), y: lamp.y)))
            } }
            let dark = Color(hex: 0x0A0E22), pale = Color(hex: 0xE9E3DA), red = Color(hex: 0xB9483F)
            // The rock it stands on, the tower with its two bands, the gallery, the lamp and the roof.
            var rock = Path()
            rock.move(to: CGPoint(x: lamp.x - 66 * unit, y: line + 9 * unit))
            rock.addCurve(to: CGPoint(x: lamp.x + 74 * unit, y: line + 9 * unit), control1: CGPoint(x: lamp.x - 24 * unit, y: line - 22 * unit), control2: CGPoint(x: lamp.x + 30 * unit, y: line - 20 * unit))
            rock.closeSubpath()
            func tower(_ from: CGFloat, _ to: CGFloat) -> Path {      // 0 at the gallery, 1 at the rock
                func half(_ t: CGFloat) -> CGFloat { (8 + 6 * t) * unit }
                func y(_ t: CGFloat) -> CGFloat { lamp.y + (9 + 76 * t) * unit }
                var p = Path()
                p.move(to: CGPoint(x: lamp.x - half(from), y: y(from))); p.addLine(to: CGPoint(x: lamp.x + half(from), y: y(from)))
                p.addLine(to: CGPoint(x: lamp.x + half(to), y: y(to))); p.addLine(to: CGPoint(x: lamp.x - half(to), y: y(to)))
                p.closeSubpath()
                return p
            }
            g.fill(tower(0, 1), with: .linearGradient(Gradient(colors: [pale, pale.opacity(0.62)]), startPoint: CGPoint(x: lamp.x - 14 * unit, y: 0), endPoint: CGPoint(x: lamp.x + 14 * unit, y: 0)))
            for (a, z) in [(0.2, 0.42), (0.64, 0.86)] { g.fill(tower(a, z), with: .color(red)) }
            g.fill(rock, with: .color(dark))
            g.fill(Path(CGRect(x: lamp.x - 12 * unit, y: lamp.y + 6 * unit, width: 24 * unit, height: 4 * unit)), with: .color(dark))
            g.fill(Path(ellipseIn: CGRect(x: lamp.x - 34 * unit, y: lamp.y - 34 * unit, width: 68 * unit, height: 68 * unit)),
                   with: .radialGradient(Gradient(colors: [light.opacity(0.85), light.opacity(0)]), center: lamp, startRadius: 2 * unit, endRadius: 34 * unit))
            g.fill(Path(roundedRect: CGRect(x: lamp.x - 6 * unit, y: lamp.y - 7 * unit, width: 12 * unit, height: 13 * unit), cornerRadius: 2 * unit), with: .color(.white))
            var roof = Path()
            roof.move(to: CGPoint(x: lamp.x - 9 * unit, y: lamp.y - 6 * unit)); roof.addLine(to: CGPoint(x: lamp.x, y: lamp.y - 16 * unit)); roof.addLine(to: CGPoint(x: lamp.x + 9 * unit, y: lamp.y - 6 * unit))
            roof.closeSubpath()
            g.fill(roof, with: .color(dark))
        default:
            break
        }
    }

    /// The same stars every time, fewer and fainter toward the horizon.
    private static func stars(_ amount: Double, in g: GraphicsContext, whole: CGRect, unit: CGFloat) {
        var seed: UInt64 = 0x5EA5_7A25
        func next() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 40 & 0xFFFF) / 65535 }
        let count = Int(120 * amount * min(2.2, max(0.45, whole.width / max(1, 390 * unit))))
        for _ in 0..<count {
            let (x, y, s) = (next(), pow(next(), 1.35), next())
            let r = max(0.45, (0.5 + 0.9 * s * s) * min(unit, 1.3))
            let at = CGPoint(x: whole.minX + x * whole.width, y: whole.minY + y * whole.height)
            g.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity((0.3 + 0.65 * s) * (1 - 0.85 * y))))
        }
    }

    private static let curtains: [(hex: UInt32, y: CGFloat, height: CGFloat, wave: CGFloat, phase: CGFloat, strength: Double)] = [
        (0xA06BFF, 0.52, 0.62, 0.055, 0.6, 0.42), (0x3FE6E0, 0.66, 0.50, 0.07, 2.1, 0.40), (0x46F5A2, 0.80, 0.62, 0.06, 4.0, 0.62),
    ]

    /// Three curtains of light: narrow strips, bright at the hem and gone at the top.
    private static func aurora(in g: GraphicsContext, whole: CGRect, line: CGFloat, unit: CGFloat) {
        var g = g
        g.clip(to: Path(whole))
        g.blendMode = .plusLighter
        let tall = min(line, 330 * unit), step = max(2, (3 * unit).rounded())      // whole points, edge to edge: no seam shows
        for c in curtains {
            let color = Color(hex: c.hex)
            var x = whole.minX.rounded(.down)
            while x < whole.maxX {
                let t = x / (390 * unit)
                let hem = line - tall * (1 - c.y) + tall * c.wave * (sin(t * 5.1 + c.phase) + 0.5 * sin(t * 11.3 + c.phase * 2))
                let fold = 0.55 + 0.45 * sin(t * 23 + c.phase * 3) * sin(t * 7.7 + c.phase)
                let top = hem - tall * c.height * (0.75 + 0.25 * sin(t * 8.9 + c.phase))
                g.fill(Path(CGRect(x: x, y: top, width: step, height: hem - top)),
                       with: .linearGradient(Gradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color.opacity(c.strength * 0.5 * fold), location: 0.7),
                                                              .init(color: color.opacity(c.strength * fold), location: 0.95), .init(color: color.opacity(0), location: 1)]),
                                             startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: hem)))
                x += step
            }
        }
    }

    /// The curtains' light on the water.
    static func reflection(in g: GraphicsContext, size: CGSize, line: CGFloat, unit: CGFloat) {
        let r = CGRect(x: 0, y: line, width: size.width, height: min(size.height - line, 170 * unit))
        g.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: 0x46F5A2, opacity: 0.30), Color(hex: 0x46F5A2, opacity: 0)]), startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY)))
    }
}
