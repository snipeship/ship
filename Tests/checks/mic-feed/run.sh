#!/bin/bash
# SillFeed (Sources/SillFeed/SillFeed.c): the timeline a device's microphone is written to and Ship Microphone's feed reads.
#   Tests/checks/mic-feed/run.sh             compile and run; opens no audio device
#   Tests/checks/mic-feed/run.sh --mutants   one-line mutants of SillFeed.c; each must fail it
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
if [ "${1:-}" = "--mutants" ]; then run_mutants python3 "$here/mutants.py" "$root"; exit; fi
xcrun --sdk macosx clang -std=c11 -O2 -Wall -Wextra -I "$root/Sources/SillFeed/include" -DSILL_FEED_SOURCE="\"$root/Sources/SillFeed/SillFeed.c\"" \
    "$here/main.c" -framework CoreAudio -framework CoreFoundation -o "$out/check"
"$out/check"
