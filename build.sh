#!/bin/bash
# Usage: ./build.sh [path/to/Proxa.app]     (default $HOME/Applications/Proxa.app)
#
# With no variable set this is the CI and source build: ad hoc signature, no entitlements, no network.
#
# Environment variables, all optional. Nothing here reads or prints a secret; the notary profile is
# only a name that points at credentials in your own Keychain.
#   PROXA_AGENT_DEBUG=1     Compile with -D DEBUG for the developer trial modes.
#   PROXA_SIGN_IDENTITY     Unset: ad hoc. "development" or a 40 character certificate SHA-1 of an
#                           Apple Development certificate: a stable development signature, as before.
#                           "developer-id" or the SHA-1 of a "Developer ID Application" certificate:
#                           the release path. Every nested executable and then the bundle are signed
#                           inside-out with --options runtime --timestamp and apps/macos/Proxa.entitlements,
#                           then `codesign --verify --strict --deep` (fatal) and `spctl --assess`
#                           (reported only, because it rejects an app that is not yet notarised).
#                           Find the SHA-1 with: security find-identity -v -p codesigning
#   PROXA_NOTARY_PROFILE    Name of a profile made once with `xcrun notarytool store-credentials`.
#                           Needs a Developer ID identity, or the script stops before building. Then:
#                           notarise and staple the app, build and sign a DMG, notarise and staple the
#                           DMG, and run spctl on both. Contacts Apple's notary service.
#   PROXA_DMG               Where to write the DMG. Default: the bundle path with .dmg in place of .app.
#                           An existing file is never overwritten. Ignored without PROXA_NOTARY_PROFILE.
#   PROXA_UPDATE_PUBLIC_KEY The update signing public key that tools/update-key.sh printed: 44 characters
#                           of base64 for 32 bytes. Written to Info.plist as ProxaUpdateKey. Without it the
#                           app can check for updates but never installs one. A public key, not a secret.
#   PROXA_CHANNEL           stable (default) or beta, sealed as ProxaChannel. beta needs a prerelease
#                           CFBundleShortVersionString such as 0.121.0-beta.1, stable needs a plain one.
# The release path also writes the signing certificate's Team ID to Info.plist as ProxaTeamID; the updater
# installs only when the running app's own signature satisfies the Developer ID requirement for that team.
# See docs/Build.md, "Release build".
set -eu
cd "$(dirname "$0")"
destination="${1:-$HOME/Applications/Proxa.app}"
# CI and source builds remain portable. Explicit development builds must never
# fall back to an unstable signature when the selected certificate is missing.
identity=${PROXA_SIGN_IDENTITY--}
notary_profile=${PROXA_NOTARY_PROFILE-}
release=0
if [[ "$identity" != "-" ]]; then
    found=$(security find-identity -v -p codesigning)
    available=$(awk '/"Apple Development:/ {print $2}' <<< "$found")
    release_available=$(awk '/"Developer ID Application:/ {print $2}' <<< "$found")
    if [[ "$identity" == "development" ]]; then identity="$available"; fi
    if [[ "$identity" == "developer-id" ]]; then identity="$release_available"; fi
    if [[ "$identity" =~ ^[[:xdigit:]]{40}$ ]] && grep -Fxiq -- "$identity" <<< "$release_available"; then
        release=1
    elif [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]] || ! grep -Fxiq -- "$identity" <<< "$available"; then
        echo "Choose one valid Apple Development or Developer ID Application signing identity by its certificate SHA-1." >&2
        exit 2
    fi
fi
# Fail closed: notarisation only makes sense for a Developer ID build, so refuse before any work.
if [[ -n "$notary_profile" && "$release" != 1 ]]; then
    echo "PROXA_NOTARY_PROFILE needs PROXA_SIGN_IDENTITY set to a Developer ID Application certificate (developer-id or its SHA-1). Nothing was built." >&2
    exit 2
fi
update_key=${PROXA_UPDATE_PUBLIC_KEY-}
if [[ -n "$update_key" ]]; then
    if [[ ! "$update_key" =~ ^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$ ]] || [[ "$(printf '%s' "$update_key" | base64 -D 2>/dev/null | wc -c | tr -d ' ')" != 32 ]]; then
        echo "PROXA_UPDATE_PUBLIC_KEY must be the 44 character public key that tools/update-key.sh printed. Nothing was built." >&2
        exit 2
    fi
