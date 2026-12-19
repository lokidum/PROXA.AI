import AppKit

/// A separate Voice instance has no route to desktop, draft or clipboard actions.
@MainActor extension App {
    func openRehearsal() {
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
        report("Choose Start, then say “What time is it?”")
    }

    func beginRehearsal(held: Bool = false) {
        guard model.guided, !model.check.active, !model.checking else { return }
        if model.check.step == .passed { closeRehearsal(); return }
        model.refresh()
        guard model.ready else {
            if held { report("Choose Enable voice before starting.") }
            else { enable() }
            return
        }
        guard let id = model.check.begin() else { return }
        startedByKey = held
        model.signalDetected = false
        model.samples = Array(repeating:0,count:53)
        prepareRehearsal(id).begin(handsFree:!held, limit:15)
    }

    func prepareRehearsal(_ id: UUID) -> Voice {
        let capture = Voice()
        rehearsal = capture
        capture.installed = voice.installed
        capture.localFailure = voice.localFailure
        capture.bufferReceived = { [weak self, weak capture] in
            guard let self, let capture, self.rehearsal === capture else { return }
            if !self.model.check.hasAudio { self.model.check.audio(id) }
        }
        capture.level = { [weak self, weak capture] level in
            guard let self, let capture, self.rehearsal === capture else { return }
            self.model.samples.removeFirst()
            self.model.samples.append(level)
            if level > 0.18 && !self.model.signalDetected {
                self.model.signalDetected = true
                self.report("Sound detected")
            }
        }
        capture.report = { [weak self, weak capture] message in
            guard let self, let capture, self.rehearsal === capture else { return }
            if capture.active {
                self.report(capture.recording ? "Listening for your voice" : message)
            } else {
                self.finishRehearsal(.failed, id:id, reason:message)
            }
        }
        capture.review = { [weak self] _ in
            self?.finishRehearsal(.failed,id:id,reason:"Incomplete speech. Try again.")
        }
        capture.execute = { [weak self] phrase in
            self?.finishRehearsal(.final(phrase),id:id)
        }
        capture.spokenStop = { [weak self] in self?.finishRehearsal(.spokenStop,id:id) }
        return capture
    }

    func finishRehearsal(_ event: GuidedCheck.Event, id: UUID, reason: String? = nil) {
        guard model.guided, model.check.active else { return }
        let before = model.check.step
        var next = model.check
        guard next.receive(event,id:id) else { return }
        revokeWork()
        let capture = rehearsal
        cancelRehearsalAudio()
        guard capture?.isClosed == true, voice.isClosed else {
            model.check.cancel()
            report("Could not verify microphone shutdown.")
            return
        }
        model.check = next
        if case .spokenStop = event, next.step != .passed {
            closeRehearsal()
        } else if next.step == .passed {
            report("Spoken Stop recognised. Microphone off.")
        } else if next.step != before {
            report("Voice matched. Start again and say “Proxa stop”.")
        } else {
            report(reason ?? "Phrase didn’t match. Try again.")
        }
    }

    func cancelRehearsalAudio() {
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
        model.check = GuidedCheck()
        model.guided = false
        model.practice = true
        report("Practice on. Actions are off.")
    }
}
