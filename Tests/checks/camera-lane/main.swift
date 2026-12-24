import Foundation

var fails = 0, passes = 0
func check(_ ok: Bool, _ name: String) { if ok { passes += 1 } else { fails += 1; print("FAIL \(name)") } }
struct Rng { var s: UInt64; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) } }
var rng = Rng(s: 20261223)
func bytes(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8(rng.below(256)) }) }

// MARK: The seal
let address = CameraLane.Address(id: 0xA1B2_C3D4, port: 5000, key: bytes(32))
check(address.isValid && !CameraLane.Address(id: 1, port: 0, key: bytes(32)).isValid && !CameraLane.Address(id: 1, port: 5, key: bytes(16)).isValid, "an address is a port and 32 bytes")
var phone = LaneSeal(address, host: false), mac = LaneSeal(address, host: true)
let secret = bytes(200), first = phone.seal(secret)!
check(first.count == 200 + 13 + 16 && first[0] == 0xC1 && first.range(of: secret.prefix(16)) == nil, "sealed: its header, its tag, nothing to read")
for i in [0, 1, 4, 5, 12, 13, 100, first.count - 1] {
    var bad = first; bad[i] ^= 1
    var m = mac
    check(m.open(bad) == nil, "byte \(i) changed: nothing")
}
check(mac.open(first.dropLast()) == nil && mac.open(Data()) == nil && mac.open(bytes(1200)) == nil && mac.open(bytes(3000)) == nil, "cut short, empty, noise, too long: nothing")
let opened = mac.open(first)
check(opened?.plain == secret && opened?.counter == 1 && mac.open(first) == nil, "taken once, and once only")
var other = LaneSeal(.init(id: address.id, port: 1, key: bytes(32)), host: true), otherLane = LaneSeal(.init(id: 7, port: 1, key: address.key), host: true)
check(other.open(first) == nil && otherLane.open(first) == nil, "another key, another lane: nothing")
check(phone.open(first) == nil, "its own way back: nothing")
let back = mac.seal(Data([9]))!
check(back[0] == 0xC2 && phone.open(back)?.plain == Data([9]) && back.suffix(17) != first.suffix(17), "and the other way")
var many = (0..<400).map { phone.seal(Data([UInt8($0 & 255)]))! }
var taken = 0, order = Array(many.indices)
for i in stride(from: 0, to: 390, by: 10) { order.swapAt(i, i + 9) }
for i in order { if mac.open(many[i]) != nil { taken += 1 } }
check(taken == 400 && many.allSatisfy { mac.open($0) == nil }, "overtaken by nine: each once \(taken)")
let late = phone.seal(Data([1]))!
for _ in 0..<128 { _ = mac.open(phone.seal(Data([2]))!) }
check(mac.open(late) == nil, "128 behind: too late to know, so not taken")
let jump = (0..<70).map { _ in phone.seal(Data([3]))! }
check(mac.open(jump[69]) != nil && mac.open(jump[5]) != nil && mac.open(jump[5]) == nil && mac.open(jump[69]) == nil && mac.open(jump[4]) != nil, "a jump of 70: those behind it once")

let far = phone.seal(Data([4]))!
check(mac.open(far) != nil, "one more")
let ahead = (0..<80).map { _ in phone.seal(Data([5]))! }
check(mac.open(ahead[79]) != nil && mac.open(far) == nil, "still known after a jump of 80")

