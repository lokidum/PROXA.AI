#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work"/drive "$work"/*.aiff "$work"/*.wav; rmdir "$work"' EXIT
swiftc -j 4 -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" \
    core/*.swift apps/macos/LocalTranscriber.swift tools/DriveSpeechCheck.swift -o "$work/drive"
cd "$work"
# File output only. No speaker playback, microphone, desktop events or external requests.
for phrase in "Open Chrome" "New tab" "Search for Canva" "Open the link" \
    "Open Chrome and open a new tab and search for Canva then open the link" \
    "Search for Canva poster templates" "Move left" "Move right" "Scroll down" "Proxa stop" "Stop"; do
    say -v Karen -o "$phrase.aiff" "$phrase [[slnc 5000]]"
    afconvert -f WAVE -d LEI16@48000 -c 1 "$phrase.aiff" "$phrase.wav"
done
./drive
