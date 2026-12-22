// iOSClient/SettingsPane.swift on its own, with DuoPosture.swift for the fold: where Settings goes over the stream.
//   - The pane: one side of the Duo's fold (the page below it in the laptop pose, the page after it in the book pose),
//     the whole stream screen everywhere else, its ground and its scroll view out through the safe area beside it.
//   - The column of rows, and the jumps to the sections: a list beside the rows or a bar under them, Done, and the room
//     at the foot, at the real sizes (every phone either way round, the iPads, the Duo in every pose), then over a grid
//     of every width from 200 to 1,400 pt at heights from 240 to 1,400, without a fold, with a book band (centred and
//     off centre) and with a laptop band, left to right and right to left.
//   - The sections: their order, words, which this build shows, and which one is lit as the rows scroll.
//   - What each way of closing it brings.
//   - In HostSettingsPanel.swift: iOS's own scroll edge effect off its one scroll view.
//   swiftc -O iOSClient/SettingsPane.swift iOSClient/DuoPosture.swift Tests/checks/settings-pane/main.swift -o .build/checks/settings-pane/check
import CoreGraphics
import Foundation

typealias Layout = SettingsPane.Layout
typealias Section = SettingsPane.Section
var fails = 0, passes = 0
func check(_ name: String, _ ok: Bool) { if !ok { fails += 1; print("FAIL", name) } else { passes += 1; print("ok  ", name) } }
func near(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 0.01) -> Bool { abs(a - b) <= tolerance }
func str(_ r: CGRect) -> String { String(format: "(%.1f, %.1f, %.1f×%.1f)", r.minX, r.minY, r.width, r.height) }
func size(_ w: CGFloat, _ h: CGFloat) -> CGSize { CGSize(width: w, height: h) }
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
/// A rect of a screen W wide, mirrored: where right to left puts what left to right has at `r`.
func mirror(_ r: CGRect, _ W: CGFloat) -> CGRect { rect(W - r.maxX, r.minY, r.width, r.height) }
func same(_ a: CGRect, _ b: CGRect) -> Bool { near(a.minX, b.minX) && near(a.minY, b.minY) && near(a.width, b.width) && near(a.height, b.height) }
func holds(_ outer: CGRect, _ inner: CGRect) -> Bool { outer.insetBy(dx: -0.001, dy: -0.001).contains(inner) }
/// Nothing of `a` on `b`: at most an edge shared.
func clear(_ a: CGRect, of b: CGRect) -> Bool {
    a.maxX <= b.minX + 0.001 || b.maxX <= a.minX + 0.001 || a.maxY <= b.minY + 0.001 || b.maxY <= a.minY + 0.001
}

// MARK: - The numbers

check("16 pt margins, a column from 300 to 600 pt, laptop pages of 200 at least",
      SettingsPane.margin == 16 && SettingsPane.minColumn == 300 && SettingsPane.maxColumn == 600 && SettingsPane.minPage == 200)
check("the list 168 pt wide, 208 on a pane of 800 or more; 20 pt between the list, the rows and Done",
      SettingsPane.list == 168 && SettingsPane.wideList == 208 && SettingsPane.wide == 800 && SettingsPane.gap == 20)
check("Done 44 pt, the least there is to touch; the list on a pane less than 500 pt tall; 12 pt at a foot with no home indicator",
      SettingsPane.done == 44 && SettingsPane.short == 500 && SettingsPane.footGap == 12)

// MARK: - The real sizes
//
// The stream screen: the screen less its top and side safe areas, down to the bottom edge (the bottom inset is the home
// indicator's). The iPhone Duo's from the iOS 27.1 simulator (docs/iphone-duo-plan.md: the status bar hidden on the inner
// display in every pose; the cover less its camera's 84 pt strip).

let bookFold = rect(455.5, 0, 40, 669), laptopFold = rect(0, 455.5, 669, 40)

