import AVFoundation
import Speech

/// Exercise the on-device audio-buffer path without opening a microphone,
/// requesting permission, printing a transcript or dispatching an action.
/// Exit codes: 0 matched, 1 mismatch, 2 permission absent, 3 model absent,
/// 4 invalid fixture, 5 recognition failed, 6 no final, 7 cancelled,
/// 8 denied, 9 restricted.
@MainActor
func runSpeechFixture(_ url: URL) async -> Int32 {
    guard url.isFileURL, (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
          let audio = try? AVAudioFile(forReading: url), audio.length > 0,
          audio.processingFormat.channelCount <= 2, audio.processingFormat.sampleRate <= 96000,
          Double(audio.length) <= 10 * audio.processingFormat.sampleRate,
          let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length))
    else { return 4 }
    do { try audio.read(into: buffer) } catch { return 4 }
    guard buffer.frameLength > 0 else { return 4 }

    #if compiler(>=6.2)
    if #available(macOS 26, *), let locale = await LocalTranscriber.installedLocale() {
        guard !Task.isCancelled else { return 7 }
        let (results, completion) = AsyncStream<Int32>.makeStream(bufferingPolicy:.bufferingOldest(1))
        let pipeline = LocalTranscriber(locale:locale) { text, final, failed in
            if failed { completion.yield(5) }
            else if final { completion.yield(Command.parse(text) == .time ? 0 : 1) }
        }
        let timeout = Task {
            do { try await Task.sleep(for:.seconds(VoiceSession.finalLimit)) } catch { return }
            completion.yield(6)
        }
        defer { timeout.cancel(); completion.finish(); pipeline.cancel() }
        pipeline.append(buffer)
        pipeline.finish()
        for await result in results { return result }
        return 7
    }
    #endif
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
    request.contextualStrings = ["TextEdit", "Proxa stop", "scroll down", "Nunik"]
    let (results, completion) = AsyncStream<Int32>.makeStream(bufferingPolicy: .bufferingOldest(1))
    let recognition = speech.recognitionTask(with: request) { result, error in
        if error != nil { completion.yield(5) }
        else if let result, result.isFinal {
            let command = Command.parse(result.bestTranscription.formattedString)
            completion.yield(command == .time ? 0 : 1)
        }
    }
    let timeout = Task {
        do { try await Task.sleep(for: .seconds(VoiceSession.finalLimit)) } catch { return }
        completion.yield(6)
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
    for await result in results { return result }
    return 7
}
