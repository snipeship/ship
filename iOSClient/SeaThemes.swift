import Foundation

// Ship's looks, as numbers. Pure (Foundation only), so Tests/checks/themes can hold every one of them, and any colour a
// person picks, to words that can be read. What a view uses is ShipTheme's Palette; what is chosen is Look.
//
// Open Sea is drawn by hand. Every other theme is the same ladder of lightness in another water: each surface keeps its
// place between the darkest and the lightest and takes the theme's hue, so nothing changes weight when the theme does.

// MARK: - Colour

/// A colour by what the eye sees of it (OKLCH): how light, how vivid, which hue. Mixing and matching happen here.
struct Tone: Equatable {
    var l: Double, c: Double, h: Double      // 0…1, 0…0.4, degrees

    init(l: Double, c: Double, h: Double) { (self.l, self.c, self.h) = (l, c, h) }

    init(_ hex: UInt32) {
        let rgb = [16, 8, 0].map { Tone.linear(Double((hex >> UInt32($0)) & 0xFF) / 255) }
        let l = cbrt(0.4122214708 * rgb[0] + 0.5363325363 * rgb[1] + 0.0514459929 * rgb[2])
        let m = cbrt(0.2119034982 * rgb[0] + 0.6806995451 * rgb[1] + 0.1073969566 * rgb[2])
        let s = cbrt(0.0883024619 * rgb[0] + 0.2817188376 * rgb[1] + 0.6299787005 * rgb[2])
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        self.l = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        c = hypot(a, b)
        h = atan2(b, a) * 180 / .pi
    }

    /// The nearest colour a screen has: less vivid until it fits, never lighter or darker.
    var hex: UInt32 {
        var chroma = max(0, c)
        for _ in 0..<40 {
            let rgb = Tone.rgb(l: min(max(l, 0), 1), c: chroma, h: h)
            if rgb.allSatisfy({ $0 >= -0.0005 && $0 <= 1.0005 }) || chroma == 0 { return Tone.pack(rgb) }
            chroma = chroma < 0.004 ? 0 : chroma * 0.93
        }
        return Tone.pack(Tone.rgb(l: min(max(l, 0), 1), c: 0, h: h))
    }

    private static func rgb(l: Double, c: Double, h: Double) -> [Double] {
        let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
        let l3 = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m3 = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s3 = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        return [4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3,
                -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3,
                -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3]
    }

    private static func pack(_ rgb: [Double]) -> UInt32 {
        rgb.reduce(0) { out, v in
            let v = min(max(v, 0), 1)
            let s = v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
            return out << 8 | UInt32((s * 255).rounded())
        }
    }

    private static func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }

    /// WCAG's luminance and contrast, what "4.5:1" means.
    static func luminance(_ hex: UInt32) -> Double {
        0.2126 * linear(Double((hex >> 16) & 0xFF) / 255) + 0.7152 * linear(Double((hex >> 8) & 0xFF) / 255) + 0.0722 * linear(Double(hex & 0xFF) / 255)
    }
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        [16, 8, 0].reduce(0) { out, shift in
            let (x, y) = (Double((a >> UInt32(shift)) & 0xFF), Double((b >> UInt32(shift)) & 0xFF))
            return out << 8 | UInt32((x + (y - x) * t).rounded())
        }
    }
    /// `hex`, lighter by as little as it takes to be read on `ground`.
    static func readable(_ hex: UInt32, on ground: UInt32, at least: Double = 4.5) -> UInt32 {
        var tone = Tone(hex), out = hex
        while contrast(out, ground) < least, tone.l < 1 { tone.l += 0.01; out = tone.hex }
        return out
    }
}

// MARK: - A theme's inks

/// Every colour of the app's own surfaces and words. The names are Palette's.
struct Tones: Equatable {
    var bar: UInt32, control: UInt32, controlOpen: UInt32, accent: UInt32, text: UInt32, barLabel: UInt32, muted: UInt32
    var panel: UInt32, trackpad: UInt32, thumbBody: UInt32, thumbTitleBar: UInt32, iconFallback: UInt32, deep: UInt32
    /// Settings' ground, its rows, and a switch that is on.
    var groundTop: UInt32, groundLow: UInt32, row: UInt32, on: UInt32
    /// What lies over the streamed window's soft picture, and is there alone when there is none.
    var veilTop: UInt32, veilLow: UInt32