struct Case {
    let name: String
    let size: CGSize
    let bottom: CGFloat
    var lead: CGFloat = 0
    var trail: CGFloat = 0
    var fold: FoldInfo = .inferred
    let place: Layout.Place
    let jumps: Layout.Jumps
    /// Left to right: the pane, the rows' column, the list, Done's left edge.
    let pane: CGRect
    let column: CGRect
    var list: CGRect? = nil
    let done: CGFloat
}
let cases: [Case] = [
    // Phones upright: the bar, the rows the width less 16 each side, Done at their end.
    Case(name: "iPhone 18 Pro Max upright", size: size(440, 894), bottom: 34, place: .whole, jumps: .bar,
         pane: rect(0, 0, 440, 894), column: rect(16, 0, 408, 894), done: 380),
    Case(name: "iPhone 15 Pro upright", size: size(393, 793), bottom: 34, place: .whole, jumps: .bar,
         pane: rect(0, 0, 393, 793), column: rect(16, 0, 361, 793), done: 333),
    Case(name: "iPhone SE with Display Zoom upright", size: size(320, 548), bottom: 0, place: .whole, jumps: .bar,
         pane: rect(0, 0, 320, 548), column: rect(16, 0, 288, 548), done: 260),
    // Phones on their side: short, so the list, the pane out under the sensor housing's strips.
    Case(name: "iPhone 18 Pro Max on its side", size: size(832, 440), bottom: 21, lead: 62, trail: 62, place: .whole, jumps: .list,
         pane: rect(-62, 0, 956, 440), column: rect(244, 0, 508, 440), list: rect(16, 0, 208, 440), done: 772),
    Case(name: "iPhone 15 Pro on its side", size: size(734, 393), bottom: 21, lead: 59, trail: 59, place: .whole, jumps: .list,
         pane: rect(-59, 0, 852, 393), column: rect(204, 0, 450, 393), list: rect(16, 0, 168, 393), done: 674),
    Case(name: "iPhone SE on its side", size: size(667, 375), bottom: 0, place: .whole, jumps: .list,
         pane: rect(0, 0, 667, 375), column: rect(204, 0, 383, 375), list: rect(16, 0, 168, 375), done: 607),
    // Too narrow for a list and a column of 300 beside it: the bar though it is short.
    Case(name: "iPhone SE with Display Zoom on its side", size: size(568, 320), bottom: 0, place: .whole, jumps: .bar,
         pane: rect(0, 0, 568, 320), column: rect(16, 0, 536, 320), done: 508),
    // iPads: the list from 800 pt, the list and the rows in the middle of what Done leaves; the bar in narrower windows.
    Case(name: "iPad Pro 13-inch sideways", size: size(1376, 1008), bottom: 20, place: .whole, jumps: .list,
         pane: rect(0, 0, 1376, 1008), column: rect(470, 0, 600, 1008), list: rect(242, 0, 208, 1008), done: 1316),
    Case(name: "iPad Pro 11-inch upright", size: size(834, 1186), bottom: 20, place: .whole, jumps: .list,
         pane: rect(0, 0, 834, 1186), column: rect(244, 0, 510, 1186), list: rect(16, 0, 208, 1186), done: 774),
    Case(name: "iPad mini upright", size: size(744, 1109), bottom: 20, place: .whole, jumps: .bar,
         pane: rect(0, 0, 744, 1109), column: rect(72, 0, 600, 1109), done: 628),
    Case(name: "iPad Pro 13-inch, a third of Split View", size: size(375, 1008), bottom: 20, place: .whole, jumps: .bar,
         pane: rect(0, 0, 375, 1008), column: rect(16, 0, 343, 1008), done: 315),
    // The Duo half folded: one side of the fold.
    Case(name: "Duo, the laptop pose", size: size(669, 951), bottom: 34, fold: .known(laptopFold), place: .lowerPage, jumps: .list,
         pane: rect(0, 495.5, 669, 455.5), column: rect(204, 495.5, 385, 455.5), list: rect(16, 495.5, 168, 455.5), done: 609),
    Case(name: "Duo, the book pose", size: size(951, 669), bottom: 34, fold: .known(bookFold), place: .trailingPage, jumps: .bar,
         pane: rect(495.5, 0, 455.5, 669), column: rect(511.5, 0, 423.5, 669), done: 891),
    // Open flat and closed: no fold to keep to.
    Case(name: "Duo, open flat sideways", size: size(951, 669), bottom: 34, fold: .known(nil), place: .whole, jumps: .list,
         pane: rect(0, 0, 951, 669), column: rect(257.5, 0, 600, 669), list: rect(29.5, 0, 208, 669), done: 891),
    Case(name: "Duo, open flat upright", size: size(669, 951), bottom: 34, fold: .known(nil), place: .whole, jumps: .bar,
         pane: rect(0, 0, 669, 951), column: rect(34.5, 0, 600, 951), done: 590.5),
    Case(name: "Duo, the cover upright", size: size(382, 678), bottom: 34, trail: 84, fold: .known(nil), place: .whole, jumps: .bar,
         pane: rect(0, 0, 466, 678), column: rect(16, 0, 350, 678), done: 322),
    Case(name: "Duo, the cover on its side", size: size(594, 466), bottom: 34, lead: 84, fold: .known(nil), place: .whole, jumps: .list,
         pane: rect(-84, 0, 678, 466), column: rect(204, 0, 310, 466), list: rect(16, 0, 168, 466), done: 534),
    // Before iOS 27.1 the crease is only inferred: never kept to (no device folds there).
    Case(name: "an inferred crease", size: size(710, 1000), bottom: 0, fold: .inferred, place: .whole, jumps: .bar,
         pane: rect(0, 0, 710, 1000), column: rect(55, 0, 600, 1000), done: 611),
]
for c in cases {
    let l = Layout(size: c.size, bottomInset: c.bottom, leadingInset: c.lead, trailingInset: c.trail, fold: c.fold)
    check("\(c.name): \(c.place.rawValue), \(c.jumps.rawValue) (\(l.description))", l.place == c.place && l.jumps == c.jumps)
    check("\(c.name): the pane \(str(c.pane)), its rows \(str(c.column)), Done from \(c.done)",
          same(l.pane, c.pane) && same(l.column, c.column) && near(l.doneX, c.done))
    check("\(c.name): " + (c.list.map { "the list \(str($0))" } ?? "no list"),
          c.list.map { want in l.list.map { same($0, want) } ?? false } ?? (l.list == nil))
    check("\(c.name): the home indicator's \(c.bottom) pt kept", l.bottom == c.bottom && l.foot == max(12, c.bottom))
}
let laptop = Layout(size: size(669, 951), bottomInset: 34, fold: .known(laptopFold))
let book = Layout(size: size(951, 669), bottomInset: 34, fold: .known(bookFold))
let bookRTL = Layout(size: size(951, 669), bottomInset: 34, fold: .known(bookFold), rightToLeft: true)
check("the laptop pose leaves the picture the whole page above the fold", laptop.pane.minY == laptopFold.maxY && laptop.band == laptopFold)
check("the book pose leaves the picture the whole leading page", book.pane.minX == bookFold.maxX && book.band == bookFold)
check("right to left the book pose's Settings is on the left page, the trailing one",
      same(bookRTL.onScreen(bookRTL.pane), rect(0, 0, 455.5, 669)) && same(bookRTL.onScreen(bookRTL.column), rect(16, 0, 423.5, 669)))

