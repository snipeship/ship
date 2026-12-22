import Foundation

/// When a paired device was last here, in words (Settings › Devices). Pure: the clock, the calendar and the language are
/// given, so Tests/checks/mac-app reads every case.
enum LastSeen {
    static func words(_ seen: Date?, connected: Bool, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        if connected { return "Connected now" }
        guard let seen else { return "Not connected yet" }
        let ago = now.timeIntervalSince(seen)
        // A clock set back since then: the day is all that can be said.
        if ago >= 0, ago < 60 { return "Last here just now" }
        if ago >= 0, ago < 3_600 {
            let minutes = Int(ago / 60)
            return "Last here \(minutes) minute\(minutes == 1 ? "" : "s") ago"
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: seen), to: calendar.startOfDay(for: now)).day ?? 0
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        switch days {
        case 0: return "Last here today at \(seen.formatted(style.hour().minute()))"
        case 1: return "Last here yesterday"
        case 2..<7: return "Last here on \(seen.formatted(style.weekday(.wide)))"
        default:
            style = style.month(.wide).day()
            if calendar.component(.year, from: seen) != calendar.component(.year, from: now) { style = style.year() }
            return "Last here on \(seen.formatted(style))"
        }
    }
}
