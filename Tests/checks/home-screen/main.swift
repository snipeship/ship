// HomeLayout and HomePolicy (iOSClient): the screens before a Mac is on screen (run.sh).
import CoreGraphics
import Foundation

var failures = 0, checks = 0
func check(_ ok: Bool, _ what: String) {
    checks += 1
    if ok { print("ok   \(what)") } else { failures += 1; print("FAIL \(what)") }
}

// The safe areas are the harness's (ContentView, `-SillLayout`), the fold the Duo's 40 pt band.
typealias L = HomeLayout
func layout(_ w: CGFloat, _ h: CGFloat, _ i: L.Insets = .init(), _ fold: FoldInfo = .known(nil)) -> L {
    L(size: CGSize(width: w - i.leading - i.trailing, height: h - i.top - i.bottom), insets: i, fold: fold)
}
let laptopBand = CGRect(x: 0, y: 455.5 - 82, width: 669, height: 40)
let bookBand = CGRect(x: 455.5, y: 0, width: 40, height: 635)
let laptop = layout(669, 951, .init(top: 82, bottom: 34), .known(laptopBand))
let book = layout(951, 669, .init(bottom: 34, trailing: 84), .known(bookBand))
let poses: [(String, L, L.Shape, CGRect?)] = [
    ("laptop", laptop, .lid, laptopBand),
    ("book", book, .pages, bookBand),
    ("flat sideways", layout(951, 669, .init(bottom: 34, trailing: 84)), .pages, nil),
    ("flat upright", layout(669, 951, .init(top: 82, bottom: 34)), .column, nil),
    ("cover", layout(466, 678, .init(bottom: 34, trailing: 84)), .column, nil),
    ("cover sideways", layout(678, 466, .init(leading: 84, bottom: 34)), .pages, nil),
    ("phone", layout(402, 874, .init(top: 62, bottom: 34)), .column, nil),
    ("large phone", layout(440, 956, .init(top: 62, bottom: 34)), .column, nil),
    ("small phone", layout(320, 568, .init(top: 20)), .column, nil),
    ("phone sideways", layout(874, 402, .init(leading: 62, bottom: 21, trailing: 62)), .pages, nil),
    ("small phone sideways", layout(568, 320), .pages, nil),
    ("iPad", layout(834, 1194, .init(top: 24, bottom: 20)), .column, nil),
    ("iPad sideways", layout(1194, 834, .init(top: 24, bottom: 20)), .pages, nil),
]
for (name, l, shape, band) in poses {
    let safe = CGRect(origin: .zero, size: l.size)
    check(l.shape == shape, "\(name): \(shape)")
    check(safe.contains(l.stage) && safe.contains(l.deck), "\(name): stage and deck inside the safe area")
    check(l.stage.width >= 150 && l.stage.height >= 150 && l.deck.width >= 250 && l.deck.height >= 250, "\(name): both large enough to use")
    let port = l.porthole
    let hole = CGRect(x: port.center.x - port.diameter / 2 - l.insets.leading, y: port.center.y - port.diameter / 2 - l.insets.top,
                      width: port.diameter, height: port.diameter)
    check(port.diameter >= 100 && CGRect(origin: .zero, size: l.full).contains(hole.offsetBy(dx: l.insets.leading, dy: l.insets.top)),
          "\(name): the porthole is whole on the screen")
    check(abs(port.center.y - l.full.height * l.horizon) < 0.01, "\(name): the porthole is on the horizon")
    check(l.sheet.minX >= 0 && l.sheet.maxX <= l.size.width && l.sheet.minY >= 0 && l.sheet.maxY <= l.size.height + l.insets.bottom,
          "\(name): a panel stays on the screen")
    if shape == .column {
        check(l.stage == l.deck && abs(l.deck.midX - l.size.width / 2) <= 0.5, "\(name): one column, in the middle")
        check(l.deck.width <= L.widestColumn, "\(name): never wider than a column reads")
    } else {
        check(!l.stage.intersects(l.deck) && !l.stage.intersects(l.sheet), "\(name): stage and deck apart, a panel off the stage")
    }
    if let band {
        let room = band.insetBy(dx: shape == .pages ? -10 : 0, dy: shape == .lid ? -10 : 0)
        check(!room.intersects(l.stage) && !room.intersects(l.deck) && !band.insetBy(dx: shape == .pages ? -5 : 0, dy: shape == .lid ? -5 : 0).intersects(l.sheet), "\(name): nothing on the fold")
        check(!room.intersects(hole), "\(name): the porthole is clear of the fold")
    }
    let sun = l.full.width * l.sun - l.insets.leading
    check(sun > l.stage.minX && sun < l.stage.maxX, "\(name): the sun is over the stage")
}
check(laptop.stage.maxY < laptopBand.minY && laptop.deck.minY > laptopBand.maxY, "laptop: looked at above, touched below")
check(laptop.full.height * laptop.horizon < laptopBand.minY + 82 && laptop.full.height * laptop.horizon > 82, "laptop: the horizon is on the upright half")
check(book.stage.maxX < bookBand.minX && book.deck.minX > bookBand.maxX, "book: a page each")
check(poses.allSatisfy { $0.1.formOnStage == ($0.2 == .lid) }, "a form goes on the stage in the laptop pose alone")
check(layout(669, 951, .init(top: 82, bottom: 34), .inferred).shape == .lid, "before iOS 27.1 the open Duo upright counts as the laptop")
check(poses.first { $0.0 == "cover" }!.1.horizon < 0.4 && poses.first { $0.0 == "phone" }!.1.horizon > 0.4, "the cover's horizon is higher than a phone's")
func tiles(_ name: String) -> Int { poses.first { $0.0 == name }!.1.tileColumns(accessibleText: false) }
check(tiles("laptop") == 0 && tiles("cover sideways") == 0 && tiles("phone sideways") == 0, "rows on the laptop's lower half and on a short screen")
check(tiles("phone") == 2 && tiles("cover") == 2 && tiles("iPad") == 2, "tiles in a column")
check(laptop.formRect.maxY < laptopBand.minY && laptop.formRect.height > laptop.stage.height, "the form's panel is clear of the fold too")
let tall = L(size: CGSize(width: 640, height: 700), fold: .known(CGRect(x: 0, y: 200, width: 640, height: 20)))
check(tall.porthole.center.y + tall.porthole.diameter / 2 < 200, "on a low lid the porthole shrinks rather than touch the fold")
check(layout(1100, 500).shape == .pages && layout(1100, 500).tileColumns(accessibleText: false) == 0, "rows on a wide screen that is short")
check(tiles("small phone") == 0, "rows where one tile would fill the width")
check(poses.allSatisfy { $0.1.tileColumns(accessibleText: true) == 0 }, "rows at accessibility text sizes")
check(L.fit(aspect: 1.6, in: CGSize(width: 320, height: 1000)) == CGSize(width: 320, height: 200), "a picture as wide as its room")
check(L.fit(aspect: 1.6, in: CGSize(width: 1000, height: 200)) == CGSize(width: 320, height: 200), "a picture as tall as its room")
check(L.fit(aspect: 0, in: CGSize(width: 10, height: 10)) == .zero && L.fit(aspect: 1.6, in: .zero) == .zero, "no shape or no room: none")

