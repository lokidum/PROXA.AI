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
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/LessonReference.swift apps/macos/LessonFile.swift tools/LessonFileCheck.swift -o build.nosync/lesson-file-check
build.nosync/lesson-file-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/LessonReference.swift apps/macos/LessonFile.swift apps/macos/BundledManual.swift tools/BundledManualCheck.swift -o build.nosync/bundled-manual-check
build.nosync/bundled-manual-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/BrowserManual.swift apps/macos/CanvaInsertion.swift apps/macos/CanvaReplacement.swift apps/macos/CanvaDownload.swift apps/macos/LocalSearchTree.swift apps/macos/SpokenToolbar.swift apps/macos/ActionObservation.swift apps/macos/ButtonBinding.swift apps/macos/BrowserFocus.swift apps/macos/PointerEvidence.swift tools/BrowserManualCheck.swift -o build.nosync/browser-manual-check
build.nosync/browser-manual-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/LessonReference.swift core/PublisherGuide.swift core/PublisherChapter.swift core/ChapterIndex.swift apps/macos/LessonFile.swift apps/macos/BundledManual.swift apps/macos/PublisherManual.swift tools/PublisherManualCheck.swift -o build.nosync/publisher-check
build.nosync/publisher-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/LessonReference.swift core/PublisherGuide.swift core/PublisherChapter.swift core/ChapterIndex.swift apps/macos/LessonFile.swift apps/macos/BundledManual.swift apps/macos/PublisherManual.swift apps/macos/TaskMatcher.swift apps/macos/GuideResearch.swift tools/GuideResearchCheck.swift -o build.nosync/research-check
build.nosync/research-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/LessonReference.swift core/PublisherGuide.swift core/PublisherChapter.swift core/ChapterIndex.swift apps/macos/LessonFile.swift apps/macos/BundledManual.swift apps/macos/PublisherManual.swift apps/macos/TaskMatcher.swift apps/macos/GuideResearch.swift tools/ChapterCheck.swift -o build.nosync/chapter-check
build.nosync/chapter-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/LessonReference.swift apps/macos/LessonFile.swift apps/macos/LocalTutor.swift apps/macos/ReferenceTutor.swift tools/ReferenceTutorCheck.swift -o build.nosync/reference-check
build.nosync/reference-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" apps/macos/LocalTutor.swift apps/macos/TutorRequest.swift apps/macos/LoopbackHTTP.swift tools/QwenProbe.swift tools/ModelComparison.swift -o build.nosync/model-comparison
build.nosync/model-comparison
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/LoopbackHTTP.swift apps/macos/Planner.swift tools/AgentLoopCheck.swift -o build.nosync/agent-loop-check
build.nosync/agent-loop-check
tools/check-local-vision.sh
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" apps/macos/PointTutor.swift tools/PointTutorCheck.swift -o build.nosync/point-tutor-check
build.nosync/point-tutor-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/ScreenBinding.swift apps/macos/ScreenBindingMac.swift tools/PointerOcclusionCheck.swift -o build.nosync/occlusion-check
build.nosync/occlusion-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/MemoryStore.swift apps/macos/MemoryWork.swift apps/macos/MeetingVault.swift apps/macos/LoginItem.swift tools/MemoryStoreCheck.swift -o build.nosync/memory-check
build.nosync/memory-check --check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift tools/InjectionCheck.swift -o build.nosync/injection-check
build.nosync/injection-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift tools/StopMatrixCheck.swift -o build.nosync/stop-matrix-check
build.nosync/stop-matrix-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/LoopbackHTTP.swift apps/macos/Planner.swift tools/ModelPickerCheck.swift -o build.nosync/model-picker-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" apps/macos/LoopbackHTTP.swift tools/LoopbackCheck.swift -o build.nosync/loopback-check
build.nosync/loopback-check
build.nosync/model-picker-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift tools/WakeGateCheck.swift -o build.nosync/wake-gate-check
build.nosync/wake-gate-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/WakeListener.swift apps/macos/WakeArmer.swift tools/WakeListenerCheck.swift -o build.nosync/wake-listener-check
build.nosync/wake-listener-check
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/LoopbackHTTP.swift apps/macos/Planner.swift apps/macos/ClaudePlanner.swift tools/CloudPlannerCheck.swift -o build.nosync/cloud-planner-check
build.nosync/cloud-planner-check
# The updater engine with a fake network, disk image and inspector over real temporary files. No network.
swiftc -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/proxa-modules" core/*.swift apps/macos/Updater.swift tools/UpdateSigner.swift tools/UpdaterCheck.swift -o build.nosync/updater-check
build.nosync/updater-check
# The owner's key scripts: instructions only, and refusals before anything is built or generated.
tools/update-key.sh >/dev/null
if tools/update-key.sh generate relative/key >/dev/null 2>&1; then echo "update-key.sh accepted a relative path" >&2; exit 1; fi
if tools/update-key.sh generate "$PWD/build.nosync/key" >/dev/null 2>&1; then echo "update-key.sh accepted a path inside the repository" >&2; exit 1; fi
if tools/update-sign.sh >/dev/null 2>&1; then echo "update-sign.sh ran without arguments" >&2; exit 1; fi
if tools/update-sign.sh relative/key x.dmg 1.2.0 4 >/dev/null 2>&1; then echo "update-sign.sh accepted a relative key path" >&2; exit 1; fi
if tools/update-sign.sh "$PWD/build.nosync/key" x.dmg 1.2.0 4 >/dev/null 2>&1; then echo "update-sign.sh accepted a key inside the repository" >&2; exit 1; fi
if out=$(tools/update-sign.sh "$PWD/build.nosync/key" x.dmg 1.2.0 4 2>&1); then :; fi
case "$out" in *"inside the repository"*) ;; *) echo "update-sign.sh did not name the repository refusal" >&2; exit 1 ;; esac
if out=$(EXPECTED_PUBLIC_KEY=short tools/update-sign.sh "${TMPDIR:-/tmp}/proxa-no-such-key" x.dmg 1.2.0 4 2>&1); then
    echo "update-sign.sh accepted a malformed EXPECTED_PUBLIC_KEY" >&2; exit 1
fi
case "$out" in *"EXPECTED_PUBLIC_KEY"*) ;; *) echo "update-sign.sh did not check EXPECTED_PUBLIC_KEY first" >&2; exit 1 ;; esac
echo "Update key scripts: instructions printed, relative and in-repository key paths refused by both scripts, malformed EXPECTED_PUBLIC_KEY refused before signing, nothing generated"
tools/check-logs.sh
tools/release-check.sh --self-test
tools/sbom.sh --check
