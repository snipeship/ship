#!/bin/bash
# Builds Ship Camera.app (Packaging/Camera: the camera extension and the small app that adds it) into .build/camera, for
# Scripts/make-app.sh to put inside Ship.app. Installs nothing.
#   Scripts/build-camera.sh           build and sign, when something of it changed
#   Scripts/build-camera.sh --check   compile it unsigned, as a check
# Signing needs Xcode signed in to the team that `git config sill.cameraTeam` names: a camera extension runs only under a development profile that lists this
# Mac, or a Developer ID one. SILL_CAMERA_TEAM names another team; make-app.sh leaves the camera out of a build that has none.
set -euo pipefail
cd "$(dirname "$0")/.."
team="${SILL_CAMERA_TEAM:-$(git config --get sill.cameraTeam || true)}"; id=local.snipeship.sill.camera; out=.build/camera; app="$out/Ship Camera.app"
build() { xcodebuild -project Packaging/Camera/ShipCamera.xcodeproj -scheme ShipCamera -configuration Release -destination 'generic/platform=macOS' "$@" build > "$out/build.log" 2>&1 \
    || { grep -E 'error:' "$out/build.log" | sort -u | cut -c1-300 >&2; echo "Ship Camera did not build ($out/build.log)" >&2; return 1; }; }
mkdir -p "$out"
if [ "${1:-}" = --check ]; then build -derivedDataPath "$out/check" CODE_SIGNING_ALLOWED=NO; echo "Ship Camera compiles"; exit 0; fi
[ -n "$team" ] || { echo "no team to sign Ship Camera with: git config sill.cameraTeam TEAMID" >&2; exit 1; }
stamp="$( { echo "$team"; find Sources/SillCameraExtension Sources/SillCameraApp Sources/SillCameraFeeder/CameraCard.swift Packaging/Camera Packaging/AppIcon.icon -type f -not -path '*/xcuserdata/*' -not -path '*/project.xcworkspace/*' | LC_ALL=C sort | xargs shasum; } | shasum | cut -c1-40)"
if [ -d "$app" ] && [ "$(cat "$out/stamp" 2>/dev/null)" = "$stamp" ]; then echo "Ship Camera: nothing changed"; exit 0; fi
build -derivedDataPath "$out/derived" -allowProvisioningUpdates DEVELOPMENT_TEAM="$team"
made="$out/derived/Build/Products/Release/Ship Camera.app"; ext="$made/Contents/Library/SystemExtensions/$id.extension.systemextension"
[ -x "$ext/Contents/MacOS/$id.extension" ] || { echo "the extension has no program in it" >&2; exit 1; }
codesign --verify --strict --deep "$made"
for x in "$made" "$ext"; do [ "$(codesign -dv "$x" 2>&1 | sed -n 's/^TeamIdentifier=//p')" = "$team" ] || { echo "$x is not signed by $team" >&2; exit 1; }; done
rm -rf "$app"; ditto "$made" "$app"; echo "$stamp" > "$out/stamp"
echo "Ship Camera $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist"): built, signed by $team"
