#!/bin/bash
# Ship's own place on the tailnet as rules (TailnetPolicy), the roads and failures of a dial (RemoteDialPolicy), and the Mac that opening Ship goes to (LaunchConnect).
#   Tests/checks/tailnet/run.sh             compile and run the check
#   Tests/checks/tailnet/run.sh --mutants   one-line mutants of the three files; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
python3 "$here/../module.py" "$name" "$root" "$out/check"
