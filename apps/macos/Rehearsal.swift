import AppKit
import AVFoundation

/// A separate Voice instance has no route to desktop, draft or clipboard actions.
@MainActor extension App {
    func openRehearsal() {
        guard !island.exclusive else { return }
        guard !model.guided, !voice.active, !model.probing else { return }
        ticket = UUID()
        desktop.cancel()
        stopHeldShortcut()
        startedByKey = false
        cancelCheck()
        voice.cancel()
        resetIsland(); present(.idle,page:.console)
        if model.recovered { model.input = ""; model.recovered = false }
        model.practice = true
        model.guided = true
        model.check = GuidedCheck()
        model.heard = ""
        model.plan = ""
        drawer(nil)
        if model.ready {
            report("Choose Start mic check, then say “What time is it?”")
        } else if model.mic == .denied {
            report("Choose Mic settings to allow microphone access.")
        } else {
            report("Choose Enable voice to check access. Recording starts separately.")
        }
    }

    func beginRehearsal(held: Bool = false, speaker: Bool = false) {
        guard model.guided, !model.check.active, !model.checking else { return }
        if model.check.step == .passed { closeRehearsal(); return }
        model.refresh()
        guard model.ready else {
            if held { report("Choose Enable voice before starting.") }
            else { enable() }
            return
        }
        if speaker {
            let name = model.check.sampleName
            guard let url = Bundle.main.url(forResource:name,withExtension:"aiff"),
                  let player = try? AVAudioPlayer(contentsOf:url), player.prepareToPlay() else {
                report("Sample unavailable. Try speaking instead.")
                return
            }
            player.volume = 0.18
            samplePlayer = player
        }
        guard let id = model.check.begin() else { samplePlayer = nil; return }
        model.speakerTest = speaker
        sampleStarted = nil
        sampleAdvanced = false
        startedByKey = held
        model.signalDetected = false
        model.samples = Array(repeating:0,count:53)
        prepareRehearsal(id).begin(handsFree:!held, limit:15)
    }

    func prepareRehearsal(_ id: UUID) -> Voice {
        let capture = Voice()
        rehearsal = capture
        capture.practiceRecognition = true
        capture.guidedTime = model.check.step == .time
        capture.installed = voice.installed
        capture.localFailure = voice.localFailure
        capture.bufferReceived = { [weak self, weak capture] in
            guard let self, let capture, self.rehearsal === capture else { return }
            if let player = self.samplePlayer, self.sampleStarted == nil {
                guard player.play() else {
                    self.finishRehearsal(.failed,id:id,reason:"Could not play the sample.")
                    return
                }
                self.sampleStarted = ProcessInfo.processInfo.systemUptime
                self.model.status = "Playing a sample through your speakers"
                // End the known sample even when room noise masks the quiet tail.
                // Never let a delayed callback finish a later microphone session.
                DispatchQueue.main.asyncAfter(deadline:.now()+player.duration+0.85) { [weak self, weak capture] in
                    guard let self, let capture, self.rehearsal === capture,
                          self.model.speakerTest, capture.recording else { return }
                    capture.release()
                }
            }
        }
        capture.level = { [weak self, weak capture] level in
            guard let self, let capture, self.rehearsal === capture else { return }
            self.model.samples.removeFirst()
            self.model.samples.append(level)
            // Ignore silent input, including buffers delivered before playback.
            let elapsed = self.sampleStarted.map { ProcessInfo.processInfo.systemUptime - $0 }
            guard !self.model.speakerTest || (elapsed ?? 0) > 0.10 else { return }
            if let player = self.samplePlayer, player.currentTime >= min(0.45,player.duration * 0.5) {
                self.sampleAdvanced = true
            }
            if level > 0.025 && !self.model.check.hasAudio { self.model.check.audio(id) }
            if level > 0.18 && !self.model.signalDetected {
                self.model.signalDetected = true
                self.model.status = "Sound detected"
            }
        }
        capture.report = { [weak self, weak capture] message in
            guard let self, let capture, self.rehearsal === capture else { return }
            if !capture.recording { self.samplePlayer?.stop() }
            if capture.active {
                self.report(capture.recording ? "Listening for your voice" : message)
            } else {
                self.finishRehearsal(.failed, id:id, reason:message)
            }
        }
        capture.review = { [weak self] _ in
            guard let self else { return }
            let retry = self.model.check.step == .stop ? "Try saying just “Stop”." : "Choose Finish after speaking."
            self.finishRehearsal(.failed,id:id,reason:"Incomplete speech. " + retry)
        }
        capture.execute = { [weak self] phrase in
            self?.finishRehearsal(.final(phrase),id:id)
        }
        capture.unconfirmedStop = { [weak self] in
            guard let self else { return }
            if self.model.check.step == .time {
                self.finishRehearsal(.spokenStop,id:id)
            } else {
                self.finishRehearsal(.failed,id:id,reason:"Stopped. The check needs a clear “Stop”.")
            }
        }
        capture.spokenStop = { [weak self] in self?.finishRehearsal(.spokenStop,id:id) }
        return capture
    }

    func finishRehearsal(_ event: GuidedCheck.Event, id: UUID, reason: String? = nil) {
        guard model.guided, model.check.active else { return }
        let before = model.check.step
        var next = model.check
        let acoustic = model.speakerTest
        let tooEarly = acoustic && !sampleAdvanced
        guard next.receive(tooEarly ? .failed : event,id:id) else { return }
        let live = rehearsal?.inputRunning == true
        let started = DispatchTime.now().uptimeNanoseconds
        revokeWork()
        let capture = rehearsal
        cancelRehearsalAudio()
        guard capture?.isClosed == true, voice.isClosed else {
            model.check.cancel()
            report("Could not verify microphone shutdown.")
            return
        }
        model.check = next
        let shutdown = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        if tooEarly {
            report(reason ?? "Sample interrupted. Start the check again.")
        } else if case .spokenStop = event, next.step != .passed {
            closeRehearsal()
        } else if next.step == .passed {
            report(live ? "Spoken Stop recognised. Capture closed in \(shutdown) ms after recognition." :
                   "Spoken Stop recognised after input closed.")
        } else if next.step != before {
            report(acoustic ? "Time matched. Test the Stop sample next." : "Voice matched. Start again and say “Proxa stop”.")
        } else if before == .stop, next.hasAudio, case .final(let phrase) = event {
            report(GuidedCheck.stopFeedback(phrase))
        } else {
            report(reason ?? (acoustic && !next.hasAudio ? "No sample detected. Check your speakers and mic." : "Phrase didn’t match. Try again."))
        }
    }

    func cancelRehearsalAudio() {
        samplePlayer?.stop()
        sampleAdvanced = false
        samplePlayer = nil
        sampleStarted = nil
        model.speakerTest = false
        rehearsal?.cancel()
        rehearsal = nil
        startedByKey = false
        stopHeldShortcut()
    }

    func closeRehearsal() {
        guard model.guided else { return }
        revokeWork()
        cancelRehearsalAudio()
        voice.cancel()
        finishClosingRehearsal()
    }

    func finishClosingRehearsal() {
        model.check = GuidedCheck()
        model.guided = false
        model.practice = true
        reportCaptureStatus("Practice on. Actions are off.")
    }
}
