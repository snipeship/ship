// The laptop deck: LaptopDeckLayout and LaptopDeckKeys (iOSClient), with the host's KeyStrokes as the Mac (run.sh).
//
// What it checks:
//   L1 every size the deck can have (widths 600 to 700, heights 320 to 420, both modes, 2 and 3 pixels a point): the
//      caps inside the deck, none over another, every gap across a row exactly 5 pt and every edge on a pixel, the outer
//      caps on the window bar's margin; the cells tile the key area: every point has a key, and it is the cap the point is on;
//      the trackpad and the two buttons clear of the keys, of each other and of the home indicator;
//   L2 the sizes a finger needs: a letter's cell at least 39.5 by 38 pt, 44.5 by 43 on the Duo's 669 by 380; an up or down
//      arrow's at least 22 tall, 25 there; the trackpad at least 88 tall, and 118 there; the buttons 44;
//   L3 the keyboard is a Mac's: every key a US MacBook has but the function row, each usage once, each one the host has a
//      key for; F1 to F12, forward delete, Home, End, Page Up and Page Down with fn; esc at the left of the number row, `
//      between the left shift and Z;
//   K1 a key: down with the touch, up with the release, two at once (rollover), nothing sent twice for a key held;
//   K2 a modifier held under a chord, before `holdDelay` and after it; held alone; let go before its key;
//   K3 tapped: the next key only, and rolled into the one after (⇧ then H and I over each other is "Hi"); tapped twice:
//      locked through every key; tapped again: off; two latched at once; a tap itself sends nothing;
//   K4 fn: its layer held, latched and locked, and never on the wire; caps lock on letters, not on digits or shortcuts;
//   K5 slid off, cancelled, two fingers on one key; the latch spent elsewhere; the trackpad's own key events while a
//      modifier is held; a press with no finger;
//   K6 60,000 random fingers' worth of events, in both modes: each event is one stroke on the host (it never has to let go of
//      anything itself), a key's down carries exactly the modifiers held and latched, what the deck thinks is down is what
//      the Mac has down, and after the fingers lift, or `releaseAll` at any moment, nothing is.
import CoreGraphics
import Foundation

