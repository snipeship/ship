import Foundation

var fails = 0, passes = 0
func check(_ name: String, _ ok: Bool) { if ok { passes += 1; print("ok   \(name)") } else { fails += 1; print("FAIL \(name)") } }
func hex(_ v: UInt32) -> String { String(format: "%06X", v) }

// The arithmetic.
check("black on white is 21:1", abs(Tone.contrast(0, 0xFFFFFF) - 21) < 0.01)
check("contrast is the same either way", Tone.contrast(0x123647, 0xF2F8FA) == Tone.contrast(0xF2F8FA, 0x123647))
var worst = 0
for r in stride(from: 0, through: 255, by: 17) { for g in stride(from: 0, through: 255, by: 17) { for b in stride(from: 0, through: 255, by: 17) {
    let c = UInt32(r << 16 | g << 8 | b), back = Tone(c).hex
    for s in [16, 8, 0] { worst = max(worst, abs(Int(c >> UInt32(s) & 0xFF) - Int(back >> UInt32(s) & 0xFF))) }
} } }
check("a colour comes back as it went in, within one step (worst \(worst))", worst <= 1)
check("half way from black to white", Tone.mix(0, 0xFFFFFF, 0.5) == 0x808080)

// Words on their surfaces.
let surfaces: [(String, KeyPath<Tones, UInt32>)] = [("bar", \.bar), ("control", \.control), ("controlOpen", \.controlOpen), ("panel", \.panel), ("trackpad", \.trackpad),
    ("deep", \.deep), ("groundTop", \.groundTop), ("groundLow", \.groundLow), ("row", \.row), ("veilTop", \.veilTop), ("veilLow", \.veilLow), ("thumbBody", \.thumbBody)]
func faults(_ t: Tones) -> [String] {
    var out: [String] = []
    for (name, path) in surfaces {
        let ground = t[keyPath: path]
        for (word, ink) in [("text", t.text), ("barLabel", t.barLabel), ("muted", t.muted), ("accent", t.accent)] {
            if name == "controlOpen", word != "text" { continue }                          // only its own white words stand on it
            let c = Tone.contrast(ink, ground)
            if c < 4.5 { out.append("\(word) on \(name) \(String(format: "%.2f", c))") }
        }
        // The signal, the good and the danger are the same in every theme, and are words too.
        if ["control", "panel", "row", "groundTop", "bar"].contains(name) {
            for (word, ink) in [("signal", UInt32(0xFFD21F)), ("danger", 0xFF9C93)] where Tone.contrast(ink, ground) < 4.5 { out.append("\(word) on \(name)") }
        }
    }
    if Tone.contrast(t.on, 0xFFFFFF) < 1.5 || Tone.contrast(t.on, t.row) < 1.8 { out.append("the switch that is on") }
    return out
}
let wheel: [UInt32] = (0..<24).flatMap { h in [0.3, 0.55, 0.8].flatMap { l in [0.04, 0.12, 0.3].map { Tone(l: l, c: $0, h: Double(h) * 15).hex } } } + [0, 0xFFFFFF, 0x808080]
for theme in SeaTheme.allCases where theme != .own {
    let t = theme.tones(own: 0)
    check("\(theme.title): every word reads at 4.5:1 \(faults(t).prefix(4))", faults(t).isEmpty)
    let accents = AccentChoice.swatches.map(\.hex) + wheel
    let bad = accents.filter { !faults(t.lit(by: $0)).isEmpty }
    check("\(theme.title): …with any accent (\(accents.count) tried) \(bad.prefix(3).map { "\(hex($0)): \(faults(t.lit(by: $0)).prefix(2))" })", bad.isEmpty)
}
let badWaters = wheel.filter { !faults(SeaTheme.own.tones(own: $0)).isEmpty }
check("Your Own: …with any water (\(wheel.count) tried) \(badWaters.prefix(3).map { "\(hex($0)): \(faults(SeaTheme.own.tones(own: $0)).prefix(2))" })", badWaters.isEmpty)
for theme in SeaTheme.allCases {
    let t = theme.tones(own: 0x7A2E8C), l = [t.deep, t.panel, t.control, t.thumbTitleBar].map { Tone($0).l }
    check("\(theme.title): the surfaces keep their order, deep to light", l == l.sorted() && Set(l).count == 4)
    check("\(theme.title): has its one line", theme.line.hasSuffix(".") && theme.line.count < 90 && !theme.line.contains("'"))
}
check("the themes are ten, each with a name of its own", SeaTheme.allCases.count == 10 && Set(SeaTheme.allCases.map(\.title)).count == 10)
let accentsOf = SeaTheme.allCases.map { $0.tones(own: 0x2E7D6B).accent }
check("…and an accent of its own", Set(accentsOf).count == 10)

