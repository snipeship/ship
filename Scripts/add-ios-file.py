#!/usr/bin/env python3
"""Adds files to the iOS app's Xcode project: the four entries a new Swift or Objective-C file in iOSClient/ needs (build
file, file reference, group, sources phase), or the two of a header (reference, group), in the project's own style. A
file already there is left alone.

    Scripts/add-ios-file.py NewView.swift [Another.swift …]
"""
import os, re, sys

here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
path = os.path.join(here, "iOSClient/Sill.xcodeproj/project.pbxproj")
text = open(path).read()
for name in sys.argv[1:]:
    if f"/* {name} */" in text:
        print(f"{name}: already in the project"); continue
    if not os.path.exists(os.path.join(here, "iOSClient", name)):
        sys.exit(f"iOSClient/{name} does not exist")
    # The next free pair: A…A2nn (build file) with A…F2nn (reference).
    used = {int(n, 16) for n in re.findall(r"A1000001000000000000F2([0-9A-F]{2})", text)}
    n = next(i for i in range(256) if i not in used)
    build, ref = f"A1000001000000000000A2{n:02X}", f"A1000001000000000000F2{n:02X}"
    assert build not in text
    quoted = f'"{name}"' if re.search(r"[^A-Za-z0-9_./]", name) else name
    def after(anchor, line):
        global text
        assert text.count(anchor) == 1, anchor
        text = text.replace(anchor, anchor + line)
    kind = {".swift": "sourcecode.swift", ".m": "sourcecode.c.objc", ".h": "sourcecode.c.h"}[os.path.splitext(name)[1]]
    compiled = not name.endswith(".h")
    if compiled: after("/* Begin PBXBuildFile section */\n", f"\t\t{build} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};\n")
    after("/* Begin PBXFileReference section */\n", f"\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {kind}; path = {quoted}; sourceTree = \"<group>\"; }};\n")
    app = re.search(r"\t*A1000001000000000000F001 /\* SillApp\.swift \*/,\n", text).group(0)
    after(app, f"\t\t\t\t{ref} /* {name} */,\n")
    src = re.search(r"\t*A1000001000000000000A001 /\* SillApp\.swift in Sources \*/,\n", text).group(0)
    if compiled: after(src, f"\t\t\t\t{build} /* {name} in Sources */,\n")
    print(f"{name}: added")
open(path, "w").write(text)
