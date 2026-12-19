import AVFoundation
import Foundation

/// Replay the generated sample without an input node, command executor or transcript logging.
@main @MainActor struct MeetingSpeechCheck {
    static func main() async throws {
        guard #available(macOS 26, *), let locale = await LocalTranscriber.installedLocale() else {
            print("Requires macOS 26 and installed English speech.")
            exit(2)
        }
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: "demo.wav"))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024) else { exit(2) }
        var revisions = 0
        var finished = false
        var finalised = false
        var latest = ""
        let pipe = LocalTranscriber(locale: locale) { text, final, failed in
            if !text.isEmpty { latest = text }
            if !final && !failed { revisions += 1 }
            if failed || final {
                finished = true
                finalised = final && !failed
            }
        }
        defer { pipe.cancel() }
        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: 1024)
            guard buffer.frameLength > 0 else { exit(2) }
            pipe.append(buffer)
            try await Task.sleep(for: .seconds(Double(buffer.frameLength) / file.processingFormat.sampleRate))
        }
        let preview = DriveWriting.meeting.format(latest, signature: "")
        pipe.finish()
        let deadline = ContinuousClock.now + .seconds(VoiceSession.finalLimit)
        while !finished && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        let summary = DriveWriting.meeting.format(latest, signature: "")
        let email = DriveWriting.followUp.format(latest, signature: "")
        let checks = [
            ("live revisions", revisions > 0 && !preview.isEmpty),
            ("final speech", finalised),
            ("owner", summary.contains("] Mia")),
            ("deadline", summary.contains("] Friday")),
            ("question", summary.contains("Latest question") && summary.localizedCaseInsensitiveContains("who signs off")),
            ("response cue", summary.contains("Suggested response")),
            ("email review", email.hasPrefix("Hi,") && email.contains("Friday") && !email.contains("Suggested response"))
        ]
        for (label, ok) in checks { print(label, ok ? "passed" : "failed") }
        if checks.contains(where: { !$0.1 }) { exit(1) }
    }
}
