#if compiler(>=6.2)
import AVFoundation
import Speech

@available(macOS 26, *)
private protocol LocalSpeechResult: SpeechModuleResult {
    var text: AttributedString { get }
    var alternatives: [AttributedString] { get }
}

@available(macOS 26, *)
extension SpeechTranscriber.Result: LocalSpeechResult {}
@available(macOS 26, *)
extension DictationTranscriber.Result: LocalSpeechResult {}

@available(macOS 26, *)
@MainActor
final class LocalTranscriber {
    private enum Failure: Error { case invalidAudio, overflow, missingFormat, incomplete }

    // The tap owns its PCM storage only for the duration of the callback.
    // Copy each plane into immutable storage before crossing to the analyser.
    private struct Chunk: Sendable {
        let format: AVAudioFormat
        let frames: AVAudioFrameCount
        let planes: [Data]

        init(_ buffer: AVAudioPCMBuffer) throws {
            format = buffer.format
            frames = buffer.frameLength
            guard frames > 0, format.sampleRate > 0, format.channelCount > 0 else { throw Failure.invalidAudio }
            planes = try UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList).map { plane in
                guard let bytes = plane.mData, plane.mDataByteSize > 0 else { throw Failure.invalidAudio }
                return Data(bytes: bytes, count: Int(plane.mDataByteSize))
            }
        }

