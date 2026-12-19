#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'find "$work" -type f -delete; rmdir "$work"' EXIT
swiftc -DDEBUG -j 4 -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$work/check"
ffmpeg -nostdin -loglevel error -f lavfi -i 'color=c=0x174a83:s=640x360:r=30:d=3' -c:v libx264 -pix_fmt yuv420p "$work/clip.mp4"
ffmpeg -nostdin -loglevel error -f lavfi -i 'sine=frequency=880:duration=0.7' "$work/music.wav"
"$work/check" --video-fixture "$work/clip.mp4" --music-fixture "$work/music.wav"
say -v Karen -o "$work/sample.aiff" "Caption available now from one to two seconds. [[slnc 4000]]"
afconvert -f WAVE -d LEI16@48000 -c 1 "$work/sample.aiff" "$work/sample.wav"
"$work/check" --video-fixture "$work/clip.mp4" --video-audio "$work/sample.wav"
