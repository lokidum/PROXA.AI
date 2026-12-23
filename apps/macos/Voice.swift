import AVFoundation
import Speech
import Accelerate
import AppKit

// Serialise endAudio with the tap's final append. Never keep a copy of the recording.
final class AudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var consume: (@Sendable (AVAudioPCMBuffer) -> Void)?
    private let meter: @Sendable (Double, TimeInterval) -> Void

    init(consume: @escaping @Sendable (AVAudioPCMBuffer) -> Void, meter: @escaping @Sendable (Double, TimeInterval) -> Void) {
        self.consume = consume
        self.meter = meter
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return }
        lock.lock()
        guard let consume else { lock.unlock(); return }
        consume(buffer)
        lock.unlock()
        var rms: Float = 0
        if let channel = buffer.floatChannelData?[0] {
            vDSP_rmsqv(channel, vDSP_Stride(buffer.stride), &rms, vDSP_Length(buffer.frameLength))
        }
        meter(Double(rms), Double(buffer.frameLength) / buffer.format.sampleRate)
    }

    func end() {
        lock.lock()
        consume = nil
        lock.unlock()
    }

    func install(on input: AVAudioInputNode) throws {
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            try input.installAudioTap(onBus: 0, bufferSize: 1024, format: nil) { [self] audio, _ in
                append(AVAudioPCMBuffer(copying: audio))
            }
        } else {
            input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [self] audio, _ in append(audio) }
        }
        #else
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [self] audio, _ in append(audio) }
        #endif
    }
}

@MainActor
final class Voice {
    private var engine: AVAudioEngine?
    private var boundary:VoiceInputBoundary?
    private var liveCapture = false
    var inputLost: (() -> Void)?

    private var lostInput:Bool {
        recording && (boundary?.broken == true || session.inputStalled(now))
    }

    private func interruptInput(_ id:UUID) {
        guard session.id == id, recording else { return }
        inputLost?()
        apply(session.inputInterrupted(id:id,now:now))
    }

    // Only real microphone sessions depend on system grants. Generated test
    // audio uses the same session state machine without requesting permission.
    private func accessLost() -> Bool {
        guard liveCapture else { return false }
        return AVCaptureDevice.authorizationStatus(for:.audio) != .authorized ||
            (recogniser != nil && SFSpeechRecognizer.authorizationStatus() != .authorized)
    }

    private func revokeCapture() {
        cancel()
        report("Voice access changed. Check Settings.")
    }
    var installed: Locale?
    var localFailure: () -> Void = {}

