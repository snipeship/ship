#!/usr/bin/env python3
"""TEST ONLY: an iPhone's camera on the Mac against synthetic test hosts on loopback (docs/iphone-mic-camera-plan.md). Each case
starts .build/release/SillHost --synthetic --pairing as Scripts/mic-check/live.py does, with SILL_TEST_CAMERA (a folder in place
of Ship Camera: `app` says who watches, `shown.txt` what they saw), pairs Scripts/sillclient.py, and sends a moving pattern
through the app's own CameraEncoder and CameraLink (pattern.swift, in software). No camera, screen or hardware encoder.
The cases run side by side, under a minute in all. A verdict a rule; exits 1 on any FAIL.

    Scripts/camera-check/build.sh OUT/tools && python3 -I Scripts/camera-check/live.py OUT [none|live|heal|lock|unpaired|two|narrow|lossy]..."""
import importlib.util, json, os, re, statistics, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("mic_live", os.path.join(os.path.dirname(HERE), "mic-check", "live.py"))
L = importlib.util.module_from_spec(spec); spec.loader.exec_module(L)
verdict = L.verdict


class Phone:
    """A paired test client and its pattern: every kind 46 it hears, and the pictures it made."""
    def __init__(self, t, name, seconds, *args, identity=True, link=()):
        self.words, self.made = [], os.path.join(t.dir, name + ".made")
        flags = ["--tls", f"--identity={t.ident(name) if identity else os.path.join(t.dir, name)}"]
        self.pattern = subprocess.Popen([os.path.join(t.tools, "pattern"), self.made, *map(str, link)], stdin=subprocess.PIPE, text=True)
        self.c = subprocess.Popen([sys.executable, "-I", L.CLIENT, t.host.port, str(seconds), "none", "--camera", "--ping=0.5", f"--device={name}", *flags, *args],
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env={**os.environ, **L.BASE_ENV})
        self.log = open(os.path.join(t.dir, name + ".client.log"), "w")
        self.reader = threading.Thread(target=self._read, daemon=True); self.reader.start()

    def _read(self):
        for l in self.c.stdout:
            self.log.write(f"{time.time():.3f} {l}"); self.log.flush()
            if not l.startswith("CAMERA "): continue
            self.words.append((time.time(), json.loads(l[7:])))
            try: self.pattern.stdin.write(l[7:]); self.pattern.stdin.flush()
            except OSError: pass

    def states(self): return [w["state"] for _, w in self.words]
    def last(self): return self.words[-1][1] if self.words else {}
    def end(self):
        try: self.c.wait(40)
        except subprocess.TimeoutExpired: self.c.kill()
        self.reader.join(2)
        try: self.pattern.stdin.close(); self.pattern.wait(3)
        except (OSError, subprocess.TimeoutExpired): self.pattern.kill()

    def times(self):
        return {int(l.split()[0]) & 0xFFFF: float(l.split()[1]) for l in open(self.made) if l[0] not in "#!"}
    def seconds(self): return [l.split()[1:] for l in open(self.made) if l[0] == "#"]


class Test:
    def __init__(self, out, tools, label, env=None, camera=True):
        self.label, self.tools, self.dir = label, tools, os.path.join(out, label)
        os.makedirs(os.path.join(self.dir, "camera"))
        self.cam = os.path.join(self.dir, "camera"); self.watch("0")
        self.host = L.Host(self.dir, "host", sink=None, env={**({"SILL_TEST_CAMERA": self.cam} if camera else {}), **(env or {})})
        self.idents = {}
    def ident(self, name):
        if name not in self.idents: self.idents[name] = L.paired(self.host, self.dir, name)
        return self.idents[name]
    def watch(self, app):
        p = os.path.join(self.cam, "app"); open(p + ".new", "w").write(app); os.replace(p + ".new", p)
        return time.time()
    def shown(self):
        try: rows = [l.split() for l in open(os.path.join(self.cam, "shown.txt")) if l.endswith("\n")]
        except FileNotFoundError: return []
        return [(float(r[0]), r[1], r[2], int(r[3])) for r in rows if len(r) == 4]
    def say(self, ok, what): verdict(ok, f"{self.label}: {what}")


def delays(shown, phone):
    made = phone.times()
    return [t - made[n] for t, kind, _, n in shown if kind == "picture" and n in made]


OFFER = '--raw46={"on":true}@0.3'


def none(t):
    p = Phone(t, "phone", 3, OFFER); p.end()
    t.say(not p.words and p.c.returncode == 0, f"a host without Ship Camera never says a word of it ({p.states()})")


