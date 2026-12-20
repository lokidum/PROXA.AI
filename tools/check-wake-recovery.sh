#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build.nosync
swiftc -j 4 -D DEBUG -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" \
    core/*.swift apps/macos/LocalTranscriber.swift tools/WakeRecoveryCheck.swift -o build.nosync/wake-recovery
work=$(mktemp -d)
trap 'rm -f "$work/chrome.aiff" && rmdir "$work"' EXIT
say -v Karen -o "$work/chrome.aiff" "Open Chrome"
build.nosync/wake-recovery "${1:-$HOME/Applications/Proxa.app}/Contents/Resources" "$work/chrome.aiff"
