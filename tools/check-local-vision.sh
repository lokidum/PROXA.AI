#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build.nosync
swiftc -parse-as-library -D VISION_COMPARISON -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" \
    apps/macos/LocalTutor.swift apps/macos/LoopbackHTTP.swift tools/QwenProbe.swift tools/VisionComparison.swift -o build.nosync/vision-comparison
exec build.nosync/vision-comparison "$@"
