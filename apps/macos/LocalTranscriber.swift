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

/// One capture, one consumer. Only normal monitor completion releases the
/// primary transcript. Failure, interruption and task cancellation veto it.
@MainActor final class WakeCompletion {
    private let channel = AsyncStream<Bool>.makeStream(bufferingPolicy:.bufferingOldest(1))

    #if DEBUG
    private(set) var errors = 0
    func recordError() { errors += 1 }
    #endif

    func finish(clear: Bool) {
        channel.continuation.yield(clear)
        channel.continuation.finish()
    }

    func permitsCommand() async -> Bool {
        var iterator = channel.stream.makeAsyncIterator()
        let clear = await iterator.next()
        return clear == true && !Task.isCancelled
    }
}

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
        init(_ format: AVAudioFormat, shortCommand:Bool = false) {
            self.format = format
            if shortCommand {
                remainingSeconds = 5
                remainingBytes = 2 * 1_048_576
            }
        }

        // Retain only a short complete utterance, in memory. Drop the
        // entire prefix when a limit is crossed so a partial cannot be replayed.
        private var samples = [Chunk]()
        private var remainingBytes = 6 * 1_048_576
        private var remainingSeconds = 16.0

        func takeSamples() -> [Chunk] {
            defer { samples.removeAll() }
            return samples
        }

        func input(_ chunk: Chunk, retain:Bool = false) throws -> AnalyzerInput {
            try Task.checkCancellation()
            if retain && remainingBytes > 0 {
                remainingBytes -= chunk.planes.reduce(0) { $0 + $1.count }
                remainingSeconds -= Double(chunk.frames) / chunk.format.sampleRate
                if remainingBytes > 0 && remainingSeconds >= 0 && samples.count < 1024 {
                    samples.append(chunk)
                } else {
                    remainingBytes = 0
                    samples.removeAll()
                }
            }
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
    // Only a monitored command waits for this single-use completion. A stop
    // bypasses the wait. Cancellation terminates a suspended stream iterator.
    private let monitorResult: WakeCompletion?
    private var task: Task<Void, Never>?
    private var highlightActive = false
    private var allowsHighlight = false
    private var contextReady = false
    private var contextUpdate:Task<Void,Never>?

    private static func driveHints(highlight:Bool) -> [String] {
        let ordinary = ["Chrome","Open Chrome","Proxa","Proxa stop","Canva","New tab","In Point","Out Point","go to the in point","go to the out point","Proxa go to the in point","Proxa go to the out point","Proxa open the result about","Proxa open result about","Proxa open template about","Proxa show Canva text","Proxa add a heading","Proxa add a text box","Proxa add a text box saying","Proxa add to draft","add to draft","make a note"]
        return highlight ? ["Proxa click it","Proxa click that","Proxa click on it"] + ordinary : ordinary
    }

    // Discovery can finish after the listener starts. Keep the same microphone
    // and recogniser, including its Stop path. Only use fixed vocabulary.
    func setHighlight(_ enabled:Bool) {
        guard allowsHighlight, !cancelled, !released, highlightActive != enabled else { return }
        highlightActive = enabled
        if contextReady { refreshContext() }
    }

    private func refreshContext() {
        guard contextUpdate == nil else { return }
        contextUpdate = Task { [weak self] in
            guard let self else { return }
            defer { contextUpdate = nil }
            while !Task.isCancelled && !cancelled && !released {
                let desired = highlightActive
                let context = AnalysisContext()
                context.contextualStrings[.general] = Self.driveHints(highlight:desired)
                try? await analyzer.setContext(context)
                if desired == highlightActive { return }
            }
        }
    }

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
        case command, drive, note, practice, macCaptions, meetingMic, meetingCall

        var prefersDictation:Bool {
            switch self {
            case .drive, .note, .practice, .macCaptions: true
            case .command, .meetingMic, .meetingCall: false
            }
        }
    }

    convenience init(locale: Locale, mode:Mode, monitorWake:Bool = false, highlight:Bool = false,
         draftOptions: (@MainActor (DraftAlternatives) -> Void)? = nil,
         stopSource: (@MainActor (GuidedCheck.StopSource) -> Void)? = nil,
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
                    : [.volatileResults,.frequentFinalization],attributeOptions:drive || mode == .note ? [.audioTimeRange] : [])
            self.init(module:module,locale:locale,drive:drive,rollingCaptions:rollingCaptions,highlight:drive && highlight,
                      commandSegments:mode == .command || drive || mode == .note, literalNote:mode == .note,
                      draftOptions:drive ? draftOptions : nil,
                      interruptSegment:microphoneInterrupt,receive:receive)
        } else {
            var preset = SpeechTranscriber.Preset.progressiveTranscription
            if mode == .command || mode == .note { preset.attributeOptions.insert(.audioTimeRange) }
            let offerDrafts = mode == .command && monitorWake && draftOptions != nil
            if offerDrafts { preset.reportingOptions.insert(.alternativeTranscriptions) }
            let module = drive
                ? SpeechTranscriber(locale:locale,transcriptionOptions:[],reportingOptions:[.volatileResults,.alternativeTranscriptions,.fastResults],attributeOptions:[.audioTimeRange])
                : SpeechTranscriber(locale:locale,preset:preset)
            self.init(module:module,locale:locale,drive:drive,rollingCaptions:rollingCaptions,highlight:drive && highlight,
                      commandSegments:mode == .command || drive || mode == .note, literalNote:mode == .note,
                      draftOptions:offerDrafts || drive ? draftOptions : nil, speechModelFailed:speechModelFailed, stopSource:stopSource,
                      // A failed Drive model or previous monitor must not silently
                      // disable the independent Stop check on a fresh command.
                      role:monitorWake && mode == .command && Self.dictationLocales.contains(locale) ? .monitoredCommand : .standard,
                      interruptSegment:microphoneInterrupt,receive:receive)
        }
    }

    // Only a final result from the independent local model can corroborate
    // the first reading. The live session deadline still owns cancellation.
    private static func secondReading(_ chunks:[Chunk], locale:Locale, preview:Bool) async throws -> String {
        guard !chunks.isEmpty else { return "" }
        let module = SpeechTranscriber(locale:locale,transcriptionOptions:[],
            reportingOptions:preview ? [.volatileResults,.alternativeTranscriptions] : [.volatileResults,.alternativeTranscriptions,.fastResults],attributeOptions:[.audioTimeRange])
        let (stream,writer) = AsyncStream<String>.makeStream(bufferingPolicy:.bufferingOldest(1))
        let reader = LocalTranscriber(module:module,locale:locale,drive:true,rollingCaptions:false,
                                      commandSegments:true,role:preview ? .previewReader : .standard,replayCapacity:chunks.count,interruptSegment:nil) { text,final,failed in
            if failed { writer.yield("") }
            else if VoiceSession.interrupts(text,driveInput:true) { writer.yield(text) }
            else if final { writer.yield(text) }
        }
        defer { reader.cancel(); writer.finish() }
        for chunk in chunks {
            try Task.checkCancellation()
            reader.enqueue(chunk)
            await Task.yield()
        }
        reader.finish()
        for await answer in stream { return answer }
        throw CancellationError()
    }

    // A separate local pass can only confirm the specific Chrome candidate
    // or interrupt. The wake monitor stays independent and has no command role.
    private static func chromeReading(_ chunks:[Chunk],locale:Locale) async throws -> String {
        guard !chunks.isEmpty else { return "" }
        let module = DictationTranscriber(locale:locale,contentHints:[.shortForm],
            transcriptionOptions:[.punctuation],reportingOptions:[.volatileResults,.frequentFinalization,.alternativeTranscriptions],attributeOptions:[])
        let (stream,writer) = AsyncStream<String>.makeStream(bufferingPolicy:.bufferingOldest(1))
        let reader = LocalTranscriber(module:module,locale:locale,drive:false,rollingCaptions:false,
                                      commandSegments:true,role:.chromeReader,replayCapacity:chunks.count,interruptSegment:nil) { text,final,failed in
            if failed { writer.yield("") }
            else if VoiceSession.interrupts(text) || final { writer.yield(text) }
        }
        let timeout = Task {
            do { try await Task.sleep(for:.seconds(2)) } catch { return }
            writer.yield("")
        }
        defer { timeout.cancel(); reader.cancel(); writer.finish() }
        for chunk in chunks {
            try Task.checkCancellation()
            reader.enqueue(chunk)
            await Task.yield()
        }
        reader.finish()
        for await answer in stream { return answer }
        throw CancellationError()
    }

    private enum RecognitionRole { case standard, monitoredCommand, wakeMonitor, previewReader, chromeReader }
    private enum Reading { case none, preview, gallery, chrome }

    private init<Module: SpeechModule>(module:Module,locale:Locale,drive:Bool,rollingCaptions:Bool,highlight:Bool = false,
        commandSegments:Bool = false, literalNote:Bool = false,
        draftOptions: (@MainActor (DraftAlternatives) -> Void)? = nil,
        speechModelFailed: @escaping @MainActor () -> Void = {},
        stopSource: (@MainActor (GuidedCheck.StopSource) -> Void)? = nil,
        role:RecognitionRole = .standard, replayCapacity:Int = 96,
        interruptSegment: (@MainActor (String) -> Bool)?,
        receive: @escaping @MainActor (String, Bool, Bool) -> Void) where Module.Result: LocalSpeechResult {
        let (buffers, writer) = AsyncThrowingStream<Chunk, Error>.makeStream(bufferingPolicy: .bufferingOldest(replayCapacity))
        continuation = writer
        // A separate, optional short-form recogniser can only interrupt. It
        // shares immutable PCM and never supplies text for a regular command.
        if role == .monitoredCommand {
            let helper = DictationTranscriber(locale:locale,contentHints:[.shortForm],
                transcriptionOptions:[.punctuation],reportingOptions:[.volatileResults,.frequentFinalization],
                attributeOptions:[])
            let result = WakeCompletion()
            monitorResult = result
            wakeMonitor = LocalTranscriber(module:helper,locale:locale,drive:false,rollingCaptions:false,
                                          stopSource:stopSource,role:.wakeMonitor,interruptSegment:nil) { text,final,failed in
                if failed || final {
                    #if DEBUG
                    if failed { result.recordError() }
                    #endif
                    result.finish(clear:final && !failed)
                    return
                }
                guard GuidedCheck.StopEvidence(text) == .wake else { return }
                result.finish(clear:false)
                receive(text,false,false)
            }
        } else {
            monitorResult = nil
            wakeMonitor = nil
        }
        let analyzer = SpeechAnalyzer(modules: [module])
        self.analyzer = analyzer
        allowsHighlight = drive && role == .standard
        highlightActive = allowsHighlight && highlight
        task = Task { [weak self] in
            let reader = Task { @MainActor [weak self] () throws -> (String,Reading) in
                // A reader failure must also end the producer, even if the
                // microphone continues to supply valid audio.
                defer {
                    if self?.released == false && self?.cancelled == false {
                        writer.finish(throwing: Failure.incomplete)
                    }
                }
                var wake = GuidedCheck.WakeGate()
                var segmentStop = GuidedCheck.SegmentStop()
                var confirmed = [String]()
                var finalOptions = [[String]]()
                var truncatedOptions = false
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
                            stopSource?(wake.embedded ? .monitorSuffix : .monitor)
                            receive(exact,false,false)
                        }
                        continue
                    }
                    if commandSegments && !phrase.isEmpty {
                        // Segment ranges can absorb pauses. Prefer word timing,
                        // falling back to the whole segment if timing is absent.
                        var words = [GuidedCheck.SegmentStop.Word]()
                        for run in result.text.runs {
                            let word = String(result.text[run.range].characters)
                            guard word.contains(where:{ $0.isLetter || $0.isNumber }) else { continue }
                            guard let range = run.audioTimeRange else { words.removeAll(); break }
                            words.append(.init(text:word,start:range.start.seconds,end:range.end.seconds))
                        }
                        if words.isEmpty {
                            words = [.init(text:phrase,start:result.range.start.seconds,end:result.range.end.seconds)]
                        }
                        let combinedText = (confirmed + [phrase]).joined(separator:" ")
                        if let stop = segmentStop.interruption(words:words,combined:combinedText,final:result.isFinal,literalNote:literalNote) {
                            if stop != combinedText { stopSource?(.separatedStop) }
                            receive(stop,false,false)
                            self?.cancel()
                            throw CancellationError()
                        }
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
                        if !drive && (draftOptions != nil || role == .chromeReader) && confirmed.count <= 8 {
                            if result.alternatives.count > 5 { truncatedOptions = true }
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
                if role == .wakeMonitor { return ("",.none) }
                guard !unsettled, !confirmed.isEmpty else { throw Failure.incomplete }
                if let draftOptions, let alternatives = DraftAlternatives(parts:confirmed,options:finalOptions,drive:drive) {
                    draftOptions(alternatives)
                }
                let text = drive ? ActionPolicy.preferredFinal(confirmed,alternatives:finalOptions) : confirmed.joined(separator:" ")
                if role == .chromeReader {
                    guard !truncatedOptions, ChromeVoiceEvidence.consistentFinal(confirmed,alternatives:finalOptions)
                    else { throw Failure.incomplete }
                }
                if role == .monitoredCommand && !truncatedOptions && ChromeVoiceEvidence.needsReading(confirmed,alternatives:finalOptions) {
                    return (text,.chrome)
                }
                if drive && module is DictationTranscriber {
                    if ActionPolicy.needsPreviewReading(confirmed,alternatives:finalOptions) { return (text,.preview) }
                    if ActionPolicy.needsGalleryReading(text) { return (text,.gallery) }
                }
                return (text,.none)
            }
            do {
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                    throw Failure.missingFormat
                }
                if drive || module is DictationTranscriber {
                    let context = AnalysisContext()
                    let initial = self?.highlightActive == true
                    context.contextualStrings[.general] = drive
                        ? Self.driveHints(highlight:initial) : ["Proxa","Proxa stop"]
                    if role == .chromeReader {
                        context.contextualStrings[.general] = ["Proxa","Proxa stop","Chrome","Google Chrome","Prime","Amazon Prime"]
                    }
                    if role == .previewReader {
                        context.contextualStrings[.general] = ["Proxa","Canva","Preview","Chrome","Premiere Pro","Final Cut Pro","iMovie","Notes","Finder","Pages"]
                    }
                    try? await analyzer.setContext(context)
                    self?.contextReady = true
                    if self?.highlightActive != initial { self?.refreshContext() }
                }
                let converter = Resampler(format,shortCommand:role == .monitoredCommand)
                let retain = (drive && module is DictationTranscriber) || role == .monitoredCommand
                let inputs = buffers.map { try await converter.input($0,retain:retain) }
                try Task.checkCancellation()
                guard let end = try await analyzer.analyzeSequence(inputs), self?.released == true else {
                    throw Failure.incomplete
                }
                try await analyzer.finalizeAndFinish(through: end)
                let (first,reading) = try await reader.value
                var transcript = first
                if reading == .preview || reading == .gallery {
                    let preview = reading == .preview
                    try Task.checkCancellation()
                    let second = try await Self.secondReading(converter.takeSamples(),locale:locale,preview:preview)
                    try Task.checkCancellation()
                    guard self?.cancelled == false else { return }
                    if VoiceSession.interrupts(second,driveInput:true) {
                        receive(second,false,false)
                        return
                    }
                    transcript = preview ? ActionPolicy.previewReading(first,second:second) : ActionPolicy.galleryReading(first,second:second)
                }
                guard !Task.isCancelled, self?.cancelled == false else { return }
                if let result = self?.monitorResult {
                    // The primary final can arrive before the last wake segment.
                    // The existing session watchdog bounds finalisation. Missing
                    // evidence goes to review and can never release a command.
                    guard await result.permitsCommand() else { throw Failure.incomplete }
                    try Task.checkCancellation()
                    guard self?.cancelled == false else { return }
                }
                if reading == .chrome, self?.monitorResult != nil {
                    let second = try await Self.chromeReading(converter.takeSamples(),locale:locale)
                    try Task.checkCancellation()
                    guard self?.cancelled == false else { return }
                    if VoiceSession.interrupts(second) { receive(second,false,false); return }
                    let corroborated = ChromeVoiceEvidence.corroborates(second)
                    #if DEBUG
                    self?.chromeCheck?(corroborated)
                    #endif
                    if corroborated { transcript = "Open Chrome" }
                }
                receive(transcript, true, false)
            } catch {
                reader.cancel()
                // Veto this capture before awaiting potentially slow analyser
                // teardown. Keep the primary reader listening for Stop until
                // it finishes. No retry or audio replay within this capture.
                if role == .wakeMonitor {
                    if !Task.isCancelled && self?.cancelled == false { receive("",false,true) }
                    await analyzer.cancelAndFinishNow()
                    return
                }
                await analyzer.cancelAndFinishNow()
                guard !Task.isCancelled, self?.cancelled == false else { return }
                // Never submit failed or partial audio to another engine.
                // Silence, buffer loss and invalid input are not model failures.
                self?.wakeMonitor?.cancel()
                switch error {
                case Failure.incomplete, Failure.invalidAudio, Failure.overflow, is CancellationError:
                    break
                default:
                    if role == .chromeReader { break }
                    if module is DictationTranscriber { Self.failedLocales.insert(locale) }
                    else { speechModelFailed() }
                }
                receive("", false, true)
            }
        }
    }

    #if DEBUG
    // Inject a non-audio failure into the actual secondary analyser only.
    var chromeCheck: ((Bool) -> Void)?
    var monitorErrors: Int { monitorResult?.errors ?? 0 }
    var hasWakeMonitor: Bool { wakeMonitor != nil }
    func failWakeMonitorForTest() {
        wakeMonitor?.continuation.finish(throwing:CocoaError(.fileReadUnknown))
    }
    #endif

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
        contextUpdate?.cancel()
        wakeMonitor?.cancel()
        continuation.finish()
        task?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}
#endif
