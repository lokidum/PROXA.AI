#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work/meeting" "$work/demo.aiff" "$work/demo.wav"; rmdir "$work"' EXIT
swiftc -j 4 -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" \
    core/*.swift apps/macos/LocalTranscriber.swift apps/macos/MeetingAssistant.swift tools/MeetingSpeechCheck.swift -o "$work/meeting"
cd "$work"
say -v Karen -o demo.aiff "Owner is Mia. [[slnc 400]] We will send the proof by Friday. [[slnc 400]] Who signs off? [[slnc 1600]]"
afconvert -f WAVE -d LEI16@48000 -c 1 demo.aiff demo.wav
./meeting
rm -f demo.aiff demo.wav
say -v Karen -o demo.aiff "When is the proof due? [[slnc 1600]]"
afconvert -f WAVE -d LEI16@48000 -c 1 demo.aiff demo.wav
./meeting --deadline
rm -f demo.aiff demo.wav
say -v Karen -o demo.aiff "We approved the design. [[slnc 550]] The proof is due on Friday. [[slnc 550]] We cancelled Friday. [[slnc 1600]]"
afconvert -f WAVE -d LEI16@48000 -c 1 demo.aiff demo.wav
./meeting --withdrawn
rm -f demo.aiff demo.wav
say -v Karen -o demo.aiff "The report is ready. [[slnc 3500]] Stop. [[slnc 1800]]"
afconvert -f WAVE -d LEI16@48000 -c 1 demo.aiff demo.wav
./meeting --interrupt
