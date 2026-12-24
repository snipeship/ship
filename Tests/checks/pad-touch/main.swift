import CoreGraphics
import Foundation

var fails = 0, passes = 0
func check(_ ok: Bool, _ name: String) { if ok { passes += 1 } else { fails += 1; print("FAIL \(name)") } }

/// A finger as TrackpadSurface feeds it: samples every 1/120 s along `path` (points from the landing), asked at its rest time.
/// What it did, and how far the pointer had followed as each thing was done.
var pad = PadTouch(), clock = 100.0
@discardableResult
func finger(_ seconds: Double, to: CGPoint = .zero, at: CGPoint = CGPoint(x: 100, y: 60), after: Double = 1, still: Double = 0, spoilAt: Double? = nil) -> [(act: PadTouch.Act, moved: Bool)] {
    clock += after
    let t0 = clock
    var out: [(PadTouch.Act, Bool)] = [], live = false, asked = false
    pad.landed(at: at, time: t0)
    func add(_ a: PadTouch.Act?) { if let a { out.append((a, live)) } }
    var t = 0.0
    while t < seconds {
        t = min(seconds, t + 1.0 / 120)
        clock = t0 + t
        if let s = spoilAt, t >= s { pad.spoil() }
        if !asked, clock >= pad.restsAt { asked = true; add(pad.rested(at: clock)) }
        let k = seconds > still ? max(0, (t - still) / (seconds - still)) : 0
        let d = CGPoint(x: to.x * k, y: to.y * k), slop = pad.slop
        if to != .zero, t > still { add(pad.moved(to: CGPoint(x: at.x + d.x, y: at.y + d.y))) }
        if hypot(d.x, d.y) > slop { live = true }
    }
    add(pad.lifted(at: clock))
    return out
}
func acts(_ r: [(act: PadTouch.Act, moved: Bool)]) -> [PadTouch.Act] { r.map(\.act) }
func fresh() { pad = PadTouch() }
func p(_ x: CGFloat, _ y: CGFloat = 0) -> CGPoint { CGPoint(x: x, y: y) }