// Each Mac's state: only what is known.
typealias P = MacPresence
let on = TailnetState.connected(name: "a", address: "b")
let day = Date(timeIntervalSince1970: 1_800_000_000)
func saved(_ t: TailnetState, _ listed: Bool?, app: Bool = false, failed: Bool = false) -> P {
    P.of(.saved, tailnet: t, listed: listed, appOn: app, failed: failed, last: day)
}
check(saved(on, true) == .online, "listed online: online")
check(saved(on, false) == .unreachable(last: day), "listed offline: not reachable")
check(saved(on, nil) == .known(last: day), "not listed: only when it was opened")
check(saved(on, true, failed: true) == .unreachable(last: day), "a failed try outweighs the tailnet's list")
check(saved(.off, nil) == .tailscaleOff && saved(.needsSignIn(again: true), nil) == .tailscaleOff && saved(.failed("x"), true) == .tailscaleOff,
      "no tailnet here: Tailscale is off, whatever an old list said")
check(saved(.off, nil, app: true) == .known(last: day) && saved(.starting, nil, app: true) == .known(last: day), "the app's tunnel carries it: no claim")
check(saved(.starting, nil) == .looking, "joining: looking")
for (row, want) in [(P.Row.network, P.onNetwork), (.notPaired, .notPaired), (.needsUpdate, .needsUpdate)] {
    check(P.of(row, tailnet: .off, listed: nil, appOn: false, failed: false, last: nil) == want, "a row of this network: \(want)")
}
check(P.online.tone == .good && P.onNetwork.tone == .good && P.tailscaleOff.tone == .quiet && P.needsUpdate.tone == .needsYou
      && P.unreachable(last: nil).tone == .quiet && P.known(last: nil).tone == .quiet && P.looking.tone == .quiet, "yellow only where the person has to act")

