import Observation
import SwiftUI
import UIKit

/// The look that is on: what the person chose (SeaThemes has the choices and their colours), and what follows from it.
/// Palette, ShipGlass, SeaScene and the laptop deck read it in their bodies, and Observation redraws whatever read it, so
/// a choice is on the whole app at once, a Mac's picture on screen or not. It is kept on this device and goes nowhere.
@Observable final class Look {
    static let shared = Look()

    static let ownKey = "Sill.themeOwn", timeKey = "Sill.seaTime", windowColourKey = "Sill.windowColour", clicksKey = "Sill.keyClicks", fillKey = "Sill.fillScreen"
    static let ownStandard: UInt32 = 0x2E7D6B

    var theme: SeaTheme { didSet { keep(theme.rawValue, SeaTheme.key); make() } }
    /// Your Own's water.
    var own: UInt32 { didSet { keep(AccentChoice.write(own), Self.ownKey); make() } }
    /// nil: the theme's.
    var accent: UInt32? { didSet { keep(AccentChoice.write(accent), AccentChoice.key); make() } }
    /// Open Sea's hour; nil: the clock's.
    var time: SeaTime? { didSet { keep(time?.rawValue ?? "", Self.timeKey); make() } }
    var glass: GlassChoice { didSet { keep(glass.rawValue, GlassChoice.key) } }
    /// The controls over a stream take the shown window's colours.
    var windowColour: Bool { didSet { keep(windowColour, Self.windowColourKey) } }
    /// …unless the theme is black, where they would be the only colour.
    var takesWindowColour: Bool { windowColour && theme != .black }
    var finish: KeyFinish { didSet { keep(finish.rawValue, KeyFinish.key); make() } }
    var backlight: Backlight { didSet { keep(backlight.rawValue, Backlight.key) } }
    var feel: KeyFeel { didSet { keep(feel.rawValue, KeyFeel.key) } }
    var clicks: Bool { didSet { keep(clicks, Self.clicksKey) } }
    /// Half-folded, the Mac's picture goes to the edges; off, it keeps a margin and clears the screen's round corners.
    var fillScreen: Bool { didSet { keep(fillScreen, Self.fillKey) } }

    private(set) var tones: Tones
    private(set) var scenery: Scenery
    private(set) var deck: DeckTones

    private init() {
        let d = UserDefaults.standard
        let theme = SeaTheme.stored(d.string(forKey: SeaTheme.key))
        let own = AccentChoice.parse(d.string(forKey: Self.ownKey)) ?? Self.ownStandard
        let accent = AccentChoice.parse(d.string(forKey: AccentChoice.key))
        let time = d.string(forKey: Self.timeKey).flatMap(SeaTime.init)
        let finish = d.string(forKey: KeyFinish.key).flatMap(KeyFinish.init) ?? .theme
        let made = Self.make(theme, own, accent, time, finish)
        (self.theme, self.own, self.accent, self.time, self.finish) = (theme, own, accent, time, finish)
        glass = d.string(forKey: GlassChoice.key).flatMap(GlassChoice.init) ?? .frosted
        windowColour = d.object(forKey: Self.windowColourKey) == nil ? true : d.bool(forKey: Self.windowColourKey)
        backlight = d.string(forKey: Backlight.key).flatMap(Backlight.init) ?? .off
        feel = KeyFeel.stored(d.string(forKey: KeyFeel.key), old: d.object(forKey: LaptopDeckSettings.hapticsKey) as? Bool)
        clicks = d.bool(forKey: Self.clicksKey)
        fillScreen = d.object(forKey: Self.fillKey) == nil ? true : d.bool(forKey: Self.fillKey)
        (tones, scenery, deck) = made
        // The sea keeps to the clock: looked at again whenever the app comes back.
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.make() }
        #if DEBUG
        // `-SillLookAfter <theme>,<finish>,<backlight>,<accent>`: that look a second after launch, as a tap would set it,
        // and nothing kept, so a picture shows that everything on screen follows.
        if let words = d.string(forKey: "SillLookAfter")?.components(separatedBy: ","), words.count == 4 {
            keeps = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.theme = SeaTheme.stored(words[0])
                self?.finish = KeyFinish(rawValue: words[1]) ?? .theme
                self?.backlight = Backlight(rawValue: words[2]) ?? .off
                self?.accent = AccentChoice.parse(words[3])
            }
        }
        #endif
    }
    @ObservationIgnored private var keeps = true

    /// Whether anything differs from a new install's look.
    var changed: Bool {
        theme != .standard || accent != nil || time != nil || glass != .frosted || !windowColour || finish != .theme || backlight != .off || feel != .light || clicks || !fillScreen
    }

    func reset() {
        (theme, own, accent, time, glass, windowColour) = (.standard, Self.ownStandard, nil, nil, .frosted, true)
        (finish, backlight, feel, clicks, fillScreen) = (.theme, .off, .light, false, true)
    }

    private func make() {
        let made = Self.make(theme, own, accent, time, finish)
        if made.0 != tones { tones = made.0 }
        if made.1 != scenery { scenery = made.1 }
        if made.2 != deck { deck = made.2 }
    }

    private static func make(_ theme: SeaTheme, _ own: UInt32, _ accent: UInt32?, _ time: SeaTime?, _ finish: KeyFinish) -> (Tones, Scenery, DeckTones) {
        var tones = theme.tones(own: own)
        if let accent { tones = tones.lit(by: accent) }
        return (tones, theme.scenery(own: own, time: time ?? clock), DeckTones.make(finish, tones: tones, water: theme.water(own: own)))
    }

    static var clock: SeaTime {
        #if DEBUG
        if let raw = UserDefaults.standard.string(forKey: "SillSeaTime"), let t = SeaTime(rawValue: raw) { return t }
        #endif
        return .at(hour: Calendar.current.component(.hour, from: Date()))
    }

    private func keep(_ value: Any, _ key: String) { if keeps { UserDefaults.standard.set(value, forKey: key) } }
}

extension Color {
    /// 0xRRGGBB of what a colour well gives back.
    var hexValue: UInt32 {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b].reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) }
    }
}
