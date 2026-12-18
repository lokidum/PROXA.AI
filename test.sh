#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build.nosync
swiftc -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift tests/*.swift -o build.nosync/checks
build.nosync/checks
