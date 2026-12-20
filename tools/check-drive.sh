#!/bin/bash
set -eu
if [[ "$#" -gt 1 || ( "$#" -eq 1 && "$1" != "--chrome-search-only" && "$1" != "--control-goals-only" ) ]]; then
    echo "Usage: $0 [--chrome-search-only|--control-goals-only]" >&2
    exit 2
fi
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work"/drive "$work"/*.aiff "$work"/*.wav; rmdir "$work"' EXIT
swiftc -j 4 -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" \
    core/*.swift apps/macos/LocalTranscriber.swift tools/DriveSpeechCheck.swift -o "$work/drive"
cd "$work"
# File output only. No speaker playback, microphone, desktop events or external requests.
chrome_samples=("Search for dogs with Chrome" "Search for dogs" "Open a new tab and search for dogs")
goal_samples=("Where do I make the sound louder" "Show me where to crop" "Which button lets me turn the picture sideways")
phrases=("${chrome_samples[@]}")
if [[ "${1:-}" == "--control-goals-only" ]]; then phrases=("${goal_samples[@]}"); fi
if [[ "$#" -eq 0 ]]; then
    phrases+=("${goal_samples[@]}" "Proxa skip it" "Proxa don't click it" "Proxa" "Proxa click" "Proxa click that" "Proxa click it" "Proxa where is colour balance" "Proxa customise this template" "Proxa show Canva text" "Proxa add a heading" "Proxa add a text box" \
    "Proxa open Notes and search for coastal walks" "Proxa find shopping list" "Proxa try Notes" \
    "Proxa open Preview then open Canva post templates" "Proxa preview then open Canva post templates" \
    "Proxa open Notes then search Google for coastal walks" "Proxa open Preview then open Canva poster templates" \
    "Proxa download Canva as PNG" "Proxa download Canva as PDF standard" \
    "Proxa change Canva text from coastal walks to ocean views" "Proxa undo Canva edit" "Proxa undo Canva" \
    "Proxa add a heading saying coastal walks" "Proxa add a text box saying open on Sunday" \
    "Show templates" "Hide templates" "Show Canva templates" "Open template two" "Dismiss templates" "Open Canva Instagram post templates" "Proxa open template about coastal walks" \
    "Open Chrome" "New tab" "Show results" "Open result two" "Proxa open result about coastal walks" "Proxa open the result about piano lessons" "Dismiss results" "Search for Canva" "Open the link" \
    "Open Chrome and open a new tab and search for Canva then open the link" \
    "Search for Canva poster templates" "Move left" "Move right" "Scroll down" \
    "Proxa add to draft blue jeans" "Proxa show wordings" "Proxa show alternatives" "Proxa use wording one" "Proxa use wording two" "Proxa use wording three" "Proxa keep wording" \
    "Proxa play preview" "Proxa pause preview" "Proxa toggle playback" "Proxa next frame" "Proxa previous frame" "Proxa next cut" "Proxa previous cut" "Proxa go to mark in" "Proxa go to mark out" "Proxa go to In point" "Proxa go to Out point" "Proxa go to the in point" "Proxa go to the out point" "Proxa stop" "Stop")
fi
for phrase in "${phrases[@]}"; do
    spoken="$phrase"
    if [[ "$phrase" == "Proxa "* && "$phrase" != "Proxa stop" ]]; then spoken="${phrase/#Proxa /Proxa, }"; fi
    say -v Karen -o "$phrase.aiff" "$spoken [[slnc 5000]]"
    afconvert -f WAVE -d LEI16@48000 -c 1 "$phrase.aiff" "$phrase.wav"
done
if [[ "$#" -eq 1 ]]; then
    ./drive "$1"
    exit 0
fi
python3 - <<'AUDIO'
import wave
with wave.open("Proxa stop.wav", "rb") as source, wave.open("quiet-lead.wav", "wb") as target:
    assert source.getparams()[:3] == (1, 2, 48000)
    target.setparams(source.getparams())
    target.writeframes(bytes(12 * 48000 * 2) + source.readframes(source.getnframes()))
with wave.open("Show Canva templates.wav", "rb") as source, wave.open("gallery-lead.wav", "wb") as target:
    assert source.getparams()[:3] == (1, 2, 48000)
    target.setparams(source.getparams())
    target.writeframes(bytes(6 * 48000 * 2) + source.readframes(source.getnframes()))
AUDIO
./drive
