"""H3 (docs/audio-plan.md §7.2, §11): each mutant changes Sources/SillAudio/AudioPlayout.swift in one place and must
fail the check (main.swift, with 1,000 random runs, which catch what the scenarios do not). The plan's
list first (the floor, the dedupe, the guard, the late test, the jump, the steps, the fades, the need
rising at once, the output latency in the need, the IO buffer in the late test, a segment's priming, a
packet after a gap, a hand-over's dedupe, a duplicate counted), then the rest of the rules.
usage: mutants.py"""
import os, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
SP = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(SP, "..", "..", ".."))   # the repository
OUT = os.path.join(ROOT, ".build", "checks", "audio-playout")
os.makedirs(OUT, exist_ok=True)
SRC = os.path.join(ROOT, "Sources/SillAudio/AudioPlayout.swift")
orig = open(SRC).read()
MUTANTS = {
    # The plan's.
    "M1 the floor the largest, not the smallest": (
        "var floor: Double? { buckets.isEmpty ? floorKept : buckets.map(\\.min).min() }",
        "var floor: Double? { buckets.isEmpty ? floorKept : buckets.map(\\.min).max() }"),
    "M2 no dedupe": ("        if recentSet.contains(key) {", "        if false {"),
    "M3 no guard": ("        return max(need(now: now), guardDelay)", "        return need(now: now)"),
    "M4 the late test's sign": ("            if time(ofSample: start) - now < ioBuffer + Self.margin {",
                                "            if time(ofSample: start) - now > ioBuffer + Self.margin {"),
    "M5 the jump at 400 ms": ("    public static let jumpOver = 0.040", "    public static let jumpOver = 0.400"),
    "M6 no step below": ("            if raw < floor - Self.stepBelow {", "            if false {"),
    "M7 no step above": ("            if raw - floor > max(Self.stepAbove, 2 * (rttMedian ?? 0)) {", "            if false {"),
    "M8 no fades": ("        guard n > 0 else { return }\n        for i in 0..<n {", "        guard n < 0 else { return }\n        for i in 0..<n {"),
    "M9 the need not rising at once (the cover waits for its second to end)": (
        "              let top = buckets.compactMap(\\.max).max() else { return start }",
        "              let top = buckets.dropLast().compactMap(\\.max).max() else { return start }"),
    "M10 the output latency left out of the need": (
        "cover(now: now) + Double(framesPerPacket) / Self.rate + ioBuffer + outputLatency + Self.margin",
        "cover(now: now) + Double(framesPerPacket) / Self.rate + ioBuffer + Self.margin"),
    "M11 the late test without the IO buffer": ("            if time(ofSample: start) - now < ioBuffer + Self.margin {",
                                                "            if time(ofSample: start) - now < Self.margin {"),
    "M12 a segment's first packet placed without its priming": (
        "stamp: stamp + Double(drop) / Self.rate, frames: kept,", "stamp: stamp, frames: kept,"),
    "M13 the packet after a seq gap played": ("        let continuous = !segmentStart && expectedSeq == seq",
                                              "        let continuous = !segmentStart"),
    "M14 a hand-over's format resetting the dedupe": (
        "           self.primingFrames == primingFrames { return false }",
        "           self.primingFrames == primingFrames { recentSet = []; recentKeys = []; recentNext = 0; return false }"),
    "M15 a duplicate counted before it is dropped": (
        "        let key = Int64(epoch & 0xFFFF) << 32 | Int64(seq)\n",
        "        record(raw: arrival - stamp, arrival: arrival)\n        let key = Int64(epoch & 0xFFFF) << 32 | Int64(seq)\n"),
    # The rest.
    "M16 the tail not faded when the next does not follow": (
        "        if let h = hand { out.schedules.append(h.tail(fadeOut: !p.contiguous,",
        "        if let h = hand { out.schedules.append(h.tail(fadeOut: false,"),
    "M17 no jump for a large error": ("            if ear >= picture, abs(decision.error) <= Self.jumpOver {",
                                      "            if ear >= picture {"),
    "M18 frames the wrong way": ("        } else if error > Self.correctFrom {\n            correcting = 1",
                                 "        } else if error > Self.correctFrom {\n            correcting = -1"),
    "M19 two frames a packet": ("? correction(decision.error) : 0", "? 2 * correction(decision.error) : 0"),
    "M20 the session's first 2 s counted in the cover": (
        "        guard let begun = sessionStart, arrival - begun >= Self.coverGrace else { return nil }",
        "        guard let begun = sessionStart, arrival - begun >= 0 else { return nil }"),
    "M21 the cover's start at home 20 ms": ("    public static let coverStartHome = 0.040", "    public static let coverStartHome = 0.020"),
    "M22 home's bounds away": ("        let bounds = away ? Self.coverAway : Self.coverHome", "        let bounds = Self.coverHome"),
    "M23 the tail's deadline without the IO buffer": ("        return time(ofSample: h.tailStart) - ioBuffer - Self.margin",
                                                      "        return time(ofSample: h.tailStart) - Self.margin"),
    "M24 the picture's lag without its refreshes": (
        "$0 - floor + Self.pictureRefreshes * refresh + Self.pictureExtra", "$0 - floor + Self.pictureExtra"),
    "M25 the frames' mean for their median": ("            raw = Self.median(sortedRaws)",
                                              "            raw = sortedRaws.reduce(0, +) / Double(sortedRaws.count)"),
    "M26 what waited for the engine never placed": ("        for a in list { out.add(place(a, now: now)) }",
                                                    "        for a in list { out.discards.append(a.id) }"),
    "M27 the step's threshold without the rtt": ("            if raw - floor > max(Self.stepAbove, 2 * (rttMedian ?? 0)) {",
                                                 "            if raw - floor > Self.stepAbove {"),
    "M28 a new segment decoded on the old state": ("            // Rule 9: a clean start.\n            plan.resetFirst = true",
                                                   "            // Rule 9: a clean start.\n            plan.resetFirst = false"),
    "M29 a join decoded without a reset": ("            plan.resetFirst = true\n            plan.dropFront = framesPerPacket",
                                           "            plan.resetFirst = false\n            plan.dropFront = framesPerPacket"),
    "M30 the floor's window 1 s": ("    public static let floorSeconds = 10", "    public static let floorSeconds = 1"),
    "M31 no body: the whole packet held": ("            guard bodyCount > 0 else { return nil }", "            guard bodyCount < 0 else { return nil }"),
    "M32 the hand's deadline from the packet's start (no headroom)": (
        "        return time(ofSample: h.tailStart) - ioBuffer - Self.margin",
        "        return time(ofSample: h.start) - ioBuffer - Self.margin"),
    "M33 the picture's window kept at a step": ("        above = nil\n        forgetMicrophone()\n        frameArrivals = []\n        frameRaws = []\n        frameHead = 0\n        sortedRaws = []\n        lastPictureRaw = nil\n        owe(.step)",
                                                "        above = nil\n        owe(.step)"),
    "M34 a jump drops even within half a packet": ("                if jumpOwed, chain - start > Double(framesPerPacket) / 2 {",
                                                   "                if jumpOwed {"),
    "M35 a jump owed forgotten after a late packet": (
        "            jumpOwed = false\n            correcting = 0\n            let ear = time(ofSample: start) + outputLatency",
        "            correcting = 0\n            let ear = time(ofSample: start) + outputLatency"),
    "M36 a step's second without a count": ("                if arrival - run.since >= 1, run.count >= Self.stepPackets {",
                                            "                if arrival - run.since >= 0.2 {"),
    "M37 a packet past the hand's deadline follows it (the timer's turn not given first)": (
        "        out.add(tick(now: now))\n", ""),
    "M38 a packet that waited behind the engine counted when the playout took it": (
        "        let arrival = came ?? now\n", "        let arrival = now\n"),
    # The microphone's mode (docs/iphone-mic-camera-plan.md: rules 14 to 16).
    "M39 the microphone's cover the largest": ("public static let coveredShare = 0.98", "public static let coveredShare = 1.0"),
    "M40 the microphone's cover the median": ("public static let coveredShare = 0.98", "public static let coveredShare = 0.5"),
    "M41 frames taken in the microphone's mode": ("        guard mode == .sound else { return }\n", ""),
    "M42 the picture's guard in the microphone's mode": (
        "let guardDelay = mode == .sound ? lag.map { $0 + 1 / streamFPS } ?? -.infinity : -.infinity",
        "let guardDelay = lag.map { $0 + 1 / streamFPS } ?? -.infinity"),
    "M43 stale sound decoded": ("if mode == .microphone, let floor, arrival - stamp - floor > Self.staleAfter {", "if false, let floor, arrival - stamp - floor > Self.staleAfter {"),
    "M44 stale sound in the cover": ("        if let staleAt, arrival - staleAt < Self.staleSettles { return }\n", ""),
    "M54 what came with stale sound in the cover": ("public static let staleSettles = 0.5", "public static let staleSettles = 0.0"),
    "M55 one frame a packet however far behind": ("public static let hurryLimit = 4", "public static let hurryLimit = 1"),
    "M56 the Mac's sound hurried": ("if mode == .microphone, correcting < 0 {", "if correcting < 0 {"),
    "M57 four frames in one place": ("            let from = half + length * k / count\n", "            let from = half\n"),
    "M45 the Mac's sound concealed": ("guard mode == .microphone, !jumpOwed, let h = hand else { return false }", "guard !jumpOwed, let h = hand else { return false }"),
    "M46 four concealed in a row": ("return h.packet.concealed < Self.concealedLimit", "return h.packet.concealed <= Self.concealedLimit"),
    "M47 nothing concealed at the deadline": ("if mayConceal { out.add(conceal()) } else {", "if false { out.add(conceal()) } else {"),
    "M48 a gap in the seqs not filled": ("for _ in 0..<missing { out.add(conceal()) }", "for _ in 0..<0 { out.add(conceal()) }"),
    "M49 no blend after a run": ("let blends = h.packet.concealed > 0", "let blends = false"),
    "M50 a packet whose place was filled dropped": (
        "            let blends = h.packet.concealed > 0\n",
        "            if a.seq != h.packet.seq &+ 1 { second.late += 1; out.discards.append(a.id); return out }\n            let blends = h.packet.concealed > 0\n"),
    "M52 the microphone's window never forgets": (
        "while micHead < micRaws.count, micRaws[micHead].arrival <= arrival - Double(Self.floorSeconds) {", "while false {"),
    "M53 the cover said from the first packet": ("public static let coverPackets = 100", "public static let coverPackets = 1"),
}
only = os.environ.get("ONLY")   # ONLY=M4: the mutants whose name has it, while working on them
if only: MUTANTS = {k: v for k, v in MUTANTS.items() if re.search(only, k)}


