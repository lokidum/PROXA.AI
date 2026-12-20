#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build.nosync
swiftc -j 4 -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" \
    core/*.swift apps/macos/LaunchTarget.swift tools/PairPreflight.swift -o build.nosync/pair-preflight
build.nosync/pair-preflight
