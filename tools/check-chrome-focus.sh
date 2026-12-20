#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build.nosync
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" \
  core/*.swift apps/macos/{BrowserManual,CanvaInsertion,CanvaReplacement,CanvaDownload,LocalSearchTree,SpokenToolbar,ActionObservation,ButtonBinding,BrowserFocus,PointerEvidence,AXSelection}.swift \
  tools/ChromeFocusCheck.swift -o build.nosync/chrome-focus-check
build.nosync/chrome-focus-check