// MARK: Parts and reports
let picture = bytes(5_000), parts = LanePart.cut(picture, frame: 9, captured: 77, flags: LanePart.key)
check(parts.count == 5 && parts.map(\.bytes).reduce(Data(), +) == picture && parts.allSatisfy { $0.serialized(sent: 1).count + 29 <= CameraLane.maxPacket }, "cut, and whole again")
check(LanePart.cut(Data(count: CameraLane.maxPart * 3), frame: 1, captured: 0, flags: 0).map { $0.serialized(sent: 1).count + 29 } == [1200, 1200, 1200], "a full part fills a packet")
var p0 = parts[4]; p0.sent = 123
check(LanePart.parse(p0.serialized(sent: 123)) == p0, "a part there and back")
check(LanePart.cut(Data(), frame: 1, captured: 0, flags: 0).isEmpty && LanePart.cut(Data(count: CameraLane.maxPart * 256 + 1), frame: 1, captured: 0, flags: 0).isEmpty, "none of nothing, none too large")
check((0..<17).allSatisfy { LanePart.parse(parts[0].serialized(sent: 1).prefix($0)) == nil }, "nothing without bytes")
var bare = parts[0]; bare.bytes = Data(); check(LanePart.parse(bare.serialized(sent: 1)) == nil, "a part of nothing is none")
var odd = parts[4]; odd.index = 5
check(LanePart.parse(odd.serialized(sent: 0)) == nil, "a part past the count is none")
var r0 = LaneReport(); r0.echo = 1; r0.held = 2; r0.queued = 3; r0.stretched = 4; r0.packets = 4; r0.bytes = 5; r0.counter = 6; r0.whole = 7; r0.refresh = true
r0.missing = (0..<64).map { .init(frame: UInt32($0), index: UInt16($0 * 3)) }
check(LaneReport.parse(r0.serialized()) == r0 && LaneReport.parse(r0.serialized() + Data([1, 2])) == r0 && LaneReport.parse(r0.serialized().dropLast()) == nil, "a report there and back, a later one's more skipped")
for n in 0..<4_000 { let d = bytes(rng.below(60)); _ = LanePart.parse(d); _ = LaneReport.parse(d); if n == 3_999 { check(true, "noise parses to nothing or something, never a trap") } }
check(abs(CameraLane.seconds(CameraLane.ticks(429_496.7300), minus: CameraLane.ticks(429_496.7290)) - 0.001) < 1e-9, "the clock's end is no jump")

// MARK: The receiver, by hand
func part(_ f: UInt32, _ i: Int, of n: Int, _ flags: UInt8 = 0) -> LanePart {
    LanePart(sent: 0, captured: f, frame: f, flags: flags, index: UInt16(i), count: UInt16(n), bytes: Data([UInt8(f & 255), UInt8(i)]))
}
var c: UInt64 = 0
func give(_ r: inout LaneReceiver, _ p: LanePart, _ at: Double) -> [UInt32] {
    c += 1; var q = p; q.sent = CameraLane.ticks(at - 0.01)
    return r.received(q, counter: c, size: 1000, at: at).map(\.frame)
}
var rx = LaneReceiver()
check(give(&rx, part(5, 0, of: 1), 0) == [] && rx.tick(at: 0.001).report?.refresh == true, "one that needs others comes first: a whole one is asked for")
check(give(&rx, part(6, 0, of: 2, LanePart.key), 0.03) == [] && give(&rx, part(6, 1, of: 2, LanePart.key), 0.031) == [6], "the key picture starts it")
check(give(&rx, part(8, 0, of: 1), 0.1) == [], "8 waits for 7")
var t = rx.tick(at: 0.101)
check(t.report?.missing == [.init(frame: 7, index: LaneReport.Missing.all)] && t.report?.refresh == false && t.report?.whole == 6, "7 is asked for \(t)")
check(rx.tick(at: 0.105).report?.missing ?? [] == [], "once")
check(give(&rx, part(7, 0, of: 1), 0.12) == [7, 8], "and there: both, in order")
check(give(&rx, part(9, 0, of: 3), 0.2) == [] && give(&rx, part(9, 2, of: 3), 0.201) == [], "9 lacks its middle")
t = rx.tick(at: 0.202)
check(t.report?.missing ?? [] == [], "not missed yet: it may only be overtaken")
t = rx.tick(at: 0.21)
check(t.report?.missing == [.init(frame: 9, index: 1)], "then asked for")
check(give(&rx, part(10, 0, of: 1), 0.23) == [], "10 waits")
for ms in stride(from: 0.22, to: 0.45, by: 0.005) { t = rx.tick(at: ms); if t.report?.refresh == true { break } }
check(t.report?.refresh == true && t.pictures.isEmpty && rx.broken, "it never came: given up, a refresh asked for")
check(give(&rx, part(11, 0, of: 1), 0.46) == [] && give(&rx, part(12, 0, of: 1, LanePart.refresh), 0.47) == [12] && give(&rx, part(13, 0, of: 1), 0.48) == [13], "what needs it is not shown; the refresh is, and goes on")
check(give(&rx, part(12, 0, of: 1), 0.49) == [] && give(&rx, part(3, 0, of: 1), 0.49) == [], "old ones are nothing")
rx.undecodable(at: 0.5)
check(rx.tick(at: 0.5).report?.refresh == true && give(&rx, part(14, 0, of: 1), 0.51) == [], "the decoder's word breaks it too")
check(give(&rx, part(1_000, 0, of: 1, LanePart.key), 0.6) == [1_000], "a device that began again")
rx = LaneReceiver()
check(give(&rx, part(UInt32.max, 0, of: 1, LanePart.key), 0) == [UInt32.max] && give(&rx, part(0, 0, of: 1), 0.03) == [0], "across the numbers' end")
var idle = LaneReceiver()
check(idle.tick(at: 5).report == nil, "nothing came: nothing to say")