    static let openSea = Tones(bar: 0x04202F, control: 0x123647, controlOpen: 0x17597A, accent: 0x8AD8F7, text: 0xF2F8FA, barLabel: 0xD3E2E9, muted: 0xA9C0CB,
                               panel: 0x062332, trackpad: 0x07293A, thumbBody: 0x173A4B, thumbTitleBar: 0x245068, iconFallback: 0x2B566C, deep: 0x04141D,
                               groundTop: 0x0A3044, groundLow: 0x041A27, row: 0x17435A, on: 0x2A9FD0, veilTop: 0x0B4660, veilLow: 0x052C42)

    /// The same ladder in another water.
    func water(_ w: Water) -> Tones {
        var t = self
        func turn(_ path: WritableKeyPath<Tones, UInt32>, depth: Double = 1) {
            var tone = Tone(t[keyPath: path])
            tone = Tone(l: tone.l * depth, c: tone.c * w.chroma, h: w.hue)
            t[keyPath: path] = tone.hex
        }
        for path in [\Tones.bar, \.panel, \.trackpad, \.deep, \.groundTop, \.groundLow, \.veilTop, \.veilLow] { turn(path, depth: w.depth) }
        for path in [\Tones.control, \.row, \.thumbBody, \.thumbTitleBar, \.iconFallback] { turn(path, depth: (1 + w.depth) / 2) }
        for path in [\Tones.text, \.barLabel, \.muted] { turn(path) }
        return t.lit(by: w.accent)
    }

    /// The accent, and the two surfaces that are made of it: a control that is open and a switch that is on. A colour too
    /// dark to read comes lighter.
    func lit(by accent: UInt32) -> Tones {
        var t = self
        t.accent = Tone.readable(Tone.readable(accent, on: row), on: veilTop)
        let a = Tone(accent)
        t.controlOpen = Tone(l: 0.445, c: min(a.c, 0.09), h: a.h).hex
        t.on = Tone(l: 0.66, c: min(a.c * 1.35, 0.14), h: a.h).hex
        return t
    }
}

/// What makes a theme's water: its hue, how vivid it is beside Open Sea's, how deep (1: as deep; 0: black), and its accent.
struct Water: Equatable {
    var hue: Double, chroma: Double, depth: Double, accent: UInt32
}

// MARK: - The view through the porthole

/// The colours of the sea and what stands on it.
struct Scenery: Equatable {
    enum Light: Equatable { case sun, moon, crescent, none }
    enum Sight: Equatable { case none, aurora, fog, island, lighthouse }
    enum Rim: Equatable { case silver, brass, black }

    var skyTop: UInt32, skyLow: UInt32, sun: UInt32, waterTop: UInt32, waterDeep: UInt32, glint: UInt32
    var light = Light.sun
    var sight = Sight.none
    /// 0…1: how many of the stars show.
    var stars = 0.0
    var rim = Rim.silver

    static func openSea(_ time: SeaTime) -> Scenery {
        switch time {
        case .dawn: return Scenery(skyTop: 0x3A6483, skyLow: 0xF3CDB4, sun: 0xFFF3DF, waterTop: 0x5F8FA3, waterDeep: 0x12384C, glint: 0xFFF0DC)
        case .day: return Scenery(skyTop: 0x1C6A99, skyLow: 0xA9DAEA, sun: 0xFFFDF0, waterTop: 0x23809F, waterDeep: 0x073349, glint: 0xF2FCFF)
        case .dusk: return Scenery(skyTop: 0x27426E, skyLow: 0xF4A183, sun: 0xFFE2B8, waterTop: 0x5D6F93, waterDeep: 0x10263F, glint: 0xFFD3A8)
        case .night: return Scenery(skyTop: 0x06121F, skyLow: 0x234A63, sun: 0xEEF6F8, waterTop: 0x1B4156, waterDeep: 0x041019, glint: 0xCFE6EE, light: .moon, stars: 0.5)
        }
    }

    /// A sea in any colour: the sky and the light a little warmer than the water.
    static func own(_ hex: UInt32) -> Scenery {
        let t = Tone(hex), c = min(t.c, 0.16)
        return Scenery(skyTop: Tone(l: 0.40, c: c * 0.75, h: t.h).hex, skyLow: Tone(l: 0.84, c: min(c, 0.08), h: t.h + 28).hex,
                       sun: Tone(l: 0.975, c: min(c, 0.02), h: t.h + 28).hex, waterTop: Tone(l: 0.56, c: c * 0.8, h: t.h).hex,
                       waterDeep: Tone(l: 0.27, c: min(c, 0.07), h: t.h).hex, glint: Tone(l: 0.95, c: min(c, 0.035), h: t.h + 28).hex)
    }
}

/// The time of day the sea shows, from the device's clock.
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

    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

// MARK: - The themes

