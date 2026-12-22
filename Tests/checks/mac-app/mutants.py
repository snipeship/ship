"""One-line mutants of the Mac app's pure files, DisconnectNotice.swift among them: each changes one place, is
compiled with the check by build.sh and must make it fail. usage: mutants.py ROOT"""
import os, subprocess, sys, tempfile
ROOT = sys.argv[1]; HERE = os.path.dirname(os.path.abspath(__file__))
M = "Sources/SillMenuBar/"
MUTANTS = [
    ("the firewall before a failed listener", M + "MacState.swift", "        if let failure = f.failure { return .failed(failure) }\n        if let firewall = f.firewall { return .firewall(firewall) }\n", "        if let firewall = f.firewall { return .firewall(firewall) }\n        if let failure = f.failure { return .failed(failure) }\n"),
    ("the switch unread", M + "MacState.swift", "        guard f.on else { return .off }\n", ""),
    ("no Tailscale a fault", M + "MacState.swift", "case .starting, .off, .noTailscale, .opening: return true", "case .starting, .off, .opening: return true\n        case .noTailscale: return false"),
    ("a broken Mac's line no warning", M + "MacState.swift", "detail: f.reach.title, symbol: \"exclamationmark.triangle\", needsPerson: true)", "detail: f.reach.title, symbol: \"exclamationmark.triangle\")"),
    ("the switch hides a session", M + "MacState.swift", "if !f.devices.isEmpty { return connected(f) }", "if !f.devices.isEmpty, f.reach != .off { return connected(f) }"),
    ("what is shown unsaid", M + "MacState.swift", "who + (what.map { \", showing \\($0)\" } ?? \"\")", "who"),
    ("the model in a name", M + "MacState.swift", "return name.isEmpty ? device : name", "return device"),
    ("two iPads read the same", M + "MacState.swift", ".count > 1 ? name : short", ".count > 1 ? short : short"),
    ("a given name called yours", M + "MacState.swift", "return names.count == 1 ? name : unknown }", "return \"your \" + name }"),
    ("the glyph quiet while something is broken", M + "MacState.swift", "if needsPerson || reach.isBroken { return .attention }", "if needsPerson { return .attention }"),
    ("a session wins over what needs the person", M + "MacState.swift", "        if needsPerson || reach.isBroken { return .attention }\n        if devices > 0 { return .connected }\n", "        if devices > 0 { return .connected }\n        if needsPerson || reach.isBroken { return .attention }\n"),
    ("a week ago by its weekday", M + "LastSeen.swift", "case 2..<7:", "case 2...7:"),
    ("yesterday by the hours, not the day", M + "LastSeen.swift", "from: calendar.startOfDay(for: seen), to: calendar.startOfDay(for: now)", "from: seen, to: now"),
    ("last year without its year", M + "LastSeen.swift", "{ style = style.year() }", "{}"),
    ("welcome for a Mac that is set up", M + "WelcomeRule.swift", "if !seen, !dismissed, !(permissions && paired)", "if !seen, !dismissed"),
    ("welcome every time", M + "WelcomeRule.swift", "if !seen, !dismissed,", "if !dismissed,"),
    ("welcome on a test host", M + "WelcomeRule.swift", "guard !synthetic else { return .nothing }", ""),
    ("the saved Displays tab forgotten", M + "SettingsTab.swift", "case \"virtualDisplay\": self = .streaming\n", ""),
    ("the saved Remote Access tab elsewhere", M + "SettingsTab.swift", "case \"remoteAccess\": self = .devices", "case \"remoteAccess\": self = .privacy"),
    ("no away bitrate reads as 0", M + "SavedAway.swift", "defaults.object(forKey: bitrateKey) == nil ? nil : defaults.integer(forKey: bitrateKey)", "defaults.integer(forKey: bitrateKey)"),
    ("an away bitrate given up is saved as 0", M + "SavedAway.swift", "else { defaults.removeObject(forKey: bitrateKey) }", "else { defaults.set(0, forKey: bitrateKey) }"),
    ("another key for the away scale", M + "SavedAway.swift", "captureScaleKey = \"awayCaptureScale\"", "captureScaleKey = \"awayScale\""),
    ("Disconnect tells the device to come back", "Sources/SillHost/DisconnectNotice.swift", "reconnect: false", "reconnect: true"),
    ("Disconnect sent as quit", "Sources/SillHost/DisconnectNotice.swift", "static let disconnected = \"disconnected\"", "static let disconnected = \"quit\""),
]
caught = 0
for name, rel, old, new in MUTANTS:
    src = open(os.path.join(ROOT, rel)).read()
    if src.count(old) != 1:
        print(f"{name}: NOT APPLIED (pattern found {src.count(old)} times)"); continue
    with tempfile.TemporaryDirectory() as t:
        file = os.path.basename(rel)
        mutant = os.path.join(t, file); open(mutant, "w").write(src.replace(old, new, 1))
        exe = os.path.join(t, "c")
        subprocess.run([os.path.join(HERE, "build.sh"), ROOT, exe, f"{file}={mutant}"], capture_output=True, text=True)
        if not os.path.exists(exe): print(f"{name}: did not compile"); continue
        r = subprocess.run([exe], capture_output=True, text=True, timeout=300)
        failed = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
        if r.returncode != 0:
            caught += 1
            print(f"{name}: caught ({failed[0][:90] if failed else f'exit status {r.returncode}'})")
        else:
            print(f"{name}: NOT CAUGHT")
print(f"mutants caught: {caught} of {len(MUTANTS)}")
sys.exit(0 if caught == len(MUTANTS) else 1)
