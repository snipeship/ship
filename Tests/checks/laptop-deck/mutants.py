"""Mutants of LaptopDeckLayout.swift and LaptopDeckKeys.swift (iOSClient): each changes one of them in one place and must
make the check (main.swift) fail. usage: mutants.py REPO"""
import concurrent.futures, os, subprocess, sys
SP = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(SP, "..", "..", ".."))
OUT = os.path.join(ROOT, ".build", "checks", "laptop-deck")
os.makedirs(OUT, exist_ok=True)
L, K = "LaptopDeckLayout.swift", "LaptopDeckKeys.swift"
MUTANTS = [
    ("L1 the caps drift off the margin", L, "Self.side + at * unit)", "Self.side + 1 + at * unit)"),
    ("L2 the gap grows across the row", L, "(at + slot.width) * unit) - Self.gap", "(at + slot.width) * unit) - Self.gap - at / 10"),
    ("L3 off the pixels", L, "(v * scale).rounded() / scale }", "v }"),
    ("L4 a dead gap between cells", L, "left - Self.gap / 2", "left"),
    ("L5 the edge keys stop at their caps", L, "at >= Self.units - 0.001 ? size.width :", "at >= Self.units + 1 ? size.width :"),
    ("L6 dead ground over the number row", L, "index == 0 ? 0 : y - Self.gap / 2", "y - Self.gap / 2"),
    ("L7 the shift key keeps the up arrow's reach", L, "return caps.last {", "return caps.first {"),
    ("L8 the left arrow only where it is drawn", L, "caps.append(Cap(key: slot.keys[0], rect: drawn, cell: cell))", "caps.append(Cap(key: slot.keys[0], rect: drawn, cell: drawn))"),
    ("L9 the trackpad under the home indicator", L, "static let bottom: CGFloat = 21", "static let bottom: CGFloat = 8"),
    ("L10 the trackpad off centre", L, "x: snap((size.width - width) / 2), y: padTop", "x: snap((size.width - width) / 2) + 6, y: padTop"),
    ("L11 a button on the trackpad", L, "snap((Self.side + pad.minX) / 2 - s / 2)", "snap(pad.minX - s / 2)"),
    ("L20 the camera's button at the trackpad", L, "size.width - 2 * rest", "size.width"),
    ("L21 the camera's button on the keyboard's", L, "+ s / 2 + gap)", "- s / 2 + gap)"),
    ("L12 rows under 38 pt", L, "max(38, 38 +", "max(30, 30 +"),
    ("L13 rows over 46 pt", L, "min(46, max", "min(60, max"),
    ("L14 no slack for a rolling finger", L, "static let slack: CGFloat = 12", "static let slack: CGFloat = 2"),
    ("L15 the up arrow's sliver", L, "static let bottomRowExtra: CGFloat = 5", "static let bottomRowExtra: CGFloat = -4"),
    ("L16 F1 is F2", L, "fn: (0x3A + UInt16(i)", "fn: (0x3B + UInt16(i)"),
    ("L17 the digits one off", L, "0x1E + UInt16(i)", "0x1F + UInt16(i)"),
    ("L18 the right shift is the left", L, 'DeckKey(id: "rshift", usage: 0xE5', 'DeckKey(id: "rshift", usage: 0xE1'),
    ("L19 the pointer runs down faster", L, "trackpad.width / 1.6", "trackpad.height"),
    ("K1 a held modifier waits for the timer", K, "out += holdModifiers { _ in true }", "out += holdModifiers { _ in false }"),
    ("K2 a hold latches as well", K, "fingers[finger]?.used = true\n", "\n"),
    ("K3 a tap goes to the Mac at once", K, "static let holdDelay = 0.2", "static let holdDelay = 0.02"),
    ("K4 a second finger presses the key again", K, "guard !twice else { return out }", ""),
    ("K5 the latch is not spent", K, "latched = ModifierLock.spent(locked: locked)\n            fnLatched", "fnLatched"),
    ("K6 fn is not spent", K, "fnLatched = fnLocked", ""),
    ("K7 the latched shift rides the next key too", K, "out += letGoOfBorrowed { flag in !wanted.contains(flag) }", ""),
    ("K8 a latched modifier stays down", K, "if borrower == finger { out += letGoOfBorrowed { _ in true } }", ""),
    ("K9 the first of two rolled keys takes the modifier with it", K, "if borrower == finger {", "if true {"),
    ("K10 a cancelled tap latches", K, "!press.used, !cancelled, time", "!press.used, time"),
    ("K11 a long press latches", K, ", time - press.since < Self.holdDelay {", " {"),
    ("K12 caps lock capitals nothing", K, "macFlags.union(capsLock ? .capsLock : [])", "macFlags"),
    ("K13 releaseAll forgets the modifiers", K, "while let usage = macModifiers.last { out.append(modifierUp(usage)) }", "macModifiers = []"),
    ("K14 releaseAll forgets the keys", K, "while let usage = macKeys.popLast() {", "while false, let usage = macKeys.popLast() {"),
    ("K15 a latch outlives releaseAll", K, "(latched, locked, fnLatched, fnLocked, lastTap) = ([], [], false, false, nil)", ""),
    ("K16 a key up with its old flags", K, "out.append(.key(hidUsage: usage, down: false, modifiers: macFlags.rawValue))\n            if borrower", "out.append(.key(hidUsage: usage, down: false, modifiers: 0))\n            if borrower"),
    ("K17 the trackpad lets go of a held modifier", K, "if !macModifiers.contains(usage) {", "if true {"),
    ("K18 the trackpad's keys forget what is held", K, "modifiers: modifiers | macFlags.rawValue", "modifiers: modifiers"),
    ("K27 a quick click goes without its modifier", K, "Self.starts(event) ? holdModifiers { _ in true } : []", "[InputEvent]()"),
    ("K28 a move puts the modifier down", K, "return action == .leftDown || action == .rightDown", "return true"),
    ("K29 a click right after a key", K, "$0 >= began - Self.typingPause", "$0 >= began + 9"),
    ("K30 no click for long after a key", K, "static let typingPause = 0.25", "static let typingPause = 2.5"),
    ("K19 two taps any time apart lock", K, "time - $0.at <= Self.doubleTap", "time - $0.at <= 100"),
    ("K20 two taps never lock", K, "static let doubleTap = 0.4", "static let doubleTap = 0.0"),
    ("K21 a finger that slid off lifts the key again", K, "gone.gone = true\n        gone.sent = nil\n", "gone.gone = false\n"),
    ("K22 fn on the wire", K, "fnActive ? key.fnUsage ?? key.usage : key.usage", "key.usage"),
    ("K23 a key between two taps still locks", K, "            lastTap = nil\n            typedAt", "            typedAt"),
    ("K24 a latched modifier's key goes down twice", K, "if borrowed.contains(press.key.usage) {", "if false {"),
    ("K25 a finger landing twice keeps the first key down", K, "var out = up(finger, at: time, cancelled: true)", "var out: [InputEvent] = []"),
    ("K26 locked without being latched", K, "self.locked = locked.intersection(latched)", "self.locked = locked"),
]

