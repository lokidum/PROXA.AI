import AppKit
import AVFoundation
import Speech
import Observation

/// Presentation only. A path update does not authorise a lookup or disable local work.
@MainActor @Observable final class BubbleFeedback {
    @ObservationIgnored private var path: NetworkWatch.Subscription?
    var offline = false
    var partial = false {
        didSet { if partial && retryCue != nil { clearRetryCue() } }
    }
    private(set) var retryCue: String?
    @ObservationIgnored private var retryExpiry: Task<Void, Never>?
    var stopped = false
    var pointing = false
    private(set) var recent: Island.Outcome = .notice
    var verified: Bool { recent == .verified }
    @ObservationIgnored private var confirmation: Task<Void, Never>?

    func observeNetwork() {
        guard path == nil else { return }
        path = NetworkWatch.shared.subscribe { [weak self] snapshot in
            guard let self, self.path != nil else { return }
            self.offline = snapshot.offline
        }
    }

    func close() {
        path?.cancel()
        path = nil
        clearRetryCue()
        clearConfirmation()
    }

    @ObservationIgnored private var observedCue = false
    @ObservationIgnored private var observedBadge = false

    func showObservedChange(_ message:String) {
        showRetryCue(message)
        confirm()
        observedCue = true
        observedBadge = true
    }

    func clearObservedChange() {
        if observedCue { clearRetryCue() }
        if observedBadge { clearConfirmation() }
    }

    func clearRetryCue() {
        observedCue = false
        retryExpiry?.cancel()
        retryExpiry = nil
        retryCue = nil
        // A cue already given to this turn is still announced: clearing the bubble never drops a failure.
    }

    /// Counts every cue shown, so a late line can tell whether a newer cue came first.
    private(set) var cuesShown = 0

    /// True while a caption is being shown: see `asCaption`.
    @ObservationIgnored private static var captioning = false

    /// Runs `body` with every cue it shows treated as a caption: shown, never announced by the turn. The page reader
    /// uses it for the words it is reading aloud, and announces the few lines that need it itself.
    static func asCaption(_ body:() -> Void) {
        let outer = captioning
        captioning = true
        defer { captioning = outer }
        body()
    }

    /// A caption of words being read aloud: shown in the bubble, never announced.
    func showCaption(_ text: String,duration:Duration = .seconds(2)) {
        showRetryCue(text,duration:duration,told:nil)
    }

    /// Shows a cue in the bubble for at least four seconds, or until the next command clears it, and announces it for
    /// VoiceOver at the end of this turn (core/CueTurn.swift). `told` says what the cue is, from the call site: a
    /// retry cue is a failure or refusal by default, `.status` also becomes the status line (the old `spokenCue`),
    /// `.progress` is a passing line, and nil is a cue whose caller has already announced it.
    func showRetryCue(_ text: String,duration:Duration = .seconds(2),told:CueTurn.Kind? = .failure) {
        cuesShown += 1
        // Replace what is shown, but append to the turn: a later cue never erases an earlier failure.
        observedCue = false
        retryExpiry?.cancel()
        retryExpiry = nil
        retryCue = text
        let visible = CueTurn.visible(duration)
        retryExpiry = Task { [weak self] in
            do { try await Task.sleep(for: visible) } catch { return }
            guard !Task.isCancelled else { return }
            self?.clearRetryCue()
        }
        if let told, !Self.captioning {
            turnCues.append(CueTurn.Cue(text:text,kind:told))
            scheduleTurn()
        }
    }

    // MARK: One turn's announcements

    @ObservationIgnored private var turnCues: [CueTurn.Cue] = []
    @ObservationIgnored private var turnReady = false
    @ObservationIgnored private var turnStatus: String?
    @ObservationIgnored private var turnScheduled = false

    private var owner: App? { NSApp.delegate as? App }

    /// "Drive ready" for this turn. Said at the end of the turn, after any reason shown in the same turn.
    func readyAtTurnEnd() {
        turnReady = true
        scheduleTurn()
    }

