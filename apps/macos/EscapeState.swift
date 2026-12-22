import AppKit

@MainActor extension App {
    /// True when Stop would stop something. Plain Escape then stops first (core/EscapeRoute.swift). Anything in
    /// doubt counts as running. Every thing `interrupt` in apps/macos/main.swift stops, and everything `endDrive`,
    /// `resetIsland` and `Desktop.cancel` clear, is checked here; a test (tests/AccessSurfaceTests.swift) lists both
    /// side by side and fails when Stop gains one this misses.
    var stopHasWork:Bool {
        // A first run practice capture and the setup Stop demo: setup's own work.
        if firstRun.capture != nil || firstRun.demoRunning { return true }
        if gaze.dwelling { return true }
        if agentHasWork { return true }
        // Every updater state Stop can end, including a check and a verified update waiting for Install.
        if UpdateController.shared.state.active { return true }
        // A parked guided lesson, kept until Stop clears it.
        if guideLoop.busy { return true }
        return setupBlocker != nil
    }

    /// Everything Stop counts as work except setup's own capture and demo.
    var workBesidesSetup:Bool { setupBlocker != nil }

    /// What keeps Voice setup closed, first match wins, with its own line (core/VoiceReportRoute.swift,
    /// `SetupGate.Cause`). The same facts Stop counts (`stopHasWork` adds only setup's own work, dwell's cooldown
    /// lock, a parked guided lesson past its window and the updater's idle states), so the two lists can never drift apart. Dwell counts here only while
    /// it is about to act, and the updater only while it downloads, checks a download or installs: a verified update
    /// waiting for Install, or a dwell cooldown, would otherwise keep setup closed until a Stop.
    var setupBlocker:SetupGate.Cause? {
        if agentExecutor.reviewing || island.request != nil { return .reviewCard }
        // The agent: queued work, a running or checked step, a card, a late approval, a held context menu.
        if agentHasWork { return .agentStep }
        // Listening, Drive and the talk key.
        if model.continuous { return .drive }
        if model.active || model.recording || model.finishing || voice.active { return .listening }
        if shortcutHeld() { return .listening }
        // The wake listener's hand-off to a capture (settling, handing over, capturing or closing).
        if wakeListener.handoffPhase != .idle { return .listening }
        if model.meetingLive { return .meeting }
        if model.checking || model.guided || model.approvalListening { return .other }
        // Meeting listening, checked directly as well as through the console's mirror.
        if meetingRecords.listening { return .meeting }
        if island.phase != .idle && island.phase != .completed { return .other }
        if island.planRun != nil || island.paused { return .other }
        if island.reading { return .readingAloud }
        if island.imageImport != nil || island.numbersID != nil || numberOverlay.live { return .other }
        // Window numbers and a native search, which hold Desktop's window and search leases.
        if island.windowNumbers != nil || island.searchPID != nil || island.queued != nil || island.launchPlan != nil { return .other }
        if gaze.aboutToAct { return .dwell }
        if pointerDriver.active || bubble.pointing { return .other }
        // Work `revokeWork` and `Desktop.cancel` drop: dictation, its target and insertion, and an email.
        if dictationInsertion != nil || dictationCapture.rewrite != nil { return .dictation }
        if dictationPending != nil || dictationBinding != nil { return .dictationWaiting }
        if emailFlow.active { return .other }
        if editorSession.busy || pointLesson.busy || pointer.busy || guideLoop.lessonRunning { return .other }
        if guideLoop.parkedRecently { return .lessonPaused }
        // Drive's own work that `endDrive` ends: a drive task or launch, a guide being prepared, a browser guide, a
        // Canva arrival, offers waiting for an answer, a pair, results being read, a draft or wording capture.
        if driveTask != nil || pendingDriveLaunch != nil || guidePreparation != nil || browserGuide != nil { return .other }
        if canvaArrival.pending != nil || canvaFollowUp != nil || searchOffer != nil || pairRun != nil { return .other }
        if observationTask != nil || resultSession.read != nil || draftCapture != nil || wordingCapture != nil { return .other }
        // Mission Control opened by a command.
        if AppCycleWatch.shared.missionShowing { return .other }
        // Saved memory work that Stop cancels.
        if MemoryWork.shared.working { return .other }
        if ReadAloud.speaking { return .readingAloud }
        if video.busy || video.exporting { return .other }
        if tutor.reading { return .readingAloud }
        if tutor.researching || tutor.thinking || meetingAssistant.thinking { return .other }
        if subtitles.phase == .consent { return .subtitlesQuestion }
        if subtitles.phase == .starting { return .subtitlesStarting }
        if [.listening, .meeting].contains(subtitles.phase) { return .subtitlesOn }
        return SetupGate.updateCause(UpdateController.shared.state)
    }

    /// Agent and Talk once work: queued work, a running or checked step, a review card, a late approval, a held
    /// context menu or drag. Stop counts it as work, and setup refuses to open over it (apps/macos/VoiceSetup.swift).
    var agentHasWork:Bool {
        agentWork != nil || agentExecutor.busy || agentExecutor.reviewing || agentExecutor.pointerMac.holding != nil
    }
}
