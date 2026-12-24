import Foundation

var fails = 0, passes = 0
func check(_ ok: Bool, _ name: String) { if ok { passes += 1 } else { fails += 1; print("FAIL \(name)") } }
typealias P = CameraPolicy
let lane = CameraLane.Address(id: 9, port: 5_000, key: Data(count: 32))

// MARK: Kind 46
let word = CameraWord(state: CameraWord.wanted, app: "Zoom", lane: lane)
check(Wire.decode(CameraWord.self, from: Wire.encode(word)) == word && word.isWanted, "the word there and back")
check(!CameraWord(state: CameraWord.wanted).isWanted && !CameraWord(state: CameraWord.wanted, lane: .init(id: 1, port: 0, key: Data(count: 32))).isWanted && !CameraWord(state: CameraWord.idle, lane: lane).isWanted,
      "no lane, half a lane, another state: not wanted")
let later = Wire.decode(CameraWord.self, from: Data(#"{"state":"resting","colour":1}"#.utf8))
check(later?.state == "resting" && later?.isWanted == false, "a later build's state asks for nothing")
let offer = CameraOffer(on: true, claim: true, pause: CameraOffer.hot)
check(Wire.decode(CameraOffer.self, from: Wire.encode(offer)) == offer && String(decoding: Wire.encode(CameraOffer(on: false)), as: UTF8.self) == #"{"on":false}"#, "the offer, with nothing it does not need")
check(CameraOffer(on: true, pause: "asleep").knownPause == CameraOffer.unavailable && CameraOffer(on: true).knownPause == nil, "a later pause is one all the same")
check(CameraWord.lease >= 3 * CameraWord.repeats, "two lost words cost nothing")
check(StreamMessageKind(rawValue: 46) == .camera, "46")
let sets = [Data([1, 2]), Data([3])], unit = Data([9, 9, 9])
let packed = CameraPicture.pack(sets: sets, unit: unit)
check(CameraPicture.unpack(packed)?.sets == sets && CameraPicture.unpack(packed)?.unit == unit && CameraPicture.unpack(CameraPicture.pack(sets: [], unit: unit))?.unit == unit, "a picture there and back")
check((0...(packed.count - 3)).allSatisfy { CameraPicture.unpack(packed.prefix($0)) == nil } && CameraPicture.unpack(Data([9]) + unit) == nil, "one cut short, one of noise: nothing")
check(CameraPicture.unpack(CameraPicture.pack(sets: Array(repeating: Data([1]), count: 9), unit: unit)) == nil, "nine sets: nothing")

// MARK: The Mac
func host(_ n: Int = 1) -> P.Host {
    var h = P.Host()
    h.switchOn = true; h.ready = true; h.unlocked = true
    for i in 1...n { h.joined(i, key: "key\(i)", name: "Phone \(i)", paired: true) }
    return h
}
let on = CameraOffer(on: true), claim = CameraOffer(on: true, claim: true), off = CameraOffer(on: false)
var h = host(2)
check(h.word(for: 1, at: 0).state == CameraWord.idle && h.films(at: 0) == nil && h.holder == nil, "nobody offers")
h.offered(1, on)
check(h.holder == 1 && h.films(at: 0) == nil && h.word(for: 1, at: 0).state == CameraWord.idle, "offered, nobody watches: no camera")
h.watched(by: ["Zoom", "Safari"], at: 1)
check(h.films(at: 1) == 1 && h.word(for: 1, at: 1) == CameraWord(state: CameraWord.wanted, app: "Zoom"), "Zoom watches: wanted, for Zoom")
h.offered(2, on)
check(h.films(at: 1) == 1 && h.word(for: 2, at: 1) == CameraWord(state: CameraWord.another, device: "Phone 1"), "a second one takes nothing")
h.offered(2, claim)
check(h.films(at: 1) == 2 && h.word(for: 1, at: 1).device == "Phone 2", "until its person says so")
h.offered(1, CameraOffer(on: true, pause: CameraOffer.background))
check(h.films(at: 1) == 2, "what the other says since changes nothing")
h.offered(2, off)
check(h.films(at: 1) == 1, "it goes: the other's again")
h.left(1)
check(h.holder == nil && h.films(at: 1) == nil, "none left")
h.offered(2, on); check(h.holder == 2, "a second offer after the first's end")
// the way things go off
for (name, change) in [("the switch", { $0.switchOn = false }), ("the camera's setup", { $0.ready = false }), ("the lock", { $0.unlocked = false }), ("the pairing", { $0.paired(2, false) }), ("the device", { $0.left(2) })] as [(String, (inout P.Host) -> Void)] {
    var x = h; check(x.films(at: 2) == 2, "films before"); change(&x)
    check(x.films(at: 2) == nil && x.word(for: 2, at: 2).state != CameraWord.wanted, "\(name) goes: so does the camera")
}
var x = h; x.switchOn = false; check(x.word(for: 2, at: 2).state == CameraWord.off, "off is said")
x = h; x.ready = false; check(x.word(for: 2, at: 2).state == CameraWord.notReady, "not set up is said")
x = h; x.unlocked = false; check(x.word(for: 2, at: 2) == CameraWord(state: CameraWord.idle), "of the lock nothing is said, nor of the app")
x = h; x.paired(2, false); check(x.word(for: 2, at: 2).state == CameraWord.unpaired, "not paired is said")
x.paired(2, true); check(x.films(at: 2) == nil, "paired again: it offers from nothing"); x.offered(2, on); check(x.films(at: 2) == 2, "and has it again")
x = host(); x.paired(1, false); x.offered(1, claim); check(x.holder == nil, "an offer of one not paired is nothing")
x.paired(1, true); check(x.holder == nil, "nor when it is paired after")
x.offered(7, on); x.paired(7, true); check(x.holder == nil, "nor one of nobody")
// linger
h.watched(by: nil, at: 10)
check(h.films(at: 10.5) == 2 && h.app(at: 10.5) == "Zoom" && h.films(at: 10.75) == nil && h.app(at: 10.75) == nil, "the app closed it: 0.7 s, then off")
h.watched(by: nil, at: 10.6); check(h.films(at: 10.75) == nil, "said twice: from the first")
h.watched(by: ["FaceTime"], at: 10.8); check(h.films(at: 11) == 2 && h.app(at: 11) == "FaceTime", "another opens it")
check(P.Host.linger < 1, "both dots off within a second")
// a new connection of the same device
h = host(2); h.watched(by: ["Zoom"], at: 0); h.offered(1, on); h.offered(2, on)
h.joined(3, key: "key1", name: "Phone 1", paired: true)
check(h.films(at: 0) == 1, "a move: the old connection until the new one offers")
h.offered(3, on); check(h.films(at: 0) == 3, "then the new one, before the other device")
h.left(1); check(h.films(at: 0) == 3, "the old one's end changes nothing")
h.left(3); check(h.films(at: 0) == 2, "the device gone: the other")
h.joined(4, key: "key1", name: "Phone 1", paired: true); h.offered(4, on)
check(h.films(at: 0) == 2, "back later: it takes nothing from the one that has it")
h = host(3); h.offered(1, on); h.offered(2, on); h.offered(3, on); h.offered(2, on); h.left(1)
check(h.holder == 3, "the next is the one that offered last")
// the still
h = host()
check(h.card(picturesAgo: nil, wantedFor: 0) == .open, "no phone: open Ship there")
h.offered(1, on)
check(h.card(picturesAgo: nil, wantedFor: 1) == .starting && h.card(picturesAgo: nil, wantedFor: 6) == .weak, "coming, then a weak connection")
check(h.card(picturesAgo: 1, wantedFor: 9) == nil && h.card(picturesAgo: 4, wantedFor: 9) == .weak, "the last picture stands for three seconds")
for (p, c) in [(CameraOffer.hidden, P.Card.off), (CameraOffer.background, .open), (CameraOffer.busy, .paused), (CameraOffer.hot, .paused), (CameraOffer.unavailable, .paused), (CameraOffer.link, .weak), ("asleep", .paused)] {
    h.offered(1, CameraOffer(on: true, pause: p)); check(h.card(picturesAgo: 0.1, wantedFor: 9) == c, "paused (\(p)): \(c), at once")
}
h.unlocked = false; check(h.card(picturesAgo: 0.1, wantedFor: 9) == .off, "locked: off")
h.unlocked = true; h.switchOn = false; check(h.card(picturesAgo: 0.1, wantedFor: 9) == .off, "the switch: off")
check(P.Card.allCases.allSatisfy { !$0.words.contains("Sill") && $0.words.count < 30 } && P.Card.starting.words.isEmpty, "the stills' words")

// MARK: The device
func device() -> P.Device {
    var d = P.Device()
    d.switchOn = true; d.permission = .granted; d.connected = true; d.foreground = true; d.chosen = true; d.word = word; d.wordAt = 100
    return d
}
check(device().films(at: 100) && device().offer == CameraOffer(on: true) && device().holds(at: 100), "all of it: it films")
let spoils: [(String, (inout P.Device) -> Void, String?)] = [
    ("the switch", { $0.switchOn = false }, nil), ("the permission", { $0.permission = .denied }, nil), ("no permission asked", { $0.permission = .undetermined }, nil), ("the connection", { $0.connected = false }, nil), ("the lock", { $0.locked = true }, nil),
    ("another window", { $0.chosen = false }, nil), ("behind another app", { $0.foreground = false }, CameraOffer.background), ("Camera Off", { $0.hidden = true }, CameraOffer.hidden), ("a call", { $0.busy = true }, CameraOffer.busy),
    ("heat", { $0.hot = true }, CameraOffer.hot), ("no camera", { $0.unavailable = true }, CameraOffer.unavailable), ("no word", { $0.word = nil }, nil), ("an idle word", { $0.word = CameraWord(state: CameraWord.idle) }, nil), ("no lane", { $0.word?.lane = nil }, nil)]
for bits in 1..<(1 << spoils.count) {
    var d = device()
    for i in spoils.indices where bits >> i & 1 == 1 { spoils[i].1(&d) }
    if d.films(at: 100) { check(false, "films with \(spoils.indices.filter { bits >> $0 & 1 == 1 }.map { spoils[$0].0 })"); break }
}
for (name, change, pause) in spoils { var d = device(); change(&d); check(!d.films(at: 100) && d.offer?.pause == pause, "\(name): off, and said as \(pause ?? "no pause")") }
check(device().films(at: 109.9) && !device().films(at: 110) && !device().holds(at: 110), "ten seconds without the Mac's word: off")
var d = device(); d.hidden = true; check(d.holds(at: 100), "Camera Off: the button stays")
d = device(); d.word = nil; check(d.offer == nil, "a Mac that said nothing of cameras hears nothing")
d = device(); d.switchOn = false; check(d.offer == CameraOffer(on: false), "the switch off: said"); d.busy = true; check(d.offer?.pause == nil, "with no pause")

func foot(_ change: (inout P.Device) -> Void, other: Bool = false) -> P.Row { var d = device(); change(&d); return P.row(d, mac: "Studio", device: "iPhone", otherWindow: other, now: 100) }
func shown(_ r: P.Row, _ enabled: Bool, _ part: String, _ name: String) { guard case .shown(let e, let f) = r else { check(false, "\(name): hidden"); return }; check(e == enabled && f.contains(part) && !f.contains("Sill"), "\(name): \(f)") }
check(foot { $0.word = nil } == .hidden && foot { $0.locked = true } == .hidden && foot { $0.connected = false } == .hidden, "no row for a Mac without one, a locked one, none")
shown(foot { _ in }, true, "Zoom on Studio sees", "in use")
shown(foot { $0.word?.app = nil }, true, "An app on Studio sees", "in use by an app without a name")
shown(foot { $0.word = CameraWord(state: CameraWord.idle) }, true, "Ready", "waiting")
shown(foot { $0.switchOn = false; $0.word = CameraWord(state: CameraWord.idle) }, true, "choose Ship Camera there", "off")
shown(foot { $0.word = CameraWord(state: CameraWord.off) }, false, "Turn on Use iPhone and iPad cameras", "the Mac's switch")
shown(foot { $0.word = CameraWord(state: CameraWord.notReady) }, false, "Set up Ship Camera", "not set up")
shown(foot { $0.word = CameraWord(state: CameraWord.unpaired) }, false, "Pair this iPhone", "not paired")
shown(foot { $0.word = CameraWord(state: CameraWord.another, device: "iPad") }, true, "off and on again", "another's")
shown(foot { $0.switchOn = false; $0.word = CameraWord(state: CameraWord.another, device: "iPad") }, true, "using iPad’s camera. Turn this on", "another's, off here")
shown(foot { $0.permission = .denied }, true, "allow it in Settings", "refused by iOS")
shown(foot({ _ in }, other: true), true, "other Ship window", "another window")
shown(foot { $0.busy = true }, true, "Another app or a call", "a call"); shown(foot { $0.hot = true }, true, "too hot", "heat"); shown(foot { $0.unavailable = true }, true, "no camera", "none")
check(P.Copy.using(app: "Zoom", microphone: true) == "Zoom is using the microphone and camera" && P.Copy.using(app: nil, microphone: false) == "An app on your Mac is using the camera", "the panel's line")

// MARK: Names
for (path, name) in [("/Applications/zoom.us.app/Contents/MacOS/zoom.us", "zoom.us"), ("/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper", "Google Chrome"),
                     ("/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.GPU.xpc/Contents/MacOS/com.apple.WebKit.GPU", "Safari"), ("/usr/libexec/avconferenced", "FaceTime"), ("/opt/homebrew/bin/ffmpeg", "ffmpeg"), ("", "An app")] {
    check(CameraAppName.of(path: path) == name, "\(name) (\(CameraAppName.of(path: path)))")
}

// MARK: Setup
typealias S = CameraSetup
check(S.state(installed: 1, bundled: nil, found: true) == .unavailable && S.state(installed: nil, bundled: 1, found: nil) == .missing && S.state(installed: 1, bundled: 1, found: false) == .waiting
      && S.state(installed: 1, bundled: 2, found: false) == .waiting && S.state(installed: 1, bundled: 2, found: true) == .old && S.state(installed: 1, bundled: 1, found: true) == .setUp && S.state(installed: 3, bundled: 2, found: true) == .setUp, "the states")
check(S.state(installed: 1, bundled: 1, found: nil) == .setUp && S.state(installed: 1, bundled: 2, found: nil) == .old, "nobody has looked: no alarm")
check(S.State.allCases.filter(S.ready) == [.old, .setUp], "it works in two of them")
check(S.State.allCases.allSatisfy { (S.Copy.button($0) == nil) == ($0 == .setUp || $0 == .unavailable) && (S.Copy.line($0) == nil) == ($0 == .setUp) }, "a line and a button for what is to do")
check(S.Copy.action(.waiting) == .allow && S.Copy.action(.missing) == .install && S.Copy.action(.old) == .install, "what the button does")
check(S.State.allCases.filter(S.Copy.removable) == [.waiting, .old, .setUp], "removable once it is there")
check(S.Copy.rowShown(switchOn: true, .missing) && !S.Copy.rowShown(switchOn: false, .missing) && S.Copy.rowShown(switchOn: false, .setUp) && !S.Copy.rowShown(switchOn: true, .unavailable), "its row in Permissions")
typealias A = CameraSetup.Answer
check(A.last("") == nil && A.last("asked\n") == .asked && A.last("asked\napproval\n") == .approval && A.last("asked\napproval\ndone\n") == .done && A.last("restart\n") == .restart && A.last("asked\nfailed 4 No such\n") == .failed("4 No such") && A.last("what\n") == nil, "macOS's answers")
check(S.Copy.failed(.install, detail: "Why.") == "Ship Camera wasn’t set up. Why." && S.Copy.failed(.remove, detail: nil) == "Ship Camera wasn’t removed." && S.Copy.failed(.install, detail: String(repeating: "x", count: 999)).count < 240, "a failure's words")
let words = S.State.allCases.flatMap { [S.Copy.line($0), S.Copy.button($0), S.Copy.rowButton($0)] }.compactMap { $0 } + [S.Copy.switchTitle, S.Copy.footnote, S.Copy.continuity, S.Copy.remove, S.Copy.rowTitle, S.Copy.rowExplanation, S.Copy.restart]
check(words.allSatisfy { !$0.contains("Sill") && !$0.contains("extension") }, "no hidden name shown")
check(S.version(at: "/nowhere") == nil, "no app there")
check(P.Copy.macOff(mac: "Studio").contains("Use iPhone and iPad cameras") && S.Copy.switchTitle.hasPrefix("Use iPhone and iPad cameras"), "both sides name the switch alike")

// MARK: The test hook
let v = CameraTestHook.variable
check(CameraTestHook.read(testHost: true, environment: [:]).line == nil && CameraTestHook.read(testHost: true, environment: [v: "/tmp/x"]).folder == "/tmp/x", "a test host's folder")
check(CameraTestHook.read(testHost: false, environment: [v: "/tmp/x"]).folder == nil && CameraTestHook.read(testHost: false, environment: [v: "/tmp/x"]).line != nil && CameraTestHook.read(testHost: true, environment: [v: "x"]).folder == nil, "never Ship's, never half a path")
print("camera-policy: \(passes) passed, \(fails) failed")
exit(fails == 0 ? 0 : 1)
