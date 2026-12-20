import AVFoundation
import Speech

// Classify only the first event consumed. A later wake monitor callback cannot
// replace the interrupt that ended the trial. No transcript enters this stream.
private enum SpeechFixtureEvent: Sendable {
    case status(Int32)
    case interrupt(GuidedCheck.StopEvidence, source:GuidedCheck.StopSource, elapsed:Double)

    func exitCode(expecting expected: GuidedCheck.StopEvidence) -> Int32 {
        switch self {
        case .status(let code): return code
        case .interrupt(let evidence, let source, let elapsed):
            print(String(format:"%@, %.1f ms from start of file input",source.reader,elapsed * 1000))
            if source.embedded {
                print("First interrupt: interruption within speech")
                return 10
            }
            let category = switch evidence {
            case .bare: "bare Stop"
            case .wake: "exact wake phrase"
            case .recognisedVariant: "recognised variant"
            case .driveVariant: "Drive variant"
            case .other: "other interruption"
            }
            print("First interrupt: \(category)")
            return evidence == expected ? 0 : 10
        }
    }
}

/// Exercise the on-device audio-buffer path without opening a microphone,
/// requesting permission, printing a transcript or dispatching an action.
/// Exit codes: 0 matched, 1 mismatch, 2 permission absent, 3 model absent,
/// 4 invalid fixture, 5 recognition failed, 6 no final, 7 cancelled,
/// 8 denied, 9 restricted, 10 cancelled without an exact phrase match.
@MainActor
func runSpeechFixture(_ url: URL, locale: Locale?, expected: Command = .time, captions:Bool = false, wakeStop:Bool = false, practice:Bool = false, drive:Bool = false, paced:Bool = false) async -> Int32 {
    guard [captions,practice,drive].filter({ $0 }).count <= 1 else { return 4 }
    let expectedStop: GuidedCheck.StopEvidence = wakeStop ? .wake : .bare
    guard url.isFileURL, (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
          let audio = try? AVAudioFile(forReading: url), audio.length > 0,
          audio.processingFormat.channelCount <= 2, audio.processingFormat.sampleRate <= 96000,
          Double(audio.length) <= 10 * audio.processingFormat.sampleRate,
          let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length))
    else { return 4 }
    do { try audio.read(into: buffer) } catch { return 4 }
    guard buffer.frameLength > 0 else { return 4 }

    #if compiler(>=6.2)
    if #available(macOS 26, *), let locale {
        guard !Task.isCancelled else { return 7 }
        let (results, completion) = AsyncStream<SpeechFixtureEvent>.makeStream(bufferingPolicy:.bufferingOldest(1))
        let mode:LocalTranscriber.Mode = captions ? .macCaptions : practice ? .practice : drive ? .drive : .command
        var started:TimeInterval = 0
        var source:GuidedCheck.StopSource = .primary
        var interrupted = false
        let pipeline = LocalTranscriber(locale:locale,mode:mode,monitorWake:mode == .command,draftOptions:{ _ in },stopSource:{ source = $0 }) { text, final, failed in
            // Match the live cancellation path. A partial never passes an ordinary command.
            if !captions && expected == .stop && VoiceSession.interrupts(text,driveInput:drive) {
                interrupted = true
                completion.yield(.interrupt(GuidedCheck.StopEvidence(text),source:source,
                    elapsed:ProcessInfo.processInfo.systemUptime - started))
            }
            else if failed { completion.yield(.status(5)) }
            else if final { completion.yield(.status(sampleMatches(text,expected,expectedStop) ? 0 : 1)) }
        }
        let playback = paced ? Double(audio.length) / audio.processingFormat.sampleRate : 0
        let timeout = Task {
            do { try await Task.sleep(for:.seconds(VoiceSession.finalLimit + playback)) } catch { return }
            completion.yield(.status(6))
        }
        defer { timeout.cancel(); completion.finish(); pipeline.cancel() }
        audio.framePosition = 0
        // Fit even a ten-second 96 kHz file inside the 96-slot input queue.
        let capacity:AVAudioFrameCount = paced ? 1024 : max(4096, AVAudioFrameCount((audio.length + 79) / 80))
        guard let chunk = AVAudioPCMBuffer(pcmFormat:audio.processingFormat,frameCapacity:capacity) else { return 4 }
        started = ProcessInfo.processInfo.systemUptime
        while audio.framePosition < audio.length {
            guard !Task.isCancelled else { return 7 }
            do { try audio.read(into:chunk,frameCount:capacity) } catch { return 4 }
            guard chunk.frameLength > 0 else { return 4 }
            if paced {
                let due = started + Double(audio.framePosition) / audio.processingFormat.sampleRate
                let delay = due - ProcessInfo.processInfo.systemUptime
                if delay > 0 { try? await Task.sleep(for:.seconds(delay)) }
                guard !Task.isCancelled else { return 7 }
                if interrupted { break }
            }
            pipeline.append(chunk)
            await Task.yield()
            if interrupted { break }
        }
        if !interrupted { pipeline.finish() }
        for await result in results { return result.exitCode(expecting:expectedStop) }
        return 7
    }
    #endif
    if captions || paced || drive || practice { return 3 }
    switch SFSpeechRecognizer.authorizationStatus() {
    case .authorized: break
    case .denied: return 8
    case .restricted: return 9
    default: return 2
    }
    guard let speech = ["en-AU", "en-US"].compactMap({ SFSpeechRecognizer(locale: Locale(identifier: $0)) })
        .first(where: { $0.supportsOnDeviceRecognition && $0.isAvailable }) else { return 3 }
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    request.taskHint = .dictation
    request.contextualStrings = ["TextEdit", "Proxa stop", "scroll down", "Nunik", "Google Chrome", "Open Chrome", "Canva", "open link"]
    let (results, completion) = AsyncStream<SpeechFixtureEvent>.makeStream(bufferingPolicy: .bufferingOldest(1))
    let legacyStart = ProcessInfo.processInfo.systemUptime
    let recognition = speech.recognitionTask(with: request) { result, error in
        if expected == .stop, let result, VoiceSession.interrupts(result.bestTranscription.formattedString) {
            completion.yield(.interrupt(GuidedCheck.StopEvidence(result.bestTranscription.formattedString),source:.primary,elapsed:ProcessInfo.processInfo.systemUptime - legacyStart))
        } else if error != nil { completion.yield(.status(5)) }
        else if let result, result.isFinal {
            completion.yield(.status(sampleMatches(result.bestTranscription.formattedString,expected,expectedStop) ? 0 : 1))
        }
    }
    let timeout = Task {
        do { try await Task.sleep(for: .seconds(VoiceSession.finalLimit)) } catch { return }
        completion.yield(.status(6))
    }
    defer {
        timeout.cancel()
        completion.finish()
        recognition.cancel()
        withExtendedLifetime(speech) {}
    }
    request.append(buffer)
    request.endAudio()
    recognition.finish()
    for await result in results { return result.exitCode(expecting:expectedStop) }
    return 7
}


// Pass synthetic phrases through the same Stop filter as a live session.
private func sampleMatches(_ text: String, _ expected: Command, _ expectedStop: GuidedCheck.StopEvidence) -> Bool {
    var session = VoiceSession()
    let id = session.start(handsFree:true,now:0)
    switch session.receive(text,final:true,failed:false,id:id,now:1) {
    case .stop: return expected == .stop && GuidedCheck.StopEvidence(text) == expectedStop
    case .run(let result): return Command.parse(result) == expected
    default: return false
    }
}