// A fold whose page could not hold Settings is not kept to (no device has one).
func book(_ w: CGFloat, page: CGFloat) -> Layout {
    Layout(size: size(w, 600), bottomInset: 0, fold: .known(rect(w - page - 40, 0, 40, 600)))
}
check("a book page of 332 pt holds a column of 300: kept to; of 331.5: the whole screen, and no band",
      book(704, page: 332).place == .trailingPage && book(704, page: 332).column.width == 300
        && book(704, page: 331.5).place == .whole && book(704, page: 331.5).band == nil)
check("the leading page's width does not matter, for nothing goes there: 150 pt of it, kept to",
      book(552, page: 362).place == .trailingPage)
func under(_ y: CGFloat, bottom: CGFloat) -> Layout {
    Layout(size: size(669, 951), bottomInset: bottom, fold: .known(rect(0, y, 669, 40)))
}
check("a laptop page of 200 pt over the home indicator: kept to; of 199: the whole screen",
      under(677, bottom: 34).place == .lowerPage && under(678, bottom: 34).place == .whole)
check("a laptop fold with 200 pt over it: kept to; with 199.5: the whole screen",
      under(200, bottom: 0).place == .lowerPage && under(199.5, bottom: 0).place == .whole)

// The list or the bar.
func plain(_ w: CGFloat, _ h: CGFloat) -> Layout { Layout(size: size(w, h), bottomInset: 0, fold: .known(nil)) }
check("a tall pane has the list from 800 pt", plain(800, 900).jumps == .list && plain(799, 900).jumps == .bar)
check("one under 500 pt tall has it from 584 pt, where the rows get their 300",
      plain(584, 499).jumps == .list && plain(584, 499).column.width == 300 && plain(583, 499).jumps == .bar && plain(584, 500).jumps == .bar)

check("the lines for the console",
      laptop.description == "the page below the fold, 0–669 by 495.5–951, rows 385 pt wide at 204, a list beside them (669×951, 34 pt kept at the bottom)"
        && book.description == "the page after the fold, 495.5–951 by 0–669, rows 423.5 pt wide at 511.5, a bar under them (951×669, 34 pt kept at the bottom)"
        && Layout(size: size(667, 375), bottomInset: 0, fold: .inferred, rightToLeft: true).description
            == "the whole screen, 0–667 by 0–375, rows 383 pt wide at 204, a list beside them (667×375, right to left)")

// MARK: - The grid

