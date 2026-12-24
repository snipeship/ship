#!/bin/bash
# Who is Ship Camera and when a camera films (CameraPolicy.swift), and Ship Camera's setup on the Mac (CameraSetup.swift).
#   Tests/checks/camera-policy/run.sh             compile and run the check
#   Tests/checks/camera-policy/run.sh --mutants   one-line mutants of both files; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
python3 "$here/../module.py" "$name" "$root" "$out/check"
