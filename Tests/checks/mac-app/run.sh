#!/bin/bash
# What Ship says on the Mac: the menu's first line, whether this Mac can be reached, the glyph, a device's last visit,
# which window opens by itself, the tab and the away quality an earlier Sill saved, and Disconnect as the device takes it.
#   Tests/checks/mac-app/run.sh             compile and run the check
#   Tests/checks/mac-app/run.sh --mutants   one-line mutants of those files; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
rm -f "$out/check"
"$here/build.sh" "$root" "$out/check"
[ -x "$out/check" ] || { echo "$name: did not compile" >&2; exit 1; }
"$out/check"
