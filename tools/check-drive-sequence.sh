#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work"/drive "$work"/*.aiff "$work"/*.wav; rmdir "$work"' EXIT
swiftc -D DEBUG -j 6 -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$work/drive"
cd "$work"
for phrase in "Proxa open template about piano lessons" "Proxa open template about coastal walks" "Open template two" \
    "Proxa open the result about piano lessons" "Proxa open result about coastal walks" "Open result two" "Open Chrome" "New tab" "Search for Canva" "Open the link" "Proxa stop" \
    "Proxa make a note meeting on Tuesday" "Proxa change Tuesday to Thursday" "Proxa undo draft" \
    "Proxa restore draft" "Proxa replace last word with Friday" "Proxa replace last two words with next week" \
    "Proxa replace last phrase with bus stop" "Proxa show wordings" "Proxa use wording two" "Proxa make a note new site" "Proxa use wording one"; do
    spoken="${phrase/#Proxa /Proxa, }"
    if [ "$phrase" = "Proxa stop" ]; then spoken="$phrase"; fi
    say -v Karen -o "$phrase.aiff" "$spoken [[slnc 5000]]"
    afconvert -f WAVE -d LEI16@48000 -c 1 "$phrase.aiff" "$phrase.wav"
done
python3 - <<'AUDIO'
import wave
with wave.open("Proxa stop.wav", "rb") as source, wave.open("quiet-lead.wav", "wb") as target:
    assert source.getparams()[:3] == (1, 2, 48000)
    target.setparams(source.getparams())
    target.writeframes(bytes(12 * 48000 * 2) + source.readframes(source.getnframes()))
AUDIO
./drive --drive-sequence-test "$work"
./drive --drive-sequence-test "$work" --local-draft
./drive --drive-sequence-test "$work" --local-results
./drive --drive-sequence-test "$work" --local-templates
