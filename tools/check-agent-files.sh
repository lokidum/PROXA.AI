#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build.nosync
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" \
  core/*.swift apps/macos/{LaunchTarget,BrowserManual,AgentFiles,Desktop,BrowserFocus,CanvaInsertion,CanvaReplacement,CanvaDownload,LocalSearchTree,SpokenToolbar,ActionObservation,ButtonBinding,PointerEvidence}.swift \
  tools/AgentFileCheck.swift -o build.nosync/agent-file-check
build.nosync/agent-file-check
