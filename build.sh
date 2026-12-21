#!/bin/bash
set -eu
cd "$(dirname "$0")"
destination="${1:-$HOME/Applications/Proxa.app}"
# CI and source builds remain portable. Explicit development builds must never
# fall back to an unstable signature when the selected certificate is missing.
identity=${PROXA_SIGN_IDENTITY--}
if [[ "$identity" != "-" ]]; then
    available=$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2}')
    if [[ "$identity" == "development" ]]; then identity="$available"; fi
    if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]] || ! grep -Fxiq -- "$identity" <<< "$available"; then
        echo "Choose one valid Apple Development signing identity by its certificate SHA-1." >&2
        exit 2
    fi
fi
if [[ -L "$destination" ]] || { [[ -e "$destination" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist" 2>/dev/null || true)" != co.nunik.proxa.local ]]; }; then
    echo "Choose a new build path or an existing Proxa bundle." >&2
    exit 2
fi
mkdir -p "$(dirname "$destination")"
stage=$(mktemp -d "$(dirname "$destination")/.ProxaBuild.XXXXXX")
app="$stage/Proxa.app"
mkdir -p "$app/Contents/MacOS"
export MACOSX_DEPLOYMENT_TARGET=14.0
flags=()
if [[ "${PROXA_AGENT_DEBUG:-0}" == 1 ]]; then flags=(-D DEBUG); fi
swiftc ${flags[@]+"${flags[@]}"} -j 4 -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$app/Contents/MacOS/Proxa"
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
# The writing rules as data. The app falls back to its built-in table if this file is missing or invalid.
mkdir -p "$app/Contents/Resources/packs"
cp packs/writing.json "$app/Contents/Resources/packs/"
cp apps/macos/Info.plist "$app/Contents/"
codesign --force --sign "$identity" --identifier co.nunik.proxa.local "$app"
codesign --verify --strict "$app"
if [[ "$identity" != "-" ]]; then
    codesign --verify --strict -R='identifier "co.nunik.proxa.local" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.12] exists' "$app"
fi

if [[ -e "$destination" ]]; then
    if [[ "$destination" == "$HOME/Applications/Proxa.app" ]] && pgrep -x Proxa >/dev/null; then
        echo "Quit Proxa before updating. Verified build at $app" >&2
        exit 3
    fi
    mv "$destination" "$stage/Previous.app"
    echo "Previous version retained at $stage/Previous.app"
fi
if ! mv "$app" "$destination"; then
    if [[ -e "$stage/Previous.app" && ! -e "$destination" ]]; then mv "$stage/Previous.app" "$destination"; fi
    exit 1
fi
if [[ ! -e "$stage/Previous.app" ]]; then rmdir "$stage"; fi