final class Rule {
    let name: String
    var firstFailure: String?
    init(_ name: String) { self.name = name }
    func expect(_ ok: @autoclosure () -> Bool, _ what: @autoclosure () -> String) {
        guard firstFailure == nil else { return }
        if !ok() { firstFailure = what() }
    }
}
let placed = Rule("the place is the rule's: below a laptop band with 200 pt on both sides of it, after a book band whose page holds 300, else the whole screen")
let covers = Rule("the pane covers exactly its place, out to the screen's edges through the safe area beside it, and all the rest is the picture's")
let offFold = Rule("nothing on a fold's band that is kept to: not the pane, the rows, the list or Done")
let inside = Rule("the rows, the list and Done inside the page, 16 pt from its sides (a page of 76 pt or more)")
let widths = Rule("the rows 600 pt wide at most, and beside a list 300 at least")
let jumpsRule = Rule("the list on a pane of 800 pt or more, or under 500 tall, where the rows keep 300 beside it; else the bar")
let apart = Rule("20 pt between the list and the rows, and at least that to Done")
let centred = Rule("the rows centred on the page with the bar, Done at their end; the list and the rows centred in what Done leaves")
let foot = Rule("the foot clear of the home indicator, 12 pt at least")
let mirrored = Rule("right to left is the mirror of left to right")
let rules = [placed, covers, offFold, inside, widths, jumpsRule, apart, centred, foot, mirrored]

var gridLayouts = 0
for w in stride(from: 200, through: 1400, by: 1) {
    for h in stride(from: 240, through: 1400, by: 20) {
        let W = CGFloat(w), H = CGFloat(h)
        let bottom: CGFloat = h % 40 == 0 ? 34 : 0
        // The safe area beside the screen: both sides (an iPhone on its side), the leading alone (the Duo's cover on its
        // side, its camera's), the trailing alone.
        let lead: CGFloat = h % 60 == 0 ? 59 : (h % 60 == 20 ? 84 : 0)
        let trail: CGFloat = h % 60 == 0 ? 59 : (h % 60 == 40 ? 47 : 0)
        let folds: [FoldInfo] = [.inferred, .known(nil), .known(rect(W / 2 - 20, 0, 40, H)), .known(rect(W * 0.4 - 20, 0, 40, H)),
                                 .known(rect(0, H / 2 - 20, W, 40))]
        for fold in folds {
            for rtl in [false, true] {
                let l = Layout(size: size(W, H), bottomInset: bottom, leadingInset: lead, trailingInset: trail, fold: fold, rightToLeft: rtl)
                gridLayouts += 1
                let at = "\(w)×\(h), \(fold), \(rtl ? "right to left" : "left to right"): \(l.description)"
                // The rules, restated in the leading-edge space.
                let down = fold.verticalBand.map { rtl ? mirror($0, W) : $0 }
                let want: Layout.Place, page: CGRect, pane: CGRect
                if let b = fold.horizontalBand, b.minY >= 200, H - b.maxY - bottom >= 200 {
                    want = .lowerPage; page = rect(0, b.maxY, W, H - b.maxY); pane = rect(-lead, b.maxY, W + lead + trail, H - b.maxY)
                } else if let b = down, W - b.maxX - 32 >= 300 {
                    want = .trailingPage; page = rect(b.maxX, 0, W - b.maxX, H); pane = rect(b.maxX, 0, W - b.maxX + trail, H)
                } else {
                    want = .whole; page = rect(0, 0, W, H); pane = rect(-lead, 0, W + lead + trail, H)
                }
                placed.expect(l.place == want && (l.band == nil) == (want == .whole), at)
                covers.expect(same(l.page, page) && same(l.pane, pane), at)
                let done = rect(l.doneX, l.page.minY + 14, 44, 44)
                if let b = l.band {
                    offFold.expect([l.pane, l.column, l.list, done].compactMap { $0 }.allSatisfy { clear($0, of: b) }, at)
                }
                if page.width >= 76 {
                    inside.expect(([l.column, done] + [l.list].compactMap { $0 }).allSatisfy {
                        holds(page.insetBy(dx: 16, dy: 0), $0)
                    }, at + ", Done from \(done.minX)")
                }
                widths.expect(l.column.width <= 600.001 && (l.list == nil || l.column.width >= 299.999), at)
                let listWidth: CGFloat = page.width >= 800 ? 208 : 168
                let beside = page.width - 32 - listWidth - 40 - 44
                jumpsRule.expect((l.jumps == .list) == ((page.width >= 800 || page.height < 500) && beside >= 300)
                                 && (l.list == nil) == (l.jumps == .bar), at)
                if let list = l.list {
                    apart.expect(near(list.width, listWidth) && near(l.column.minX - list.maxX, 20) && l.doneX - l.column.maxX >= 19.999, at)
                    centred.expect(near(list.minX - (page.minX + 16), page.maxX - 16 - 44 - 20 - l.column.maxX) && near(l.doneX, page.maxX - 60), at)
                } else {
                    centred.expect(near(l.column.midX, page.midX) && near(l.column.width, min(600, page.width - 32)) && near(l.doneX, l.column.maxX - 44), at)
                }
                foot.expect(l.foot == max(12, bottom), at)
                if rtl {
                    // Each part is where the mirror of the same screen with the mirrored fold puts it.
                    let of = Layout(size: size(W, H), bottomInset: bottom, leadingInset: lead, trailingInset: trail,
                                    fold: fold.band.map { .known(mirror($0, W)) } ?? fold)
                    mirrored.expect(l.place == of.place && same(l.onScreen(l.pane), mirror(of.pane, W)) && same(l.onScreen(l.column), mirror(of.column, W))
                                    && near(l.doneX, of.doneX), at)
                }
            }
        }
    }
}
for rule in rules {
    check("\(rule.name) (\(gridLayouts) layouts)" + (rule.firstFailure.map { ": first at \($0)" } ?? ""), rule.firstFailure == nil)
}

