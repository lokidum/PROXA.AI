#!/bin/bash
set -euo pipefail
app=${1:?Supply the signed DEBUG Proxa.app path}
app=$(cd "$app" && pwd -P)
binary="$app/Contents/MacOS/Proxa"
codesign --verify --strict "$app"
[[ -x "$binary" ]] || exit 2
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
"$fixture/Contents/MacOS/ControlFixture" --agent-fixture &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for attempt in {1..100}; do
    [[ -f "$dir/ready-$pid" ]] && break
    sleep 0.05
done
[[ -f "$dir/ready-$pid" && $(cat "$dir/count-$pid") == 0 ]] || { echo "Fixture was not ready"; exit 2; }
# Allow native title-bar and focus notifications to settle after activation.
sleep 0.6
"$binary" --agent-action-check "$pid" "$fixture"
sleep 0.55
kill -0 "$pid"
[[ -f "$dir/replaced-$pid" && $(cat "$dir/count-$pid") == 1 ]] || { echo "Expected a replacement and exactly one press"; exit 3; }
echo "Fixture confirmed exactly one press"
