"""Mutants of iOSClient/SettingsPane.swift (docs/settings-pane-plan.md): each changes it in one place and must
fail the check (main.swift), compiled with DuoPosture.swift as the check is. usage: mutants.py"""
import os, subprocess, sys
SP = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(SP, "..", "..", ".."))   # the repository
OUT = os.path.join(ROOT, ".build", "checks", "settings-pane")  # the mutants' sources and binaries
os.makedirs(OUT, exist_ok=True)
SRC = os.path.join(ROOT, "iOSClient/SettingsPane.swift")
DUO = os.path.join(ROOT, "iOSClient/DuoPosture.swift")
orig = open(SRC).read()
MUTANTS = {
    # The numbers.
    "M1 margins of 8": ("static let margin: CGFloat = 16", "static let margin: CGFloat = 8"),
    "M2 a column from 280": ("static let minColumn: CGFloat = 300", "static let minColumn: CGFloat = 280"),
    "M3 a column of any width": ("static let maxColumn: CGFloat = 600", "static let maxColumn: CGFloat = 6000"),
    "M4 pages of 150": ("static let minPage: CGFloat = 200", "static let minPage: CGFloat = 150"),
    "M5 Done under 44 pt": ("static let done: CGFloat = 44", "static let done: CGFloat = 40"),
    # The laptop pose.
    "M6 the laptop pose ignored": ("if let across = fold.horizontalBand, across", "if false, let across = fold.horizontalBand, across"),
    "M7 the lower page's least without the home indicator": ("H - across.maxY - max(0, bottomInset) >= SettingsPane.minPage {", "H - across.maxY >= SettingsPane.minPage {"),
    "M8 a fold with no room for the picture over it": ("across.minY >= SettingsPane.minPage,", "across.minY >= 0,"),
    "M9 the lower page's ground onto the fold": ("pane = CGRect(x: -L, y: across.maxY, width: W + L + T, height: H - across.maxY)",
                                                 "pane = CGRect(x: -L, y: across.minY, width: W + L + T, height: H - across.minY)"),
    "M10 the laptop pose's Settings over the picture": ("page = CGRect(x: 0, y: across.maxY, width: W, height: H - across.maxY)",
                                                        "page = CGRect(x: 0, y: 0, width: W, height: across.minY)"),
    # The book pose.
    "M11 the book pose ignored": ("} else if let b = fold.verticalBand", "} else if false, let b = fold.verticalBand"),
    "M12 the book pose's Settings over both pages": ("pane = CGRect(x: b.maxX, y: 0, width: W - b.maxX + T, height: H)", "pane = CGRect(x: -L, y: 0, width: W + L + T, height: H)"),
    "M13 the fold not mirrored right to left": ("rightToLeft ? CGRect(x: width - r.maxX, y: r.minY, width: r.width, height: r.height) : r", "r"),
    "M14 a narrow page kept to": ("W - b.maxX - 2 * m >= SettingsPane.minColumn {", "W - b.maxX >= SettingsPane.minColumn {"),
    "M15 the book page's ground short of its strip": ("width: W - b.maxX + T, height: H)", "width: W - b.maxX, height: H)"),
    # The whole screen.
    "M16 the ground short of the safe area beside the screen": ("pane = CGRect(x: -L, y: 0, width: W + L + T, height: H)", "pane = page"),
    "M17 the leading and trailing strips swapped": ("let L = max(0, leadingInset), T = max(0, trailingInset)", "let L = max(0, trailingInset), T = max(0, leadingInset)"),
    # The list or the bar.
    "M18 no list on a short pane": ("page.width >= SettingsPane.wide || page.height < SettingsPane.short, beside", "page.width >= SettingsPane.wide, beside"),
    "M19 no list on a wide pane": ("page.width >= SettingsPane.wide || page.height < SettingsPane.short, beside", "page.height < SettingsPane.short, beside"),
    "M20 a list with no room for the rows": (", beside >= SettingsPane.minColumn {", ", beside >= 200 {"),
    "M21 the list wherever it fits": ("if page.width >= SettingsPane.wide || page.height < SettingsPane.short, beside", "if beside"),
    "M22 the rows against the list": ("x: from + listWidth + SettingsPane.gap,", "x: from + listWidth,"),
    "M23 the rows under Done": ("- SettingsPane.gap - SettingsPane.gap - SettingsPane.done", "- SettingsPane.gap"),
    "M24 the list at the leading edge": ("let from = page.minX + m + (beside - width) / 2", "let from = page.minX + m"),
    "M25 the rows at the leading edge over the bar": ("x: page.minX + (page.width - width) / 2,", "x: page.minX + m,"),
    "M26 Done at the page's corner over the bar": ("(list == nil ? column.maxX : page.maxX - SettingsPane.margin)", "(page.maxX - SettingsPane.margin)"),
    # The foot.
    "M32 the home indicator forgotten": ("self.bottom = max(0, bottomInset)", "self.bottom = 0"),
    "M33 the bar in the home indicator's room": ("max(bottom, SettingsPane.footGap)", "SettingsPane.footGap"),
    "M34 the bar at the very foot without a home indicator": ("max(bottom, SettingsPane.footGap)", "bottom"),
    # The sections.
    "M35 Tailscale in every build": ("allCases.filter { $0 != .tailscale || tailscale }", "allCases"),
    "M36 the first title that passed is lit": ("shown.last { passed.contains($0) }", "shown.first { passed.contains($0) }"),
    "M37 the last section never lit at the end": ("if atEnd, let last = shown.last { return last }", ""),
    "M38 the sound before the picture": ("case mac, picture, sound,", "case mac, sound, picture,"),
    "M39 a long word in the bar": ('case .mac: return "Mac"\n', 'case .mac: return "This Mac"\n'),
    # Closing.
    "M27 the overlay puts the keyboard back":("var backToStream: Bool { self == .done || self == .harness }",
                                               "var backToStream: Bool { self == .done || self == .harness || self == .overlay }"),
    "M28 the harness's close keeps it down": ("var backToStream: Bool { self == .done || self == .harness }", "var backToStream: Bool { self == .done }"),
    "M29 the tour under the closing pane": ("var waitsForClose: Bool { self == .tour || self == .fullScreen }", "var waitsForClose: Bool { self == .fullScreen }"),
    "M30 the overlay waits": ("var waitsForClose: Bool { self == .tour || self == .fullScreen }",
                              "var waitsForClose: Bool { self == .tour || self == .fullScreen || self == .overlay }"),
    "M31 a slower close": ("static let closeSeconds: Double = 0.25", "static let closeSeconds: Double = 0.4"),
}
caught = 0
for name, (old, new) in MUTANTS.items():
    if orig.count(old) != 1:
        print(f"{name}: NOT APPLIED (pattern found {orig.count(old)} times)"); continue
    path = os.path.join(OUT, "mutant.swift")
    open(path, "w").write(orig.replace(old, new))
    b = subprocess.run(["swiftc", "-O", path, DUO, os.path.join(SP, "main.swift"), "-o", os.path.join(OUT, "mutant")],
                       capture_output=True, text=True)
    if b.returncode != 0:
        print(f"{name}: DOES NOT COMPILE\n{b.stderr[:600]}"); continue
    r = subprocess.run([os.path.join(OUT, "mutant")], capture_output=True, text=True, timeout=600)
    failed = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
    ok = r.returncode != 0
    caught += ok
    print(f"{'caught' if ok else 'MISSED'} {name}: {len(failed)} failing, e.g. {[f[:110] for f in failed[:2]]}")
print(f"{caught} of {len(MUTANTS)} mutants caught")
sys.exit(0 if caught == len(MUTANTS) else 1)