// MARK: - The sections

let all = Section.allCases
check("the sections in order: the Mac, the picture, the sound, the controls, Tailscale, the device, about",
      all == [.mac, .picture, .sound, .controls, .tailscale, .device, .about])
check("their titles", all.map { $0.title(device: "iPhone") } == ["This Mac", "Picture", "Sound", "Controls", "Tailscale", "This iPhone", "About"]
      && Section.device.title(device: "iPad") == "This iPad")
check("the jumps' words, one each", all.map { $0.jump(device: "iPad") } == ["Mac", "Picture", "Sound", "Controls", "Tailscale", "iPad", "About"])
check("Tailscale only in a build that has it, and nothing else missing",
      Section.shown(tailscale: true) == all && Section.shown(tailscale: false) == all.filter { $0 != .tailscale })
func lit(_ passed: Set<Section>, atEnd: Bool = false, tailscale: Bool = true) -> Section {
    Section.current(passed: passed, atEnd: atEnd, of: Section.shown(tailscale: tailscale))
}
check("before any title reaches the top, the first is lit", lit([]) == .mac)
check("the last title to reach it is lit, in the sections' order", lit([.mac, .picture]) == .picture && lit([.sound, .mac, .picture]) == .sound)
check("at the end of the rows the last is lit, whatever reached the top", lit([.mac, .picture, .sound], atEnd: true) == .about)
check("a section this build does not show is never lit", lit([.mac, .tailscale], tailscale: false) == .mac)

// MARK: - Closing

typealias Close = SettingsPane.Close
check("Done (and Esc, ⌘., the escape gesture) and the harness's stand-in go back to the stream: the keyboard, VoiceOver's reading",
      Close.done.backToStream && Close.harness.backToStream)
check("the overlay, the tour, full screen and a bar's control take over: no keyboard, no reading",
      [Close.overlay, .tour, .fullScreen, .bar].allSatisfy { !$0.backToStream })
check("the tour and full screen wait for the pane's motion; nothing else does",
      Close.allCases.filter(\.waitsForClose) == [.tour, .fullScreen])
check("six ways", Close.allCases.count == 6)
check("the motion: 0.35 s up, 0.25 s down", SettingsPane.openSeconds == 0.35 && SettingsPane.closeSeconds == 0.25)

// MARK: - The panel's scroll view

// iOS's own scroll edge effect off every edge (2026-11-24: left on, it blurred all but the last rows of the 13-inch
// iPad's sideways harness photos): the pane's own fade is the only edge. The panel makes its scroll views in one place.
let panel = (try? String(contentsOfFile: "iOSClient/HostSettingsPanel.swift", encoding: .utf8)) ?? ""
check("iOS's scroll edge effect off all four edges, but for the DEBUG argument that shows it",
      panel.contains("content.scrollEdgeEffectHidden(!Self.kept, for: .all)") && panel.contains(".modifier(SystemEdgeEffect())"))
check("and one place that makes the rows' scroll view, the whole pane wide (the only other is the list's own)",
      panel.components(separatedBy: "ScrollView {").count - 1 == 2 && panel.contains("let area = l.pane\n        return ScrollView {"))

print(fails == 0 ? "settings-pane: all \(passes) checks pass" : "settings-pane: \(fails) of \(fails + passes) checks FAILED")
exit(fails == 0 ? 0 : 1)