def run(item):
    n, (what, name, old, new) = item
    text = open(os.path.join(ROOT, "iOSClient", name)).read()
    if text.count(old) != 1: return what, f"NOT APPLIED (pattern found {text.count(old)} times)"
    path, binary = os.path.join(OUT, f"mutant{n}.swift"), os.path.join(OUT, f"mutant{n}")
    open(path, "w").write(text.replace(old, new))
    if os.path.exists(binary): os.remove(binary)
    subprocess.run([os.path.join(SP, "build.sh"), ROOT, binary, f"{name}={path}"], capture_output=True)
    if not os.path.exists(binary): return what, "DID NOT COMPILE"
    try: status = subprocess.run([binary], capture_output=True, timeout=120).returncode
    except subprocess.TimeoutExpired: status = 1
    os.remove(binary)
    return what, "caught" if status else "SURVIVED"

# The files as they are must pass, or every mutant would count as caught.
clean = os.path.join(OUT, "unchanged")
subprocess.run([os.path.join(SP, "build.sh"), ROOT, clean], capture_output=True)
if not os.path.exists(clean) or subprocess.run([clean], capture_output=True).returncode:
    sys.exit("the check fails on the files as they are; 0 of 1 mutants caught")

caught = 0
with concurrent.futures.ThreadPoolExecutor(4) as pool:
    for what, verdict in pool.map(run, enumerate(MUTANTS)):
        caught += verdict == "caught"
        print(f"{verdict:14} {what}")
print(f"{caught} of {len(MUTANTS)} mutants caught")
sys.exit(0 if caught == len(MUTANTS) else 1)