enum SeaTheme: String, CaseIterable, Identifiable {
    case openSea, black, midnight, northernLights, redSky, lagoon, fog, violetHour, lighthouse, own

    static let standard = SeaTheme.openSea
    static let key = "Sill.theme"

    var id: String { rawValue }

    static func stored(_ raw: String?) -> SeaTheme { raw.flatMap(SeaTheme.init) ?? standard }

    var title: String {
        switch self {
        case .openSea: return "Open Sea"
        case .black: return "Black"
        case .midnight: return "Midnight"
        case .northernLights: return "Northern Lights"
        case .redSky: return "Red Sky"
        case .lagoon: return "Lagoon"
        case .fog: return "Harbor Fog"
        case .violetHour: return "Violet Hour"
        case .lighthouse: return "Lighthouse"
        case .own: return "Your Own"
        }
    }

    /// One line under the themes, about the one that is on.
    var line: String {
        switch self {
        case .openSea: return "The sea at the hour it is where you are."
        case .black: return "Nothing but black, down to the keyboard. Your Mac is the only light."
        case .midnight: return "Black water under a full moon. Pure black, so an OLED screen rests."
        case .northernLights: return "Green and violet curtains over a still sea."
        case .redSky: return "Sailors’ delight, with a brass porthole."
        case .lagoon: return "Shallow, warm and very turquoise."
        case .fog: return "No color at all, so nothing competes with your Mac."
        case .violetHour: return "The few minutes after sunset."
        case .lighthouse: return "A dark coast and one warm light."
        case .own: return "Pick the water. Ship works out the rest, and keeps every word readable."
        }
    }

    /// nil: Open Sea, as drawn.
    func water(own: UInt32) -> Water? {
        switch self {
        case .openSea: return nil
        case .black: return Water(hue: 0, chroma: 0, depth: 0, accent: 0xF0F0F2)
        case .midnight: return Water(hue: 250, chroma: 0.4, depth: 0.42, accent: 0xB9DCF5)
        case .northernLights: return Water(hue: 182, chroma: 0.95, depth: 0.94, accent: 0x7EF0BE)
        case .redSky: return Water(hue: 16, chroma: 1.15, depth: 0.96, accent: 0xFFB78F)
        case .lagoon: return Water(hue: 198, chroma: 1.25, depth: 1.08, accent: 0x83F0E0)
        case .fog: return Water(hue: 235, chroma: 0.12, depth: 0.98, accent: 0xDCE6EC)
        case .violetHour: return Water(hue: 303, chroma: 1.3, depth: 1, accent: 0xE4BCFF)
        case .lighthouse: return Water(hue: 270, chroma: 1.1, depth: 0.95, accent: 0xFFDCA0)
        case .own:
            let t = Tone(own)
            return Water(hue: t.h, chroma: min(1.35, t.c / 0.075), depth: 1, accent: Tone(l: 0.85, c: min(t.c, 0.1), h: t.h).hex)
        }
    }

    func tones(own: UInt32) -> Tones {
        var t = water(own: own).map(Tones.openSea.water) ?? .openSea
        if self == .midnight { t.deep = 0; t.bar = 0; t.groundLow = 0 }
        if self == .black { t.panel = 0x0B0B0C }        // what opens over the black still has an edge
        return t
    }

    func scenery(own: UInt32, time: SeaTime) -> Scenery {
        switch self {
        case .openSea: return .openSea(time)
        case .black: return Scenery(skyTop: 0x000000, skyLow: 0x000000, sun: 0xF0F0F2, waterTop: 0x0A0A0B, waterDeep: 0x000000, glint: 0x9A9A9E, light: .none, stars: 0.6, rim: .black)
        case .midnight: return Scenery(skyTop: 0x000000, skyLow: 0x142233, sun: 0xEDF4F8, waterTop: 0x0E1B29, waterDeep: 0x000000, glint: 0xC3DAE9, light: .moon, stars: 1, rim: .black)
        case .northernLights: return Scenery(skyTop: 0x030E18, skyLow: 0x14454C, sun: 0xE9FFF6, waterTop: 0x12414A, waterDeep: 0x020B11, glint: 0x9DF3CE, light: .none, sight: .aurora, stars: 0.8)
        case .redSky: return Scenery(skyTop: 0x4B1128, skyLow: 0xFF8D50, sun: 0xFFE1AE, waterTop: 0x97333D, waterDeep: 0x24070F, glint: 0xFFC48F, rim: .brass)
        case .lagoon: return Scenery(skyTop: 0x0D6A80, skyLow: 0xCDF6EC, sun: 0xFFFFFF, waterTop: 0x14948D, waterDeep: 0x04505E, glint: 0xFFFFFF, sight: .island)
        case .fog: return Scenery(skyTop: 0x4A5459, skyLow: 0xC2CBCF, sun: 0xF3F6F7, waterTop: 0x77848A, waterDeep: 0x1F2629, glint: 0xF3F6F7, sight: .fog)
        case .violetHour: return Scenery(skyTop: 0x2D1A58, skyLow: 0xF2A2CB, sun: 0xFFF3F8, waterTop: 0x7C51A0, waterDeep: 0x180C35, glint: 0xFFD6ED, light: .crescent, stars: 0.35)
        case .lighthouse: return Scenery(skyTop: 0x080D28, skyLow: 0x39457A, sun: 0xFFEBC0, waterTop: 0x27325F, waterDeep: 0x050819, glint: 0xFFE2A4, light: .none, sight: .lighthouse, stars: 0.7, rim: .brass)
        case .own: return .own(own)
        }
    }
}

