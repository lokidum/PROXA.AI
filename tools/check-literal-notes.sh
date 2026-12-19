#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'find "$work" -type f -delete; rmdir "$work"' EXIT
swiftc -j 4 -D DEBUG -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$work/check"
clips=()
for phrase in 'Bus stop' 'Open Chrome' 'New tab' 'Train station' 'Stop' 'Proxa stop' 'Call me tomorrow, Proxa stop'; do
    clip="$work/${#clips[@]}"
    say -v Karen -o "$clip.aiff" "$phrase. [[slnc 4000]]"
    afconvert -f WAVE -d LEI16@48000 -c 1 "$clip.aiff" "$clip.wav"
    clips+=("$clip.wav")
done
"$work/check" --literal-note-test "${clips[@]}"