// The sky.
for theme in SeaTheme.allCases {
    for time in SeaTime.allCases {
        let bad = (theme == .own ? wheel : [0]).map { theme.scenery(own: $0, time: time) }.filter { Tone.contrast($0.skyTop, 0xF2F8FA) < 4.5 || Tone.contrast($0.waterDeep, 0xF2F8FA) < 7 }
        check("\(theme.title), \(time.rawValue): white words read on the top of the sky and the deep water", bad.isEmpty)
    }
}
check("only Open Sea keeps to the clock", SeaTheme.allCases.filter { t in Set(SeaTime.allCases.map { t.scenery(own: 1, time: $0).skyTop }).count > 1 } == [.openSea])
check("a moon at night, a sun by day", Scenery.openSea(.night).light == .moon && Scenery.openSea(.day).light == .sun && Scenery.openSea(.dusk).stars == 0)
check("the hours: dawn 5 to 9, day to 17, dusk to 20, night", (0..<24).map { SeaTime.at(hour: $0) }
    == Array(repeating: .night, count: 5) + Array(repeating: .dawn, count: 4) + Array(repeating: .day, count: 8) + Array(repeating: .dusk, count: 3) + Array(repeating: .night, count: 4))
check("each sight has its theme", SeaTheme.northernLights.scenery(own: 0, time: .day).sight == .aurora && SeaTheme.fog.scenery(own: 0, time: .day).sight == .fog
    && SeaTheme.lagoon.scenery(own: 0, time: .day).sight == .island && SeaTheme.lighthouse.scenery(own: 0, time: .day).sight == .lighthouse)

for theme in SeaTheme.allCases {
    let least = SeaTime.allCases.flatMap { time in (theme == .own ? wheel : [0]).map { Tone.contrast(theme.scenery(own: $0, time: time).waterTop, 0xF2F8FA) } }.min()!
    check("\(theme.title): the first run's big white words read right under the horizon (\(String(format: "%.2f", least)), 3 or more)", least >= 3)
}

// Open Sea as drawn, Midnight black.
check("Open Sea is the standard, exactly as drawn", SeaTheme.standard == .openSea && SeaTheme.openSea.tones(own: 0xFF0000) == Tones.openSea)
check("Midnight is true black", SeaTheme.midnight.tones(own: 0).deep == 0 && SeaTheme.midnight.tones(own: 0).bar == 0 && SeaTheme.midnight.scenery(own: 0, time: .day).skyTop == 0)
let black = SeaTheme.black.tones(own: 0), unlit = SeaTheme.black.scenery(own: 0, time: .day)
check("Black is black wherever nothing stands on it", [black.deep, black.bar, black.trackpad, black.groundTop, black.groundLow, black.veilTop, black.veilLow, unlit.skyTop, unlit.skyLow, unlit.waterDeep].allSatisfy { $0 == 0 })
check("…with no colour in any surface or word", [black.control, black.panel, black.row, black.thumbBody, black.thumbTitleBar, black.iconFallback, black.text, black.muted, black.barLabel].allSatisfy { Tone($0).c < 0.006 })
for finish in [KeyFinish.theme, .black] {
    let d = DeckTones.make(finish, tones: black, water: SeaTheme.black.water(own: 0))
    check("…its keyboard's metal black too, \(finish.title), the caps just out of it", d.well == 0 && Tone(d.plateTop).l < 0.17 && Tone(d.padLow).l < 0.18 && Tone(d.capFoot.0).l > Tone(d.plateTop).l)
}
check("…and Space Black in every other theme as it was", SeaTheme.allCases.filter { $0 != .black }.allSatisfy { DeckTones.make(.black, tones: $0.tones(own: 0), water: $0.water(own: 0)).plateTop == 0x313338 })

