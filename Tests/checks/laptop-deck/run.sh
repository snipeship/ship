#!/bin/bash
# The laptop deck (iOSClient): LaptopDeckLayout, where the MacBook keyboard and the trackpad under the window bar of the
# half-folded iPhone Duo sit at every size the deck can have, and LaptopDeckKeys, what fingers on it send to the Mac.
# Compiled as one module with StreamProtocol, KeyChords and TextComposition, and with the host's own KeyStrokes, which
# says what the Mac makes of every event: named scenarios with the exact events, and random fingers that must always end
# with every key up.
#   Tests/checks/laptop-deck/run.sh             compile and run the check
#   Tests/checks/laptop-deck/run.sh --mutants   one-line mutants of the two files; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
rm -f "$out/check"
"$here/build.sh" "$root" "$out/check"
[ -x "$out/check" ] || { echo "$name: did not compile" >&2; exit 1; }
"$out/check"
