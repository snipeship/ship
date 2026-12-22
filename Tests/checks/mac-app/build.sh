#!/bin/bash
# usage: build.sh ROOT OUT [SOURCE=OVERRIDE ...]
# Compiles the Mac app's pure files (Sources/SillMenuBar: MacState, SettingsTab, LastSeen, SavedAway, WelcomeRule),
# the host's DisconnectNotice and the device's GoodbyePolicy with StreamProtocol's sources as one module (`import
# StreamProtocol` stripped). An OVERRIDE replaces one file by its name (a mutant).
ROOT=$1; OUT=$2; shift 2
T=$(mktemp -d)
cp "$ROOT"/Sources/StreamProtocol/*.swift "$T/"
for f in Sources/SillMenuBar/{MacState,SettingsTab,LastSeen,SavedAway,WelcomeRule} Sources/SillHost/DisconnectNotice iOSClient/GoodbyePolicy; do
    sed '/^import StreamProtocol$/d' "$ROOT/$f.swift" > "$T/$(basename "$f").swift"
done
for o in "$@"; do
    name="${o%%=*}"; src="${o#*=}"
    sed '/^import StreamProtocol$/d' "$src" > "$T/$name"
done
cp "$(dirname "$0")/main.swift" "$T/main.swift"
swiftc -O "$T"/*.swift -o "$OUT" 2>&1 | grep -E "error" ; rm -rf "$T"
