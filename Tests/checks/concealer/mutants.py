"""One-line mutants of Concealer.swift; each must fail the check. usage: mutants.py WORKTREE"""
import os, subprocess, sys, tempfile
WT = sys.argv[1]
HERE = os.path.dirname(os.path.abspath(__file__))
SRC = open(os.path.join(WT, "Sources/SillAudio/Concealer.swift")).read()
MUTANTS = [
    ("the shortest period always", "if s > score { score = s; best = lag }", "if score == -.infinity { score = s; best = lag }"),
    ("never fades", "let gain = max(0, 1 - Float(made + i) / Float(longest))", "let gain: Float = 1"),
    ("each part starts the cycle again", "out[i] = cycle[(made + i) % cycle.count] * gain", "out[i] = cycle[i % cycle.count] * gain"),
    ("nothing blended", "for i in rest.indices { x[i] += rest[i] }", ""),
    ("a blend with no run", "guard made > 0 else { return }", ""),
    ("the run not faded under the packet", "AudioPlayout.fade(&rest, in: false, frames: rest.count)", ""),
    ("a new run where the last one ended", "        cycle = []\n        made = 0\n    }\n\n    /// The next", "        cycle = []\n    }\n\n    /// The next"),
]
caught = 0
for name, old, new in MUTANTS:
    with tempfile.TemporaryDirectory() as t:
        if SRC.count(old) != 1: print(f"{name}: NOT APPLIED ({SRC.count(old)})"); continue
        path = os.path.join(t, "Concealer.swift"); open(path, "w").write(SRC.replace(old, new))
        exe = os.path.join(t, "check")
        c = subprocess.run(["swiftc", "-O", os.path.join(WT, "Sources/SillAudio/AudioPlayout.swift"), path, os.path.join(HERE, "main.swift"), "-o", exe], capture_output=True, text=True)
        if c.returncode: print(f"{name}: DOES NOT COMPILE\n{c.stderr[:400]}"); continue
        r = subprocess.run([exe], capture_output=True, text=True)
        ok = r.returncode != 0; caught += ok
        print(f"{'caught' if ok else 'MISSED'} {name}")
print(f"{caught} of {len(MUTANTS)} mutants caught")
sys.exit(0 if caught == len(MUTANTS) else 1)
