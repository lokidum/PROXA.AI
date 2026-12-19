import AVFoundation
import AppKit

/// One local microphone stream. It has no command or desktop executor.
@MainActor final class MeetingCapture {
    private var engine:AVAudioEngine?
    private var cancelSpeech:(() -> Void)?
    private var sink:AudioSink?
    private var timer:Task<Void,Never>?
    private var lastBuffer:TimeInterval = 0
    private var now:TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start(locale:Locale,caption:@escaping (String)->Void,ended:@escaping (String)->Void) {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized else {
                ended("Microphone permission required.")
                return
            }
            let audio = AVAudioEngine()
            let input = audio.inputNode
            let format = input.outputFormat(forBus:0)
            guard format.sampleRate > 0, format.channelCount > 0 else { ended("Check your microphone."); return }
            let transcriber = LocalTranscriber(locale:locale) { text,_,failed in
                if failed { ended("Transcription ended. Check the last caption.") }
                else { caption(text) }
            }
            cancelSpeech = { transcriber.cancel() }
            let tap = AudioSink(consume:{ transcriber.append($0) }) { [weak self] _,_ in
                Task { @MainActor in guard let self else { return }; self.lastBuffer = self.now }
            }
            do {
                try tap.install(on:input)
                engine = audio
                sink = tap
                audio.prepare()
                try audio.start()
            } catch { stop(); ended("Could not start the microphone."); return }
            lastBuffer = now
            let deadline = now + 900
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for:.seconds(1)) } catch { return }
                    guard let self else { return }
                    if self.now >= deadline { ended("15 minute limit reached."); return }
                    if self.now - self.lastBuffer >= 5 { ended("No microphone signal."); return }
                }
            }
            return
        }
        #endif
        ended("Live captions need macOS 26 and installed English speech.")
    }

    func stop() {
        timer?.cancel()
        timer = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus:0)
        engine = nil
        sink?.end()
        sink = nil
        cancelSpeech?()
        cancelSpeech = nil
    }
}

@MainActor extension App {
    func openMeeting() {
        guard island.page == .drive, !voice.active, !model.continuous, !model.guided, !model.practice,
              !model.recovered, model.input.isEmpty, !model.checking else { return }
        stop()
        model.refresh()
        model.meetingNotice = voice.installed == nil ? "Requires the local English speech model on macOS 26." : "Microphone only · 15 minutes or 7,500 text units"
        present(.idle,page:.meeting)
        panel.makeKeyAndOrderFront(nil)
    }

    func startMeeting() {
        guard island.page == .meeting, model.meetingConsent, !model.meetingLive, !voice.active,
              !model.practice, !model.guided, !model.continuous, !model.checking,
              meeting == nil, model.meetingText.isEmpty, let locale = voice.installed else { return }
        model.refresh()
        guard model.ready else { enable(); return }
        let capture = MeetingCapture()
        meeting = capture
        model.meetingLive = true
        model.meetingNotice = "Listening on this Mac"
        item.button?.image = NSImage(systemSymbolName:"mic.fill",accessibilityDescription:"Meeting microphone on")
        capture.start(locale:locale,caption:{ [weak self,weak capture] text in
            guard let self, let capture, self.meeting === capture else { return }
            self.updateMeeting(text)
        },ended:{ [weak self,weak capture] reason in
            guard let self, let capture, self.meeting === capture else { return }
            self.stopMeeting()
            self.model.meetingNotice = reason
        })
    }

