"""Mutants of SillFeed (Sources/SillFeed/SillFeed.c): each changes it in one place, must compile with the check and make it
fail. The memory orders and the odd count of a cycle being written have none: an arm64 Mac seldom shows either missing.
usage: mutants.py ROOT"""
import os, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
ROOT = sys.argv[1]; HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(ROOT, "Sources/SillFeed/SillFeed.c")
MUTANTS = [
    ("the device's own count", "    if (!f->started) { f->started = true; f->zero = deviceSample; }\n", ""),
    ("a cycle left out ignored", "    int64_t at = llround(deviceSample - f->zero);", "    int64_t at = was; f->zero = deviceSample - (double)was;"),
    ("back with the device's count", "if (at < was || at - was > kRing)", "if (at - was > kRing)"),
    ("far ahead with the device's count", "if (at < was || at - was > kRing)", "if (at < was)"),
    ("the count begun again forgotten", "{ f->zero = deviceSample - (double)was; at = was; }", "{ at = was; }"),
    ("never cleared", "atomic_store_explicit(&f->ring[(s + kSillFeedAhead) % kRing], 0.f, memory_order_relaxed);", ";"),
    ("a left out cycle's places not cleared", "for (int64_t s = was; s < next; s++)", "for (int64_t s = at; s < next; s++)"),
    ("late sound written", "        if (s < next) { late++; continue; }\n", "        if (s < 0) continue;\n"),
    ("late sound not counted", "{ late++; continue; }", "{ continue; }"),
    ("written past the end", "        if (s >= end) break;\n", ""),
    ("the next cycle's sample said", "atomic_store_explicit(&f->sample, at,", "atomic_store_explicit(&f->sample, next,"),
    ("a reading before the first cycle", "        if (c == 0) return false;\n", ""),
    ("the first of a write lost", "    for (uint32_t i = 0; i < count; i++) {\n        const int64_t s", "    for (uint32_t i = 1; i < count; i++) {\n        const int64_t s"),
]
orig = open(SRC).read()
def run(m):
    name, old, new = m
    if orig.count(old) != 1: return False, f"{name}: NOT APPLIED (pattern found {orig.count(old)} times)"
    with tempfile.TemporaryDirectory() as t:
        src = os.path.join(t, "SillFeed.c"); open(src, "w").write(orig.replace(old, new, 1))
        exe = os.path.join(t, "check")
        c = subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-std=c11", "-O2", "-I", os.path.join(ROOT, "Sources/SillFeed/include"), f'-DSILL_FEED_SOURCE="{src}"',
                            os.path.join(HERE, "main.c"), "-framework", "CoreAudio", "-framework", "CoreFoundation", "-o", exe], capture_output=True, text=True)
        if c.returncode != 0: return False, f"{name}: did not compile\n{c.stderr[:300]}"
        try:
            r = subprocess.run([exe], capture_output=True, text=True, timeout=60)
        except subprocess.TimeoutExpired:
            return True, f"{name}: caught (timed out)"
        failed = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
        return (True, f"{name}: caught ({failed[0][:100] if failed else r.returncode})") if r.returncode else (False, f"{name}: NOT CAUGHT")
with ThreadPoolExecutor(6) as pool: results = list(pool.map(run, MUTANTS))
for _, line in results: print(line)
caught = sum(ok for ok, _ in results)
print(f"mutants caught: {caught} of {len(MUTANTS)}")
sys.exit(0 if caught == len(MUTANTS) else 1)