// A tap, and what is none
for t in [0.03, 0.08, 0.15, 0.28] { fresh(); check(acts(finger(t)) == [.click], "a tap of \(t) s clicks") }
fresh(); check(acts(finger(0.1, to: p(3, 3))) == [.click], "a tap that rolls 4 pt clicks")
for d in [6.0, 10, 20, 40, 120] { for t in [0.05, 0.1, 0.2, 0.6, 1.2] { fresh(); check(finger(t, to: p(d)).isEmpty, "a move of \(d) pt in \(t) s clicks nothing") } }
fresh(); check(finger(0.35).isEmpty, "a finger that rests 0.35 s: neither")
fresh(); check(finger(0.8, to: p(4)).isEmpty, "a finger that creeps 5 pt a second presses nothing")
fresh(); check(acts(finger(0.6)) == [.press, .release], "held still: the button down, and up as it lifts")
fresh(); let held = finger(1.2, to: p(80), still: 0.5); check(acts(held) == [.press, .release] && !held[0].moved, "held, then moved: a drag from where it was")
// Two
fresh(); check(acts(finger(0.08)) == [.click] && acts(finger(0.08, after: 0.12)) == [.click] && acts(finger(0.08, after: 0.12)) == [.click], "three taps, three clicks")
fresh(); finger(0.08); check(pad.slop == PadTouch.slop, "between: the pointer free")
clock += 0.1; pad.landed(at: p(100, 60), time: clock); check(pad.slop == PadTouch.tapTravel, "the second tap: the pointer waits"); _ = pad.lifted(at: clock + 0.05)
for (t, d) in [(0.4, 60.0), (0.1, 30), (1.5, 200)] {
    fresh(); finger(0.08); let r = finger(t, to: p(d), after: 0.12)
    check(acts(r) == [.press, .release] && !r[0].moved, "a tap, then \(d) pt in \(t) s: a drag from where the pointer stood")
}
fresh(); finger(0.08); let slow = finger(1, to: p(50), after: 0.12, still: 0.3); check(acts(slow) == [.press, .release] && !slow[0].moved, "a tap, then a rest, then a move: a drag")
fresh(); finger(0.08); check(acts(finger(0.25, after: 0.12)) == [.press, .release], "a tap and a longer one: down and up, a double click still")
fresh(); finger(0.08); check(finger(0.4, to: p(60), after: 0.35).isEmpty, "0.35 s after the tap: a move")
fresh(); finger(0.08); check(finger(0.4, to: p(60), at: p(200, 60), after: 0.1).isEmpty, "100 pt away: a move")
fresh(); finger(0.08); finger(0.4, to: p(60), after: 0.1); check(finger(0.2, to: p(60), after: 0.1).isEmpty, "after a drag: a move")
fresh(); finger(0.2, to: p(40)); check(finger(0.3, to: p(40), after: 0.1).isEmpty, "a move after a move: a move")
fresh(); finger(0.08); finger(0.05, to: p(60), after: 0.05); check(finger(0.1, to: p(60), after: 0.05).isEmpty, "a tap counts for the next landing alone")
// What spoils it
fresh(); finger(0.08); pad.spoil(); check(finger(0.4, to: p(60), after: 0.1).isEmpty, "a palm's tap, let go: a move after it")
fresh(); check(finger(0.1, spoilAt: 0.03).isEmpty && finger(0.8, spoilAt: 0.1).isEmpty, "a second finger: no click, no hold")
fresh(); finger(0.08); check(finger(0.4, to: p(60), after: 0.1, spoilAt: 0.01).isEmpty && finger(0.3, to: p(60), after: 0.1).isEmpty, "nor a drag, nor one after it")
fresh(); check(acts(finger(0.8, spoilAt: 0.6)) == [.press, .release], "a held button still comes up")
fresh(); pad.landed(at: .zero, time: 1); _ = pad.rested(at: 1.5); check(pad.pressed && pad.cancelled() == .release && !pad.pressed && pad.lifted(at: 2) == nil, "taken away by iOS: the button up, once")
fresh(); pad.landed(at: .zero, time: 1); check(pad.cancelled() == nil && pad.lifted(at: 1.05) == nil && pad.moved(to: p(50)) == nil && pad.rested(at: 9) == nil, "and nothing else")
check(PadTouch.again + PadTouch.holdAgain < 0.5, "a drag's press counts as the double click's second (the Mac's 0.5 s)")

// Any touches at all
struct Rng { var s: UInt64; mutating func unit() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(s >> 11) / Double(1 << 53) } }
var r = Rng(s: 20261223), bad = 0, seen: [Int] = [0, 0]
fresh()
for _ in 0..<50_000 {
    let long = 0.02 + r.unit() * (r.unit() < 0.6 ? 0.25 : 1), rest = r.unit() < 0.3 ? r.unit() * 0.6 : 0
    let far = rest >= long ? 0 : r.unit() < 0.4 ? 0 : r.unit() * (r.unit() < 0.5 ? 8 : 150), turn = r.unit() * 6.28, spoil = r.unit() < 0.1 ? r.unit() * 0.6 : nil
    let a = finger(long, to: p(far * cos(turn), far * sin(turn)), at: p(100 + r.unit() * 60, 60), after: r.unit() * 0.6, still: rest, spoilAt: spoil)
    let l = acts(a)
    if !(l.isEmpty || l == [.click] || l == [.press, .release]) || pad.pressed { bad += 1 }
    if l.first == .press, a[0].moved { bad += 1 }
    if l.first == .press { seen[0] += 1 }
    if l == [.click] { seen[1] += 1; if far > PadTouch.tapTravel { bad += 1 } }
}
check(bad == 0 && seen[0] > 1000 && seen[1] > 1000, "50,000 touches: \(bad) wrong, \(seen[0]) drags, \(seen[1]) clicks")
print("pad-touch: \(passes) passed, \(fails) failed")
exit(fails == 0 ? 0 : 1)