// MARK: - The accent

/// A colour of one's own for what is lit: links, the shown window's ring, a latched key. Empty: the theme's.
enum AccentChoice {
    static let key = "Sill.accent"
    static let swatches: [(name: String, hex: UInt32)] = [
        ("Ice", 0x8AD8F7), ("Mint", 0x84EDBE), ("Lime", 0xCBE873), ("Sand", 0xF3DBA6), ("Peach", 0xFFB78F), ("Rose", 0xFFA9C6), ("Lilac", 0xD9BCFF), ("Pearl", 0xE4ECF0),
    ]
    static func parse(_ raw: String?) -> UInt32? {
        guard let raw, raw.count == 6 else { return nil }
        return UInt32(raw, radix: 16)
    }
    static func write(_ hex: UInt32?) -> String { hex.map { String(format: "%06X", $0 & 0xFFFFFF) } ?? "" }
}

// MARK: - Glass

enum GlassChoice: String, CaseIterable {
    case frosted, clear, tinted
    static let key = "Sill.glass"
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

// MARK: - The laptop's keyboard

/// What the Duo's keyboard is made of.
enum KeyFinish: String, CaseIterable, Identifiable {
    case theme, black, snow, sand
    static let key = "Sill.keyFinish"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .theme: return "Theme"
        case .black: return "Space Black"
        case .snow: return "Snow"
        case .sand: return "Sand"
        }
    }
}

/// The light under the keys.
enum Backlight: String, CaseIterable {
    case off, accent, rainbow
    static let key = "Sill.backlight"
    var title: String {
        switch self {
        case .off: return "Off"
        case .accent: return "Accent"
        case .rainbow: return "Rainbow"
        }
    }
    /// The light at a key, `across` 0…1 from the keyboard's left edge to its right, as bright as its cap needs.
    func light(accent: UInt32, across: Double, on cap: UInt32) -> UInt32? {
        let light: UInt32
        switch self {
        case .off: return nil
        case .accent: light = Tone(l: max(0.85, Tone(accent).l), c: min(0.13, Tone(accent).c * 1.15), h: Tone(accent).h).hex
        case .rainbow: light = Tone(l: 0.85, c: 0.13, h: 20 + 320 * min(max(across, 0), 1)).hex
        }
        return Tone.readable(light, on: cap)
    }
}

/// How a key answers the finger.
enum KeyFeel: String, CaseIterable {
    case off, light, firm
    static let key = "Sill.keyFeel"
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    /// `old`: the switch this was until the looks came, off only when someone had turned it off.
    static func stored(_ raw: String?, old: Bool?) -> KeyFeel { raw.flatMap(KeyFeel.init) ?? (old == false ? .off : .light) }
}

/// The colours of the keyboard, its metal and its trackpad. The metal is never light: the window bar's white words
/// stand on it too.
struct DeckTones: Hashable {
    var plateTop: UInt32, plateLow: UInt32, well: UInt32, padTop: UInt32, padLow: UInt32
    /// A cap's body, at the front edge and at the hinge: its top, its foot.
    var capTop: (UInt32, UInt32), capFoot: (UInt32, UInt32)
    /// The keys that are not characters, where the finish has two colours of cap.
    var sideTop: (UInt32, UInt32), sideFoot: (UInt32, UInt32)
    var ink: UInt32
    /// What a key says while fn is on.
    var fnInk: UInt32
    /// A modifier that is on, and one that is locked with its own dark ink.
    var litTop: UInt32, litFoot: UInt32, lockTop: UInt32, lockFoot: UInt32, lockInk: UInt32
    /// Dark words on light caps: the backlight then shows round the caps only.
    var lightCaps = false

