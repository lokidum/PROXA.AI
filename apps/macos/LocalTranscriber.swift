#if compiler(>=6.2)
import AVFoundation
import Speech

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
    private let analyzer: SpeechAnalyzer
    private var task: Task<Void, Never>?
    private var released = false
    private var cancelled = false

    static func installedLocale() async -> Locale? {
        guard SpeechTranscriber.isAvailable else { return nil }
        let installed = await SpeechTranscriber.installedLocales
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

    init(locale: Locale, drive:Bool = false, rollingCaptions:Bool = false, receive: @escaping @MainActor (String, Bool, Bool) -> Void) {
        let (buffers, writer) = AsyncThrowingStream<Chunk, Error>.makeStream(bufferingPolicy: .bufferingOldest(96))
        continuation = writer
        let module = drive
            ? SpeechTranscriber(locale:locale,transcriptionOptions:[],reportingOptions:[.volatileResults,.alternativeTranscriptions,.fastResults],attributeOptions:[])
            : SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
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
                var confirmed = [String]()
                var finalOptions = [[String]]()
                var lastCaption = ContinuousClock.now
                var unsettled = false
                for try await result in module.results {
                    try Task.checkCancellation()
                    guard self?.cancelled == false else { throw CancellationError() }
                    let phrase = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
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
                        if drive {
                            finalOptions.append(result.alternatives.prefix(5).map {
                                String($0.characters).trimmingCharacters(in:.whitespacesAndNewlines)
                            })
                        }
                    }
                    let combined = unsettled ? confirmed + [phrase] : confirmed
                    if !combined.isEmpty { receive(combined.joined(separator: " "), false, false) }
                }
                guard !unsettled, !confirmed.isEmpty else { throw Failure.incomplete }
                return drive ? ActionPolicy.preferredFinal(confirmed,alternatives:finalOptions) : confirmed.joined(separator:" ")
            }
            do {
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
                    throw Failure.missingFormat
                }
                if drive {
                    let context = AnalysisContext()
                    context.contextualStrings[.general] = ["Chrome","Open Chrome","Proxa","Proxa stop","Canva","New tab"]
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
                receive(transcript, true, false)
            } catch {
                reader.cancel()
                await analyzer.cancelAndFinishNow()
                guard !Task.isCancelled, self?.cancelled == false else { return }
                receive("", false, true)
            }
        }
    }

    nonisolated func append(_ buffer: AVAudioPCMBuffer) {
        do {
            if case .dropped = continuation.yield(try Chunk(buffer)) {
                continuation.finish(throwing: Failure.overflow)
            }
        } catch {
            continuation.finish(throwing: error)
        }
    }

    func finish() {
        guard !released, !cancelled else { return }
        released = true
        continuation.finish()
    }

    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        continuation.finish()
        task?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}
#endif
