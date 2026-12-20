#!/bin/bash
set -eu
app=${1:?Supply the signed Proxa.app path}
cd "$(dirname "$0")/.."
dir=$(mktemp -d /private/tmp/proxa-controls.XXXXXX)
fixture="$dir/ControlFixture.app"
mkdir -p "$fixture/Contents/MacOS"
cat > "$fixture/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>co.nunik.proxa.controlfixture</string>
<key>CFBundleExecutable</key><string>ControlFixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
swiftc tools/ControlFixture.swift -o "$fixture/Contents/MacOS/ControlFixture"
codesign -s - "$fixture"
if [[ "$app" == --speech || "$app" == --speech-stale || "$app" == --speech-overview ]]; then
    swiftc -D DEBUG -j 6 -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$dir/drive"
    for name in goal stop overview; do
        if [[ "$name" == overview && "$app" != --speech-overview ]]; then continue; fi
        phrase="Where do I make the sound louder"
        if [[ "$name" == overview ]]; then phrase="Describe this window"; fi
        if [[ "$name" == stop ]]; then phrase="Proxa stop"; fi
        say -v Karen -o "$dir/$name.aiff" "$phrase [[slnc 5000]]"
        afconvert -f WAVE -d LEI16@48000 -c 1 "$dir/$name.aiff" "$dir/$name.wav"
    done
    mode=--speech
    if [[ "$app" == --speech-stale ]]; then mode=--speech-stale; fi
    "$fixture/Contents/MacOS/ControlFixture" "$mode" &
    pid=$!
    trap 'kill "$pid" 2>/dev/null || true' EXIT
    sleep 2
    "$dir/drive" --drive-sequence-test "$dir" --guide-fixture "$pid" "$app" -proxa.learning.voice NO -proxa.requireWake NO -proxa.coach.enabled YES
    exit 0
fi
open -n "$fixture"
sleep 2
"$app/Contents/MacOS/Proxa" --control-goal-check