// MARK: The ladder, the pacer
check(CameraFormat.rung(for: 2_500_000, from: 0) == 0 && CameraFormat.rung(for: 1_000_000, from: 0) == 1 && CameraFormat.rung(for: 200_000, from: 0) == 3, "down at once")
check(CameraFormat.rung(for: 1_200_000, from: 1) == 1 && CameraFormat.rung(for: 1_400_000, from: 1) == 0 && CameraFormat.rung(for: 2_500_000, from: 3) == 2, "up a step at a time, and a quarter past")
var pacer = CameraPacer()
pacer.add(LanePart.cut(bytes(20_000), frame: 1, captured: 0, flags: 0))
check(!pacer.takes(pace: 2_400_000), "a picture still going out: the next is not taken")
var now = 0.0, sent = 0, worst = 0
while true { let d = pacer.due(at: now, pace: 2_400_000); sent += d.parts.count; worst = max(worst, d.parts.count); guard let n = d.next else { break }; now = n }
check(sent == 18 && worst == 1 && abs(now - 0.07) < 0.02 && pacer.takes(pace: 2_400_000), "20 KB at twice 1.2 Mbit/s: spread over \(Int(now * 1000)) ms, \(worst) at most at once")
pacer.asked([.init(frame: 1, index: 3), .init(frame: 1, index: 3), .init(frame: 99, index: 0)])
check(pacer.waiting == 1 && pacer.due(at: now + 1, pace: 2_400_000).parts.map(\.index) == [3], "asked for again: once, and none that is unknown")
pacer.add(LanePart.cut(bytes(9_000), frame: 2, captured: 0, flags: 0)); pacer.add(LanePart.cut(bytes(3_000), frame: 3, captured: 0, flags: LanePart.key))
check(pacer.waiting == 3, "a whole picture leaves nothing older to send")

var stood = CameraRate(); stood.started(at: 0)
for i in 0..<40 { var r = LaneReport(); r.queued = 300; r.packets = UInt32(i * 6); r.counter = r.packets; r.bytes = UInt32(i * 7_000); r.echo = CameraLane.ticks(Double(i) / 40 - 0.05); stood.heard(r, at: Double(i) / 40) }
check(stood.bitrate < CameraFormat.startBitrate * 3 / 4, "30 ms standing in the line, nothing lost: slower (\(stood.bitrate))")
check(!stood.silent(at: 1.5) && stood.silent(at: 2.1), "heard, then nothing for a second: silent")

// MARK: Over a link
struct Link { var mbit: Double, trip: Double, loss: Double, name: String, jitter = 0.0, burst = 0.0 }
struct Outcome { var typing95 = 0.0, typingWorst = 0.0, mbit = 0.0, delay = 0.0, delay95 = 0.0, fps = 0.0, freeze = 0.0, bitrateEnd = 0 }

