// The Mac app's words and small rules (Sources/SillMenuBar), and Disconnect's goodbye as the device takes it.
//   Tests/checks/mac-app/run.sh
import Foundation

var failures = 0, cases = 0
func check(_ ok: Bool, _ what: String) {
    cases += 1
    if ok { print("ok   \(what)") } else { failures += 1; print("FAIL \(what)") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ what: String) { check(a == b, a == b ? what : "\(what): \(a) (want \(b))") }

// MARK: Whether this Mac can be reached: the first thing in the way wins

do {
    var f = MacReach.Facts(address: "100.64.0.1")
    eq(MacReach.judge(f), .ready(address: "100.64.0.1"), "on, listening, an address: ready")
    f.listening = false
    eq(MacReach.judge(f), .opening, "the listener not up yet")
    f.firewall = "blocked"
    eq(MacReach.judge(f), .firewall("blocked"), "the firewall in the way")
    f.failure = "why"
    eq(MacReach.judge(f), .failed("why"), "a listener that failed, before the firewall")
    f.portTaken = 7455
    eq(MacReach.judge(f), .portTaken(7455), "a port taken, before a failure")
    f.address = nil
    eq(MacReach.judge(f), .noTailscale, "no Tailscale, before the port")
    f.on = false
    eq(MacReach.judge(f), .off, "switched off, before Tailscale")
    f.identityProblem = "key"
    eq(MacReach.judge(f), .noKey("key"), "no key, before the switch")
    f.started = false
    eq(MacReach.judge(f), .starting, "not started, before all")
}
let reaches: [MacReach] = [.starting, .noKey("k"), .off, .noTailscale, .portTaken(7455), .failed("f"), .firewall("The macOS firewall blocks all incoming connections."),
                           .opening, .ready(address: "100.64.0.1")]
for r in reaches {
    check([r.isReady, r.isOff, r.isBroken].filter { $0 }.count == 1, "\(r) is ready, off or broken, and only one")
    check(!r.title.isEmpty && !r.title.hasSuffix(".") && r.advice.hasSuffix("."), "\(r): a title, and advice in whole sentences")
}
eq(reaches.filter(\.isBroken), [.noKey("k"), .portTaken(7455), .failed("f"), .firewall("The macOS firewall blocks all incoming connections.")],
   "broken: only what nobody chose")
eq(MacReach.noTailscale.advice, "Open Tailscale on this Mac and connect. Ship notices by itself.", "no Tailscale: what to do")

// MARK: The menu's first line

func line(_ change: (inout StateLine.Facts) -> Void) -> StateLine {
    var f = StateLine.Facts(reach: .ready(address: "100.64.0.1"), paired: ["iPhone (iPhone19,1)"])
    change(&f)
    return StateLine.make(f)
}
func device(_ name: String?) -> StateLine.Device { StateLine.Device(name: name) }
eq(line { _ in }.title, "Ready for your iPhone", "ready, one iPhone paired")
eq(line { $0.paired = ["iPad (iPad14,1)"] }.title, "Ready for your iPad", "…an iPad")
eq(line { $0.paired = ["iPad (iPad14,1)"] }.symbol, "ipad", "…with its picture")
eq(line { $0.paired = ["Studio iPhone"] }.title, "Ready for Studio iPhone", "…a device with a name of its own")
eq(line { $0.paired = ["iPhone (iPhone19,1)", "iPhone (iPhone17,1)"] }.title, "Ready for your iPhones", "…two iPhones")
eq(line { $0.paired = ["iPhone (iPhone19,1)", "iPad (iPad14,1)"] }.title, "Ready for your devices", "…an iPhone and an iPad")
eq(line { $0.paired = ["Studio", "Studio"] }.title, "Ready for your devices", "…two of one given name")
eq(line { $0.paired = [] }.title, "Ready to pair", "nothing paired yet")
eq(line { $0.devices = [device("J.’s iPhone")]; $0.showing = .app("Safari") }.title, "J.’s iPhone is connected, showing Safari", "connected, a window")
eq(line { $0.devices = [device("iPhone (iPhone19,1)")]; $0.showing = .desktop }.title, "Your iPhone is connected, showing the desktop", "connected, the desktop")
eq(line { $0.devices = [device("iPhone (iPhone19,1)")]; $0.showing = .ownDisplay }.title, "Your iPhone is connected, showing its own desktop", "…on Ship's display")
eq(line { $0.devices = [device("iPhone (iPhone19,1)")]; $0.showing = .lockScreen }.title, "Your iPhone is connected, showing the lock screen", "…locked")
eq(line { $0.devices = [device("iPhone (iPhone19,1)")] }, StateLine(title: "Your iPhone is connected", detail: "Pick a window on it to start", symbol: "iphone"),
   "connected, nothing picked")
eq(line { $0.devices = [device("iPhone")]; $0.screenRecording = false }.detail, "It can’t see your windows yet", "connected without Screen Recording")
eq(line { $0.devices = [device(nil)] }.title, "A device is connected", "a device that has not said its name")
eq(line { $0.devices = [device("a phone")] }.title, "A phone is connected", "a sentence begins with a capital")
eq(line { $0.devices = [device("iMac tester")] }.title, "iMac tester is connected", "…but a name is left as it is")
eq(line { $0.devices = [device("iPhone"), device("iPad")]; $0.showing = .app("Xcode") }.title, "2 devices are connected, showing Xcode", "two devices")
eq(line { $0.devices = [device("iPhone")]; $0.note = "It’s recording the stream" }.detail, "It’s recording the stream", "what a session has to say")
eq(line { $0.devices = [device("iPhone")]; $0.reach = .off }.title, "Your iPhone is connected", "a session still there wins over the switch")
eq(line { $0.reach = .off }.title, "Ship is off", "switched off")
eq(line { $0.reach = .noTailscale }.title, "Waiting for Tailscale", "no Tailscale")
eq(line { $0.reach = .starting }.title, "Getting ready…", "starting")
eq(line { $0.screenRecording = false }.title, "Ship can’t see your windows yet", "no Screen Recording")
for r in reaches {
    let l = line { $0.reach = r }
    eq(l.needsPerson, r.isBroken, "\(r): the line is a warning only when something is broken")
    if r.isBroken { check(l.title == "Devices can’t connect" && l.detail == r.title, "\(r): …and says what") }
    if let d = l.detail, d.hasSuffix(".") { check(d.contains(". "), "\(r): no full stop after a single sentence") }
}
check(line { $0.startupError = "E"; $0.devices = [device("iPhone")] }.needsPerson, "a host that could not start wins")
eq(StateLine.app(inTitle: "Safari — Apple Developer"), "Safari", "the app in a window's title")
eq(StateLine.app(inTitle: "Safari"), "Safari", "…with no title")
eq(StateLine.app(inTitle: "An Application With A Very Long Name"), "An Application With A Very…", "…cut to fit a menu")
eq(StateLine.title("iPad (iPad14,1)", among: ["iPad (iPad14,1)", "iPhone (iPhone19,1)"]), "iPad", "the only iPad")
eq(StateLine.title("iPad (iPad14,1)", among: ["iPad (iPad14,1)", "iPad (iPad17,4)"]), "iPad (iPad14,1)", "one of two iPads")

// MARK: The glyph

let ready = MacReach.ready(address: "a")
eq(GlyphState.allCases.count, 4, "four glyphs")
eq(GlyphState.judge(reach: ready, needsPerson: false, devices: 0), .idle, "ready")
eq(GlyphState.judge(reach: ready, needsPerson: false, devices: 1), .connected, "connected")
eq(GlyphState.judge(reach: ready, needsPerson: true, devices: 1), .attention, "needs the person, connected or not")
eq(GlyphState.judge(reach: .off, needsPerson: false, devices: 1), .connected, "a session wins over off")
for r in reaches where !r.isReady {
    eq(GlyphState.judge(reach: r, needsPerson: false, devices: 0), r.isBroken ? .attention : .off, "\(r)")
}

// MARK: A device's last visit

do {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let locale = Locale(identifier: "en_US")
    let now = Date(timeIntervalSince1970: 1_790_265_600)       // Thursday, 24 September 2026, 16:00 UTC
    func words(_ ago: Double?, connected: Bool = false) -> String {
        LastSeen.words(ago.map { now.addingTimeInterval(-$0) }, connected: connected, now: now, calendar: calendar, locale: locale)
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }
    eq(words(5_000, connected: true), "Connected now", "connected, whatever was seen")
    eq(words(nil), "Not connected yet", "never here")
    eq(words(30), "Last here just now", "30 seconds")
    eq(words(60), "Last here 1 minute ago", "a minute")
    eq(words(3_599), "Last here 59 minutes ago", "under an hour")
    eq(words(7_200), "Last here today at 2:00 PM", "today")
    eq(words(57_601), "Last here yesterday", "a second before midnight")
    eq(words(2 * 86_400), "Last here on Tuesday", "two days")
    eq(words(6 * 86_400), "Last here on Friday", "six days")
    eq(words(7 * 86_400), "Last here on September 17", "a week: the same weekday would mislead")
    eq(words(300 * 86_400), "Last here on November 28, 2025", "last year")
    eq(words(-7_200), "Last here today at 6:00 PM", "a clock set back")
}

// MARK: What opens by itself

for dismissed in [false, true] { for seen in [false, true] { for permissions in [false, true] { for paired in [false, true] {
    let opens = WelcomeRule.opens(synthetic: false, seen: seen, dismissed: dismissed, permissions: permissions, paired: paired)
    let want: WelcomeRule.Opens = !seen && !dismissed && !(permissions && paired) ? .welcome : !permissions && !dismissed ? .privacy : .nothing
    eq(opens, want, "seen \(seen), dismissed \(dismissed), permissions \(permissions), paired \(paired)")
    eq(WelcomeRule.opens(synthetic: true, seen: seen, dismissed: dismissed, permissions: permissions, paired: paired), .nothing, "…never on a test host")
} } } }

// MARK: What an earlier Sill saved

eq(SettingsTab.allCases.map(\.title), ["General", "Devices", "Streaming", "Privacy"], "the four sections")
for (saved, tab) in [("general", SettingsTab.general), ("devices", .devices), ("streaming", .streaming), ("privacy", .privacy),
                     ("virtualDisplay", .streaming), ("permissions", .privacy), ("remoteAccess", .devices)] {
    eq(SettingsTab(saved: saved), tab, "the saved tab \(saved)")
}
eq(SettingsTab(saved: "elsewhere"), nil, "a tab nobody knows")

do {
    // A defaults domain of this check's own, gone when it ends.
    let suite = "sill-check-mac-app-\(getpid())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    check(SavedAway.bitrate(in: defaults) == nil && SavedAway.captureScale(in: defaults) == nil, "nothing saved: no separate away quality")
    check(defaults.object(forKey: "awayBitrate") == nil && defaults.object(forKey: "awayCaptureScale") == nil, "…and reading wrote nothing")
    defaults.set(8_000_000, forKey: "awayBitrate")             // the keys as every Sill for Mac before saved them
    check(SavedAway.bitrate(in: defaults) == 8_000_000 && SavedAway.captureScale(in: defaults) == nil, "a saved away bitrate is honoured, alone")
    defaults.set(1.0, forKey: "awayCaptureScale")
    eq(SavedAway.captureScale(in: defaults), 1, "…and a saved away scale")
    defaults.set("4000000", forKey: "awayBitrate")
    eq(SavedAway.bitrate(in: defaults), 4_000_000, "a launch argument's string is a number")
    SavedAway.save(bitrate: 25_000_000, in: defaults)
    SavedAway.save(captureScale: 2, in: defaults)
    check(defaults.integer(forKey: "awayBitrate") == 25_000_000 && defaults.double(forKey: "awayCaptureScale") == 2, "a device's change to it is saved under the same keys")
    SavedAway.save(bitrate: nil, in: defaults)
    check(defaults.object(forKey: "awayBitrate") == nil && SavedAway.captureScale(in: defaults) == 2, "given up: the key goes, the other stays")
    SavedAway.save(captureScale: nil, in: defaults)
    check(defaults.object(forKey: "awayCaptureScale") == nil, "…and the other's")
}

// MARK: Disconnect, as every device since 2026-09-25 takes it

do {
    let sent = Goodbye.disconnected(mac: "MacBook Pro")
    eq(sent.reason, "disconnected", "the reason on the wire")
    check(![Goodbye.quit, Goodbye.removed, Goodbye.remoteOff, Goodbye.internetOff, Goodbye.busy, Goodbye.pairingRequired, Goodbye.update].contains(sent.reason),
          "a reason of its own, never an older one's name")
    let data = try! JSONEncoder().encode(sent)
    let got = try! JSONDecoder().decode(Goodbye.self, from: data)
    let outcome = GoodbyePolicy.outcome(got, mac: "MacBook Pro", device: "iPhone", saved: true)
    eq(outcome.text, "MacBook Pro ended the session. Tap it to connect again.", "the device says what happened and what to do")
    check(!outcome.reconnect, "…and does not dial again by itself")
    check(outcome.remoteAllowed, "…and may still use this Mac from away: it stays paired")
}

print(failures == 0 ? "mac-app: all \(cases) passed" : "mac-app: \(failures) of \(cases) FAILED")
exit(failures == 0 ? 0 : 1)
