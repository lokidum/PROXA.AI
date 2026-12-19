#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="${1:-$HOME/Applications/Proxa.app}"
mkdir -p "$app/Contents/MacOS"
export MACOSX_DEPLOYMENT_TARGET=14.0
swiftc -j 4 -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$app/Contents/MacOS/Proxa"
mkdir -p "$app/Contents/Resources"
work=$(mktemp -d)
trap 'rm -f "$work"/Proxa.iconset/icon_*.png && rmdir "$work/Proxa.iconset" "$work"' EXIT
mkdir "$work/Proxa.iconset"
cat apps/macos/WaveMark.swift tools/Icon.swift | swift -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" - "$work/Proxa.iconset"
iconutil -c icns "$work/Proxa.iconset" -o "$app/Contents/Resources/Proxa.icns"
# A locally synthesised phrase for the offline recogniser check. No user audio.
say -v Karen -o "$app/Contents/Resources/VoiceCheck.aiff" "What time is it" ||
    say -v Samantha -o "$app/Contents/Resources/VoiceCheck.aiff" "What time is it"
say -v Karen -o "$app/Contents/Resources/StopCheck.aiff" "Proxa stop" ||
    say -v Samantha -o "$app/Contents/Resources/StopCheck.aiff" "Proxa stop"
say -v Karen -o "$app/Contents/Resources/ShortStopCheck.aiff" "Stop" ||
    say -v Samantha -o "$app/Contents/Resources/ShortStopCheck.aiff" "Stop"
cp ThirdPartyNotices.txt "$app/Contents/Resources/"
cp apps/macos/Info.plist "$app/Contents/"
codesign --force --sign - --identifier co.nunik.proxa.local "$app"
codesign --verify --strict "$app"
