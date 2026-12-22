import AppKit

@MainActor extension App {
    /// True when Stop would stop something. Plain Escape then stops first (core/EscapeRoute.swift). Anything in
    /// doubt counts as running. Every thing `interrupt` in apps/macos/main.swift stops, and everything `endDrive`,
    /// `resetIsland` and `Desktop.cancel` clear, is checked here; a test (tests/AccessSurfaceTests.swift) lists both
    /// side by side and fails when Stop gains one this misses.
    var stopHasWork:Bool {
        // Listening, Drive and the talk key.
        if model.continuous || model.active || model.recording || model.finishing || voice.active { return true }
        if shortcutHeld() { return true }
        // The wake listener's hand-off to a capture (settling, handing over, capturing or closing).
        if wakeListener.handoffPhase != .idle { return true }
        if model.checking || model.guided || model.meetingLive || model.approvalListening { return true }
        // Meeting listening, checked directly as well as through the console's mirror.
        if meetingRecords.listening { return true }
        if island.phase != .idle && island.phase != .completed { return true }
        if island.request != nil || island.planRun != nil || island.reading || island.paused { return true }
        if island.imageImport != nil || island.numbersID != nil || numberOverlay.live { return true }
        // Window numbers and a native search, which hold Desktop's window and search leases.
        if island.windowNumbers != nil || island.searchPID != nil || island.queued != nil || island.launchPlan != nil { return true }
        // The agent: queued work, a running or checked step, a card, a late approval, a held context menu.
        if agentWork != nil || agentExecutor.busy || agentExecutor.reviewing || agentExecutor.pointerMac.holding != nil { return true }
        if pointerDriver.active || bubble.pointing || gaze.dwelling { return true }
        // Work `revokeWork` and `Desktop.cancel` drop: dictation, its target and insertion, and an email.
        if dictationInsertion != nil || dictationPending != nil || dictationBinding != nil || dictationCapture.rewrite != nil { return true }
        if emailFlow.active { return true }
        if editorSession.busy || pointLesson.busy || pointer.busy || guideLoop.busy { return true }
        // Drive's own work that `endDrive` ends: a drive task or launch, a guide being prepared, a browser guide, a
        // Canva arrival, offers waiting for an answer, a pair, results being read, a draft or wording capture.
        if driveTask != nil || pendingDriveLaunch != nil || guidePreparation != nil || browserGuide != nil { return true }
        if canvaArrival.pending != nil || canvaFollowUp != nil || searchOffer != nil || pairRun != nil { return true }
        if observationTask != nil || resultSession.read != nil || draftCapture != nil || wordingCapture != nil { return true }
        // A first run practice capture, and Mission Control opened by a command.
        if firstRun.capture != nil || AppCycleWatch.shared.missionShowing { return true }
        // Saved memory work that Stop cancels.
        if MemoryWork.shared.working { return true }
        if ReadAloud.speaking || video.busy || video.exporting { return true }
        if tutor.researching || tutor.reading || tutor.thinking || meetingAssistant.thinking { return true }
        if [.consent, .starting, .listening, .meeting].contains(subtitles.phase) { return true }
        return UpdateController.shared.state.active
    }
}
