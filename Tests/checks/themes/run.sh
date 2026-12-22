#!/bin/bash
# SeaThemes (iOSClient): every theme's colours, any accent and any water a person can pick, and the keyboard's finishes
# and backlight, held to words that can be read.
#   Tests/checks/themes/run.sh             compile and run the check
#   Tests/checks/themes/run.sh --mutants   one-line mutants of the file; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
python3 "$here/../module.py" "$name" "$root" "$out/check"
