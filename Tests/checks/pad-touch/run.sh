#!/bin/bash
# When a finger on the trackpad clicks, takes hold and lets go (iOSClient/PadTouch.swift).
#   Tests/checks/pad-touch/run.sh             compile and run the check
#   Tests/checks/pad-touch/run.sh --mutants   one-line mutants of it; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
python3 "$here/../module.py" "$name" "$root" "$out/check"
