"""Mutants of the app icon choice: one-line changes of AppIconChoice.swift (iOSClient), each compiled with the
check (main.swift), and changes of the wiring the check reads (the project's icon settings, the documents, the
previews, Ship for Mac's icon) made in a copy of those files, which the unchanged check is pointed at. Every one
must make the check fail. usage: mutants.py"""
import os, shutil, subprocess, sys, tempfile
SP = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(SP, "..", "..", ".."))   # the repository
OUT = os.path.join(ROOT, ".build", "checks", "app-icon")
os.makedirs(OUT, exist_ok=True)
SRC = os.path.join(ROOT, "iOSClient/AppIconChoice.swift")
orig = open(SRC).read()

ALTERNATE = "var alternateIconName: String? { self == Self.standard ? nil : iconName }"
SOURCE = [
    # The choices.
    ("C1 a new install shows Midnight", "static let standard = AppIconChoice.original", "static let standard = AppIconChoice.midnight"),
    ("C2 Midnight first in Settings", "    case original\n    case midnight\n", "    case midnight\n    case original\n"),
    ("C3 the porthole's document under another name", 'case .original: return "AppIcon"', 'case .original: return "AppIconPorthole"'),
    ("C4 Midnight's name misspelt (setAlternateIconName would fail)", 'case .midnight: return "AppIconMidnight"', 'case .midnight: return "AppIconmidnight"'),
    ("C5 the porthole asked for by name, not as the primary", ALTERNATE, "var alternateIconName: String? { iconName }"),
    ("C6 the alternates asked for as the primary", ALTERNATE, "var alternateIconName: String? { self != Self.standard ? nil : iconName }"),
    ("C7 the previews under another name", 'var previewImageName: String { iconName + "Preview" }', 'var previewImageName: String { "Preview" + iconName }'),
    ("C8 one id for every choice", "    var id: String { rawValue }\n\n    /// What a new install shows", '    var id: String { "icon" }\n\n    /// What a new install shows'),
    ("C9 Red Sky's name misspelt", 'case .redSky: return "AppIconRedSky"', 'case .redSky: return "AppIconRedsky"'),
    ("C10 the fog before the lagoon in Settings", "    case lagoon\n    case fog\n", "    case fog\n    case lagoon\n"),
    ("C11 the fog under the lagoon's name", 'case .fog: return "AppIconFog"', 'case .fog: return "AppIconLagoon"'),
    ("C12 the lighthouse's name the lagoon's but for its case (one folder on a Mac's disk)", 'case .lighthouse: return "AppIconLighthouse"',
     'case .lighthouse: return "AppIconlagoon"'),
    # The words.
    ("W1 Open Sea called Default", 'case .original: return "Open Sea"', 'case .original: return "Default"'),
    ("W2 the fog by another name than its theme's", 'case .fog: return "Harbor Fog"', 'case .fog: return "Harbour Fog"'),
    ("W3 two icons called Midnight", 'case .violetHour: return "Violet Hour"', 'case .violetHour: return "Midnight"'),
    ("W4 VoiceOver without \"icon\"", 'var spoken: String { "\\(title) icon" }', "var spoken: String { title }"),
    ("W5 the hints the wrong way round", 'selected ? "Ship’s icon now." : "Changes Ship’s icon on the Home Screen to this one."',
     'selected ? "Changes Ship’s icon on the Home Screen to this one." : "Ship’s icon now."'),
    ("W6 the refusal silent", 'static let failed = "Ship’s icon didn’t change. Try again in a moment."', 'static let failed = ""'),
    ("W7 a straight apostrophe in the refusal", "Ship’s icon didn’t change.", "Ship's icon didn’t change."),
    # Which icon shows.
    ("S1 no name reads as Midnight", "guard let name else { return standard }", "guard let name else { return .midnight }"),
    ("S2 an unknown name reads as Midnight", "return allCases.first { $0.alternateIconName == name } ?? standard",
     "return allCases.first { $0.alternateIconName == name } ?? .midnight"),
    ("S3 a name matched without its case", "return allCases.first { $0.alternateIconName == name } ?? standard",
     "return allCases.first { $0.alternateIconName?.lowercased() == name.lowercased() } ?? standard"),
    ("S4 a name matched by its start (AppIconMidnight2 read as AppIconMidnight)", "return allCases.first { $0.alternateIconName == name } ?? standard",
     "return allCases.first { $0.alternateIconName.map { name.hasPrefix($0) } ?? false } ?? standard"),
    ("S5 a name matched with its white space trimmed", "return allCases.first { $0.alternateIconName == name } ?? standard",
     "return allCases.first { $0.alternateIconName == name.trimmingCharacters(in: .whitespacesAndNewlines) } ?? standard"),
    # What a tap asks.
    ("R1 judged against the choice it reads as (Open Sea never clears an unknown name)",
     "choice.alternateIconName == name ? .none : .set(choice.alternateIconName)",
     "choice == current(alternateIconName: name) ? .none : .set(choice.alternateIconName)"),
    ("R2 always asks (an alert for the icon already set)", "choice.alternateIconName == name ? .none : .set(choice.alternateIconName)",
     ".set(choice.alternateIconName)"),
    ("R3 asks for the name already set", "choice.alternateIconName == name ? .none : .set(choice.alternateIconName)",
     "choice.alternateIconName == name ? .none : .set(name)"),
    ("R4 never asks", "choice.alternateIconName == name ? .none : .set(choice.alternateIconName)", ".none"),
    # Whether the group shows.
    ("O1 shown where iOS cannot change the icon", "supportsAlternateIcons && allCases.count > 1", "allCases.count > 1"),
    ("O2 never shown", "supportsAlternateIcons && allCases.count > 1", "supportsAlternateIcons && allCases.count > allCases.count"),
]

