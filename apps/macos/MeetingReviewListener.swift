import AVFoundation

/// The Record view's click-opened listener. Thin: the decisions are in `core/MeetingReviewListen.swift`.
///
/// One short capture with the existing `Voice` capture class, its existing time limit and its existing spoken
/// Stop, held in its own instance so nothing it hears can reach Drive or command handling. The final text goes
/// to `MeetingVoice` only, then the capture closes. It never opens by itself, never during a live meeting and
/// never asks for a permission.
@MainActor extension App {
    private var meetingListenBusy: Bool {
        if voice.active || model.active || model.continuous { return true }
        if numberVoice != nil || approvalVoice != nil || cardStop.open { return true }
        if rehearsal != nil || video.capture != nil { return true }
        return meeting != nil || meetingRecords.listening
    }

    /// The person clicked "Listen for a command".
    func listenOnRecord() {
        model.refreshVoiceAccess()
        // Access is read, never requested: without it the click shows a plain message and opens nothing.
        let granted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let refusal = MeetingReviewListen.openRefusal(recordOnScreen: meetingRecordOnScreen != nil,
                                                      meetingLive: model.meetingLive,
                                                      microphoneBusy: meetingListenBusy, voiceReady: model.ready && granted)
        if let refusal {
            meetingRecords.notice = refusal.message + "."
            return
        }
        let capture = Voice()
        capture.installed = voice.installed
        capture.localFailure = voice.localFailure
        capture.pause = .standard
        capture.execute = { [weak self, weak capture] text in
            guard let self, let capture, self.meetingRecords.capture === capture else { return }
            self.finishRecordListen(.final(text))
        }
        capture.review = { [weak self, weak capture] _ in
            // Incomplete text is dropped here, never shown in a runnable field and never acted on.
            guard let self, let capture, self.meetingRecords.capture === capture else { return }
            self.finishRecordListen(.incomplete)
        }
        capture.spokenStop = { [weak self, weak capture] in
            guard let self, let capture, self.meetingRecords.capture === capture else { return }
            self.finishRecordListen(.stopped)
        }
        capture.report = { [weak self, weak capture] message in
            guard let self, let capture, self.meetingRecords.capture === capture, !capture.active else { return }
            // The capture ended without a final, for example on silence or a lost input.
            self.meetingRecords.endListening()
            self.meetingRecords.notice = message
        }
        meetingRecords.notice = MeetingReviewListen.listeningStatus
        // Marked as listening first, so the wake armer (if on) sees the microphone in use and stays released.
        meetingRecords.startListening(capture)
        // Leaving the Record view (another page, Source, closing the review) closes the listener.
        let leaveWatch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeRecordListenIfLeft() }
        }
        // It closes the microphone, so it is a deadline: a tight tolerance, not the batching one.
        leaveWatch.tolerance = 0.005
        meetingRecords.leaveWatch = leaveWatch
        capture.begin(handsFree: true)
        if !capture.active, meetingRecords.capture === capture {
            meetingRecords.endListening()
            meetingRecords.notice = "Could not start listening. Nothing was recorded."
        }
    }

    /// Closes the listener when the Record view is no longer on screen or a meeting has started.
    func closeRecordListenIfLeft() {
        guard meetingRecords.listening, meetingRecordOnScreen == nil || model.meetingLive else { return }
        stopRecordListen()
    }

    /// The person chose Stop listening. Only the listener closes. The record stays on screen.
    func stopRecordListen() {
        guard meetingRecords.listening else { return }
        finishRecordListen(.stopped)
    }

    private func finishRecordListen(_ heard: MeetingReviewListen.Heard) {
        meetingRecords.endListening()
        let onScreen = meetingRecordOnScreen
        let outcome = MeetingReviewListen.outcome(heard, recordOnScreen: onScreen != nil, meetingLive: model.meetingLive,
                                                  record: onScreen, followUpEnabled: MeetingVoice.followUpEnabled,
                                                  carryOn: MeetingVoice.carryOnEnabled, wideActions: MeetingVoice.wideActionsEnabled)
        if let message = outcome.message { meetingRecords.notice = message }
        if case .act(let decision) = outcome {
            if case .final(let raw) = heard {
                meetingRecords.notice = ""
                applyMeetingVoice(decision, raw: raw, fromDrive: false)
            }
        }
        wakeListener.reconcile()
    }
}
