#!/bin/bash
# The C calls with nothing let out of this Mac, then the end-to-end tests of tsbridge, with the tags the iPhone's library is built with: two nodes, a control server and a relay on 127.0.0.1. No real tailnet, no login.
#   Tailscale/test.sh [-run Name]
set -euo pipefail
cd "$(dirname "$0")"
command -v go >/dev/null || { echo "Go is not installed (go.dev/dl): nothing tested." >&2; exit 1; }
CC="$(xcrun -f clang)"; SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"; export CC SDKROOT
out="$(mktemp -d)"; trap 'rm -rf "$out"' EXIT
go vet -tags "$(cat tags)" ./...
go test -c -tags "$(cat tags)" -o "$out/tests" ./tsbridge
# Proof that nothing looks for this Mac's own Tailscale: a stand-in lsof (which the library would run first) that leaves a mark.
printf '#!/bin/sh\ntouch "%s/lsof-ran"\nexit 1\n' "$out" > "$out/lsof"; chmod +x "$out/lsof"
status=0
if [ $# -eq 0 ]; then
    go build -tags "$(cat tags)" -buildmode=c-archive -o "$out/libshiptailscale.a" ./bridge
    "$CC" -Wall -isysroot "$SDKROOT" -I "$out" -I bridge bridge/ctest/main.c "$out/libshiptailscale.a" -framework CoreFoundation -framework Security -framework SystemConfiguration \
        -framework Network -framework IOKit -lresolv -o "$out/ctest"
    mkdir "$out/state"
    sandbox-exec -p '(version 1)(allow default)(deny network-outbound)' "$out/ctest" "$out/state" || status=1
fi
PATH="$out:$PATH" "$out/tests" -test.v -test.timeout 480s "${@/#-run/-test.run}" 2>&1 | grep -vE '^(20[0-9]{2}/|$)' || status=1
[ ! -e "$out/lsof-ran" ] || { echo "FAIL: something looked for this Mac's own Tailscale"; status=1; }
exit $status
