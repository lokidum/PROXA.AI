#!/bin/bash
# Release preflight for a built Proxa.app. Read only: it inspects the bundle and the source tree and
# changes nothing, contacts no server and needs no Apple account.
#
#   tools/release-check.sh [path/to/Proxa.app]   report READY or NOT READY, one line per item
#   tools/release-check.sh --strict [Proxa.app]  the same report, but exit 1 when it says NOT READY
#   tools/release-check.sh --self-test           check this script's own parsing on small fixtures
#
# Publishing an update (docs/Build.md, "Publishing an update"). The in-app updater reads the repository's
# GitHub Releases and accepts a release only when all of these hold, so this check prints the exact names:
#   1. Build with PROXA_SIGN_IDENTITY=developer-id, PROXA_NOTARY_PROFILE, PROXA_UPDATE_PUBLIC_KEY, PROXA_CHANNEL
#      (beta only for a version such as 0.121.0-beta.1) and PROXA_DMG=.../Proxa-<version>.dmg.
#   2. tools/release-check.sh --strict <app> says READY.
#   3. tools/update-sign.sh <key> <dmg> <version> <build> writes the signed manifest and its signature.
#   4. Create a GitHub release tagged v<version> (for example v0.120.0 or v0.121.0-beta.1) and attach the
#      DMG, Proxa-<version>.manifest.json and Proxa-<version>.manifest.json.sig, one of each. Mark a beta as
#      a prerelease.
# This script never creates a tag or a release and never contacts GitHub.
#
# Without --strict it always exits 0 after printing a report, so it never fails an ordinary test run. A missing bundle
# exits 2. A failed self-test exits 1. READY means every item below passed. It is a checklist for the
# owner before notarisation. It does not prove that Apple will accept the build or that Gatekeeper
# will open it: only the notary service and a second Mac can show that (docs/Build.md, Release build).
set -u
cd "$(dirname "$0")/.."

# The value of a top-level string key, or nothing.
# Older plutil prints its "no value" message to standard output, so trust the output only on success.
plist_string() { local v; if v=$(plutil -extract "$2" raw -o - "$1" 2>/dev/null); then printf '%s\n' "$v"; fi; }

# True when a top-level key exists in a plist file.
plist_has() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" >/dev/null 2>&1; }

# One of "Developer ID", "Apple Development", "ad hoc", "other", "unsigned", read from `codesign -dvv` text.
signature_kind() {
    local text=$1
    if grep -q '^Authority=Developer ID Application:' <<< "$text"; then echo "Developer ID"
    elif grep -q '^Authority=Apple Development:' <<< "$text"; then echo "Apple Development"
    elif grep -q '^Signature=adhoc' <<< "$text"; then echo "ad hoc"
    elif grep -q '^Authority=' <<< "$text"; then echo "other"
    else echo "unsigned"; fi
}

# 0 when the flags line of `codesign -dvv` text includes the runtime flag.
has_runtime() { grep -Eq '^CodeDirectory .*flags=0x[0-9a-f]+\([^)]*runtime' <<< "$1"; }

