import Foundation

var passes = 0, failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passes += 1 } else { failures += 1; print("FAIL (line \(line)): \(what)") }
}
/// A voice-like tone: a pitch and its second and third harmonics.
func voice(_ hz: Double, from: Int = 0, _ count: Int) -> [Float] {
    (from..<(from + count)).map { i in
        let p = 2 * Double.pi * hz * Double(i) / 48_000
        return Float(0.3 * sin(p) + 0.2 * sin(2 * p + 0.4) + 0.1 * sin(3 * p + 1.1))
    }
}
func rms(_ x: [Float]) -> Float { (x.reduce(0) { $0 + $1 * $1 } / Float(max(1, x.count))).squareRoot() }
func steepest(_ x: [Float]) -> Float { zip(x, x.dropFirst()).map { abs($0 - $1) }.max() ?? 0 }

for hz in [80.0, 110, 150, 220, 390] {
    let period = Concealer.period(of: voice(hz, 1200))
    let cycles = Double(period) * hz / 48_000
    check(abs(cycles - cycles.rounded()) < 0.02 && cycles > 0.9, "\(Int(hz)) Hz: a period of \(period) frames, \(cycles) cycles")
}
do {
    // 480 frames concealed: they go on where the voice stopped, close to what it would have said, and no click.
    let hz = 150.0
    var c = Concealer()
    let before = voice(hz, 2400)
    for at in stride(from: 0, to: 2400, by: 240) { c.played(Array(before[at..<(at + 240)])) }
    let first = c.next(480), truth = voice(hz, from: 2400, 480)
    let off = zip(first, truth).enumerated().map { $1.0 - $1.1 * (1 - Float($0) / 1440) }
    check(rms(off) < 0.02, "the voice goes on: off by \(rms(off))")
    let second = c.next(480), third = c.next(480)
    check(rms(second) < rms(first) && rms(third) < rms(second) && abs(third.last!) < 0.001, "and fades out: \(rms(first)), \(rms(second)), \(rms(third))")
    check(c.next(100).allSatisfy { $0 == 0 }, "nothing past 30 ms")
    check(steepest([before.last!] + first + second + third) < steepest(before) * 1.2, "no step anywhere in the run")
}
do {
    // One packet missing, the next one blended: the level holds and nothing clicks.
    let hz = 150.0
    var c = Concealer()
    c.played(voice(hz, 1200))
    let run = c.next(480)
    var next = voice(hz, from: 1680, 480)
    AudioPlayout.fade(&next, in: true)
    c.blend(into: &next)
    c.played(next)
    let all = [voice(hz, 1200).last!] + run + next
    check(steepest(all) < steepest(voice(hz, 1200)) * 1.3, "the join has no click")
    let truth = voice(hz, from: 1680, 240)
    check(rms(Array(next.prefix(240))) > rms(truth) * 0.8, "and no dip: \(rms(Array(next.prefix(240)))) against \(rms(truth))")
    // Sound played again: the next run starts at full level, from the new sound.
    c.played(voice(220, 1200))
    let again = c.next(48)
    check(abs(again[0] - voice(220, from: 1200, 1)[0]) < 0.03, "a new run repeats the newest sound at full level")
}
do {
    var c = Concealer()
    check(c.next(480) == [Float](repeating: 0, count: 480), "nothing played yet: silence")
    var x: [Float] = [0.5, 0.5]
    var fresh = Concealer()
    fresh.played(voice(100, 1200))
    fresh.blend(into: &x)
    check(x == [0.5, 0.5], "no run, nothing blended")
    var short = Concealer()
    short.played([0.1, 0.2, 0.3])
    check(short.next(3).allSatisfy(\.isFinite) && short.next(0).isEmpty, "three frames to repeat: no trap")
}
print("concealer: \(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