PBX = "iOSClient/Sill.xcodeproj/project.pbxproj"
ALTS = ('ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "AppIconMidnight AppIconNorthernLights AppIconRedSky AppIconLagoon AppIconFog '
        'AppIconVioletHour AppIconLighthouse";')
XC = "iOSClient/Assets.xcassets"
def line(text):        # the project's one line that holds this
    found = [l for l in open(os.path.join(ROOT, PBX)).read().split("\n") if text in l]
    return (found[0] + "\n") if len(found) == 1 else "no single line holds " + text
# Changes of the wiring: (name, file, old, new, found) for a text change, `old` found that many times in the file and
# the first replaced (every one when found is negative: -n for n found); (name, path, None, None, 0) removes the
# file or folder; (name, path, "", text, None) writes a new file; (name, path, offset, value, "byte") sets one byte.
WIRING = [
    ("P1 the first configuration without the alternates", PBX, "\t\t\t\t" + ALTS + "\n", "", 2),
    ("P2 neither configuration with the alternates", PBX, "\t\t\t\t" + ALTS + "\n", "", -2),
    ("P3 an alternate the choices do not have", PBX, ALTS, ALTS.replace('Lighthouse";', 'Lighthouse AppIconPride";'), 2),
    ("P4 every icon set included instead", PBX, "\t\t\t\t" + ALTS + "\n", "\t\t\t\tASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES;\n", -2),
    ("P5 another primary icon", PBX, "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;", "ASSETCATALOG_COMPILER_APPICON_NAME = AppIconMidnight;", 2),
    ("P6 Midnight's document not a resource", PBX, line("/* AppIconMidnight.icon in Resources */,"), "", 1),
    ("P7 the porthole's document a plain folder", PBX, "lastKnownFileType = folder.iconcomposer.icon; name = AppIcon.icon;",
     "lastKnownFileType = folder; name = AppIcon.icon;", 1),
    ("P8 Midnight's document at another path", PBX, "path = ../Packaging/AppIconMidnight.icon;", "path = ../design/AppIconMidnight.icon;", 1),
    ("P9 the lagoon left out of the alternates", PBX, ALTS, ALTS.replace(" AppIconLagoon", ""), -2),
    ("P10 the fog before the lagoon in the project", PBX, ALTS, ALTS.replace("AppIconLagoon AppIconFog", "AppIconFog AppIconLagoon"), -2),
    ("P11 the lighthouse's document not in the project", PBX, line("/* AppIconLighthouse.icon */ = {isa = PBXFileReference;"), "", 1),
    ("D1 a layer of the porthole missing", "Packaging/AppIcon.icon/Assets/rim.svg", None, None, 0),
    ("D2 a layer of Midnight's missing", "Packaging/AppIconMidnight.icon/Assets/sun.svg", None, None, 0),
    ("D3 the fog's document without its icon.json", "Packaging/AppIconFog.icon/icon.json", None, None, 0),
    ("D4 Red Sky's icon.json not JSON", "Packaging/AppIconRedSky.icon/icon.json", '"groups": [', '"groups": [[', 1),
    ("D5 a layer naming no picture", "Packaging/AppIconRedSky.icon/icon.json", '"image-name": "sky.svg"', '"picture": "sky.svg"', 1),
    ("D6 a document no choice names, left in Packaging", "Packaging/AppIconClassic.icon/icon.json", "", '{"groups":[]}', None),
    ("D7 the lagoon's document missing", "Packaging/AppIconLagoon.icon", None, None, 0),
    ("A1 the old icon set back beside the document", XC + "/AppIcon.appiconset/Contents.json", "", '{"images":[]}', None),
    ("A2 Midnight's preview missing", XC + "/AppIconMidnightPreview.imageset", None, None, 0),
    ("A3 the porthole's preview naming a picture that is not there", XC + "/AppIconPreview.imageset/Contents.json",
     '"filename" : "AppIconPreview.png"', '"filename" : "AppIconPreview@3x.png"', 1),
    ("A4 a preview at 16 bits a channel (twice the bytes)", XC + "/AppIconPreview.imageset/AppIconPreview.png", 24, 16, "byte"),
    ("A5 a preview 1056 pixels wide", XC + "/AppIconFogPreview.imageset/AppIconFogPreview.png", 18, 4, "byte"),
    ("A6 a preview of an icon no choice names", XC + "/AppIconClassicPreview.imageset/Contents.json", "", '{"images":[]}', None),
    ("M1 Ship for Mac's icon another", "Packaging/Info.plist", "<key>CFBundleIconName</key>\n\t<string>AppIcon</string>",
     "<key>CFBundleIconName</key>\n\t<string>AppIconMidnight</string>", 1),
    ("M2 make-app.sh compiling Midnight's for Ship for Mac", "Scripts/make-app.sh", 'doc="$PWD/Packaging/AppIcon.icon"',
     'doc="$PWD/Packaging/AppIconMidnight.icon"', 1),
]
# What the check reads, copied for the wiring's mutants: the project, every document in Packaging, the asset
# catalog, Ship for Mac's Info.plist and make-app.sh.
READS = ([PBX] + sorted("Packaging/" + d for d in os.listdir(os.path.join(ROOT, "Packaging")) if d.endswith(".icon"))
         + [XC, "Packaging/Info.plist", "Scripts/make-app.sh", "iOSClient/SeaThemes.swift"])

