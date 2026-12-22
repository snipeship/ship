import Foundation

/// What the home screen says about each Mac, and which one it puts first. Pure: Foundation and TailnetPolicy's state,
/// held by Tests/checks/home-screen.
///
/// The state is only what Ship knows. It never knocks on a Mac to find out: a connection opened and dropped counts
/// against this device at the Mac's door (DoorPolicy.Places), and enough of them would lock it out. So a Mac is "online"
/// when the tailnet lists it as online, and not reachable when the tailnet says so or the last try failed; without
/// either, the line says when it was last opened, and nothing more.
enum MacPresence: Equatable {
    /// On this Wi-Fi network or cable, and paired.
    case onNetwork
    /// On this network, and not paired with this device yet.
    case notPaired
    /// Its Ship is too old to connect to.
    case needsUpdate
    /// The tailnet lists it as online.
    case online
    /// This device is still joining the tailnet.
    case looking
    /// The tailnet lists it as offline, or the last try did not reach it.
    case unreachable(last: Date?)
    /// Neither Ship nor the Tailscale app is on a tailnet here: nothing could reach it.
    case tailscaleOff
    /// Nothing says more than when it was last opened.
    case known(last: Date?)

    /// How a Mac is listed: a paired one, or a row of this network and what its row says.
    enum Row: Equatable { case saved, network, notPaired, needsUpdate }

    /// `listed`: whether the tailnet lists the Mac, and as online; nil when it does not list it. `appOn`: the Tailscale
    /// app's tunnel is up on this device. `failed`: the last try to open it failed, and nothing was tried since.
    static func of(_ row: Row, tailnet: TailnetState, listed: Bool?, appOn: Bool, failed: Bool, last: Date?) -> MacPresence {
        switch row {
        case .network: return .onNetwork
        case .notPaired: return .notPaired
        case .needsUpdate: return .needsUpdate
        case .saved: break
        }
        if failed { return .unreachable(last: last) }
        if tailnet.isConnected, let listed { return listed ? .online : .unreachable(last: last) }
        if appOn || tailnet.isConnected { return .known(last: last) }
        return tailnet == .starting ? .looking : .tailscaleOff
    }

    enum Tone { case good, needsYou, quiet }

    var tone: Tone {
        switch self {
        case .onNetwork, .online: return .good
        case .needsUpdate: return .needsYou
        // Tailscale off is one thing to do, and the capsule at the foot of the screen says it once for every Mac.
        case .notPaired, .looking, .unreachable, .known, .tailscaleOff: return .quiet
        }
    }

    func words(now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        func when(_ date: Date) -> String { Self.when(date, now: now, calendar: calendar, locale: locale) }
        switch self {
        case .onNetwork: return "Ready on this network"
        case .notPaired: return "Not paired yet"
        case .needsUpdate: return "Update Ship on this Mac"
        case .online: return "Online through Tailscale"
        case .looking: return "Looking…"
        case .unreachable(let last): return last.map { "Not reachable, last opened \(when($0))" } ?? "Not reachable"
        case .tailscaleOff: return "Tailscale is off here"
        case .known(let last): return last.map { "Last opened \(when($0))" } ?? "Not opened yet"
        }
    }

    /// "today at 09:12", "yesterday", "on Friday", "on 3 December".
    static func when(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let format = DateFormatter()
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.locale = locale
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        // A clock set back since: no day in the future is ever shown.
        if days <= 0 {
            format.dateStyle = .none
            format.timeStyle = .short
            return "today at \(format.string(from: min(date, now)))"
        }
        if days == 1 { return "yesterday" }
        format.setLocalizedDateFormatFromTemplate(days < 7 ? "EEEE" : "dMMMM")
        return "on \(format.string(from: date))"
    }
}

enum HomePolicy {
    /// Which Mac stands first: the one being opened, else the paired one opened last, else the first paired one, else
    /// the first there is. `macs` in the list's own order.
    static func first(_ macs: [(id: String, name: String, saved: Bool, last: Date?)], opening: String?) -> String? {
        if let opening, let mac = macs.first(where: { $0.name == opening }) { return mac.id }
        let saved = macs.filter(\.saved)
        // The first of equals, so two Macs never opened keep the list's order.
        var best: (id: String, last: Date)?
        for mac in saved {
            guard let last = mac.last else { continue }
            if best == nil || last > best!.last { best = (mac.id, last) }
        }
        return best?.id ?? saved.first?.id ?? macs.first?.id
    }

    /// Whether the tailnet lists a saved Mac as online, by any of its saved addresses; nil when it does not list it.
    static func listed(_ hosts: [String], in macs: [TailnetMac]) -> Bool? {
        let mine = macs.filter { mac in hosts.contains { $0.caseInsensitiveCompare(mac.address) == .orderedSame } }
        return mine.isEmpty ? nil : mine.contains(where: \.online)
    }

    /// The capsule at the foot of the home screen. With Ship's own connection off and the Tailscale app on, that is what
    /// carries it, and asking to connect again would be wrong.
    static func capsule(_ state: TailnetState, appOn: Bool) -> (words: String, tone: MacPresence.Tone) {
        if state == .off, appOn { return ("Using the Tailscale app", .good) }
        switch state {
        case .connected: return (TailnetCopy.short(state), .good)
        case .starting: return (TailnetCopy.short(state), .quiet)
        // The app carries Ship meanwhile: nothing is waiting on the person.
        default: return (TailnetCopy.short(state), appOn ? .quiet : .needsYou)
        }
    }

    /// Which screen someone with no Mac yet sees.
    enum FirstRun: Equatable { case welcome, tailscale, choose }

    static func firstRun(_ state: TailnetState) -> FirstRun {
        switch state {
        case .off: return .welcome
        case .connected: return .choose
        default: return .tailscale
        }
    }
}

extension HomePolicy {
    /// Whether a status line is worth a note under the card: why a Mac did not open, what Forget left, a Mac that shows
    /// its code. Not the line of rest, and not the progress the card itself shows ("Opening through Tailscale…").
    static func isNote(_ status: String, idle: [String], opening: Bool) -> Bool {
        guard !status.isEmpty, !idle.contains(status) else { return false }
        return !(opening && ["Connecting to ", "Reconnecting to ", "Waiting for "].contains(where: status.hasPrefix))
    }
}
