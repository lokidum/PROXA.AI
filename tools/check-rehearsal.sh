#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -f "$work"/check "$work"/time.aiff "$work"/stop.aiff "$work"/short.aiff && rmdir "$work"' EXIT
swiftc -D DEBUG -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/*.swift apps/macos/DesignSystem/*.swift -o "$work/check"
say -v Karen -o "$work/time.aiff" 'What time is it? [[slnc 4000]]'
say -v Karen -o "$work/stop.aiff" 'Proxa stop. [[slnc 4000]]'
say -v Karen -o "$work/short.aiff" 'Stop. [[slnc 4000]]'
"$work/check" --rehearsal-test "$work/time.aiff" "$work/stop.aiff" "$work/short.aiff" "$@"
