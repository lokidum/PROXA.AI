#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="${1:-$HOME/Applications/Proxa.app}"
mkdir -p "$app/Contents/MacOS"
export MACOSX_DEPLOYMENT_TARGET=14.0
swiftc -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift -o "$app/Contents/MacOS/Proxa"
cp apps/macos/Info.plist "$app/Contents/"
codesign --force --sign - --identifier co.nunik.proxa.local "$app"
codesign --verify --strict "$app"
