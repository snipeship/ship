#!/bin/bash
# SettingsPane (iOSClient/SettingsPane.swift), with DuoPosture.swift for the fold: where Settings goes
# over the stream (one side of the Duo's fold, or the whole screen), its rows, its jumps and Done, at the real
# sizes and over a grid of every width from 200 to 1,400 pt, left to right and right to left; its sections; and
# what each way of closing it brings.
#   Tests/checks/settings-pane/run.sh             compile and run the check
#   Tests/checks/settings-pane/run.sh --mutants   one-line mutants of SettingsPane.swift; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py"; exit; fi
swiftc -O iOSClient/SettingsPane.swift iOSClient/DuoPosture.swift "$here/main.swift" -o "$out/check"
"$out/check"
