#!/bin/bash
# Builds Tailscale's library for Ship's iPhone and iPad app (Tailscale/, Go) into Tailscale/build, which git ignores: one static library for devices, one for the
# arm64 simulator, their header and module map, and Tailscale.xcconfig, which the Xcode project includes when it is there. So:
#   Scripts/build-tailscale.sh          build (a few minutes the first time), then build the app in Xcode as usual: Ship has its own Tailscale connection
#   Scripts/build-tailscale.sh --clean  take it away again: the app builds without it, and offers the Tailscale app alone
# Needs Go 1.27.3 or later from go.dev or Homebrew (it fetches the exact toolchain go.mod names), and Xcode.
set -euo pipefail
cd "$(dirname "$0")/../Tailscale"
if [ "${1:-}" = --clean ]; then rm -rf build; echo "Tailscale/build is gone: the app builds without its own Tailscale connection."; exit 0; fi
[ $# -eq 0 ] || { echo "Usage: Scripts/build-tailscale.sh [--clean]" >&2; exit 2; }
command -v go >/dev/null || { echo "Go is not installed (go.dev/dl, or brew install go). The app builds without it, and without its own Tailscale connection." >&2; exit 1; }
min=26.0   # IPHONEOS_DEPLOYMENT_TARGET
new=build.new; rm -rf "$new"; mkdir -p "$new/include"; trap 'rm -rf "$new"' EXIT

library() {   # SDK, clang target, folder
    local sdk cc out="$new/$3"
    sdk="$(xcrun --sdk "$1" --show-sdk-path)"; cc="$(xcrun --sdk "$1" -f clang)"   # Xcode's: another clang first on PATH has no iOS
    mkdir -p "$out"
    CGO_ENABLED=1 GOOS=ios GOARCH=arm64 CC="$cc" CGO_CFLAGS="-target $2 -isysroot $sdk -Oz" CGO_LDFLAGS="-target $2 -isysroot $sdk" \
        go build -mod=readonly -trimpath -buildmode=c-archive -tags "$(cat tags)" -ldflags "-s -w" -o "$out/libshiptailscale.a" ./bridge
    mv "$out/libshiptailscale.h" "$new/include/"      # the same for both
    echo "$3: $(($(stat -f %z "$out/libshiptailscale.a") / 1000000)) MB"
}
library iphoneos "arm64-apple-ios$min" iphoneos
library iphonesimulator "arm64-apple-ios$min-simulator" iphonesimulator

cp bridge/ship_tailscale_save.h module/module.modulemap "$new/include/"
cp module/Tailscale.xcconfig "$new/"
rm -rf build; mv "$new" build
echo "Built Tailscale/build. Xcode finds it at the next build; if the project is open, close it and open it again once."
