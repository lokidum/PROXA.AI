#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build.nosync
swiftc -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift tests/*.swift -o build.nosync/checks
build.nosync/checks
swiftc -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/Desktop.swift tests/desktop/Identity.swift -o build.nosync/identity
build.nosync/identity
# Test-only Accessibility stand-ins must remain isolated from the app build.
swiftc -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/Desktop.swift tests/desktop/WindowFixture.swift -o build.nosync/window-fixture
build.nosync/window-fixture
swiftc -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" apps/macos/ImageReader.swift tests/desktop/ImageFixture.swift -o build.nosync/image-fixture
build.nosync/image-fixture
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" apps/macos/LocalTutor.swift apps/macos/TutorRequest.swift tools/TutorCheck.swift -o build.nosync/tutor-check
build.nosync/tutor-check
