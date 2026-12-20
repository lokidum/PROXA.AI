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
open -n "$fixture"
sleep 2
"$app/Contents/MacOS/Proxa" --control-goal-check
