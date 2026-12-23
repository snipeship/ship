#!/bin/bash
# The Mac's workspaces on a device (Sources/SillHost/AeroSpacePlan.swift, Sources/StreamProtocol/Workspaces.swift).
#   Tests/checks/workspaces/run.sh             compile and run the check
#   Tests/checks/workspaces/run.sh --mutants   one-line mutants of both files; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
python3 "$here/../module.py" "$name" "$root" "$out/check"