// The words, and the days.
var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
let uk = Locale(identifier: "en_GB")
func at(_ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date { utc.date(from: DateComponents(year: 2027, month: m, day: d, hour: h, minute: min))! }
let now = at(3, 10, 9)
func when(_ d: Date) -> String { P.when(d, now: now, calendar: utc, locale: uk) }
check(when(at(3, 10, 8, 5)) == "today at 08:05", "today, with its time")
check(when(at(3, 9, 23, 59)) == "yesterday", "ten hours ago, but yesterday")
check(when(at(3, 7, 12)) == "on Sunday", "this week by its day")
check(when(at(3, 4, 12)) == "on Thursday" && when(at(3, 3, 12)) == "on 3 March", "a week ago by its date, never the same weekday")
check(when(at(3, 11, 12)) == "today at 09:00", "a day in the future is never shown")
func words(_ p: P) -> String { p.words(now: now, calendar: utc, locale: uk) }
check(words(.unreachable(last: at(3, 9, 12))) == "Not reachable, last opened yesterday" && words(.unreachable(last: nil)) == "Not reachable", "not reachable, with and without a day")
check(words(.known(last: nil)) == "Not opened yet" && words(.known(last: at(3, 9, 1))) == "Last opened yesterday", "known only by its last day")
check(words(.tailscaleOff) == "Tailscale is off here" && words(.online) == "Online through Tailscale" && words(.onNetwork) == "Ready on this network", "the plain states")

// Which Mac stands first.
typealias H = HomePolicy
let macs: [(id: String, name: String, saved: Bool, last: Date?)] = [
    ("n", "Studio", false, nil), ("a", "Air", true, at(3, 1, 1)), ("b", "Pro", true, at(3, 9, 1)), ("c", "Mini", true, nil)]
check(H.first(macs, opening: nil) == "b", "the one opened last")
check(H.first(macs, opening: "Mini") == "c", "the one being opened, before it")
check(H.first(macs, opening: "Gone") == "b", "one no longer listed changes nothing")
check(H.first([macs[0], macs[3]], opening: nil) == "c", "a paired Mac never opened before one not paired")
check(H.first([macs[0]], opening: nil) == "n" && H.first([], opening: nil) == nil, "the only one; none")
let list = [TailnetMac(name: "x", address: "100.101.1.2", online: false), TailnetMac(name: "y", address: "100.101.1.3", online: true)]
check(H.listed(["192.168.1.2", "100.101.1.3"], in: list) == true && H.listed(["100.101.1.2"], in: list) == false, "listed by any of its addresses")
check(H.listed(["100.101.1.9"], in: list) == nil && H.listed([], in: list) == nil, "not listed: nothing is said")

// The capsule, the first run, the notes.
check(H.capsule(.off, appOn: true).words == "Using the Tailscale app" && H.capsule(.off, appOn: true).tone == .good, "the app carries it: said so")
check(H.capsule(.off, appOn: false) == (TailnetCopy.connect, .needsYou), "off: the way to connect")
check(H.capsule(on, appOn: false).tone == .good && H.capsule(.starting, appOn: false).tone == .quiet, "connected and starting")
check(H.capsule(.needsApproval, appOn: false).tone == .needsYou && H.capsule(.failed("x"), appOn: true).tone == .quiet, "yellow unless the app carries it meanwhile")
check(H.firstRun(.off) == .welcome && H.firstRun(on) == .choose, "the first run: welcome, then choose")
check([TailnetState.starting, .needsSignIn(again: false), .needsApproval, .failed("x")].allSatisfy { H.firstRun($0) == .tailscale }, "Tailscale's steps between them")
let idle = ["Choose a paired Mac or add one over Tailscale.", "Connect over Tailscale"]
check(!H.isNote("", idle: idle, opening: false) && idle.allSatisfy { !H.isNote($0, idle: idle, opening: false) }, "the line of rest is no note")
check(!H.isNote("Connecting to Pro remotely…", idle: idle, opening: true) && !H.isNote("Waiting for Pro…", idle: idle, opening: true), "nor what the card shows")
check(H.isNote("Pro isn’t answering.", idle: idle, opening: true) && H.isNote("Forgot Pro.", idle: idle, opening: false), "a reason is")

print("\(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
