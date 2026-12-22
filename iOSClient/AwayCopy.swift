import Foundation
// In the app StreamProtocol is its own module; the away-copy check compiles this file together with
// Sources/StreamProtocol/HostSettings.swift as one module, where there is nothing to import.
#if canImport(StreamProtocol)
import StreamProtocol
#endif

/// Away from home and the link, on the device (docs/remote-bundle-plan.md §5.8, §6.7 and §8): every
/// string the Settings panel and the stream screen show for them, which callout shows, and when the
/// stream screen's line comes and goes (`LinkLine`). Values only ever from the Mac's own state on this
/// connection (`away` and `link` in its kind 16), never a pending pick. Pure (Foundation and
/// StreamProtocol's HostSettings.swift), checked with swiftc (Tests/checks/away-copy).
enum AwayCopy {
    /// A quality with its resolution, in a sentence: "Low and Standard", "12 Mbps and Retina".
    static func title(_ bitrate: Int, _ captureScale: Double) -> String {
        "\(QualityPreset.name(forBitrate: bitrate)) and \(captureScale >= 1.5 ? "Retina" : "Standard")"
    }

    /// The same for VoiceOver: "Low and Standard", "12 megabits per second and Retina".
    static func spoken(_ bitrate: Int, _ captureScale: Double) -> String {
        "\(spokenName(bitrate)) and \(captureScale >= 1.5 ? "Retina" : "Standard")"
    }
    private static func spokenName(_ bitrate: Int) -> String {
        QualityPreset(rawValue: bitrate)?.name ?? "\(QualityPreset.mbps(bitrate)) megabits per second"
    }

    /// A quality with its rate, as Settings' row and its menu show it: "Balanced, 15 Mbps"; "Custom, 12 Mbps" for a
    /// rate set by hand on the Mac.
    static func quality(_ bitrate: Int) -> String {
        "\(QualityPreset(rawValue: bitrate)?.name ?? "Custom"), \(QualityPreset.mbps(bitrate))\u{00A0}Mbps"
    }

    // MARK: How the connection answers

    /// The round trip in a word and a number: "Quick, 12 ms", "Good, 48 ms", "Slow, 180 ms"; "Measuring…" for a second
    /// without an answer. Quick is under what a hand on a trackpad notices, slow is where typing starts to trail.
    static func response(ms: Int?) -> String {
        guard let ms else { return "Measuring…" }
        return "\(ms < 35 ? "Quick" : ms < 100 ? "Good" : "Slow"), \(ms)\u{00A0}ms"
    }

    // MARK: Under Quality and Resolution

    /// One line, only when the Mac keeps another quality for devices at home than for those away from it: the two
    /// choices then set the one this connection has, which a person would not guess. Nil while one pair drives both, and
    /// from a Mac that says nothing of it.
    static func footnote(_ away: AwayQuality?, mac: String) -> String? {
        guard let a = away, a.homeBitrate != a.awayBitrate || a.homeCaptureScale != a.awayCaptureScale else { return nil }
        let home = title(a.homeBitrate, a.homeCaptureScale)
        if !a.thisConnectionAway { return "On the road, \(mac) uses \(title(a.awayBitrate, a.awayCaptureScale))." }
        return a.awayRunning ? "These are for the road. At home, \(mac) uses \(home)."
            : "A device at home is connected, so \(mac) uses \(home) until it leaves."
    }

    // MARK: The link

    /// A suggestion as the device names it: "Low and Standard" when it changes the resolution, else the
    /// preset's name alone ("Balanced"); and spoken ("Low and Standard", "Balanced").
    static func suggestion(_ link: LinkReport) -> (title: String, spoken: String, change: HostSettingsChange)? {
        guard let bitrate = link.suggestedBitrate else { return nil }
        let change = HostSettingsChange(bitrate: bitrate, captureScale: link.suggestedCaptureScale)
        if let scale = link.suggestedCaptureScale {
            return (title(bitrate, scale), spoken(bitrate, scale), change)
        }
        let name = QualityPreset.name(forBitrate: bitrate)
        return (name, spokenName(bitrate), change)
    }