/// The whole chain in half-millisecond steps: a camera of 30 pictures a second, an encoder that keeps to its rate give or take
/// a third, both ends as they ship, one queue on the way that a key's packet stands in too.
func run(_ l: Link, seconds: Double, camera: Bool = true, change: (at: Double, mbit: Double)? = nil, cut: ClosedRange<Double>? = nil) -> Outcome {
    let step = 0.0005, clock = 1_000.0                          // the two clocks need not agree
    var rate = CameraRate(), pace = CameraPacer(), rx = LaneReceiver()
    var up = LaneSeal(address, host: false), hub = LaneSeal(address, host: true)
    var free = 0.0, mbit = l.mbit
    var toMac: [(at: Double, data: Data?, typed: Double?)] = [], toPhone: [(at: Double, data: Data)] = []
    var frame: UInt32 = 0, needs = CameraRefresh(), stands: UInt32 = 0, whole: UInt32 = 0, nextShot = 0.0, nextKey = 0.013, nextDue = 0.0, rung = 0, bad = false
    var packets: UInt64 = 0, nextHello = 0.0
    var typing: [Double] = [], delays: [Double] = [], shown: [Double] = [], got = 0
    rate.started(at: 0)
    func carry(_ size: Int, _ t: Double) -> Double? {
        if let cut, cut.contains(t) { return nil }
        if l.burst > 0 { if bad { if rng.unit() < 0.2 { bad = false } } else if rng.unit() < l.burst { bad = true }; if bad { return nil } }
        if rng.unit() < l.loss { return nil }
        let start = max(t, free)
        guard start - t < 0.25 else { return nil }              // the router's own room
        free = start + Double(size + 60) * 8 / (mbit * 1e6)
        return free + l.trip / 2 + rng.unit() * l.jitter
    }
    var t = 0.0
    while t < seconds {
        if let change, t >= change.at { mbit = change.mbit }
        if t >= nextKey {                                      // a person typing, all the time
            nextKey += 0.08 + rng.unit() * 0.06
            let start = max(t, free); free = start + 150 * 8 / (mbit * 1e6)
            if t > 3 { typing.append(start - t) }
        }
        if camera {
            for m in toPhone where m.at <= t {
                guard let o = up.open(m.data), let r = LaneReport.parse(o.plain) else { continue }
                rate.heard(r, at: t); pace.asked(r.missing); whole = r.whole
                needs.heard(r, roundTrip: rate.roundTrip, at: t)
                nextDue = min(nextDue, t)
            }
            toPhone.removeAll { $0.at <= t }
            if t >= nextShot {
                rung = CameraFormat.rung(for: rate.bitrate, from: rung)
                let fps = Double(CameraFormat.ladder[rung].fps)
                nextShot += 1 / fps
                if pace.takes(pace: rate.pace), !rate.waits(at: t), !rate.silent(at: t) {
                    frame += 1
                    let size: Int, flags: UInt8
                    if needs.take(at: t) { stands = frame; size = whole == 0 ? rate.keyBytes : rate.keyBytes / 2; flags = whole == 0 ? LanePart.key : LanePart.refresh } else {
                        size = Int(Double(rate.bitrate) / 8 / fps * (0.67 + rng.unit() * 0.66)); flags = 0
                    }
                    pace.add(LanePart.cut(Data(count: max(60, size)), frame: frame, captured: CameraLane.ticks(t), flags: flags))
                    nextDue = min(nextDue, t)
                }
            }
            if rate.silent(at: t), t >= nextHello {
                needs.again()                                  // the first picture after it stands by itself
                nextHello = t + 0.25
                packets += 1
                if let s = up.seal(Data()), let at = carry(s.count, t) { toMac.append((at, s, nil)) }
            }
            if t >= nextDue {
                let d = pace.due(at: t, pace: rate.pace)
                for p in d.parts {
                    packets += 1
                    let packet = up.seal(p.serialized(sent: CameraLane.ticks(t)))!
                    if p.frame == stands, p.index == p.count - 1 { needs.went(counter: packets, at: t) }
                    if let at = carry(packet.count, t) { toMac.append((at, packet, nil)) }
                }
                nextDue = d.next ?? .infinity
            }
            for m in toMac where m.at <= t {
                guard let data = m.data, let o = hub.open(data) else { continue }
                guard let p = LanePart.parse(o.plain) else { rx.greeted(); continue }
                got += data.count
                for x in rx.received(p, counter: o.counter, size: data.count, at: t + clock) { show(x) }
            }
            toMac.removeAll { $0.at <= t }
            if Int(t / step) % 8 == 0 {
                let k = rx.tick(at: t + clock)
                k.pictures.forEach(show)
                if let r = k.report, let s = hub.seal(r.serialized()), !(cut?.contains(t) ?? false), rng.unit() >= l.loss { toPhone.append((t + l.trip / 2, s)) }
            }
        }
        t += step
    }
    func show(_ x: LaneReceiver.Picture) {
        if t > 3 { delays.append(CameraLane.seconds(CameraLane.ticks(t), minus: x.captured)); shown.append(t) }
    }
    func at(_ a: [Double], _ q: Double) -> Double { a.isEmpty ? 0 : a.sorted()[min(a.count - 1, Int(Double(a.count) * q))] }
    var o = Outcome()
    o.typing95 = at(typing, 0.95) * 1000; o.typingWorst = (typing.max() ?? 0) * 1000
    o.mbit = Double(got) * 8 / seconds / 1e6; o.delay = at(delays, 0.5) * 1000; o.delay95 = at(delays, 0.95) * 1000
    o.fps = Double(shown.count) / (seconds - 3); o.freeze = zip(shown.dropFirst(), shown).map { $0 - $1 }.max().map { $0 * 1000 } ?? 99_999
    o.bitrateEnd = rate.bitrate
    if ProcessInfo.processInfo.environment["V"] != nil { print("    end: rate \(rate.bitrate) pace \(rate.pace) trip \(rate.roundTrip) broken \(rx.broken) lost \(rx.lost) frame \(frame) whole \(whole) answers \(rx.answersIn) waiting \(pace.waiting) silent \(rate.silent(at: t)) nextDue \(nextDue)") }
    return o
}
func line(_ name: String, _ o: Outcome) {
    func s(_ v: Double, _ d: Int = 1) -> String { String(format: "%.\(d)f", v) }
    print("  \(name.padding(toLength: 34, withPad: " ", startingAt: 0)) typing +\(s(o.typing95)) ms (worst \(s(o.typingWorst)))  camera \(s(o.mbit, 2)) Mbit/s, \(s(o.fps, 0)) fps, \(s(o.delay, 0)) ms (95%: \(s(o.delay95, 0))), longest still \(s(o.freeze, 0)) ms")
}
let two = { (mbit: Double) in 2.0 * 1260 * 8 / (mbit * 1e6) * 1000 }         // two packet times
let links = [Link(mbit: 100, trip: 0.004, loss: 0, name: "home Wi-Fi", jitter: 0.004), Link(mbit: 50, trip: 0.012, loss: 0.01, name: "poor Wi-Fi, 1% lost", jitter: 0.012),
             Link(mbit: 20, trip: 0.05, loss: 0.01, name: "50 ms, 1% lost"), Link(mbit: 20, trip: 0.06, loss: 0, name: "cellular, lost in bursts", jitter: 0.015, burst: 0.003),
             Link(mbit: 5, trip: 0.03, loss: 0, name: "5 Mbit/s up"), Link(mbit: 3, trip: 0.03, loss: 0, name: "3 Mbit/s up"),
             Link(mbit: 1.5, trip: 0.04, loss: 0, name: "1.5 Mbit/s up"), Link(mbit: 0.8, trip: 0.06, loss: 0, name: "0.8 Mbit/s up")]