    static func == (a: DeckTones, b: DeckTones) -> Bool { a.all == b.all && a.lightCaps == b.lightCaps }
    func hash(into h: inout Hasher) { h.combine(all) }
    var all: [UInt32] {
        [plateTop, plateLow, well, padTop, padLow, capTop.0, capTop.1, capFoot.0, capFoot.1, sideTop.0, sideTop.1, sideFoot.0, sideFoot.1,
         ink, fnInk, litTop, litFoot, lockTop, lockFoot, lockInk]
    }

    static func make(_ finish: KeyFinish, tones t: Tones, water w: Water?) -> DeckTones {
        func turn(_ hex: UInt32, _ depth: Double = 1) -> UInt32 {
            guard let w else { return hex }
            let tone = Tone(hex)
            return Tone(l: tone.l * depth, c: tone.c * w.chroma, h: w.hue).hex
        }
        let a = Tone(t.accent)
        let deep = w?.depth ?? 1
        var d = DeckTones(plateTop: turn(0x1B4A60, (1 + deep) / 2), plateLow: turn(0x0C2E3F, (1 + deep) / 2), well: turn(0x031019, deep),
                          padTop: turn(0x0E3445, (1 + deep) / 2), padLow: turn(0x124054, (1 + deep) / 2),
                          capTop: (turn(0x1D4A5F, (1 + deep) / 2), turn(0x2B647E, (1 + deep) / 2)), capFoot: (turn(0x143A4C, (1 + deep) / 2), turn(0x1D4E65, (1 + deep) / 2)),
                          sideTop: (0, 0), sideFoot: (0, 0),
                          ink: t.text, fnInk: t.accent,
                          litTop: Tone(l: 0.54, c: min(a.c * 1.2, 0.12), h: a.h).hex, litFoot: Tone(l: 0.46, c: min(a.c * 1.1, 0.1), h: a.h).hex,
                          lockTop: t.accent, lockFoot: Tone(l: a.l - 0.1, c: min(a.c * 1.1, 0.14), h: a.h).hex, lockInk: 0x04141D)
        (d.sideTop, d.sideFoot) = (d.capTop, d.capFoot)
        // In a theme with no light in its water the metal is black too, Space Black's as well: grey round the keys was
        // the one thing on screen that was not.
        let unlit = deep == 0
        switch finish {
        case .theme where unlit, .black where unlit:
            (d.plateTop, d.plateLow, d.well, d.padTop, d.padLow) = (0x0C0C0D, 0x050506, 0x000000, 0x0A0A0B, 0x0F0F10)
            (d.capTop, d.capFoot) = ((0x161618, 0x1E1E21), (0x0E0E10, 0x141416))
            (d.sideTop, d.sideFoot) = (d.capTop, d.capFoot)
            d.ink = 0xF4F6F8
        case .theme: break
        case .black:
            (d.plateTop, d.plateLow, d.well, d.padTop, d.padLow) = (0x313338, 0x1B1C1F, 0x050506, 0x232428, 0x2A2B30)
            (d.capTop, d.capFoot) = ((0x1D1E21, 0x27282C), (0x131416, 0x1A1B1E))
            (d.sideTop, d.sideFoot) = (d.capTop, d.capFoot)
            d.ink = 0xF4F6F8
        case .snow:
            (d.plateTop, d.plateLow, d.well, d.padTop, d.padLow) = (0x596066, 0x40474C, 0x23282C, 0x4A5156, 0x545B61)
            (d.capTop, d.capFoot) = ((0xF1F3F5, 0xFBFCFD), (0xDADEE2, 0xE6E9EC))
            (d.sideTop, d.sideFoot) = ((0xD5DADF, 0xE1E5E9), (0xBFC5CB, 0xCCD2D7))
            (d.ink, d.lightCaps) = (0x1B2126, true)
        case .sand:
            (d.plateTop, d.plateLow, d.well, d.padTop, d.padLow) = (0x655B4B, 0x483F33, 0x261F17, 0x51483A, 0x5B5142)
            (d.capTop, d.capFoot) = ((0xEFE4CC, 0xF7EEDB), (0xD9CAA9, 0xE4D7BA))
            (d.sideTop, d.sideFoot) = ((0xC4AF86, 0xD0BD97), (0xAE986E, 0xBBA67D))
            (d.ink, d.lightCaps) = (0x2E261B, true)
        }
        if d.lightCaps {
            d.fnInk = Tone(l: 0.39, c: min(a.c * 1.3, 0.12), h: a.h).hex
            d.litTop = Tone(l: 0.54, c: min(a.c * 1.2, 0.12), h: a.h).hex
        }
        return d
    }
}
