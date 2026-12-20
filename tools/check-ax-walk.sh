#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d /private/tmp/proxa-ax-walk.XXXXXX)
trap 'rm -f "$dir/measure"; rmdir "$dir"' EXIT
swiftc -parse-as-library -O -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" tools/AXWalkMeasure.swift -o "$dir/measure"
"$dir/measure" "$@"
