#!/bin/bash
# usage: build.sh WT OUT [FILE=OVERRIDE ...]
# Compiles the check with StreamProtocol's sources as one module (each file's `import StreamProtocol` stripped),
# -package-name sill for the host file's `package` access. FILE=OVERRIDE compiles OVERRIDE in FILE's place (the mutants').
WT=$1; OUT=$2; shift 2; T=$(mktemp -d)
cp "$WT"/Sources/StreamProtocol/*.swift "$T"/
for rel in Sources/SillHost/KeyStrokes.swift iOSClient/KeyChords.swift iOSClient/TextComposition.swift \
           iOSClient/LaptopDeckLayout.swift iOSClient/LaptopDeckKeys.swift; do
    f="$(basename "$rel")"; src="$WT/$rel"
    for o in "$@"; do [ "${o%%=*}" = "$f" ] && src="${o#*=}"; done
    sed '/^import StreamProtocol$/d' "$src" > "$T/$f"
done
cp "$(dirname "$0")/main.swift" "$T/main.swift"
swiftc -O -package-name sill "$T"/*.swift -o "$OUT" 2>&1 | grep -E "error" ; rm -rf "$T"
