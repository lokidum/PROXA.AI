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
# Let the fixture change selection only once the pointer hit is verified.
# A fixed delay can expire during a cold model load and invalidate the target.
"$fixture/Contents/MacOS/ControlFixture" --wait-for-hit &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for attempt in {1..100}; do
    [[ -f "$dir/ready-$pid" ]] && break
    sleep 0.05
done
[[ -f "$dir/ready-$pid" ]] || { echo "Fixture did not gain keyboard focus"; exit 2; }
set -o pipefail
NSUnbufferedIO=YES "$app/Contents/MacOS/Proxa" --control-goal-check |
while IFS= read -r line; do
    printf '%s\n' "$line"
    if [[ "$line" == "Local model, native Volume button, pointer and fresh hit passed" ]]; then
        touch "$dir/selection-$pid"
    fi
done