var fails = 0, passes = 0
func check(_ what: String, _ ok: Bool) {
    if ok { passes += 1; print("ok   \(what)") } else { fails += 1; print("FAIL \(what)") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ what: String) { check(what + (a == b ? "" : ": \(a) (want \(b))"), a == b) }
/// A rule over many sizes or many random events: one line, with the first place it broke.
final class Rule {
    let what: String; var broke: String?
    init(_ what: String) { self.what = what }
    func holds(_ ok: Bool, _ at: @autoclosure () -> String) { if !ok, broke == nil { broke = at() } }
    func said() { check(what + (broke.map { " — broke at \($0)" } ?? ""), broke == nil) }
}

// MARK: - L1, L2

let inside = Rule("L1 every cap, the well, the trackpad and the buttons inside the deck")
let apart = Rule("L1 no cap over another, the trackpad and the buttons clear of the keys and of each other")
let gaps = Rule("L1 every gap across a row is 5 pt, and every cap's edges are on pixels")
let margins = Rule("L1 the outer caps on the window bar's 14 pt margin, within a pixel")
let tiles = Rule("L1 every point of the key area has a key, the cap it is on among them")
let nothing = Rule("L1 a point below the key area has none")
let foot = Rule("L1 the trackpad ends 21 pt over the foot, clear of the home indicator")
let least = Rule("L2 a letter's cell at least 39.5 by 38 pt, an arrow's at least 22 tall, the trackpad at least 88, the buttons 44")
var sizes = 0
for width in stride(from: CGFloat(600), through: 700, by: 4.5) {
    for height in stride(from: CGFloat(320), through: 420, by: 10) {
        for mode in [LaptopDeckLayout.Mode.keyboard, .largeTrackpad] {
            for scale in [CGFloat(2), 3] {
                sizes += 1
                let l = LaptopDeckLayout(size: CGSize(width: width, height: height), mode: mode, scale: scale)
                let at = "\(width)×\(height) \(mode) @\(scale)"
                let bounds = CGRect(origin: .zero, size: l.size)
                let buttons = [l.systemKeyboardButton, l.trackpadSizeButton, l.microphoneButton, l.cameraButton].compactMap { $0 }
                for (i, a) in buttons.enumerated() { for b in buttons[(i + 1)...] { apart.holds(!a.intersects(b), at) } }
                if let m = l.microphoneButton { apart.holds(m.minX >= 4, at) }
                if let c = l.cameraButton { apart.holds(c.maxX <= l.trackpad.minX - 4, "\(at) the camera's to the trackpad") }
                inside.holds((l.caps.map(\.rect) + [l.well, l.trackpad] + buttons).allSatisfy { bounds.contains($0) }, at)
                inside.holds(l.caps.allSatisfy { l.well.contains($0.rect) }, at)
                for (i, a) in l.caps.enumerated() { for b in l.caps[(i + 1)...] { apart.holds(!a.rect.intersects(b.rect), "\(at) \(a.key.id) \(b.key.id)") } }
                apart.holds(!l.keyArea.intersects(l.trackpad) && buttons.allSatisfy { !$0.intersects(l.trackpad) && !$0.intersects(l.keyArea) }, at)
                eqQuiet(buttons.count, mode == .keyboard ? 4 : 0, apart, at)
                // Rows by the cells' left to right order, one cap per column.
                for y in stride(from: l.well.minY + 8, to: l.well.maxY - 5, by: 3) {
                    let row = l.caps.filter { $0.rect.minY <= y && $0.rect.maxY > y }.sorted { $0.rect.minX < $1.rect.minX }
                    for (a, b) in zip(row, row.dropFirst()) where abs(a.cell.maxX - b.cell.minX) < 0.001 {
                        gaps.holds(abs(b.rect.minX - a.rect.maxX - 5) < 0.0001, "\(at) \(a.key.id) \(b.key.id)")
                    }
                    if row.first?.key.id != "up", let first = row.first, let last = row.last, first.cell.minX == 0, last.cell.maxX == width {
                        margins.holds(abs(first.rect.minX - 14) <= 1 / scale && abs(last.rect.maxX - (width - 14)) <= 1 / scale, at)
                    }
                }
                for cap in l.caps {
                    for v in [cap.rect.minX, cap.rect.maxX] {
                        gaps.holds(abs(v * scale - (v * scale).rounded()) < 0.001, "\(at) \(cap.key.id)")
                    }
                    if case .letter = cap.key.legend { least.holds(cap.cell.width >= 39.49 && cap.cell.height >= 37.9, "\(at) \(cap.key.id) \(cap.cell.size)") }
                    if ["up", "down"].contains(cap.key.id) { least.holds(cap.cell.height >= 22, "\(at) \(cap.key.id) \(cap.cell.height)") }
                }
                least.holds(l.trackpad.height >= 88 && buttons.allSatisfy { $0.width == 44 && $0.height == 44 }, "\(at) \(l.trackpad.height)")
                foot.holds(abs(l.trackpad.maxY - (height - 21)) <= 1 / scale, at)
                for x in stride(from: CGFloat(0), to: width, by: 6.7) {
                    for y in stride(from: CGFloat(0), to: l.keyArea.maxY, by: 4.3) {
                        let p = CGPoint(x: x, y: y)
                        let hit = l.key(at: p)
                        tiles.holds(hit != nil, "\(at) \(p)")
                        // The up arrow's reach into the shift key is the one place a cap gives a touch away.
                        if let on = l.caps.first(where: { $0.rect.contains(p) }), hit?.key.id != "up" {
                            tiles.holds(hit?.key.id == on.key.id, "\(at) \(p) \(on.key.id) got \(hit?.key.id ?? "none")")
                        }
                    }
                    nothing.holds(l.key(at: CGPoint(x: x, y: l.keyArea.maxY + 0.5)) == nil, at)
                }
            }
        }
    }
}
func eqQuiet<T: Equatable>(_ a: T, _ b: T, _ rule: Rule, _ at: String) { rule.holds(a == b, "\(at): \(a), want \(b)") }
[inside, apart, gaps, margins, tiles, nothing, foot, least].forEach { $0.said() }
print("     over \(sizes) decks")

let duo = LaptopDeckLayout(size: CGSize(width: 669, height: 380), mode: .keyboard, scale: 3)
let large = LaptopDeckLayout(size: CGSize(width: 669, height: 380), mode: .largeTrackpad, scale: 3)
func cap(_ id: String, _ l: LaptopDeckLayout = duo) -> LaptopDeckLayout.Cap { l.caps.first { $0.key.id == id }! }
check("L2 on the Duo a letter's cell is 44.5 by 43 pt: \(cap("G").cell.size)", cap("G").cell.width >= 44 && cap("G").cell.height >= 43)
check("L2 on the Duo the up arrow is \(cap("up").cell.height) tall, the down arrow \(cap("down").cell.height)", min(cap("up").cell.height, cap("down").cell.height) >= 25)
check("L2 on the Duo the trackpad is \(duo.trackpad.size), large \(large.trackpad.size)", duo.trackpad.height >= 118 && duo.trackpad.width >= 345 && large.trackpad.height >= 270 && large.trackpad.width >= 640)
eq(duo.trackpad.midX.rounded(), 335, "L2 the trackpad is centred")
eq((LaptopDeckLayout.rowPitch(height: 100), LaptopDeckLayout.rowPitch(height: 900)) == (38, 46), true, "L2 the rows never under 38 nor over 46")
check("L2 the space bar is five keys wide", abs(cap("space").rect.width - 5 * cap("G").rect.width - 20) < 2)
eq(duo.key(at: CGPoint(x: cap("up").rect.midX, y: cap("up").rect.minY - 5))?.key.id, "up", "L2 just over the up arrow, against the shift key, is the up arrow")
eq(duo.key(at: CGPoint(x: cap("left").rect.midX, y: cap("up").rect.midY))?.key.id, "left", "L2 the empty room over the left arrow is its own")
let g = cap("G")
check("L2 a finger holds its key 12 pt past its cell, and no further",
      duo.holds(g, at: CGPoint(x: g.cell.maxX + 11, y: g.cell.midY)) && !duo.holds(g, at: CGPoint(x: g.cell.maxX + 13, y: g.cell.midY))
          && duo.holds(g, at: CGPoint(x: g.cell.midX, y: g.cell.minY - 11)) && !duo.holds(g, at: CGPoint(x: g.cell.midX, y: g.cell.maxY + 13)))
check("L2 a stroke down moves the pointer as a stroke across does", abs(duo.trackpadSpan - duo.trackpad.width / 1.6) < 0.001)

// MARK: - L3

let usages = duo.caps.map(\.key.usage).filter { $0 != 0 }
eq(Set(usages).count, usages.count, "L3 each usage once")
eq(Set(duo.caps.map(\.key.id)).count, duo.caps.count, "L3 each name once")
let mac = Set<UInt16>(0x04...0x31).union(0x33...0x38).union([0x4F, 0x50, 0x51, 0x52, 0xE0, 0xE1, 0xE2, 0xE3, 0xE5, 0xE6, 0xE7])
eq(Set(usages), mac, "L3 every key of a US MacBook but the function row")
let fnUsages = duo.caps.compactMap(\.key.fnUsage)
eq(Set(fnUsages), Set(0x3A...0x45).union([0x4A, 0x4B, 0x4C, 0x4D, 0x4E]), "L3 with fn: F1 to F12, forward delete, Home, End, Page Up, Page Down")
check("L3 the host has a key for every one", (usages + fnUsages).allSatisfy { KeyStrokes.virtualKeys[$0] != nil })
check("L3 esc at the left of the number row, ` between shift and Z",
      duo.caps[0].key.id == "esc" && duo.caps[1].key.id == "1" && cap("`").rect.minX > cap("lshift").rect.maxX && cap("`").rect.maxX < cap("Z").rect.minX)
for (id, usage, fn) in [("A", 0x04, nil), ("Z", 0x1D, nil), ("1", 0x1E, 0x3A), ("0", 0x27, 0x43), ("-", 0x2D, 0x44), ("=", 0x2E, 0x45), ("left", 0x50, 0x4A),
                        ("right", 0x4F, 0x4D), ("up", 0x52, 0x4B), ("down", 0x51, 0x4E), ("delete", 0x2A, 0x4C)] as [(String, UInt16, UInt16?)] {
    check("L3 \(id) is \(String(usage, radix: 16))", cap(id).key.usage == usage && cap(id).key.fnUsage == fn)
}
eq(large.caps.map(\.key.id), ["globe", "esc", "tab", "lshift", "ctrl", "lopt", "lcmd", "space", "left", "up", "down", "right", "keyboard"], "L3 the large trackpad's row")

// MARK: - The Mac at the other end

let device = ObjectIdentifier(Rule.self)
/// The events as the Mac takes them, and what is down there.
struct Mac {
    var strokes = KeyStrokes()
    var log: [String] = []
    /// An event that made the host let go of something the deck had not: the deck's books and the Mac's differ.
    var surprises = 0
    mutating func take(_ events: [InputEvent]) {
        for event in events {
            guard case .key(let usage, let down, let modifiers) = event else { surprises += 1; continue }
            let made = strokes.key(usage: usage, down: down, modifiers: modifiers, from: device) ?? []
            if made.count != 1 { surprises += 1 }
            let name = duo.caps.first { $0.key.usage == usage }?.key.id ?? duo.caps.first { $0.key.fnUsage == usage }?.key.fnName ?? "?"
            var flags = ""
            for (bit, sign) in [(KeyStrokes.control, "⌃"), (KeyStrokes.option, "⌥"), (KeyStrokes.shift, "⇧"), (KeyStrokes.command, "⌘"), (KeyStrokes.capsLock, "⇪")]
            where (made.last?.flags ?? 0) & bit != 0 { flags += sign }
            log.append((down ? "+" : "-") + flags + name)
        }
    }
}
/// Fingers on the deck: "lcmd↓", "A↑", "0.3" (seconds pass, the hold timer with them), "A" (a touch of 50 ms).
func play(_ script: String, _ keys: inout LaptopDeckKeys, _ mac: inout Mac, from start: Double = 100) -> String {
    var now = start
    mac.log = []
    func pass(_ seconds: Double) {
        let end = now + seconds
        while let due = keys.nextHold, due <= end { mac.take(keys.elapsed(at: due)) }
        now = end
    }
    for word in script.split(separator: " ").map(String.init) {
        if let seconds = Double(word), word.contains(".") { pass(seconds); continue }
        if word == "away" { mac.take(keys.releaseAll()); continue }
        if word.hasSuffix("↓") { let id = String(word.dropLast()); mac.take(keys.down(cap(id).key, finger: id, at: now)) }
        else if word.hasSuffix("↑") { mac.take(keys.up(String(word.dropLast()), at: now)) }
        else if word.hasSuffix("→") { mac.take(keys.slidOff(String(word.dropLast()), at: now)) }
        else { mac.take(keys.down(cap(word).key, finger: word, at: now)); pass(0.05); mac.take(keys.up(word, at: now)) }
        pass(0.01)
    }
    return mac.log.joined(separator: " ")
}
func scene(_ what: String, _ script: String, _ want: String, quiet: Bool = true) {
    var keys = LaptopDeckKeys(), mac = Mac()
    eq(play(script, &keys, &mac), want, what)
    if mac.surprises > 0 { check(what + ": the host never lets go by itself", false) }
    if quiet, !(keys.isQuiet && mac.strokes.down.isEmpty) { check(what + ": nothing left down", false) }
}

scene("K1 a key goes down and up", "A", "+A -A")
scene("K1 two keys rolled over each other", "H↓ I↓ H↑ I↑", "+H +I -H -I")
scene("K1 a key held a second is sent once (the Mac repeats it)", "A↓ 1.0 A↑", "+A -A")
scene("K1 four at once", "A↓ S↓ D↓ F↓ S↑ A↑ F↑ D↑", "+A +S +D +F -S -A -F -D")
scene("K2 a chord at once", "lcmd↓ C↓ C↑ lcmd↑", "+⌘lcmd +⌘C -⌘C -lcmd")
scene("K2 two keys under one held modifier", "lcmd↓ C V lcmd↑", "+⌘lcmd +⌘C -⌘C +⌘V -⌘V -lcmd")
scene("K2 held alone it goes down on the Mac, for a click, and latches nothing", "lcmd↓ 0.5 lcmd↑ C", "+⌘lcmd -lcmd +C -C")
scene("K2 the modifier let go before its key", "lcmd↓ Z↓ lcmd↑ Z↑", "+⌘lcmd +⌘Z -lcmd -Z")
scene("K2 three held", "ctrl↓ lopt↓ lcmd↓ space↓ space↑ lcmd↑ lopt↑ ctrl↑",
      "+⌃ctrl +⌃⌥lopt +⌃⌥⌘lcmd +⌃⌥⌘space -⌃⌥⌘space -⌃⌥lcmd -⌃lopt -ctrl")
scene("K2 the right-hand keys are their own", "rshift↓ A rshift↑", "+⇧rshift +⇧A -⇧A -rshift")
scene("K2 a modifier pressed while a key is held carries on with it", "left↓ 0.5 lshift↓ 0.3 lshift↑ left↑", "+left +⇧lshift -lshift -left")
scene("K3 a tap sends nothing", "lcmd", "")
scene("K3 tapped, the next key only", "lcmd C C", "+⌘lcmd +⌘C -⌘C -lcmd +C -C")
scene("K3 tapped, then two keys rolled over each other", "lshift H↓ I↓ H↑ I↑", "+⇧lshift +⇧H -lshift +I -H -I")
scene("K3 tapped twice, locked through every key", "lcmd lcmd Z Z", "+⌘lcmd +⌘Z -⌘Z -lcmd +⌘lcmd +⌘Z -⌘Z -lcmd")
scene("K3 locked, two keys rolled over each other: it stays down between them", "lcmd lcmd Z↓ Y↓ Z↑ Y↑", "+⌘lcmd +⌘Z +⌘Y -⌘Z -⌘Y -lcmd")
scene("K3 locked, then tapped: off", "lcmd lcmd 1.0 lcmd Z", "+Z -Z")
scene("K3 tapped, and again later: off", "lcmd 1.0 lcmd Z", "+Z -Z")
scene("K3 tapped twice with a key between is two latches", "lcmd Z lcmd Y Y", "+⌘lcmd +⌘Z -⌘Z -lcmd +⌘lcmd +⌘Y -⌘Y -lcmd +Y -Y")
scene("K3 a tap before the last key is no part of a double tap", "lcmd Z lcmd lcmd Y Y", "+⌘lcmd +⌘Z -⌘Z -lcmd +⌘lcmd +⌘Y -⌘Y -lcmd +⌘lcmd +⌘Y -⌘Y -lcmd")
scene("K3 two latched", "lcmd lshift Z Z", "+⇧lshift +⇧⌘lcmd +⇧⌘Z -⇧⌘Z -⇧lcmd -lshift +Z -Z")
scene("K3 one latched, another held", "lshift lcmd↓ Z↓ Z↑ lcmd↑", "+⌘lcmd +⇧⌘lshift +⇧⌘Z -⇧⌘Z -⌘lshift -lcmd")
scene("K3 a latched modifier pressed again under its own chord is one key", "lcmd Z↓ lcmd↓ 0.3 Z↑ lcmd↑", "+⌘lcmd +⌘Z -⌘Z -lcmd")
scene("K4 fn held", "fn↓ 1 delete left fn↑ 1", "+F1 -F1 +Forward delete -Forward delete +Home -Home +1 -1")
scene("K4 fn held alone latches nothing", "fn↓ 0.5 fn↑ 1", "+1 -1")
scene("K4 fn tapped, the next key only", "fn = =", "+F12 -F12 += -=")
scene("K4 fn locked, and off", "fn fn up down fn up", "+Page up -Page up +Page down -Page down +up -up")
scene("K4 a key with no fn is itself", "fn A 1", "+A -A +1 -1")
scene("K4 fn let go before its key: the key that went down comes up", "fn↓ 1↓ fn↑ 1↑", "+F1 -F1")
scene("K4 caps lock: letters in capitals, digits as they are", "caps A 1 caps A", "+⇧⇪A -A +⇪1 -1 +A -A")
scene("K4 caps lock leaves a shortcut alone", "caps lcmd A", "+⌘lcmd +⌘⇪A -⌘A -lcmd")
scene("K5 slid off, the key comes up and its lift says nothing", "A↓ A→ A↑", "+A -A")
scene("K5 slid off a modifier, nothing latches", "lcmd↓ lcmd→ lcmd↑ C", "+C -C")
scene("K5 slid off a modifier that was down", "lcmd↓ 0.3 lcmd→ C↓ C↑ lcmd↑", "+⌘lcmd -lcmd +C -C")
scene("K5 the app goes away with everything down", "lcmd↓ lshift A↓ S↓ away A↑ S↑ lcmd↑", "+⌘lcmd +⇧⌘lshift +⇧⌘A -⌘lshift +⌘S -⌘S -⌘A -lcmd")
scene("K5 and nothing stays latched or locked", "lcmd lcmd fn away 1", "+1 -1")
do {
    var keys = LaptopDeckKeys(), mac = Mac()
    mac.take(keys.down(cap("A").key, finger: 1, at: 0)); mac.take(keys.down(cap("A").key, finger: 2, at: 0.1))
    mac.take(keys.up(2, at: 0.2)); mac.take(keys.up(1, at: 0.3))
    eq(mac.log, ["+A", "-A"], "K5 two fingers on one key are one press")
    mac.take(keys.down(cap("A").key, finger: 1, at: 1)); mac.take(keys.down(cap("S").key, finger: 1, at: 2))
    mac.take(keys.up(1, at: 3))
    eq(Array(mac.log.dropFirst(2)), ["+A", "-A", "+S", "-S"], "K5 a finger never heard to lift lets go as it lands again")
    mac.take(keys.down(cap("lcmd").key, finger: 1, at: 4)); mac.take(keys.up(1, at: 4.05, cancelled: true))
    eq(keys.latched, [], "K5 a cancelled tap latches nothing")
    mac.take(keys.down(cap("lcmd").key, finger: 1, at: 5)); mac.take(keys.elapsed(at: 5.2)); mac.take(keys.up(1, at: 5.19))
    eq(keys.latched, [], "K5 a lift told just after the hold's time latches nothing")
}
do {
    var keys = LaptopDeckKeys(), mac = Mac()
    _ = play("lshift lcmd lcmd", &keys, &mac)
    eq((keys.latched, keys.locked) == ([.shift, .command], [.command]), true, "K5 ⇧ latched and ⌘ locked")
    keys.adopt(latched: .command, locked: .command)
    eq(play("A", &keys, &mac), "+⌘lcmd +⌘A -⌘A -lcmd", "K5 a click spent the ⇧: the next key goes without it")
    keys.adopt(latched: [], locked: .command)
    eq(keys.locked, [], "K5 nothing locked that is not latched")
}
do {
    var keys = LaptopDeckKeys(), mac = Mac()
    _ = play("lcmd↓ 0.3", &keys, &mac)
    mac.log = []
    for event in KeyChord.modifiersDown([.shift, .command]) + KeyChord.modifiersUp([.shift, .command]) { mac.take(keys.carry(event)) }
    eq(mac.log, ["+⇧⌘lshift", "-⌘lshift"], "K5 the trackpad's ⇧ around a click keeps the ⌘ a finger holds, and never presses or lets go of it")
    eq(mac.surprises, 0, "K5 and the host lets go of nothing")
    let click = InputEvent.pointer(.leftDown, x: 0.5, y: 0.5), move = InputEvent.pointer(.move, x: 0.5, y: 0.5)
    eq(keys.carry(click), [click], "K5 a click itself passes as it is")
    // A click sooner than the hold's time.
    for (name, event) in [("click", click), ("right click", .pointer(.rightDown, x: 0.5, y: 0.5)), ("scroll", .scrollGesture(.began, x: 0.5, y: 0.5)),
                          ("scroll's delta", .scroll(x: 0.5, y: 0.5, dx: 0, dy: 0.1)), ("pinch", .magnify(.began, x: 0.5, y: 0.5, amount: 0)),
                          ("turn", .rotate(.began, x: 0.5, y: 0.5, degrees: 0))] {
        var quick = LaptopDeckKeys(), host = Mac()
        host.take(quick.down(cap("lcmd").key, finger: 1, at: 1))
        eq(quick.carry(move), [move], "K5 a move waits for no modifier")
        let out = quick.carry(event)
        eq(out.count == 2 && out.last == event, true, "K5 a quick ⌘-\(name): ⌘ goes down first")
        host.take(Array(out.prefix(1)))
        host.take(quick.up(1, at: 1.1))
        eq(host.log, ["+⌘lcmd", "-lcmd"], "K5 a quick ⌘-\(name): ⌘ around it")
        eq(quick.latched, [], "K5 a quick ⌘-\(name) latches nothing")
    }
    do {
        var both = LaptopDeckKeys(), host = Mac()
        _ = play("lshift", &both, &host)
        host.log = []
        host.take(both.down(cap("lcmd").key, finger: 1, at: 1))
        for event in KeyChord.modifiersDown(.shift) + KeyChord.modifiersUp(.shift) { host.take(both.carry(event)) }
        eq(host.log, ["+⌘lcmd", "+⇧⌘lshift", "-⌘lshift"], "K5 ⇧ latched and ⌘ under a finger: both around the click")
        eq(host.surprises, 0, "K5 and neither lets go of the other")
    }
    // A hand that types brushes the trackpad.
    var typist = LaptopDeckKeys()
    eq(typist.brushes(touchBegan: 5), false, "K5 nothing typed, nothing brushed")
    _ = typist.down(cap("lcmd").key, finger: 1, at: 4.9)
    eq(typist.brushes(touchBegan: 5), false, "K5 a modifier is no typing: ⌘-click works")
    _ = typist.down(cap("A").key, finger: 2, at: 5)
    eq([5.1, 5.24, 5.3, 4.5].map { typist.brushes(touchBegan: $0) }, [true, true, false, true], "K5 a touch just after a key, or before it and still there, is a hand's")
    mac.take(keys.releaseAll())
    var spoken = LaptopDeckKeys(), other = Mac()
    other.take(spoken.press(cap("lcmd").key, at: 10)); eq(spoken.latched, .command, "K5 VoiceOver on ⌘ latches it")
    other.take(spoken.press(cap("Q").key, at: 11)); eq(other.log, ["+⌘lcmd", "+⌘Q", "-⌘Q", "-lcmd"], "K5 and on Q sends the shortcut")
}

// MARK: - K6

struct Random: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return (state ^ (state >> 29)) &* 0xBF58476D1CE4E5B9 }
}
var random = Random(state: 20261221)
let one = Rule("K6 every event is one stroke on the host")
let same = Rule("K6 what the deck thinks is down is what the Mac has down")
let carries = Rule("K6 a key's down carries exactly the modifiers held and latched")
let up = Rule("K6 the fingers lifted, nothing is down")
let away = Rule("K6 releaseAll at any moment, nothing is down and nothing latched")
let within = Rule("K6 what is locked is latched")
var steps = 0
for run in 0..<3000 {
    var keys = LaptopDeckKeys(), mac = Mac(), now = 0.0
    var down: Set<Int> = []
    let layout = run % 5 == 0 ? large : duo
    // Modifiers come up often enough to meet each other.
    let modifiers = layout.caps.filter { $0.key.isModifier }
    func settle() {
        one.holds(mac.surprises == 0, "run \(run)")
        same.holds(Set(mac.strokes.down.keys) == Set(keys.macKeys + keys.macModifiers) && keys.macKeys.count == Set(keys.macKeys).count, "run \(run)")
        within.holds(keys.locked.isSubset(of: keys.latched), "run \(run)")
    }
    for _ in 0..<20 {
        steps += 1
        now += Double.random(in: 0.005...0.25, using: &random)
        mac.take(keys.elapsed(at: now))
        let finger = Int.random(in: 0..<6, using: &random)
        switch Int.random(in: 0..<20, using: &random) {
        case 0: if down.contains(finger) { mac.take(keys.slidOff(finger, at: now)) }
        case 1: mac.take(keys.up(finger, at: now, cancelled: true)); down.remove(finger)
        case 2: keys.adopt(latched: keys.locked, locked: keys.locked)
        case 3 where run % 3 == 0: mac.take(keys.releaseAll()); away.holds(mac.strokes.down.isEmpty && keys.isQuiet && keys.active.isEmpty && !keys.fnActive, "run \(run)")
        default:
            if down.contains(finger) { mac.take(keys.up(finger, at: now)); down.remove(finger); break }
            let pick = (Bool.random(using: &random) ? modifiers : layout.caps).randomElement(using: &random)!.key
            let wanted = keys.active, caps = keys.capsLock
            let events = keys.down(pick, finger: finger, at: now)
            mac.take(events)
            down.insert(finger)
            if pick.role == .key, case .key(let usage, true, let flags)? = events.last {
                let letter = (0x04...0x1D).contains(usage) && caps && wanted.isDisjoint(with: .shortcutMakers)
                let want = wanted.union(caps ? .capsLock : []).union(letter ? .shift : [])
                carries.holds(flags == want.rawValue, "run \(run): \(pick.id) carried \(flags), want \(want.rawValue)")
            }
        }
        settle()
    }
    if run % 2 == 0 {
        for finger in down.shuffled(using: &random) { now += 0.03; mac.take(keys.up(finger, at: now)) }
        up.holds(mac.strokes.down.isEmpty && keys.isQuiet && keys.held.isEmpty && !keys.fnHeld, "run \(run)")
    } else {
        mac.take(keys.releaseAll())
        away.holds(mac.strokes.down.isEmpty && keys.isQuiet && keys.active.isEmpty && !keys.fnActive, "run \(run)")
        for finger in down { mac.take(keys.up(finger, at: now)) }
        away.holds(mac.strokes.down.isEmpty && keys.latched.isEmpty, "run \(run), the lifts after it")
    }
    settle()
}
[one, same, carries, up, away, within].forEach { $0.said() }
print("     over \(steps) random events")

print(fails == 0 ? "\nall \(passes) checks passed" : "\n\(fails) of \(passes + fails) checks FAILED")
exit(fails == 0 ? 0 : 1)