fi
channel=${PROXA_CHANNEL:-stable}
short_version=$(plutil -extract CFBundleShortVersionString raw -o - apps/macos/Info.plist)
if [[ "$channel" != stable && "$channel" != beta ]]; then
    echo "PROXA_CHANNEL must be stable or beta. Nothing was built." >&2
    exit 2
fi
if [[ "$channel" == beta && "$short_version" != *-* ]] || [[ "$channel" == stable && "$short_version" == *-* ]]; then
    echo "PROXA_CHANNEL=$channel does not match version $short_version: a beta has a prerelease such as -beta.1, a stable release has none. Nothing was built." >&2
    exit 2
fi
team_id=""
if [[ "$release" == 1 ]]; then
    team_id=$(grep -Fi -- "$identity" <<< "$found" | sed -n 's/.*(\([A-Z0-9]\{10\}\))".*/\1/p' | head -n 1)
    if [[ ! "$team_id" =~ ^[A-Z0-9]{10}$ ]]; then
        echo "Could not read the Team ID from the Developer ID certificate's name. Nothing was built." >&2
        exit 2
    fi
fi
dmg=""
if [[ -n "$notary_profile" ]]; then
    if ! xcrun --find notarytool >/dev/null 2>&1 || ! xcrun --find stapler >/dev/null 2>&1; then
        echo "notarytool and stapler are needed for notarisation. Install Xcode or the command line tools. Nothing was built." >&2
        exit 2
    fi
    dmg=${PROXA_DMG:-${destination%.app}.dmg}
    if [[ -e "$dmg" || -L "$dmg" ]]; then
        echo "The DMG path already exists. Choose a new PROXA_DMG path. Nothing was built." >&2
        exit 2
    fi