    private func scheduleTurn() {
        guard !turnScheduled else { return }
        turnScheduled = true
        // The status at the start of the turn: only a line set after this was announced in this turn.
        turnStatus = owner?.model.status
        // The main queue runs this after the code that asked, so every cue of the same turn is in.
        let finish: @MainActor () -> Void = { [weak self] in self?.finishTurn() }
        if let owner { owner.afterTurn(finish) } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { finish() } }
        }
    }

    private func finishTurn() {
        // Ready only while Drive is still on: a Stop in the same turn has said "Stopped" and that stands.
        let cues = turnCues, before = turnStatus
        let ready = turnReady && owner?.model.continuous == true
        turnCues = []
        turnReady = false
        turnStatus = nil
        turnScheduled = false
        let status = owner?.model.status
        let reported:String? = status != before ? status : nil
        let plan = CueTurn.plan(ready:ready,cues:cues,reported:reported,speaking:ReadAloud.speaking)
        for step in plan {
            switch step {
            case .status(let text):
                // The status line and its high priority announcement, the same path as before.
                if let owner { owner.reportCaptureStatus(text) } else { Self.announce(text,.high) }
            case .announce(let text): Self.announce(text,.high)
            case .quiet(let text): Self.announce(text,.low)
            case .later(let text,let status): afterReading(text,status:status)
            }
        }
    }

    @ObservationIgnored private var waiting: [(text:String,status:Bool)] = []
    @ObservationIgnored private var waiter: Task<Void,Never>?

    /// A failure given while Proxa reads aloud: said as soon as the reading ends, so it is never lost and never
    /// spoken over the reading.
    private func afterReading(_ text: String,status:Bool) {
        waiting.append((text,status))
        guard waiter == nil else { return }
        waiter = Task { @MainActor [weak self] in
            while ReadAloud.speaking {
                do { try await Task.sleep(for:.milliseconds(250)) } catch { return }
            }
            guard let self else { return }
            let lines = self.waiting
            self.waiting = []
            self.waiter = nil
            for line in lines {
                if line.status, let owner = self.owner { owner.reportCaptureStatus(line.text) } else { Self.announce(line.text,.high) }
            }
        }
    }

    /// The accessibility announcement path. Never spoken through ReadAloud, so Drive never hears itself.
    static func announce(_ text: String,_ priority: NSAccessibilityPriorityLevel) {
        if let check = (NSApp.delegate as? App)?.announcedForCheck {
            // The smoke check reads the order and priority here and nothing is posted.
            check(text, priority == .high ? .high : .low)
            return
        }
        NSAccessibility.post(element:NSApp as Any,notification:.announcementRequested,
                             userInfo:[.announcement:text,.priority:priority.rawValue])
    }

    func clearConfirmation() {
        observedBadge = false
        confirmation?.cancel()
        confirmation = nil
        recent = .notice
    }

    func confirm(_ outcome: Island.Outcome = .verified) {
        clearConfirmation()
        guard outcome != .notice else { return }
        recent = outcome
        confirmation = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(1200)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.clearConfirmation()
        }
    }
}

@MainActor extension App {
    /// An approval may listen for an answer. Keep the question visible and
    /// leave microphone visibility to the separate recording indicator.
    var bubbleState: ProxaState {
        if island.phase == .approval || subtitles.phase == .consent { return .waiting }
        if island.paused || island.phase == .held { return .paused }
        if island.phase == .working {
            return island.reading || island.planRun != nil ? .working : .driving
        }
        if video.exporting || video.busy { return .working }
        if model.meetingLive || subtitles.phase == .listening || subtitles.phase == .meeting {
            return .transcribing
        }
        if model.finishing || (model.recording && bubble.partial) { return .transcribing }
        if tutor.researching || tutor.reading || tutor.library.loading { return .researching }
        if bubble.pointing || tutor.thinking || meetingAssistant.thinking || model.checking ||
           island.phase == .thinking || subtitles.phase == .starting { return .thinking }
        if tutor.chapterPrompt != nil || model.recovered || !model.editorPrompt.isEmpty { return .waiting }
        if model.recording { return .listening }
        if subtitles.phase == .failed || island.outcome == .failed { return .stuck }
        if bubble.verified && island.phase == .completed { return .done }
        if bubble.stopped { return .paused }
        if model.mic == .denied || model.mic == .restricted ||
            (!model.usesAnalyzer && !model.probing &&
             (model.classicSpeech == .denied || model.classicSpeech == .restricted)) { return .stuck }
        return bubble.offline ? .offline : .idle
    }

    var listeningRetryCue: String? {
        guard model.continuous, model.recording, island.phase == .listening, !bubble.partial else { return nil }
        return bubble.retryCue
    }

    var driveBadge: Island.Outcome {
        guard model.continuous, model.recording, !bubble.partial, island.phase == .listening,
              bubbleState == .listening else { return .notice }
        return bubble.recent
    }

    func checkBubbleState() {
        let mic = model.mic, probing = model.probing
        defer {
            bubble.clearConfirmation()
            bubble.partial = false
            bubble.offline = false
            model.mic = mic
            model.probing = probing
            island.phase = .idle
            island.outcome = .notice
        }
        model.mic = .authorized
        model.probing = true
        precondition(bubbleState == .idle)
        bubble.offline = true
        precondition(bubbleState == .offline)
        model.recording = true
        precondition(bubbleState == .listening)
        bubble.partial = true
        precondition(bubbleState == .transcribing)
        island.phase = .approval
        precondition(bubbleState == .waiting)
        model.recording = false
        island.phase = .thinking
        precondition(bubbleState == .thinking)
        tutor.reading = true
        precondition(bubbleState == .researching)
        tutor.reading = false
        island.phase = .working
        precondition(bubbleState == .driving)
        island.reading = true
        precondition(bubbleState == .working)
        island.paused = true
        precondition(bubbleState == .paused)
        island.paused = false
        island.reading = false
        island.phase = .completed
        precondition(bubbleState != .done)
        island.outcome = .failed
        precondition(bubbleState == .stuck)
        island.outcome = .verified
        bubble.confirm()
        precondition(bubbleState == .done)
        resetIsland()
        precondition(!bubble.verified && bubbleState == .offline)
        model.continuous = true
        model.recording = true
        for result in [Island.Outcome.verified, .failed] {
            island.phase = .completed
            bubble.confirm(result)
            resetIsland(resumingDrive:true)
            present(.listening)
            precondition(bubbleState == .listening && driveBadge == result)
            bubble.partial = true
            precondition(driveBadge == .notice && bubbleState == .transcribing)
        }
        model.recording = false
        endDrive()
        resetIsland()
        precondition(bubble.recent == .notice)
        model.mic = .denied
        precondition(bubbleState == .stuck)
        print("All 12 bubble states, approval priority, verification and cancellation passed")
    }
}
