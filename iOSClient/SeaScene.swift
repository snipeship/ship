import SwiftUI

/// The time of day the sea shows, from the device's clock. Pure, so a check can hold it to its hours.
enum SeaTime: String, CaseIterable {
    case dawn, day, dusk, night

    static func at(hour: Int) -> SeaTime {
        switch hour {
        case 5..<9: return .dawn
        case 9..<17: return .day
        case 17..<20: return .dusk
        default: return .night
        }
    }

    static var now: SeaTime {
        #if DEBUG
        if let raw = UserDefaults.standard.string(forKey: "SillSeaTime"), let t = SeaTime(rawValue: raw) { return t }
        #endif
        return at(hour: Calendar.current.component(.hour, from: Date()))
    }

    /// The sky's top and its horizon, the sun or moon, the water at the horizon and in the deep, and the glints.
    /// Every sky is dark enough at the top for white words (4.5:1), so the whole app has one ink.
    var colors: (skyTop: Color, skyLow: Color, sun: Color, waterTop: Color, waterDeep: Color, glint: Color) {
        switch self {
        case .dawn: return (Color(hex: 0x3A6483), Color(hex: 0xF3CDB4), Color(hex: 0xFFF3DF), Color(hex: 0x5F8FA3), Color(hex: 0x12384C), Color(hex: 0xFFF0DC))
        case .day: return (Color(hex: 0x1C6A99), Color(hex: 0xA9DAEA), Color(hex: 0xFFFDF0), Color(hex: 0x23809F), Color(hex: 0x073349), Color(hex: 0xF2FCFF))
        case .dusk: return (Color(hex: 0x27426E), Color(hex: 0xF4A183), Color(hex: 0xFFE2B8), Color(hex: 0x5D6F93), Color(hex: 0x10263F), Color(hex: 0xFFD3A8))
        case .night: return (Color(hex: 0x06121F), Color(hex: 0x234A63), Color(hex: 0xEEF6F8), Color(hex: 0x1B4156), Color(hex: 0x041019), Color(hex: 0xCFE6EE))
        }
    }
}

/// The view through the porthole: a sky, a sun low over it, and the sea with the sun's path on it. A still picture,
/// drawn once per size and never animated by itself, so the glass over it costs nothing after its first frame.
struct SeaScene: View {
    var time: SeaTime = .now
    /// Where the horizon is, as a part of the height, and where the sun stands, as a part of the width (HomeLayout has
    /// both for a whole screen, so that neither the sun nor the porthole over it lands on the Duo's fold).
    var horizon: CGFloat = 0.44
    var sun: CGFloat = 0.66
    /// Points of the same sky and water past each edge, outside its frame: for the splash, which tilts it.
    var bleed: CGFloat = 0

    var body: some View {
        let c = time.colors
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
            // A soft light round the sun, then the sun, sunk a third under the horizon.
            g.fill(Path(CGRect(x: -b, y: -b, width: whole.width, height: b + line)),
                   with: .radialGradient(Gradient(colors: [c.sun.opacity(0.5), c.sun.opacity(0)]), center: sun, startRadius: 30 * unit, endRadius: 210 * unit))
            g.fill(Path(ellipseIn: CGRect(x: sun.x - 52 * unit, y: sun.y - 52 * unit, width: 104 * unit, height: 104 * unit)), with: .color(c.sun))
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
            // The sun's path: short bars, wider apart and fainter as they come nearer.
            for (y, w, dx) in [(3.0, 74.0, 0.0), (12, 124, -6), (22, 58, 10), (34, 100, -14), (48, 154, 4), (64, 64, -26), (82, 116, 12), (104, 48, -20), (128, 88, 8), (158, 40, -10)] {
                let r = CGRect(x: sun.x + (dx - w / 2) * unit, y: line + y * unit, width: w * unit, height: 2.6 * unit)
                g.fill(Path(roundedRect: r, cornerRadius: r.height / 2), with: .color(c.glint.opacity(max(0.12, 0.92 - y / 175))))
            }
        }
        .padding(-bleed)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The porthole: a round pane with the sea behind it and a bright metal rim. The app's icon, its splash and its home
/// screen are this one shape.
struct Porthole: View {
    var time: SeaTime = .now
    var diameter: CGFloat
    /// The horizon's tilt, for the splash: the ship finds its level.
    var tilt: Angle = .zero

    var body: some View {
        SeaScene(time: time, horizon: 0.5)
            .frame(width: diameter * 1.5, height: diameter * 1.5)
            .rotationEffect(tilt)
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .overlay { PortholeRim(diameter: diameter) }
            .accessibilityHidden(true)
    }
}

/// The rim alone, over whatever the pane shows.
struct PortholeRim: View {
    var diameter: CGFloat
    var body: some View {
        let width = max(2, diameter * 0.055)
        Circle()
            .strokeBorder(AngularGradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0x9FB6C1), Color(hex: 0xEAF3F6), Color(hex: 0x7F9AA7), Color(hex: 0xFFFFFF)],
                                          center: .center, angle: .degrees(-120)), lineWidth: width)
            .overlay { Circle().inset(by: width).stroke(Color.black.opacity(0.28), lineWidth: max(1, width * 0.18)) }
            .padding(-width * 0.6)
            .shadow(color: .black.opacity(0.35), radius: diameter * 0.08, y: diameter * 0.05)
            .allowsHitTesting(false)
    }
}
