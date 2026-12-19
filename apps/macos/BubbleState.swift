import AppKit
import AVFoundation
import Speech
import Network
import Observation

/// Presentation only. A path update does not authorise a lookup or disable local work.
@MainActor @Observable final class BubbleFeedback {
    @ObservationIgnored private var path: NWPathMonitor?
    var offline = false
    var partial = false
    var stopped = false
    var pointing = false
    private(set) var verified = false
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
        clearConfirmation()
    }

    func clearConfirmation() {
        confirmation?.cancel()
        confirmation = nil
        verified = false
    }

    func confirm() {
        clearConfirmation()
        verified = true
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
        if model.recording { return .listening }
        if tutor.chapterPrompt != nil || model.recovered { return .waiting }
        if subtitles.phase == .failed || island.outcome == .failed { return .stuck }
        if bubble.verified && island.phase == .completed { return .done }
        if bubble.stopped { return .paused }
        if model.mic == .denied || model.mic == .restricted ||
            (!model.usesAnalyzer && !model.probing &&
             (model.classicSpeech == .denied || model.classicSpeech == .restricted)) { return .stuck }
        return bubble.offline ? .offline : .idle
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
        model.mic = .denied
        precondition(bubbleState == .stuck)
        print("All 12 bubble states, approval priority, verification and cancellation passed")
    }
}
