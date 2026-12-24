#!/bin/bash
# TEST ONLY: builds `pattern` (an iPhone's camera without the iPhone) into OUT, from the app's own files. live.py also needs
# `swift build -c release`.
#   Scripts/camera-check/build.sh [OUT]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$(cd "$here/../.." && pwd)"; out="${1:-$root/.build/camera-check}"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
mkdir -p "$out"; cp "$here/pattern.swift" "$t/main.swift"
P="$root/Sources/StreamProtocol"
xcrun swiftc -O -parse-as-library -emit-module -emit-library -static -module-name StreamProtocol "$P"/*.swift -emit-module-path "$t/StreamProtocol.swiftmodule" -o "$t/libStreamProtocol.a"
xcrun swiftc -O -I "$t" -L "$t" -lStreamProtocol "$root/iOSClient/CameraEncoder.swift" "$root/iOSClient/CameraLink.swift" "$t/main.swift" -o "$out/pattern"