# 0 when version $1 is not newer than version $2 (dotted numbers, so 14.0 is not newer than 14.0.0).
version_le() { [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | head -n 1)" == "$1" ]]; }

# The minimum macOS recorded in the executable's Mach-O header.
binary_minos() { vtool -show-build "$1" 2>/dev/null | awk '$1 == "minos" {print $2; exit}'; }

# A plist on stdin as sorted text, so two plists can be compared whatever their layout.
normalise() { plutil -p - 2>/dev/null || true; }

# Usage description keys the source needs. Always the microphone and speech recognition, which
# Voice.swift requests; the others only when the source uses the API that triggers the prompt.
required_usage_keys() {
    local root=$1
    echo NSMicrophoneUsageDescription
    echo NSSpeechRecognitionUsageDescription
    local pair key pattern
    for pair in \
        "NSAudioCaptureUsageDescription|AudioHardwareCreateProcessTap|CATapDescription" \
        "NSAppleEventsUsageDescription|NSAppleScript|NSAppleEventDescriptor" \
        "NSCameraUsageDescription|AVCaptureDevice.*\\.video|AVCaptureSession" \
        "NSContactsUsageDescription|CNContactStore" \
        "NSCalendarsUsageDescription|EKEventStore" \
        "NSLocationUsageDescription|CLLocationManager" \
        "NSPhotoLibraryUsageDescription|PHPhotoLibrary" \
        "NSBluetoothAlwaysUsageDescription|CBCentralManager|CBPeripheralManager"; do
        key=${pair%%|*}
        pattern=${pair#*|}
        if grep -rEq --include='*.swift' "$pattern" "$root/apps/macos" "$root/core" 2>/dev/null; then echo "$key"; fi
    done
}

# Entitlement keys the source needs under the hardened runtime. Always the microphone; the address book
# only when the source uses CNContactStore, which is what triggers the Contacts prompt.
required_entitlement_keys() {
    local root=$1
    echo com.apple.security.device.audio-input
    if grep -rEq --include='*.swift' 'CNContactStore' "$root/apps/macos" "$root/core" 2>/dev/null; then
        echo com.apple.security.personal-information.addressbook
    fi
}

# "v<version> Proxa-<version>.dmg" for MAJOR.MINOR.PATCH with an optional prerelease such as -beta.1, or
# nothing. The updater compares only such versions, so anything else cannot be offered as an update.
update_names() {
    local n='(0|[1-9][0-9]{0,8})' id='(0|[1-9][0-9]{0,8}|[0-9]*[A-Za-z-][0-9A-Za-z-]{0,19})'
    if [[ "$1" =~ ^$n\.$n\.$n(-$id(\.$id)*)?$ ]]; then echo "v$1 Proxa-$1.dmg"; fi
}

# The only channel a version may be sealed with: beta for a prerelease, stable otherwise.
channel_for() { if [[ "$1" == *-* ]]; then echo beta; else echo stable; fi; }

# True for the 44 character base64 form of a 32 byte public key.
update_key_valid() {
    [[ "$1" =~ ^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$ ]] && [[ "$(printf '%s' "$1" | base64 -D 2>/dev/null | wc -c | tr -d ' ')" == 32 ]]
}

# The TeamIdentifier line of codesign -dvv output, or nothing.
signature_team() { sed -n 's/^TeamIdentifier=\([A-Z0-9]\{10\}\)$/\1/p' <<< "$1" | head -n 1; }

# The documents published with a release. None of them is inside the app bundle, so they are read from the tree.
release_documents="README.md SECURITY.md CHANGELOG.md docs/Help.md docs/Support.md docs/Privacy.md docs/Terms.md docs/AccessibilityStatement.md docs/Testers.md"

# Each of those documents under $1 that still holds a placeholder or unreviewed-draft phrase, or is missing.
# It matches these phrases only. A draft worded some other way would pass.
draft_markers() {
    local root=$1 doc
    for doc in $release_documents; do
        if [[ ! -f "$root/$doc" ]]; then echo "$doc(missing)"
        elif grep -qiE 'to be added by the owner|to be chosen by the owner|draft for a lawyer|not yet reviewed by a lawyer|needs a lawyer|not reviewed by|has not reviewed' "$root/$doc"; then echo "$doc"; fi
    done
}

# The exit status for a finished report: 1 only when --strict was given and some item failed.
verdict_status() { # verdict_status strict failed
    if [[ "$1" == 1 && "$2" -gt 0 ]]; then echo 1; else echo 0; fi
}

item() {
    # item PASS|FAIL label detail
    total=$((total + 1))
    if [[ "$1" == FAIL ]]; then failed=$((failed + 1)); fi
    printf '  %-4s  %-24s %s\n' "$1" "$2" "$3"
}

check_bundle() {
    local app=$1 root=$PWD plist="$1/Contents/Info.plist" sig entitled kind detail key missing present
    total=0
    failed=0
    echo "Proxa release check: $app"

    sig=$(codesign -dvv "$app" 2>&1 || true)
    kind=$(signature_kind "$sig")
    if [[ "$kind" == "Developer ID" ]]; then item PASS "signature" "Developer ID Application"
    else item FAIL "signature" "$kind. A release needs Developer ID Application."; fi

    if has_runtime "$sig"; then item PASS "hardened runtime" "runtime flag set"
    else item FAIL "hardened runtime" "runtime flag not set"; fi

    entitled=$(codesign -d --entitlements :- "$app" 2>/dev/null || true)
    local file=apps/macos/Proxa.entitlements
    if [[ -z "$entitled" ]]; then
        item FAIL "entitlements" "none embedded. $file lists the keys a release needs."
    elif [[ "$(normalise <<< "$entitled")" == "$(normalise < "$file")" ]]; then
        item PASS "entitlements" "embedded entitlements equal $file"
    else
        item FAIL "entitlements" "embedded entitlements differ from $file"
    fi

    if [[ -n "$entitled" ]] && grep -q 'com.apple.security.get-task-allow' <<< "$entitled"; then
        item FAIL "get-task-allow" "present. A debugger can attach. Never ship it."
    else
        item PASS "get-task-allow" "absent"
    fi

    local ekey emissing=""
    while IFS= read -r ekey; do
        if ! plist_has "$file" "$ekey"; then emissing="$emissing $ekey"; fi
        if [[ -n "$entitled" ]] && ! grep -q "$ekey" <<< "$entitled"; then emissing="$emissing $ekey(embedded)"; fi
    done < <(required_entitlement_keys "$root")
    if [[ -z "$emissing" ]]; then item PASS "entitlement keys" "every key the source needs is set"
    else item FAIL "entitlement keys" "missing:$emissing"; fi

    missing=""
    present=""
    while IFS= read -r key; do
        if [[ -n "$(plist_string "$plist" "$key")" ]]; then present="$present $key"; else missing="$missing $key"; fi
    done < <(required_usage_keys "$root")
    if [[ -z "$missing" ]]; then item PASS "usage descriptions" "present:$present"
    else item FAIL "usage descriptions" "missing:$missing"; fi

    local minimum
    minimum=$(plist_string "$plist" LSMinimumSystemVersion)
    if [[ -n "$minimum" ]]; then item PASS "minimum macOS" "LSMinimumSystemVersion $minimum"
    else item FAIL "minimum macOS" "LSMinimumSystemVersion missing"; fi

    local minos
    minos=$(binary_minos "$app/Contents/MacOS/Proxa")
    if [[ -z "$minos" || -z "$minimum" ]]; then item FAIL "binary minimum" "could not read the executable's minimum macOS"
    elif version_le "$minos" "$minimum"; then item PASS "binary minimum" "executable needs macOS $minos or later, within $minimum"
    else item FAIL "binary minimum" "executable needs macOS $minos but LSMinimumSystemVersion says $minimum. Release builds set -target."; fi

    local short build
    short=$(plist_string "$plist" CFBundleShortVersionString)
    build=$(plist_string "$plist" CFBundleVersion)
    if [[ -n "$short" && "$build" =~ ^[0-9]+$ ]]; then item PASS "version and build" "$short (build $build)"
    else item FAIL "version and build" "version '${short}' build '${build}': need a version and a whole number build"; fi

    local names
    names=$(update_names "$short")
    if [[ -n "$names" ]]; then item PASS "update version" "$short can be offered by the in-app updater"
    else item FAIL "update version" "'${short}' is not MAJOR.MINOR.PATCH (optionally -beta.N), so the in-app updater cannot compare it"; fi

    local channel
    channel=$(plist_string "$plist" ProxaChannel)
    if [[ -n "$channel" && "$channel" == "$(channel_for "$short")" ]]; then item PASS "update channel" "$channel"
    else item FAIL "update channel" "ProxaChannel '${channel}' but version $short needs $(channel_for "$short"). Set PROXA_CHANNEL."; fi

    if update_key_valid "$(plist_string "$plist" ProxaUpdateKey)"; then item PASS "update key" "ProxaUpdateKey pinned"
    else item FAIL "update key" "ProxaUpdateKey missing or malformed. Set PROXA_UPDATE_PUBLIC_KEY (tools/update-key.sh)."; fi

    local team sealed
    team=$(signature_team "$sig")
    sealed=$(plist_string "$plist" ProxaTeamID)
    if [[ -n "$team" && "$team" == "$sealed" ]]; then item PASS "update team" "ProxaTeamID $sealed equals the signature's team"
    else item FAIL "update team" "ProxaTeamID '${sealed}' does not equal the signature's team '${team}'"; fi

    if xcrun stapler validate "$app" >/dev/null 2>&1; then item PASS "stapled ticket" "present"
    else item FAIL "stapled ticket" "none. Notarise and staple (docs/Build.md, Release build)."; fi

    # Chrome's and Brave's private strings must match the browsers on the release Mac: Proxa refuses a browser more
    # than two majors newer than its table (core/PrivateWindowChromium.swift), and a changed string would be missed.
    local strings
    if strings=$(tools/chromium-private-strings.sh 2>&1); then
        if [[ "$strings" == "$(cat core/ChromiumPrivateStrings.swift)" ]]; then
            item PASS "browser strings" "core/ChromiumPrivateStrings.swift matches the installed Chrome and Brave"
        else
            item FAIL "browser strings" "differ from the installed browsers. Run tools/chromium-private-strings.sh > core/ChromiumPrivateStrings.swift"
        fi
    else
        item FAIL "browser strings" "could not be checked: ${strings##*: }. Install Chrome and Brave on the release Mac."
    fi

    local drafts
    drafts=$(draft_markers "$root" | tr '\n' ' ')
    if [[ -z "$drafts" ]]; then item PASS "release documents" "no placeholder or unreviewed-draft phrase found"
    else item FAIL "release documents" "placeholder, unreviewed-draft phrase or missing file: ${drafts% }"; fi

    if [[ "$failed" == 0 ]]; then
        echo "READY: all $total items passed."
        echo "Publish as an update: run tools/update-sign.sh, then a GitHub release tagged ${names% *} with the assets ${names#* }, Proxa-$short.manifest.json and Proxa-$short.manifest.json.sig (docs/Build.md, Publishing an update)."
    else
        echo "NOT READY: $failed of $total items failed."
    fi
}

self_test() {
    local dir passed=0 text
    dir=$(mktemp -d "${TMPDIR:-/tmp}/proxa-release-check.XXXXXX") || exit 1
    local fails=0
    expect() { # expect label expected actual
        if [[ "$2" == "$3" ]]; then passed=$((passed + 1)); else echo "FAIL $1: expected '$2' got '$3'" >&2; fails=$((fails + 1)); fi
    }
    cat > "$dir/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleShortVersionString</key><string>1.2.3</string>
<key>CFBundleVersion</key><string>45</string>
<key>NSMicrophoneUsageDescription</key><string>Listen.</string>
<key>NSSpeechRecognitionUsageDescription</key><string></string>
</dict></plist>
PLIST
    cat > "$dir/a.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>com.apple.security.device.audio-input</key><true/>
</dict></plist>
PLIST
    cat > "$dir/b.plist" <<'PLIST'
<plist version="1.0">
<dict><key>com.apple.security.device.audio-input</key>
<true/></dict>
</plist>
PLIST
    cat > "$dir/c.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>com.apple.security.device.audio-input</key><true/>
<key>com.apple.security.get-task-allow</key><true/>
</dict></plist>
PLIST
    expect "version" "1.2.3" "$(plist_string "$dir/Info.plist" CFBundleShortVersionString)"
    expect "build" "45" "$(plist_string "$dir/Info.plist" CFBundleVersion)"
    expect "present key" "Listen." "$(plist_string "$dir/Info.plist" NSMicrophoneUsageDescription)"
    expect "empty key" "" "$(plist_string "$dir/Info.plist" NSSpeechRecognitionUsageDescription)"
    expect "absent key" "" "$(plist_string "$dir/Info.plist" LSMinimumSystemVersion)"
    plist_has "$dir/c.plist" "com.apple.security.get-task-allow" && text=yes || text=no
    expect "get-task-allow found" "yes" "$text"
    plist_has "$dir/a.plist" "com.apple.security.get-task-allow" && text=yes || text=no
    expect "get-task-allow absent" "no" "$text"
    expect "same plist, other layout" "$(normalise < "$dir/a.plist")" "$(normalise < "$dir/b.plist")"
    [[ "$(normalise < "$dir/a.plist")" != "$(normalise < "$dir/c.plist")" ]] && text=differ || text=same
    expect "different plists differ" "differ" "$text"
    expect "adhoc kind" "ad hoc" "$(signature_kind $'Identifier=x\nSignature=adhoc\nTeamIdentifier=not set')"
    expect "developer id kind" "Developer ID" "$(signature_kind $'Authority=Developer ID Application: Example (ABCDE12345)\nAuthority=Apple Root CA')"
    expect "development kind" "Apple Development" "$(signature_kind $'Authority=Apple Development: Example (ABCDE12345)')"
    expect "unsigned kind" "unsigned" "$(signature_kind $'Identifier=x')"
    has_runtime $'CodeDirectory v=20500 size=300 flags=0x10000(runtime) hashes=3+2' && text=yes || text=no
    expect "runtime flag" "yes" "$text"
    has_runtime $'CodeDirectory v=20400 size=300 flags=0x2(adhoc) hashes=3+2' && text=yes || text=no
    expect "no runtime flag on adhoc" "no" "$text"
    has_runtime $'CodeDirectory v=20500 size=300 flags=0x10002(adhoc,runtime) hashes=3+2' && text=yes || text=no
    expect "runtime with adhoc" "yes" "$text"
    version_le 14.0 14.0.0 && text=yes || text=no
    expect "equal versions" "yes" "$text"
    version_le 14.0 27.2 && text=yes || text=no
    expect "older is within newer" "yes" "$text"
    version_le 27.2 14.0 && text=yes || text=no
    expect "newer is not within older" "no" "$text"
    version_le 9.0 14.0 && text=yes || text=no
    expect "numeric not text order" "yes" "$text"
    mkdir -p "$dir/src/apps/macos" "$dir/src/core"
    echo 'let tap = AudioHardwareCreateProcessTap(a, &b)' > "$dir/src/apps/macos/Tap.swift"
    text=$(required_usage_keys "$dir/src" | tr '\n' ' ')
    expect "usage keys from source" "NSMicrophoneUsageDescription NSSpeechRecognitionUsageDescription NSAudioCaptureUsageDescription " "$text"
    text=$(required_entitlement_keys "$dir/src" | tr '\n' ' ')
    expect "entitlements without contacts" "com.apple.security.device.audio-input " "$text"
    echo 'let s = CNContactStore()' > "$dir/src/apps/macos/Mail.swift"
    text=$(required_entitlement_keys "$dir/src" | tr '\n' ' ')
    expect "entitlements with contacts" "com.apple.security.device.audio-input com.apple.security.personal-information.addressbook " "$text"
    plist_has apps/macos/Proxa.entitlements "com.apple.security.personal-information.addressbook" && text=yes || text=no
    expect "repo entitlements carry address book" "yes" "$text"
    expect "update names" "v0.119.2 Proxa-0.119.2.dmg" "$(update_names 0.119.2)"
    expect "update names 1.10.0" "v1.10.0 Proxa-1.10.0.dmg" "$(update_names 1.10.0)"
    expect "two part version" "" "$(update_names 1.10)"
    expect "leading zero" "" "$(update_names 01.2.3)"
    expect "beta bundle version" "v0.121.0-beta.1 Proxa-0.121.0-beta.1.dmg" "$(update_names 0.121.0-beta.1)"
    expect "empty prerelease" "" "$(update_names 1.2.3-)"
    expect "odd prerelease" "" "$(update_names '1.2.3-be$ta')"
    expect "prerelease leading zero" "" "$(update_names 1.2.3-beta.01)"
    expect "build in bundle version" "" "$(update_names 1.2.3+4)"
    expect "beta channel" "beta" "$(channel_for 0.121.0-beta.1)"
    expect "stable channel" "stable" "$(channel_for 0.121.0)"
    update_key_valid "$(printf 'A%.0s' {1..43})=" && text=yes || text=no
    expect "update key format" "yes" "$text"
    update_key_valid "short=" && text=yes || text=no
    expect "short update key" "no" "$text"
    update_key_valid "$(printf 'A%.0s' {1..42})B=" && text=yes || text=no
    expect "non canonical update key" "no" "$text"
    expect "signature team" "ABCDE12345" "$(signature_team $'Identifier=x\nTeamIdentifier=ABCDE12345')"
    expect "ad hoc team" "" "$(signature_team $'Identifier=x\nTeamIdentifier=not set')"
    expect "path trick" "" "$(update_names '1.2.3/../x')"
    expect "strict and ready" "0" "$(verdict_status 1 0)"
    expect "strict and not ready" "1" "$(verdict_status 1 2)"
    expect "not strict and not ready" "0" "$(verdict_status 0 2)"
    expect "not strict and ready" "0" "$(verdict_status 0 0)"
    local doc
    mkdir -p "$dir/clean/docs" "$dir/draft/docs" "$dir/empty"
    for doc in $release_documents; do
        echo 'Contact: hello' > "$dir/clean/$doc"
        echo 'Contact: hello' > "$dir/draft/$doc"
    done
    expect "clean documents pass" "" "$(draft_markers "$dir/clean")"
    echo 'Contact: [contact to be added by the owner]' > "$dir/draft/SECURITY.md"
    expect "placeholder contact fails" "SECURITY.md" "$(draft_markers "$dir/draft")"
    # The real marker sentences from the documents, each alone in an otherwise clean set.
    marker_case() { # marker_case label document sentence
        printf '%s\n' "$3" > "$dir/clean/$2"
        expect "$1" "$2" "$(draft_markers "$dir/clean")"
        echo 'Contact: hello' > "$dir/clean/$2"
    }
    marker_case "privacy draft fails" docs/Privacy.md '**Draft, not yet reviewed by a lawyer.**'
    marker_case "terms draft fails" docs/Terms.md '**Draft outline only. This needs a lawyer before anyone is asked to agree to it. It is not legal advice and is not in force.**'
    marker_case "terms governing law fails" docs/Terms.md 'These terms are governed by the law of an Australian state or territory, to be chosen by the owner with a lawyer.'
    marker_case "statement draft fails" docs/AccessibilityStatement.md '**Draft. Not reviewed by an accessibility specialist or a lawyer.**'
    marker_case "tester form draft fails" docs/Testers.md 'No outside tester has used Proxa yet. A lawyer has not reviewed the consent form.'
    echo '**Draft for a lawyer to review.**' > "$dir/draft/docs/Terms.md"
    expect "lawyer marker fails" "SECURITY.md docs/Terms.md " "$(draft_markers "$dir/draft" | tr '\n' ' ')"
    expect "missing documents fail" "$(wc -w <<< "$release_documents" | tr -d ' ')" "$(draft_markers "$dir/empty" | grep -c 'missing')"
    rm -rf -- "$dir"
    if [[ "$fails" == 0 ]]; then
        echo "Release check self-test: $passed checks passed"
        exit 0
    fi
    exit 1
}

strict=0
app=""
for arg in "$@"; do
    case "$arg" in
        --self-test) self_test ;;
        --strict) strict=1 ;;
        *) app=$arg ;;
    esac
done
if [[ -z "$app" ]]; then app="$HOME/Applications/Proxa.app"; fi
if [[ ! -d "$app/Contents" ]]; then
    echo "No app bundle at $app. Pass the path to a built Proxa.app." >&2
    exit 2
fi
check_bundle "$app"
exit "$(verdict_status "$strict" "$failed")"
