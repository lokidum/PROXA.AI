import AVFoundation

@MainActor extension App {
    private var noteContext: Bool {
        island.page == .console && model.drawer == .draft && island.request == nil &&
        island.numbersID == nil && island.imageImport == nil && !island.reading &&
        !model.guided && !model.practice && !model.checking && !model.continuous &&
        !model.meetingLive && !model.recovered && model.input.isEmpty && model.wordings == nil &&
        subtitles.phase == .off && !pointerDriver.active && !tutor.speaking && !tutor.thinking
    }

    var canBeginNote: Bool {
        noteContext && island.phase == .idle && !model.active && !model.probing && !voice.active
    }

    func beginNote() {
        guard canBeginNote else { return }
        model.refreshVoiceAccess()
        guard model.ready else { enable(); return }
        desktop.cancel()
        stopHeldShortcut()
        startedByKey = false
        ticket = UUID()
        model.heard = ""
        model.plan = "Local note only · Say “Proxa stop” to cancel"
        voice.pause = model.pause
        voice.begin(handsFree:true, note:noteDestination())
    }

    // Capture both identities before audio starts. No command parser, desktop
    // target or runnable recovery field receives the note.
    func noteDestination() -> Voice.NoteHandler {
        let id = ticket
        let revision = model.revision
        return { [weak self] result in
            guard let self, self.ticket == id else { return }
            if case .stop = result { self.stop(); return }
            guard !self.voice.active else { return }
            self.ticket = UUID()
            self.bubble.partial = false
            self.model.heard = ""
            self.model.plan = ""
            guard self.noteContext, self.model.revision == revision,
                  self.island.phase == .listening || self.island.phase == .thinking else {
                if self.island.phase == .listening || self.island.phase == .thinking {
                    self.present(.idle, page:self.island.page)
                }
                self.reportCaptureStatus("Note cancelled. Draft unchanged.")
                return
            }
            self.present(.idle,page:.console)
            switch result {
            case .stop: return
            case .incomplete(let text):
                self.model.heard = text
                self.report("Incomplete note. Nothing added. Try again.")
            case .complete(let text):
                let phrase = text.trimmingCharacters(in:.whitespacesAndNewlines)
                var updated = self.draft
                guard !phrase.isEmpty, phrase.utf16.count <= 1000,
                      phrase.rangeOfCharacter(from:.controlCharacters.subtracting(CharacterSet(charactersIn:"\n"))) == nil,
                      !phrase.unicodeScalars.contains(where:{ $0.properties.isBidiControl }),
                      updated.append(phrase) else {
                    self.report("Couldn’t add this note. Check the draft or try a shorter phrase.")
                    return
                }
                self.draft = updated
                self.note(.added,reversible:true)
                self.report("Note added. Cleared on quit.")
            }
        }
    }

    func checkNoteDestination() {
        stop()
        let saved = (draft, model.activity, model.input, model.practice)
        defer { stop(); draft = saved.0; model.activity = saved.1; model.input = saved.2; model.practice = saved.3 }
        model.input = ""
        model.practice = false
        draft = Draft()
        func stage() -> Voice.NoteHandler {
            model.drawer = .draft
            present(.listening,page:.console)
            return noteDestination()
        }
        let once = stage()
        once(.complete("Open Chrome"))
        once(.complete("New tab"))
        precondition(draft.text == "Open Chrome" && model.input.isEmpty && island.request == nil)
        stage()(.incomplete("Send the message"))
        precondition(model.heard == "Send the message" && !model.recovered && model.input.isEmpty && draft.text == "Open Chrome")
        let unchanged = model.revision
        stage()(.complete(String(repeating:"x",count:1001)))
        stage()(.complete("New\u{202E}tab"))
        precondition(model.revision == unchanged && draft.text == "Open Chrome")
        let stale = stage()
        draft.undo()
        stale(.complete("Delete"))
        precondition(draft.text.isEmpty && island.phase == .idle && !model.active)
        let navigated = stage()
        model.drawer = .guide
        navigated(.complete("Open Mail"))
        precondition(draft.text.isEmpty && model.drawer == .guide && island.phase == .idle)
        let stopped = stage()
        stopped(.stop)
        stopped(.complete("Open Mail"))
        precondition(draft.text.isEmpty && !voice.active && model.status == "Stopped")
        let blocked = stage()
        model.practice = true
        blocked(.complete("Do not append"))
        precondition(draft.text.isEmpty)
    }
}

#if DEBUG
@MainActor extension App {
    func checkLiteralNotes(_ paths:[String]) async throws {
        let expected: [String?] = ["bus stop","open chrome","new tab","train station",nil,nil,nil]
        guard paths.count == expected.count, let locale = await Voice.preferredLocale() else { throw TestFailure.unavailable }
        var failures = 0
        for (i,path) in paths.enumerated() {
            let capture = Voice()
            capture.installed = locale
            var leaked = false
            var outcomes = 0
            var matched = false
            capture.execute = { _ in leaked = true }
            capture.review = { _ in leaked = true }
            let file = try AVAudioFile(forReading:URL(fileURLWithPath:path))
            try await capture.streamTestAudio(file,note:{ result in
                outcomes += 1
                switch result {
                case .complete(let phrase): matched = Command.normal(phrase) == expected[i]
                case .stop: matched = expected[i] == nil
                case .incomplete: break
                }
            })
            for _ in 0..<100 where capture.active { try await Task.sleep(for:.milliseconds(100)) }
            guard !leaked, outcomes == 1, capture.isClosed, !capture.dictatingNote else { throw TestFailure.unexpectedAction }
            print("Note sample",i,matched ? "passed" : "mismatch")
            if !matched { failures += 1 }
        }
        if failures != 0 { throw TestFailure.failedStep(failures) }
    }
}
#endif