caught = 0
total = len(SOURCE) + len(WIRING)
exe = os.path.join(OUT, "check")
c = subprocess.run(["swiftc", "-O", SRC, os.path.join(SP, "main.swift"), "-o", exe], capture_output=True, text=True)
if c.returncode != 0:
    print(f"the check does not compile: {c.stderr.strip()[:300]}"); sys.exit(1)
base = subprocess.run([exe, ROOT], capture_output=True, text=True, timeout=120)
if base.returncode != 0:
    print("the check fails without a mutant: " + next((l for l in base.stdout.splitlines() if l.startswith("FAIL")), "?")); sys.exit(1)

def judge(name, r):
    global caught
    failed = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
    if r.returncode != 0:
        caught += 1
        print(f"{name}: caught ({len(failed)} FAIL lines; first: {failed[0][:150] if failed else 'exit ' + str(r.returncode)})")
    else:
        print(f"{name}: SURVIVED")

for name, old, new in SOURCE:
    if orig.count(old) != 1:
        print(f"{name}: NOT APPLIED (pattern found {orig.count(old)} times)"); continue
    src = os.path.join(OUT, "AppIconChoice.swift")
    open(src, "w").write(orig.replace(old, new, 1))
    mexe = os.path.join(OUT, "mutant")
    if os.path.exists(mexe): os.remove(mexe)
    c = subprocess.run(["swiftc", "-O", src, os.path.join(SP, "main.swift"), "-o", mexe], capture_output=True, text=True)
    if c.returncode != 0:
        print(f"{name}: did not compile: {c.stderr.strip().splitlines()[0] if c.stderr.strip() else ''}"); continue
    judge(name, subprocess.run([mexe, ROOT], capture_output=True, text=True, timeout=120))

for name, rel, old, new, count in WIRING:
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        for item in READS:
            src, dst = os.path.join(ROOT, item), os.path.join(tmp, item)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            (shutil.copytree if os.path.isdir(src) else shutil.copy2)(src, dst)
        target = os.path.join(tmp, rel)
        if count == "byte":        # one byte of a binary file
            if not os.path.exists(target):
                print(f"{name}: NOT APPLIED ({rel} is not there)"); continue
            data = bytearray(open(target, "rb").read())
            data[old] = new
            open(target, "wb").write(bytes(data))
        elif old is None:
            if not os.path.exists(target):
                print(f"{name}: NOT APPLIED ({rel} is not there)"); continue
            (shutil.rmtree if os.path.isdir(target) else os.remove)(target)
        elif count is None:        # a new file
            os.makedirs(os.path.dirname(target), exist_ok=True)
            open(target, "w").write(new)
        else:
            text = open(target).read()
            if text.count(old) != abs(count):
                print(f"{name}: NOT APPLIED (pattern found {text.count(old)} times in {rel}, wanted {abs(count)})"); continue
            open(target, "w").write(text.replace(old, new) if count < 0 else text.replace(old, new, 1))
        judge(name, subprocess.run([exe, tmp], capture_output=True, text=True, timeout=120))

print(f"{caught} of {total} mutants caught")
sys.exit(0 if caught == total else 1)
