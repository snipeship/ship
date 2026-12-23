#!/bin/bash
# Concealer (Sources/SillAudio/Concealer.swift): what fills a device's microphone where a packet is missing.
#   Tests/checks/concealer/run.sh             compile and run
#   Tests/checks/concealer/run.sh --mutants   one-line mutants of Concealer.swift; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
swiftc -O Sources/SillAudio/AudioPlayout.swift Sources/SillAudio/Concealer.swift "$here/main.swift" -o "$out/check"
"$out/check"