    static func preferredLocale() async -> Locale? {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            let (stream, writer) = AsyncStream<Locale?>.makeStream(bufferingPolicy:.bufferingOldest(1))
            let probe = Task { writer.yield(await LocalTranscriber.installedLocale()) }
            let timeout = Task {
                do { try await Task.sleep(for:.seconds(3)) } catch { return }
                writer.yield(nil)
            }
            defer { timeout.cancel(); probe.cancel(); writer.finish() }
            for await locale in stream { return locale }
        }
        #endif
        return nil
    }
    private var completeInput: (() -> Void)?
    private var cancelLocal: (() -> Void)?
    private var task: SFSpeechRecognitionTask?
    private var sink: AudioSink?
    private var recogniser: SFSpeechRecognizer?
    private var timer: Task<Void, Never>?
    private var permission: Task<Void, Never>?
    private var session = VoiceSession()
    private var updateHighlight: ((Bool) -> Void)?
    func setHighlight(_ enabled:Bool) { updateHighlight?(enabled) }
    var highlightedControl: () -> Bool = { false }
    var teacherSpeaking: () -> Bool = { false }
    private var overlapsLesson = false
    var hasLessonAudio:Bool { overlapsLesson && recording }
    func markLessonAudio() { overlapsLesson = true }
    private var delivery = SpeechDelivery()
    var recoverEmptyDrive: (() -> Bool)?
    var renewSilence:(() -> Void)?
    var directSpeech = false
    var guidedTime = false
    var practiceRecognition = false
    enum NoteResult { case complete(String), incomplete(String), stop }
    typealias NoteHandler = @MainActor (NoteResult) -> Void
    private var noteHandler: NoteHandler?
    var dictatingNote: Bool { noteHandler != nil }
    var pause = VoiceSession.Pause.standard
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var bufferReceived: () -> Void = {}
    #if DEBUG
    var chromeCheck: ((Bool) -> Void)?
    var stopEvidence: ((GuidedCheck.StopEvidence) -> Void)?
    #endif
    var unconfirmedStop: (() -> Void)?
    var spokenStop: (() -> Void)?
    /// Set only for the microphone that hears Stop while a card is read aloud: false for words that are Proxa's own.
    var stopFilter: ((String) -> Bool)?
    var inputRunning: Bool { engine?.isRunning == true && sink != nil }
    var isClosed: Bool { !active && engine == nil && sink == nil && task == nil && cancelLocal == nil }
    var active: Bool { session.phase != .idle }
    var finishing: Bool { session.phase == .finishing }
    var recording: Bool { session.phase == .capturing }
    var report: (String) -> Void = { _ in }
    var caption: (String) -> Void = { _ in }
    /// Called just before any capture makes its audio engine. Set only while "Always listen for Proxa" is
    /// configured, so the wake armer gives the input back first and two engines never hold it together.
    static var willOpenMicrophone: (@MainActor () -> Void)?
    private var pendingDraft:DraftAlternatives?
    private(set) var deliveredDraft:DraftAlternatives?
    var execute: (String) -> Void = { _ in }
    var review: (String) -> Void = { _ in }
    var audioSample: (Double,TimeInterval) -> Void = { _,_ in }
    var level: (Double) -> Void = { _ in }

    /// `answered` runs once the request has finished, whatever the answer, so a page waiting on it can read the
    /// permissions again at once. It is a reading only: it never asks for anything.
    func enable(speechOnly: Bool = false, micOnly: Bool = false, answered: (@MainActor () -> Void)? = nil) {
        guard !active else { return }
        permission?.cancel()
        permission = Task { [weak self] in
            defer { answered?() }
            guard let self, !Task.isCancelled else { return }
            if !speechOnly {
                switch AVCaptureDevice.authorizationStatus(for:.audio) {
                case .denied: settings("Microphone"); return
                case .restricted: report("Microphone access is restricted"); return
                default: break
                }
                if AVCaptureDevice.authorizationStatus(for:.audio) == .notDetermined {
                    report("Choose Allow in the macOS microphone prompt.")
                }
                let allowed = await AVCaptureDevice.requestAccess(for:.audio)
                guard !Task.isCancelled else { return }
                guard allowed else { report("Microphone blocked. Choose Enable voice again for Settings."); return }
                if installed != nil || micOnly { report("Microphone allowed"); return }
            }
            switch SFSpeechRecognizer.authorizationStatus() {
            case .denied: settings("SpeechRecognition"); return
            case .restricted: report("Speech access is restricted"); return
            default: break
            }
            let status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning:$0) }
            }
            guard !Task.isCancelled else { return }
            report(status == .authorized ? "Speech allowed. Try the sample check." : "Speech blocked. Check Privacy & Security.")
        }
    }

    private func settings(_ pane: String) {
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) {
            NSWorkspace.shared.open(url)
        }
        report("Allow access in Privacy & Security")
    }

    func begin(handsFree: Bool = false, limit: TimeInterval = VoiceSession.captureLimit, monitorWake:Bool = false, note:NoteHandler? = nil) {
        guard !active else { return }
        permission?.cancel()
        guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized else {
            report("Choose Enable voice for microphone access")
            return
        }
        if installed == nil && SFSpeechRecognizer.authorizationStatus() != .authorized {
            report("Choose Enable voice for speech access")
            return
        }
        Self.willOpenMicrophone?()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { emptyFailure("Check your input device"); return }

        guard let sink = makeStream(handsFree:handsFree,limit:limit,monitorWake:monitorWake,note:note) else { return }
        do {
            try sink.install(on: input)
            self.engine = engine
            liveCapture = true
            let id = session.id
            boundary?.observe(engine) { [weak self] in self?.interruptInput(id) }
            engine.prepare()
            try engine.start()
        } catch {
            emptyFailure("Could not start the microphone. Check Sound input.")
            return
        }
        report(handsFree ? (pause == .manual ? "Listening. Choose Finish." : "Listening. Pause to finish.") : "Listening. Release to finish.")
    }

    private func makeStream(handsFree:Bool,limit:TimeInterval,monitorWake:Bool,note:NoteHandler?) -> AudioSink? {
        guard note == nil || (!directSpeech && !practiceRecognition && !guidedTime && !monitorWake && handsFree) else { return nil }
        noteHandler = note
        overlapsLesson = teacherSpeaking()
        delivery = SpeechDelivery()
        let boundary = VoiceInputBoundary()
        self.boundary = boundary
        let id = session.start(handsFree: handsFree, now: now, limit: limit, pause:pause, guidedTime:guidedTime, drive:directSpeech, literalNote:dictatingNote)
        #if DEBUG
        var source = GuidedCheck.StopSource.primary
        let recordSource: (@MainActor (GuidedCheck.StopSource) -> Void)? = { source = $0 }
        #else
        let recordSource: (@MainActor (GuidedCheck.StopSource) -> Void)? = nil
        #endif
        let receive: @MainActor (String,Bool,Bool) -> Void = { [weak self] text, final, failed in
            #if DEBUG
            self?.received(text,final:final,failed:failed,id:id,suffix:source == .monitorSuffix)
            #else
            self?.received(text,final:final,failed:failed,id:id)
            #endif
        }
        let consume: @Sendable (AVAudioPCMBuffer) -> Void
        #if compiler(>=6.2)
        if #available(macOS 26, *), let installed {
            let mode:LocalTranscriber.Mode = dictatingNote ? .note : directSpeech ? .drive : practiceRecognition ? .practice : .command
            let pipeline = LocalTranscriber(locale:installed,mode:mode,monitorWake:monitorWake,
                highlight:mode == .drive && !overlapsLesson && highlightedControl(),
                draftOptions:{ [weak self] options in
                    guard let self, self.session.id == id, self.active else { return }
                    self.pendingDraft = options
                },stopSource:recordSource,speechModelFailed:{ [weak self] in
                    guard let self, self.session.id == id else { return }
                    self.localFailure()
                },receive:receive)
            #if DEBUG
            pipeline.chromeCheck = chromeCheck
            #endif
            consume = { pipeline.append($0) }
            completeInput = { pipeline.finish() }
            updateHighlight = { [weak pipeline] enabled in pipeline?.setHighlight(enabled) }
            cancelLocal = { pipeline.cancel() }
        } else {
            guard let feed = legacy(receive) else { return nil }
            consume = feed
        }
        #else
        guard let feed = legacy(receive) else { return nil }
        consume = feed
        #endif
        let sink = AudioSink(consume:{ buffer in
            boundary.buffer(at:ProcessInfo.processInfo.systemUptime)
            consume(buffer)
        }) { [weak self] rms, duration in
            DispatchQueue.main.async {
                guard let self, self.session.id == id, self.recording else { return }
                if self.lostInput { self.interruptInput(id); return }
                self.bufferReceived()
                self.audioSample(rms,duration)
                self.level(min(1, sqrt(max(0, rms) * 8)))
                let effect = self.session.audio(rms, duration: duration, id: id, now: self.now)
                self.apply(effect)
            }
        }
        self.sink = sink
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                guard let self, self.session.id == id else { return }
                if self.accessLost() { self.revokeCapture(); return }
                if self.lostInput { self.interruptInput(id); continue }
                if let renew = self.renewSilence, self.session.canRenewSilence(now:self.now) {
                    self.cancel()
                    renew()
                    return
                }
                let effect = self.session.tick(id: id, now: self.now)
                self.apply(effect)
            }
        }
        return sink
    }

    #if DEBUG
    /// Feed generated PCM at real-time speed through the same converter, level
    /// meter and silence detector as the microphone. Never open an input node.
    func streamTestAudio(_ file: AVAudioFile, handsFree:Bool = true, monitorWake:Bool = false, note:NoteHandler? = nil, sendSilenceWhile:(() -> Bool)? = nil, started:(() -> Void)? = nil) async throws {
        guard installed != nil, let sink = makeStream(handsFree:handsFree,limit:15,monitorWake:monitorWake,note:note),
              let chunk = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:1024) else { return }
        started?()
        while self.sink === sink && recording && file.framePosition < file.length {
            // A generated follow-up can wait for a visible cue while audio keeps streaming.
            if sendSilenceWhile?() == true {
                chunk.frameLength = chunk.frameCapacity
                for buffer in UnsafeMutableAudioBufferListPointer(chunk.mutableAudioBufferList) {
                    if let data = buffer.mData { memset(data,0,Int(buffer.mDataByteSize)) }
                }
            } else {
                try file.read(into:chunk,frameCount:1024)
            }
            guard chunk.frameLength > 0 else { return }
            sink.append(chunk)
            try await Task.sleep(for:.seconds(Double(chunk.frameLength)/file.processingFormat.sampleRate))
        }
    }
    #endif

    /// Everything the recogniser says of capture `id` comes through here.
    private func received(_ text:String,final:Bool,failed:Bool,id:UUID,suffix:Bool = false) {
        guard session.id == id else { return }
        if overlapsLesson && LessonAudio.interrupts(text) {
            apply(.stop)
            return
        }
        // Let the session evaluate Stop first, even on the deadline.
        // A concurrent device change can veto a final, never a Stop.
        let lost = lostInput
        let effect = session.receive(text, final:final, failed:failed, id:id, now:now, inputBroken:lost)
        if lost && effect != .stop {
            if effect == .none { interruptInput(id); return }
            inputLost?()
        }
        if effect != .stop && (final || failed) && accessLost() {
            revokeCapture()
            return
        }
        if !text.isEmpty && effect != .stop { caption(text) }

        #if DEBUG
        if effect == .stop { stopEvidence?(suffix ? .other : GuidedCheck.StopEvidence(text)) }
        #endif
        if effect == .stop, let unconfirmedStop = unconfirmedStop, !GuidedCheck.confirmsStop(text) {
            unconfirmedStop()
            if engine != nil { cancel() }
            return
        }
        if effect == .stop, let stopFilter = stopFilter, !stopFilter(text) {
            cancel()
            review("")
            return
        }
        apply(effect)
    }

    /// Set up by the smoke check only: words go through the same path as the recogniser's, with no microphone.
    func hearForCheck(_ text:String,final:Bool = false) {
        if session.phase == .idle { _ = session.start(handsFree:true,now:now,limit:VoiceSession.captureLimit,pause:pause,guidedTime:false,drive:directSpeech,literalNote:false) }
        received(text,final:final,failed:false,id:session.id)
    }

    private func legacy(_ receive: @escaping @MainActor (String,Bool,Bool) -> Void) -> (@Sendable (AVAudioPCMBuffer) -> Void)? {
        guard let speech = ["en-AU", "en-US"].compactMap({ SFSpeechRecognizer(locale:Locale(identifier:$0)) })
            .first(where: { $0.supportsOnDeviceRecognition && $0.isAvailable }) else {
            emptyFailure("Offline English unavailable. Check Dictation settings.")
            return nil
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.contextualStrings = dictatingNote ? ["Proxa", "Proxa stop"] : ["TextEdit", "Proxa stop", "scroll down", "Nunik", "Proxa", "Show grid", "Move right", "Google Chrome", "Open Chrome", "Canva", "open link"]
        recogniser = speech
        task = speech.recognitionTask(with:request) { result,error in
            let text = result?.bestTranscription.formattedString ?? ""
            let final = result?.isFinal ?? false
            let failed = error != nil
            DispatchQueue.main.async { receive(text,final,failed) }
        }
        completeInput = { request.endAudio() }
        return { request.append($0) }
    }

    func release() {
        if accessLost() { revokeCapture(); return }
        if lostInput { interruptInput(session.id); return }
        let effect = session.release(now: now)
        apply(effect)
    }

    private func apply(_ effect: VoiceSession.Effect) {
        if overlapsLesson && LessonAudio.discard(effect), let renew = renewSilence {
            cancel()
            renew()
            return
        }
        switch effect {
        case .none: break
        case .finishInput:
            guard delivery.requestFinalTranscript() else { return }
            closeAudio()
            completeInput?()
            completeInput = nil
            task?.finish()
            report("Finishing transcript on this Mac")
        case .hold:
            closeAudio()
            report("Mic off. Finish within 8 seconds or choose Stop.")
        case .run(let text):
            guard delivery.deliverFinalTranscriptIfNeeded() else { return }
            if let noteHandler {
                cancel()
                noteHandler(.complete(text))
                return
            }
            let options = pendingDraft
            cancel()
            if directSpeech, let command = Drive.addressed(text),
               case let .add(body) = DriveDraftEdit.parse(command), options?.original == body {
                deliveredDraft = options
            } else if !directSpeech, case let .draft(body) = Command.parse(text), options?.original == body {
                deliveredDraft = options
            }
            defer { deliveredDraft = nil }
            execute(text)
        case .review(let text):
            if let noteHandler {
                cancel()
                noteHandler(.incomplete(text))
                return
            }
            cancel()
            review(text)

        case .failed(let reason):
            emptyFailure(reason)
        case .stop:
            if let noteHandler {
                cancel()
                noteHandler(.stop)
                return
            }
            // The controller revokes desktop work before tearing down audio.
            if let spokenStop { spokenStop() } else { execute("stop") }
            if engine != nil { cancel() }
        }
    }

    // VoiceSession routes any nonempty partial to review instead, never here.
    private func emptyFailure(_ reason: String) {
        cancel()
        if recoverEmptyDrive?() != true { report(reason) }
    }

    private func closeAudio() {
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            self.engine = nil
        }
        sink?.end()
        sink = nil
        level(0)
    }

    func cancel() {
        liveCapture = false
        boundary = nil
        noteHandler = nil
        pendingDraft = nil
        session.cancel()
        timer?.cancel()
        timer = nil
        permission?.cancel()
        permission = nil
        closeAudio()
        cancelLocal?()
        cancelLocal = nil
        updateHighlight = nil
        completeInput = nil
        task?.cancel()
        task = nil
        recogniser = nil
    }
}