def judge(item):
    """One mutant, compiled and run in a folder of its own: (caught, its line)."""
    name, (old, new) = item
    if orig.count(old) != 1:
        return False, f"{name}: NOT APPLIED (pattern found {orig.count(old)} times)"
    with tempfile.TemporaryDirectory(dir=OUT) as t:
        path, exe = os.path.join(t, "AudioPlayout.swift"), os.path.join(t, "mutant")
        open(path, "w").write(orig.replace(old, new))
        b = subprocess.run(["swiftc", "-O", path, os.path.join(SP, "main.swift"), "-o", exe], capture_output=True, text=True)
        if b.returncode != 0:
            return False, f"{name}: DOES NOT COMPILE\n{b.stderr[:600]}"
        try:
            r = subprocess.run([exe, "1000"], capture_output=True, text=True, timeout=600)
            out, code = r.stdout, r.returncode
        except subprocess.TimeoutExpired:
            out, code = "FAIL (timed out)", 1
    failed = [l[5:] for l in out.splitlines() if l.startswith("FAIL")]
    return code != 0, f"{'caught' if code else 'MISSED'} {name}: {len(failed)} failing, e.g. {[f[:110] for f in failed[:2]]}"


caught = 0
with ThreadPoolExecutor(8) as pool:   # eight at a time
    for ok, line in pool.map(judge, MUTANTS.items()):
        caught += ok
        print(line)
print(f"{caught} of {len(MUTANTS)} mutants caught")
sys.exit(0 if caught == len(MUTANTS) else 1)