def live(t):
    p = Phone(t, "phone", 20, OFFER); time.sleep(2)
    t.say(p.states()[-1:] == ["idle"] and not t.shown(), f"offered, nobody watches: idle ({p.states()})")
    at = t.watch("Zoom"); time.sleep(6)
    seen = t.shown(); pictures = [s for s in seen if s[1] == "picture"]
    if not pictures: return t.say(False, f"no picture at all ({p.states()})")
    word = next((w for a, w in p.words if a > at and w["state"] == "wanted"), {})
    t.say(word.get("app") == "Zoom" and len(word["lane"]["key"]) == 44, "wanted, for Zoom, with a lane of its own")
    t.say(pictures[0][0] - at < 1.2, f"the first picture {pictures[0][0] - at:.2f} s after the app opened the camera (at most 1.2)")
    t.say(seen[0][1] == "still" and seen[0][0] - at < 0.6, "something to show before it")
    d = delays(pictures, p); late = [s for s in pictures if s[0] > at + 2]
    rate = (len(late) - 1) / (late[-1][0] - late[0][0])
    t.say(statistics.median(d) < 0.08, f"from made to shown: median {statistics.median(d) * 1000:.0f} ms, slowest 5% over {sorted(d)[len(d) * 95 // 100] * 1000:.0f} ms (at most 80)")
    # A phone's encoder takes 5 to 10 ms, this Mac's in software 30 to 60: what it had no time for is not the link's loss.
    s = p.seconds(); a, b = s[max(1, len(s) - 5)], s[-1]; made, skipped, slow = 30 * (s.index(b) - s.index(a)), int(b[3]) - int(a[3]), int(b[6]) - int(a[6])
    t.say(skipped <= made * 0.05 and rate > 0.93 * 30 * (1 - slow / made) - 2, f"{rate:.1f} pictures a second: of {made} made the link let {skipped} go, the software encoder {slow}")
    t.say(len({w["lane"]["id"] for _, w in p.words if w["state"] == "wanted"}) == 1 and p.states().count("wanted") >= 2, "one lane while it lasts, said again every 3 s")
    port = word["lane"]["port"]
    ls = subprocess.run(["lsof", "-nP", "-a", "-p", str(t.host.p.pid), "-iUDP"], capture_output=True, text=True).stdout
    t.say(re.search(rf"UDP 127\.0\.0\.1:{port}\b", ls) and "*:" not in ls, "it listens on the connection's own address alone")
    off = t.watch("0"); time.sleep(2.5)
    idle = next((a for a, w in p.words if a > off and w["state"] == "idle"), None)
    t.say(idle is not None and idle - off < 1.2, f"the app closed it: the phone hears it {idle and idle - off:.2f} s later (at most 1.2)")
    ls = subprocess.run(["lsof", "-nP", "-a", "-p", str(t.host.p.pid), "-iUDP"], capture_output=True, text=True).stdout
    t.say(str(port) not in ls, "and nothing listens any more")
    p.end()


def heal(t):
    p = Phone(t, "phone", 12, OFFER); time.sleep(1); t.watch("Zoom"); time.sleep(3)
    kids = lambda: subprocess.run(["pgrep", "-P", str(t.host.p.pid), "SillCameraFeeder"], capture_output=True, text=True).stdout.split()
    k = kids(); t.say(len(k) == 1, f"one feeder ({k})")
    # shown.txt begins anew with the next feeder
    os.kill(int(k[0]), 9); at = time.time(); time.sleep(3)
    back = next((s[0] for s in t.shown() if s[1] == "picture" and s[0] > at), None)
    t.say(back and back - at < 2, f"the feeder killed: a picture again {back and back - at:.2f} s later (at most 2)")
    k = kids(); os.kill(int(k[0]), 17); at = time.time()      # stopped, as if a call of macOS's hung
    for _ in range(80):
        time.sleep(0.1)
        if kids() and kids() != k: break
    t.say(kids() != k, f"a feeder that hangs is replaced ({time.time() - at:.1f} s)")
    p.end(); time.sleep(0.5)


