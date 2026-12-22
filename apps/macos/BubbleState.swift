import AppKit
import AVFoundation
import Speech
import Network
import Observation

/// Presentation only. A path update does not authorise a lookup or disable local work.
@MainActor @Observable final class BubbleFeedback {
    @ObservationIgnored private var path: NWPathMonitor?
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
        let monitor = NWPathMonitor()
        path = monitor
        monitor.pathUpdateHandler = { [weak self] update in
            let unavailable = update.status == .unsatisfied
            Task { @MainActor in
                guard let self, self.path != nil else { return }
                self.offline = unavailable
            }
        }
        monitor.start(queue:.main)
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
    }

    /// Counts every cue shown, so a late line can tell whether a newer cue came first.
    private(set) var cuesShown = 0

    func showRetryCue(_ text: String,duration:Duration = .seconds(2)) {
        cuesShown += 1
        clearRetryCue()
        retryCue = text
        retryExpiry = Task { [weak self] in
            do { try await Task.sleep(for: duration) } catch { return }
            guard !Task.isCancelled else { return }
            self?.clearRetryCue()
        }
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
