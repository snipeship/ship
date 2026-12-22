#!/bin/bash
# HomeLayout and HomePolicy (iOSClient): where the screens before a Mac is on screen put things in every pose of the
# iPhone Duo, on phones and iPads, and what the home screen says of each Mac.
#   Tests/checks/home-screen/run.sh             compile and run the check
#   Tests/checks/home-screen/run.sh --mutants   one-line mutants of the two files; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
python3 "$here/../module.py" "$name" "$root" "$out/check"