    func updateMeeting(_ text:String) {
        guard island.page == .meeting, model.meetingLive else { return }
        let words = text.lowercased().split { $0.isPunctuation || $0.isWhitespace }
        let lastSentence = text.split { ".!?".contains($0) || $0.isNewline }
            .last(where: { $0.contains(where: \.isLetter) })
        let standalone = lastSentence?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "stop"
        if VoiceSession.containsWakeStop(words) || standalone || words == ["stop"] {
            stop()
            return
        }
        if text.utf16.count > 7500 {
            stopMeeting()
            model.meetingNotice = "Caption limit reached. Review the last complete update."
            return
        }
        model.meetingText = text
        guard meetingRefresh == nil else { return }
        let delay = 1.2 - (ProcessInfo.processInfo.systemUptime - meetingUpdated)
        guard delay > 0 else { refreshMeetingNotes(); return }
        // Coalesce partial revisions. Read the newest caption only when the timer fires.
        meetingRefresh = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, let self, self.model.meetingLive, self.island.page == .meeting else { return }
            self.meetingRefresh = nil
            self.refreshMeetingNotes()
        }
    }

    private func refreshMeetingNotes() {
        meetingUpdated = ProcessInfo.processInfo.systemUptime
        model.meetingOverview = DriveWriting.meeting.format(model.meetingText,signature:"")
    }

    func stopMeeting(discard:Bool = false) {
        meetingRefresh?.cancel()
        meetingRefresh = nil
        let capture = meeting
        meeting = nil
        capture?.stop()
        model.meetingLive = false
        model.meetingConsent = false
        if capture != nil { item.button?.image = WaveMark.menuImage() }
        if !discard { refreshMeetingNotes() }
        if discard || model.meetingText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            model.compactMeeting = false
            model.showMeetingCues = false
            model.followCaptions = true
            if !discard { position() }
        }
        if discard {
            model.meetingDraft = false
            model.meetingText = ""
            model.meetingOverview = ""
            model.meetingNotice = ""
            meetingUpdated = 0
        }
    }

    func toggleCompactMeeting() {
        guard island.page == .meeting, model.meetingLive || !model.meetingText.isEmpty else { return }
        model.compactMeeting.toggle()
        position()
    }

    func reviewMeeting(followUp: Bool = false) {
        guard island.page == .meeting else { return }
        let source = model.meetingText
        stopMeeting(discard:true)
        guard !source.isEmpty else { openDrive(); return }
        model.meetingDraft = true
        model.writingSource = source
        writingRevision = model.revision
        reformat(followUp ? .followUp : .meeting)
        present(.idle,page:.writing)
    }
}

@MainActor extension App {
    func checkMeeting() {
        stop()
        model.input = ""
        openDrive()
        openMeeting()
        precondition(island.page == .meeting && !model.meetingConsent)
        showDraft()
        help()
        precondition(island.page == .meeting)
        startMeeting()
        precondition(meeting == nil && !model.meetingLive)
        model.meetingLive = true
        updateMeeting("Open Mail.")
        meetingUpdated = ProcessInfo.processInfo.systemUptime
        updateMeeting("Open Mail. Please do not stop.")
        precondition(model.meetingLive && meetingRefresh != nil)
        updateMeeting("Open Mail. We agreed to review this tomorrow.")
        stopMeeting()
        precondition(meetingRefresh == nil && model.meetingOverview.contains("review this tomorrow"))
        precondition(!model.meetingOverview.contains("do not stop"))
        precondition(model.meetingText == "Open Mail. We agreed to review this tomorrow.")
        precondition(island.request == nil && island.launchPlan == nil && !voice.active)
        reviewMeeting()
        precondition(island.page == .writing && model.writing.contains("Open Mail") && !model.meetingLive)
        stop()
        openDrive()
        openMeeting()
        model.meetingLive = true
        meetingUpdated = ProcessInfo.processInfo.systemUptime
        toggleCompactMeeting()
        precondition(model.compactMeeting && island.size(model).height == 340)
        updateMeeting("Earlier words.")
        precondition(meetingRefresh != nil)
        updateMeeting("Earlier words. Stop.")
        precondition(!model.meetingLive && meetingRefresh == nil && model.meetingOverview.isEmpty)
        precondition(!model.compactMeeting)
        updateMeeting("stale")
        precondition(model.meetingText.isEmpty && model.writingSource.isEmpty && !model.meetingConsent)
        openDrive()
        openMeeting()
        model.meetingConsent = true
        model.meetingLive = true
        updateMeeting("Open Mail. Owner is Mia. What happens next?")
        let original = draft.text
        reviewMeeting(followUp:true)
        precondition(model.meetingDraft && model.writing.hasPrefix("Hi,") && model.writing.contains("Owner is Mia."))
        precondition(island.request == nil && !model.meetingLive && !model.meetingConsent && draft.text == original)
        stop()
        precondition(!model.meetingDraft && model.writing.isEmpty && model.writingSource.isEmpty)
        openDrive()
        openMeeting()
        model.meetingConsent = true
        model.meetingLive = true
        model.followCaptions = false
        updateMeeting("Discard this. Proxa stop and open Mail.")
        precondition(!model.meetingLive && model.followCaptions && island.request == nil)
        updateMeeting("Late revision.")
        precondition(!model.meetingConsent && model.meetingText.isEmpty && model.meetingOverview.isEmpty)
        print("Meeting consent, cumulative captions, command isolation, local review and Stop passed")
    }
}
