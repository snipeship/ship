#!/bin/bash
# The live lane that carries the camera (Sources/StreamProtocol/CameraLane.swift, CameraSending.swift, Camera.swift).
#   Tests/checks/camera-lane/run.sh             compile and run the check
#   Tests/checks/camera-lane/run.sh --mutants   one-line mutants of both files; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
python3 "$here/../module.py" "$name" "$root" "$out/check"
