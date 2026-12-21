#!/bin/bash
# Signs the manifest for one release DMG with the owner's update key.
#
#   tools/update-sign.sh KEY DMG VERSION BUILD [DAYS]
#
#   KEY      absolute path of the private key file from tools/update-key.sh (yours, mode 0600)
#   DMG      the notarised, stapled Proxa-<VERSION>.dmg
#   VERSION  the app's CFBundleShortVersionString, for example 0.120.0 or 0.121.0-beta.1
#   BUILD    the app's CFBundleVersion, digits only
#   DAYS     days until the manifest expires, 1 to 365, default 90. Publish before it expires.
#
#   EXPECTED_PUBLIC_KEY  optional environment variable: the public key the release builds pin. When set,
#                        a key file that does not match it is refused before anything is signed.
#
# Writes Proxa-<VERSION>.manifest.json and Proxa-<VERSION>.manifest.json.sig beside the DMG and never
# overwrites either. A prerelease version is signed for the beta channel, anything else for stable. The
# minimum macOS and the bundle identifier (the manifest's product) come from apps/macos/Info.plist. The key
# must be outside this repository. Never prints the private key. Contacts no server.
set -eu
cd "$(dirname "$0")/.."

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; }

if [[ $# -lt 4 || $# -gt 5 ]]; then usage >&2; exit 2; fi
key=$1 dmg=$2 version=$3 build=$4 days=${5:-90}
case "$key" in /*) ;; *) echo "Give the key as an absolute path." >&2; exit 2 ;; esac
repo=$(pwd -P)
keyfolder=$(cd "$(dirname "$key")" 2>/dev/null && pwd -P) || { echo "The key's folder does not exist." >&2; exit 2; }
case "$keyfolder/" in
    "$repo/"*) echo "Refused: the key is inside the repository. Keep it outside, offline." >&2; exit 2 ;;
esac
expected=${EXPECTED_PUBLIC_KEY:-}
if [[ -n "$expected" ]]; then
    if [[ ! "$expected" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
        echo "Refused: EXPECTED_PUBLIC_KEY is not a 44 character base64 public key." >&2
        exit 2
    fi
else
    expected=-
fi
if [[ ! -f "$dmg" || -L "$dmg" ]]; then echo "The DMG is not a regular file." >&2; exit 2; fi
if [[ "$(basename "$dmg")" != "Proxa-$version.dmg" ]]; then
    echo "The DMG must be named Proxa-$version.dmg, the name the updater looks for." >&2
    exit 2
fi
minimum=$(plutil -extract LSMinimumSystemVersion raw -o - apps/macos/Info.plist)
product=$(plutil -extract CFBundleIdentifier raw -o - apps/macos/Info.plist)
mkdir -p build.nosync
swiftc -O -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/UpdateCheck.swift core/UpdateManifest.swift \
    tools/UpdateSigner.swift tools/UpdateSignTool.swift -o build.nosync/update-sign-tool
build.nosync/update-sign-tool sign "$key" "$dmg" "$version" "$build" "$minimum" "$days" "$product" "$expected"
