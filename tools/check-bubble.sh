#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
options=()
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [[ -d "$plugins" ]]; then
    options+=(-Xswiftc -plugin-path -Xswiftc "$plugins")
fi
swift test "${options[@]}" --disable-xctest --disable-automatic-resolution --scratch-path "${PROXA_TEST_BUILD:-build.nosync/components}" -j 3
