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
        let ending = text.lowercased().split { $0.isPunctuation || $0.isWhitespace }.suffix(2)
        if ending.last == "stop", let first = ending.first,
           ending.count == 1 || ["proxa","proxy","proxes","peroxa"].contains(first) {
            stop()
            return
        }
        if text.utf16.count > 7500 {
            stopMeeting()
            model.meetingNotice = "Caption limit reached. Review the last complete update."
            return
        }
        model.meetingText = text
        let now = ProcessInfo.processInfo.systemUptime
        if now - meetingUpdated >= 1.2 {
            meetingUpdated = now
            model.meetingOverview = DriveWriting.meeting.format(text,signature:"")
        }
    }

    func stopMeeting(discard:Bool = false) {
        let capture = meeting
        meeting = nil
        capture?.stop()
        model.meetingLive = false
        model.meetingConsent = false
        if capture != nil { item.button?.image = WaveMark.menuImage() }
        if discard {
            model.meetingText = ""
            model.meetingOverview = ""
            model.meetingNotice = ""
            meetingUpdated = 0
        }
    }

    func reviewMeeting() {
        guard island.page == .meeting else { return }
        let source = model.meetingText
        stopMeeting(discard:true)
        guard !source.isEmpty else { openDrive(); return }
        model.writingSource = source
        writingRevision = model.revision
        reformat(.meeting)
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
        updateMeeting("Open Mail. We agreed to review this tomorrow.")
        precondition(model.meetingText == "Open Mail. We agreed to review this tomorrow.")
        precondition(island.request == nil && island.launchPlan == nil && !voice.active)
        reviewMeeting()
        precondition(island.page == .writing && model.writing.contains("Open Mail") && !model.meetingLive)
        stop()
        updateMeeting("stale")
        precondition(model.meetingText.isEmpty && model.writingSource.isEmpty && !model.meetingConsent)
        print("Meeting consent, cumulative captions, command isolation, local review and Stop passed")
    }
}