def lock(t):
    f = os.path.join(t.dir, "locked")
    p = Phone(t, "phone", 15, OFFER); time.sleep(1); t.watch("Zoom"); time.sleep(3)
    t.say("wanted" in p.states(), "wanted before the lock")
    open(f, "w").write("1"); at = time.time(); time.sleep(3)
    n = len([s for s in t.shown() if s[1] == "picture" and s[0] > at + 1.5])
    t.say(p.last().get("state") == "idle" and n == 0, f"locked: the camera is let go, no picture after ({p.states()[-3:]}, {n})")
    os.remove(f); time.sleep(7.5)          # the host is sure of an unlock after five seconds
    t.say(p.last().get("state") == "wanted" and any(s[1] == "picture" and s[0] > at + 5 for s in t.shown()), "unlocked: back by itself")
    p.end()


def two(t):
    a = Phone(t, "one", 12, OFFER); time.sleep(0.5); t.ident("two"); t.watch("Zoom"); time.sleep(1.5)
    b = Phone(t, "two", 7, '--raw46={"on":true}@0.5', '--raw46={"on":true,"claim":true}@3'); time.sleep(2.5)
    t.say(a.last().get("state") == "wanted" and b.last().get("state") == "another" and b.last().get("device"), f"a second phone takes nothing by itself ({b.last()})")
    time.sleep(2.5)
    t.say(a.last().get("state") == "another" and b.last().get("state") == "wanted", "until its person turns it on there")
    b.end(); time.sleep(1.5)
    t.say(a.last().get("state") == "wanted", "and as it goes, the first has it again")
    a.end()


def unpaired(t):
    p = Phone(t, "stranger", 4, OFFER, "--pin=none", identity=False); t.watch("Zoom"); p.end()
    t.say(p.states() == ["unpaired"] and not [s for s in t.shown() if s[1] == "picture"], f"a device that is not paired is never asked ({p.states()})")


def poor(t, link, least, slowest):
    # `least` of 30 pictures a second, as a share of those the software encoder had time for.
    p = Phone(t, "phone", 17, OFFER, link=link); time.sleep(1); t.watch("Zoom"); time.sleep(14)
    seen = [s for s in t.shown() if s[1] == "picture"]
    late = [s for s in seen if s[0] > seen[-1][0] - 7] if seen else []
    if len(late) < 5: return t.say(False, f"hardly a picture over {link} ({len(seen)}) {p.seconds()[-2:]}")
    d = delays(late, p); rate = (len(late) - 1) / (late[-1][0] - late[0][0]); s = p.seconds()[-5:]
    slow = (int(s[-1][6]) - int(s[0][6])) / (30 * (len(s) - 1)); least = least * (1 - slow)
    t.say(rate > least and statistics.median(d) < slowest, f"{link[0]} Mbit/s, {link[1]} ms, {link[2]}% lost: {rate:.0f} pictures a second, median {statistics.median(d) * 1000:.0f} ms,"
          f" {statistics.mean(int(x[0]) for x in s):.0f} kbit/s sent (at least {least:.0f}: the software encoder had no time for {slow * 100:.0f}%; at most {slowest * 1000:.0f} ms)")
    gaps = [b[0] - a[0] for a, b in zip(late, late[1:])]
    t.say(max(gaps) < 1, f"the longest it stood still: {max(gaps):.2f} s (under 1)")
    p.end()


def narrow(t): poor(t, (1.0, 25, 0), 12, 0.2)
def lossy(t): poor(t, (12, 25, 2), 20, 0.2)


CASES = {"none": none, "live": live, "heal": heal, "lock": lock, "two": two, "unpaired": unpaired, "narrow": narrow, "lossy": lossy}


def run(out, tools, name):
    t = None
    try:
        t = Test(out, tools, name, camera=name != "none", env={"SILL_TEST_LOCKED_FILE": os.path.join(out, name, "locked"), "SILL_TEST_LOCK_IGNORE_MAC": "1",
                                                                **({"SILL_TEST_REQUIRE_PAIRING": "0"} if name == "unpaired" else {})})
        CASES[name](t)
    except BaseException as e: verdict(False, f"{name}: {type(e).__name__} {e}")
    finally:
        if t: t.host.stop()


if __name__ == "__main__":
    out = os.path.abspath(sys.argv[1]); names = sys.argv[2:] or list(CASES)
    tools = os.environ.get("CAMERA_TOOLS", os.path.join(out, "tools"))
    for i in range(0, len(names), 4):
        some = [threading.Thread(target=run, args=(out, tools, n)) for n in names[i:i + 4]]
        for s in some: s.start(); time.sleep(0.3)
        for s in some: s.join()
    bad = [w for ok, w in L.verdicts if not ok]
    print(f"{len(L.verdicts) - len(bad)} ok, {len(bad)} FAIL"); sys.exit(1 if bad else 0)