    /// The callout while the link is behind, and its button. First match wins: away while a device at
    /// home is connected (the Mac keeps the home quality: nothing here would change it); a suggestion;
    /// nothing lower. Nil while the link keeps up, and for "stalled", which is the Mac's alone: a
    /// report of it queues behind the backlog it describes, so it can only arrive once the path is
    /// back, when it is no longer true.
    struct Callout: Equatable {
        let text: String
        /// "Use Low and Standard", its spoken form, and the change it sends; nil for none.
        let button: Button?
        struct Button: Equatable {
            let title: String
            let spoken: String
            let change: HostSettingsChange
        }
    }

    static func callout(link: LinkReport?, away: AwayQuality?, mac: String) -> Callout? {
        guard let link, link.isBehind else { return nil }
        let quality = QualityPreset.name(forBitrate: link.bitrate)
        if let a = away, a.thisConnectionAway, !a.awayRunning {
            return Callout(text: "This connection can’t carry \(quality), which \(mac) keeps while a device at home is connected.", button: nil)
        }
        if let s = suggestion(link) {
            return Callout(text: "This connection can’t carry \(quality).",
                           button: Callout.Button(title: "Use \(s.title)", spoken: "Use \(s.spoken)", change: s.change))
        }
        return Callout(text: "This connection is too slow for a steady picture, even at Low.", button: nil)
    }

    /// The old slow-link callout (the round trip over 250 ms away from home) shows only for a Mac that
    /// sent no `away`, an older one: a Mac that judges the link itself says when it cannot keep up,
    /// and a high round trip with nothing withheld is no reason to lower the quality.
    static func showsRttCallout(away: AwayQuality?, remote: Bool, slowLink: Bool) -> Bool {
        away == nil && remote && slowLink
    }

    /// The stream screen's line while the link is behind: "The link can’t keep up with Pro. Lower it in
    /// Settings." when the panel offers something to pick, else "The link to Mac mini can’t keep up."
    static func streamLine(link: LinkReport?, away: AwayQuality?, mac: String) -> String? {
        guard let c = callout(link: link, away: away, mac: mac), let link else { return nil }
        if c.button != nil { return "The link can’t keep up with \(QualityPreset.name(forBitrate: link.bitrate)). Lower it in Settings." }
        return "The link to \(mac) can’t keep up."
    }
}

/// The stream screen's line over time (docs/remote-bundle-plan.md §6.7): it shows as soon as a
/// report of behind arrives, while the Settings panel, the drawer and the pairing overlay are closed
/// (`allowed`); it goes 2 s after the report clears, so a quick flip back does not flicker; and
/// VoiceOver hears it once a spell, as it first shows (a spell ends when the line goes). The linger
/// is for a line on screen only: a report that clears while something is open over the stream, or a
/// lingering line that something covers, ends its spell at once, so closing the panel right after
/// its callout's button never brings up, or speaks, a report that has gone (the review of
/// 2026-09-27).
struct LinkLine: Equatable {
    static let linger = 2.0
    /// The line's text through its spell, the linger included; nil once it has gone.
    private(set) var text: String?
    /// On screen: a text, and nothing open over the stream.
    private(set) var visible = false
    /// When the report cleared, while the line lingers.
    private var clearedAt: Double?
    private var announced = false

    /// A report's line now (nil: none, or not behind), whether nothing is open over the stream, and the
    /// time. Returns the text to announce, once a spell.
    mutating func update(report: String?, allowed: Bool, now: Double) -> String? {
        if let report {
            text = report
            clearedAt = nil
        } else if text != nil {
            let since = clearedAt ?? now
            clearedAt = since
            // Gone at the linger's end, or at once while nothing shows it: the linger keeps a line on
            // screen from flickering, and a line off screen has nothing to keep.
            if now >= since + Self.linger || !allowed {
                text = nil
                clearedAt = nil
                announced = false
            }
        }
        visible = text != nil && allowed
        guard visible, !announced, let t = text else { return nil }
        announced = true
        return t
    }

    /// When to look again: the linger's end, while the line lingers.
    var recheckAt: Double? { clearedAt.map { $0 + Self.linger } }
}