elif [[ -n "${PROXA_DMG-}" ]]; then
    echo "PROXA_DMG is ignored without PROXA_NOTARY_PROFILE." >&2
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
# swiftc ignores MACOSX_DEPLOYMENT_TARGET and would record the build Mac's own macOS as the minimum,
# so every build names the floor explicitly. The binary, LSMinimumSystemVersion and docs then agree.
target=(-target "$(uname -m)-apple-macos14.0")
# -O: the shipping app is optimised. Tests in test.sh stay unoptimised on purpose, so they compile fast.
swiftc -O ${flags[@]+"${flags[@]}"} ${target[@]+"${target[@]}"} -j 4 -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$app/Contents/MacOS/Proxa"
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
# App knowledge packs: one JSON file per app, read and checked at launch (docs/Packs.md). Only .json files.
mkdir -p "$app/Contents/Resources/packs/apps"
cp packs/apps/*.json "$app/Contents/Resources/packs/apps/"
cp apps/macos/Info.plist "$app/Contents/"
# Sealed by the signature that follows: the update channel, the pinned update key and the expected team.
/usr/libexec/PlistBuddy -c "Add :ProxaChannel string $channel" "$app/Contents/Info.plist"
if [[ -n "$update_key" ]]; then
    /usr/libexec/PlistBuddy -c "Add :ProxaUpdateKey string $update_key" "$app/Contents/Info.plist"
fi
if [[ -n "$team_id" ]]; then
    /usr/libexec/PlistBuddy -c "Add :ProxaTeamID string $team_id" "$app/Contents/Info.plist"
fi
# Release path only. Signs every nested Mach-O file and nested bundle first, deepest first, then the
# bundle, each with the hardened runtime, a secure timestamp and the entitlements file.
release_sign() {
    local bundle=$1 entitlements=apps/macos/Proxa.entitlements path slashes line
    plutil -lint "$entitlements" >/dev/null
    if /usr/libexec/PlistBuddy -c 'Print :com.apple.security.get-task-allow' "$entitlements" >/dev/null 2>&1; then
        echo "$entitlements must not contain get-task-allow in a release." >&2
        exit 2
    fi
    local found=() ordered=()
    while IFS= read -r -d '' path; do
        if [[ -d "$path" ]]; then
            found+=("$path")
        elif [[ "$path" != "$bundle/Contents/MacOS/Proxa" && "$(file -b "$path")" == *Mach-O* ]]; then
            found+=("$path")
        fi
    done < <(find "$bundle/Contents" \( -type d \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' -o -name '*.appex' \) -o -type f \) -print0)
    while IFS= read -r line; do ordered+=("${line#* }"); done < <(
        for path in ${found[@]+"${found[@]}"}; do slashes=${path//[^\/]/}; echo "${#slashes} $path"; done | sort -rn -s)
    for path in ${ordered[@]+"${ordered[@]}"}; do
        codesign --force --sign "$identity" --options runtime --timestamp --entitlements "$entitlements" "$path"
    done
    codesign --force --sign "$identity" --identifier co.nunik.proxa.local --options runtime --timestamp --entitlements "$entitlements" "$bundle"
    codesign --verify --strict --deep "$bundle"
    codesign --verify --strict -R='identifier "co.nunik.proxa.local" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate 1[field.1.2.840.113635.100.6.2.6] exists' "$bundle"
    # Reported, not fatal: Gatekeeper rejects a Developer ID app until it is notarised.
    if spctl --assess --type execute --verbose=2 "$bundle"; then
        echo "spctl accepts the signed app."
    else
        echo "spctl does not accept the app yet. Expected before notarisation." >&2
    fi
}

# Submits one file and waits. Stops unless Apple reports Accepted. The profile name is never printed.
release_notarise() {
    local output
    if ! output=$(xcrun notarytool submit "$1" --keychain-profile "$notary_profile" --wait 2>&1); then
        printf '%s\n' "$output" >&2
        echo "Notarisation could not be submitted or finished. The signed build is in $stage." >&2
        exit 4
    fi
    printf '%s\n' "$output"
    if ! grep -Eq '^ *status: Accepted$' <<< "$output"; then
        echo "Apple did not accept the submission. Read the log with: xcrun notarytool log <id above> --keychain-profile <your profile>. The signed build is in $stage." >&2
        exit 4
    fi
}

# The app is notarised and stapled first so the copy inside the DMG carries its own ticket, then the
# DMG is signed, notarised and stapled too.
release_notarise_all() {
    local bundle=$1 zip="$stage/notarise.zip" folder="$stage/dmg"
    ditto -c -k --keepParent "$bundle" "$zip"
    release_notarise "$zip"
    xcrun stapler staple "$bundle"
    xcrun stapler validate "$bundle"
    spctl --assess --type execute --verbose=2 "$bundle"
    mkdir "$folder"
    ditto "$bundle" "$folder/Proxa.app"
    ln -s /Applications "$folder/Applications"
    hdiutil create -quiet -volname Proxa -srcfolder "$folder" -format UDZO -fs HFS+ "$stage/Proxa.dmg"
    codesign --force --sign "$identity" --timestamp "$stage/Proxa.dmg"
    release_notarise "$stage/Proxa.dmg"
    xcrun stapler staple "$stage/Proxa.dmg"
    xcrun stapler validate "$stage/Proxa.dmg"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$stage/Proxa.dmg"
    rm -rf -- "$folder" "$zip"
}

if [[ "$release" == 1 ]]; then
    release_sign "$app"
    if [[ -n "$notary_profile" ]]; then release_notarise_all "$app"; fi
else
    codesign --force --sign "$identity" --identifier co.nunik.proxa.local "$app"
    codesign --verify --strict "$app"
    if [[ "$identity" != "-" ]]; then
        codesign --verify --strict -R='identifier "co.nunik.proxa.local" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.12] exists' "$app"
    fi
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
if [[ -n "$dmg" ]]; then
    mv "$stage/Proxa.dmg" "$dmg"
    echo "Notarised DMG: $dmg"
fi
if [[ ! -e "$stage/Previous.app" ]]; then rmdir "$stage"; fi
if [[ "$release" == 1 ]]; then
    # A notarised build has been stapled by now, so anything still failing is a real problem: stop here.
    # Without a notary profile the ticket is expected to be missing, so the report stays informational.
    if [[ -n "$notary_profile" ]]; then
        tools/release-check.sh --strict "$destination"
    else
        tools/release-check.sh "$destination" || true
    fi
fi