        func pcm() throws -> AVAudioPCMBuffer {
            guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { throw Failure.invalidAudio }
            pcm.frameLength = frames
            let destination = UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList)
            guard planes.count == destination.count else { throw Failure.invalidAudio }
            for (plane, target) in zip(planes, destination) {
                guard plane.count == target.mDataByteSize, let bytes = target.mData else { throw Failure.invalidAudio }
                plane.copyBytes(to: bytes.assumingMemoryBound(to: UInt8.self), count: plane.count)
            }
            return pcm
        }
    }

    // Keep one converter across chunks so fractional sample positions survive.
    private actor Resampler {
        let format: AVAudioFormat
        var converter: AVAudioConverter?
        init(_ format: AVAudioFormat) { self.format = format }

        func input(_ chunk: Chunk) throws -> AnalyzerInput {
            try Task.checkCancellation()
            let source = try chunk.pcm()
            if source.format == format { return AnalyzerInput(buffer: source) }
            if converter == nil {
                converter = AVAudioConverter(from: source.format, to: format)
                converter?.primeMethod = .none
            }
            let frames = ceil(Double(chunk.frames) * format.sampleRate / source.format.sampleRate) + 64
            guard let converter, converter.inputFormat == source.format,
                  frames < Double(UInt32.max),
                  let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
            else { throw Failure.invalidAudio }
            var supplied = false
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, flag in
                guard !supplied else { flag.pointee = .noDataNow; return nil }
                supplied = true
                flag.pointee = .haveData
                return source
            }
            guard status != .error, error == nil, output.frameLength > 0 else { throw Failure.invalidAudio }
            return AnalyzerInput(buffer: output)
        }
    }

    private nonisolated let continuation: AsyncThrowingStream<Chunk, Error>.Continuation
    private nonisolated let wakeMonitor: LocalTranscriber?
    private let analyzer: SpeechAnalyzer
    private var task: Task<Void, Never>?
    private var released = false
    private var cancelled = false

    // Probe once during speech setup. Never download assets or change the
    // recogniser of a running session, even if availability changes.
    private static var dictationLocales = Set<Locale>()
    private static var failedLocales = Set<Locale>()

    static func supportsDictation(_ locale:Locale) -> Bool {
        dictationLocales.contains(locale) && !failedLocales.contains(locale)
    }

    // The standard recogniser must remain available when optional inventory hangs.
    static func optionalLocales(timeout:Duration = .milliseconds(500),
                                load:@escaping @Sendable () async -> [Locale]) async -> Set<Locale> {
        let (stream, writer) = AsyncStream<Set<Locale>>.makeStream(bufferingPolicy:.bufferingOldest(1))
        let lookup = Task { writer.yield(Set(await load())) }
        let timer = Task {
            do { try await Task.sleep(for:timeout) } catch { return }
            writer.yield([])
        }
        defer { timer.cancel(); lookup.cancel(); writer.finish() }
        for await locales in stream { return locales }
        return []
    }

    static func installedLocale() async -> Locale? {
        guard SpeechTranscriber.isAvailable else { return nil }
        async let dictation = optionalLocales { await DictationTranscriber.installedLocales }
        let installed = await SpeechTranscriber.installedLocales
        dictationLocales = await dictation
        for region in ["AU", "US"] {
            if let locale = installed.first(where: { $0.language.languageCode?.identifier == "en" && $0.region?.identifier == region }) {
                return locale
            }
        }
        return nil
    }

    // Keep recent Mac captions only. Never split a grapheme to meet the byte limit.
    nonisolated static func captionTail(_ text: String) -> String {
        guard text.utf8.count > 1_200 else { return text }
        var bytes = 0
        var start = text.endIndex
        while start > text.startIndex {
            let previous = text.index(before: start)
            bytes += text[previous..<start].utf8.count
            guard bytes <= 1_200 else { break }
            start = previous
        }
        return String(text[start...])
    }

    enum Mode {
        case command, drive, practice, macCaptions, meetingMic, meetingCall

        var prefersDictation:Bool {
            switch self {
            case .drive, .practice, .macCaptions: true
            case .command, .meetingMic, .meetingCall: false
            }
        }
    }

    convenience init(locale: Locale, mode:Mode, monitorWake:Bool = false,
         draftOptions: (@MainActor (DraftAlternatives) -> Void)? = nil,
         speechModelFailed: @escaping @MainActor () -> Void = {},
         interruptSegment: (@MainActor (String) -> Bool)? = nil,
         receive: @escaping @MainActor (String, Bool, Bool) -> Void) {
        let drive = mode == .drive
        let rollingCaptions = mode == .macCaptions
        let microphoneInterrupt = mode == .meetingMic ? interruptSegment : nil
        if mode.prefersDictation && Self.supportsDictation(locale) {
            let module = DictationTranscriber(locale:locale,contentHints:rollingCaptions ? [] : [.shortForm],
                transcriptionOptions:drive ? [] : [.punctuation],reportingOptions:drive
                    ? [.volatileResults,.frequentFinalization,.alternativeTranscriptions]
                    : [.volatileResults,.frequentFinalization],attributeOptions:[])
            self.init(module:module,locale:locale,drive:drive,rollingCaptions:rollingCaptions,
                      interruptSegment:microphoneInterrupt,receive:receive)
        } else {
            var preset = SpeechTranscriber.Preset.progressiveTranscription
            let offerDrafts = mode == .command && monitorWake && draftOptions != nil
            if offerDrafts { preset.reportingOptions.insert(.alternativeTranscriptions) }
            let module = drive
                ? SpeechTranscriber(locale:locale,transcriptionOptions:[],reportingOptions:[.volatileResults,.alternativeTranscriptions,.fastResults],attributeOptions:[])
                : SpeechTranscriber(locale:locale,preset:preset)
            self.init(module:module,locale:locale,drive:drive,rollingCaptions:rollingCaptions,
                      draftOptions:offerDrafts ? draftOptions : nil, speechModelFailed:speechModelFailed,
                      role:monitorWake && mode == .command && Self.supportsDictation(locale) ? .monitoredCommand : .standard,
                      interruptSegment:microphoneInterrupt,receive:receive)
        }
    }

    private enum RecognitionRole { case standard, monitoredCommand, wakeMonitor }

    private init<Module: SpeechModule>(module:Module,locale:Locale,drive:Bool,rollingCaptions:Bool,
        draftOptions: (@MainActor (DraftAlternatives) -> Void)? = nil,
        speechModelFailed: @escaping @MainActor () -> Void = {},
        role:RecognitionRole = .standard,
        interruptSegment: (@MainActor (String) -> Bool)?,
        receive: @escaping @MainActor (String, Bool, Bool) -> Void) where Module.Result: LocalSpeechResult {
        let (buffers, writer) = AsyncThrowingStream<Chunk, Error>.makeStream(bufferingPolicy: .bufferingOldest(96))
        continuation = writer
        // A separate, optional short-form recogniser can only interrupt. It
        // shares immutable PCM and never supplies text for a regular command.
        if role == .monitoredCommand {
            let helper = DictationTranscriber(locale:locale,contentHints:[.shortForm],
                transcriptionOptions:[.punctuation],reportingOptions:[.volatileResults,.frequentFinalization],
                attributeOptions:[])
            wakeMonitor = LocalTranscriber(module:helper,locale:locale,drive:false,rollingCaptions:false,
                                          role:.wakeMonitor,interruptSegment:nil) { text,_,failed in
                guard !failed, GuidedCheck.StopEvidence(text) == .wake else { return }
                receive(text,false,false)
            }
        } else {
            wakeMonitor = nil
        }
        let analyzer = SpeechAnalyzer(modules: [module])
        self.analyzer = analyzer
        task = Task { [weak self] in
            let reader = Task { @MainActor [weak self] () throws -> String in
                // A reader failure must also end the producer, even if the
                // microphone continues to supply valid audio.
                defer {
                    if self?.released == false && self?.cancelled == false {
                        writer.finish(throwing: Failure.incomplete)
                    }
                }
                var wake = GuidedCheck.WakeGate()
                var confirmed = [String]()
                var finalOptions = [[String]]()
                var lastCaption = ContinuousClock.now
                var unsettled = false
                for try await result in module.results {
                    try Task.checkCancellation()
                    guard self?.cancelled == false else { throw CancellationError() }
                    let phrase = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    // A standalone microphone Stop loses its boundary when joined
                    // to an earlier segment without terminal punctuation.
                    if !phrase.isEmpty, interruptSegment?(phrase) == true {
                        self?.cancel()
                        throw CancellationError()
                    }
                    // A new segment can be a complete interruption even after
                    // earlier dictation has finalised. Never forward its payload.
                    if role == .wakeMonitor {
                        if let exact = wake.interruption(phrase,final:result.isFinal,
                                                        start:result.range.start.seconds,end:result.range.end.seconds) {
                            receive(exact,false,false)
                        }
                        continue
                    }
                    unsettled = !result.isFinal && !phrase.isEmpty
                    if rollingCaptions {
                        let now = ContinuousClock.now
                        if now - lastCaption >= .seconds(6) { confirmed.removeAll() }
                        lastCaption = now
                        let prior = confirmed.last ?? ""
                        let combined = phrase.isEmpty ? prior : Self.captionTail(prior.isEmpty ? phrase : prior + " " + phrase)
                        if result.isFinal && !combined.isEmpty { confirmed = [combined] }
                        if !combined.isEmpty { receive(combined, false, false) }
                        continue
                    }
                    if result.isFinal && !phrase.isEmpty {
                        confirmed.append(phrase)
                        if draftOptions != nil && confirmed.count <= 8 {
                            finalOptions.append(result.alternatives.prefix(5).map { String($0.characters) })
                        } else if drive {
                            finalOptions.append(result.alternatives.prefix(5).map {
                                String($0.characters).trimmingCharacters(in:.whitespacesAndNewlines)
                            })
                        }
                    }
                    let combined = unsettled ? confirmed + [phrase] : confirmed
                    if !combined.isEmpty { receive(combined.joined(separator: " "), false, false) }
                }
                if role == .wakeMonitor { return "" }
                guard !unsettled, !confirmed.isEmpty else { throw Failure.incomplete }
                if let draftOptions, let alternatives = DraftAlternatives(parts:confirmed,options:finalOptions) {
                    draftOptions(alternatives)
                }
                return drive ? ActionPolicy.preferredFinal(confirmed,alternatives:finalOptions) : confirmed.joined(separator:" ")
            }
            do {
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                    throw Failure.missingFormat
                }
                if drive || module is DictationTranscriber {
                    let context = AnalysisContext()
                    context.contextualStrings[.general] = !drive
                        ? ["Proxa","Proxa stop"]
                        : ["Chrome","Open Chrome","Proxa","Proxa stop","Canva","New tab"]
                    try? await analyzer.setContext(context)
                }
                let converter = Resampler(format)
                let inputs = buffers.map { try await converter.input($0) }
                try Task.checkCancellation()
                guard let end = try await analyzer.analyzeSequence(inputs), self?.released == true else {
                    throw Failure.incomplete
                }
                try await analyzer.finalizeAndFinish(through: end)
                let transcript = try await reader.value
                guard !Task.isCancelled, self?.cancelled == false else { return }
                self?.wakeMonitor?.cancel()
                receive(transcript, true, false)
            } catch {
                reader.cancel()
                await analyzer.cancelAndFinishNow()
                guard !Task.isCancelled, self?.cancelled == false else { return }
                // Never submit failed or partial audio to another engine.
                // Silence, buffer loss and invalid input are not model failures.
                self?.wakeMonitor?.cancel()
                switch error {
                case Failure.incomplete, Failure.invalidAudio, Failure.overflow, is CancellationError:
                    break
                default:
                    if role != .wakeMonitor {
                        if module is DictationTranscriber { Self.failedLocales.insert(locale) }
                        else { speechModelFailed() }
                    }
                }
                receive("", false, true)
            }
        }
    }

    nonisolated func append(_ buffer: AVAudioPCMBuffer) {
        do {
            let chunk = try Chunk(buffer)
            enqueue(chunk)
            wakeMonitor?.enqueue(chunk)
        } catch {
            continuation.finish(throwing: error)
            wakeMonitor?.continuation.finish(throwing: error)
        }
    }

    private nonisolated func enqueue(_ chunk:Chunk) {
        if case .dropped = continuation.yield(chunk) {
            continuation.finish(throwing: Failure.overflow)
        }
    }

    func finish() {
        guard !released, !cancelled else { return }
        released = true
        continuation.finish()
        wakeMonitor?.finish()
    }

    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        wakeMonitor?.cancel()
        continuation.finish()
        task?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}
#endif