for l in links {
    let o = run(l, seconds: 40)
    line(l.name, o)
    check(o.typing95 <= max(5, l.mbit < 5 ? two(l.mbit) : 5), "\(l.name): typing's slowest 5% wait \(o.typing95) ms")
    check(o.fps > (l.mbit < 1 ? 12 : l.mbit < 2 ? 24 : 27), "\(l.name): \(o.fps) pictures a second")
    check(o.delay < l.trip * 500 + l.jitter * 1000 + (l.mbit < 5 ? 70 : 35), "\(l.name): \(o.delay) ms from the encoder to the camera")
    check(o.freeze < (l.mbit < 1 ? 700 : 450), "\(l.name): never still for \(o.freeze) ms")
    if l.mbit >= 5 { check(o.mbit > 1.9, "\(l.name): \(o.mbit) of 2.5 Mbit/s used") } else { check(o.mbit > l.mbit * 0.45, "\(l.name): \(o.mbit) Mbit/s used of \(l.mbit)") }
}
let drop = run(Link(mbit: 20, trip: 0.03, loss: 0, name: ""), seconds: 40, change: (15, 1.5))
line("20, then 1.5 Mbit/s", drop)
check(drop.bitrateEnd < 1_500_000 && drop.typing95 < two(1.5) + 25 && drop.freeze < 900, "a link that shrinks: \(drop)")
let gone = run(Link(mbit: 20, trip: 0.03, loss: 0, name: ""), seconds: 30, cut: 12...15)
line("nothing gets through for 3 s", gone)
check(gone.freeze > 2_900 && gone.freeze < 4_000 && gone.fps > 25, "a gap of 3 s: pictures again within a second of its end (\(gone.freeze))")
let none = run(Link(mbit: 5, trip: 0.03, loss: 0, name: ""), seconds: 10, camera: false)
check(none.typing95 == 0, "no camera: nothing in the way")
var weak = CameraRate(); weak.started(at: 0)
check(!weak.silent(at: 1) && weak.silent(at: 2), "nothing ever heard: silent after a second and a half")
for i in 0..<900 { var r = LaneReport(); r.queued = 900; r.packets = UInt32(i * 2); r.counter = UInt32(i * 3); r.bytes = UInt32(i * 600); r.echo = CameraLane.ticks(Double(i) / 40 - 0.05); weak.heard(r, at: Double(i) / 40) }
check(weak.tooWeak && weak.bitrate == CameraFormat.minBitrate, "a link that carries nothing is said to be too weak")
print("camera-lane: \(passes) passed, \(fails) failed")
exit(fails == 0 ? 0 : 1)