// What is stored.
check("every theme read back by its name", SeaTheme.allCases.allSatisfy { SeaTheme.stored($0.rawValue) == $0 })
check("nothing stored, or a theme this build has not: Open Sea", SeaTheme.stored(nil) == .openSea && SeaTheme.stored("") == .openSea && SeaTheme.stored("Midnight") == .openSea)
check("an accent written and read back", AccentChoice.swatches.allSatisfy { AccentChoice.parse(AccentChoice.write($0.hex)) == $0.hex } && AccentChoice.write(0x00000A) == "00000A")
check("no accent, or no colour: the theme's", AccentChoice.write(nil) == "" && AccentChoice.parse("") == nil && AccentChoice.parse(nil) == nil && AccentChoice.parse("GGGGGG") == nil && AccentChoice.parse("FFF") == nil)
check("the key feel: the old switch turned off stays off, else light", KeyFeel.stored(nil, old: false) == .off && KeyFeel.stored(nil, old: true) == .light && KeyFeel.stored(nil, old: nil) == .light
    && KeyFeel.stored("firm", old: false) == .firm && KeyFeel.stored("loud", old: nil) == .light)

// The keyboard.
for theme in SeaTheme.allCases { for finish in KeyFinish.allCases {
    let bad = ([nil] + AccentChoice.swatches.map { Optional($0.hex) }).flatMap { accent -> [String] in
        var t = theme.tones(own: 0x8C5A2E)
        if let accent { t = t.lit(by: accent) }
        let d = DeckTones.make(finish, tones: t, water: theme.water(own: 0x8C5A2E))
        var out: [String] = []
        func need(_ what: String, _ a: UInt32, _ b: UInt32, _ least: Double) { let c = Tone.contrast(a, b); if c < least { out.append("\(what) \(String(format: "%.2f", c))") } }
        for cap in [d.capTop.0, d.capTop.1, d.capFoot.0, d.capFoot.1, d.sideTop.0, d.sideTop.1, d.sideFoot.0, d.sideFoot.1] { need("ink", d.ink, cap, 4.5); need("fn", d.fnInk, cap, 3) }
        need("lock", d.lockInk, d.lockTop, 4.5); need("lit", 0xFFFFFF, d.litTop, 3); need("lit foot", 0xFFFFFF, d.litFoot, 4.5)
        need("bar label on the metal", t.barLabel, d.plateTop, 4.5)
        if Tone(d.well).l >= Tone(d.plateLow).l { out.append("the well over the metal") }
        if d.lightCaps != (Tone(d.capTop.0).l > 0.7) { out.append("light caps") }
        if !d.lightCaps { for b in [Backlight.accent, .rainbow] { for x in [0.0, 0.3, 0.5, 0.8, 1] { need("\(b) light", b.light(accent: t.accent, across: x, on: d.capTop.1)!, d.capTop.1, 4.5) } } }
        return out
    }
    check("\(theme.title), \(finish.title) keys: words on the caps, the bar's words on the metal \(bad.prefix(3))", bad.isEmpty)
} }
check("no backlight, no light", Backlight.off.light(accent: 0x8AD8F7, across: 0.5, on: 0) == nil)
check("the accent's light is one colour across the keys, the rainbow's many",
      Set([0, 0.5, 1].map { Backlight.accent.light(accent: 0x8AD8F7, across: $0, on: 0)! }).count == 1 && Set((0...10).map { Backlight.rainbow.light(accent: 0, across: Double($0) / 10, on: 0)! }).count == 11)
check("the rainbow ends where it ends", Backlight.rainbow.light(accent: 0, across: 1.4, on: 0) == Backlight.rainbow.light(accent: 0, across: 1, on: 0) && Backlight.rainbow.light(accent: 0, across: -1, on: 0) == Backlight.rainbow.light(accent: 0, across: 0, on: 0))
check("a deck differs by its accent and its finish", DeckTones.make(.theme, tones: .openSea, water: nil) != DeckTones.make(.black, tones: .openSea, water: nil)
    && DeckTones.make(.black, tones: .openSea, water: nil) != DeckTones.make(.black, tones: Tones.openSea.lit(by: 0xFFA9C6), water: nil))

print("themes: \(passes) passed, \(fails) failed")
exit(fails == 0 ? 0 : 1)
