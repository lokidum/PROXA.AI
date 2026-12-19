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
        let interrupt = CommandLine.arguments.contains("--interrupt")
        var stops = 0
        var late = 0
        let pipe = LocalTranscriber(locale:locale,mode:.meetingMic,interruptSegment:{ segment in
            guard interrupt, GuidedCheck.StopEvidence(segment) == .bare else { return false }
            stops += 1
            return true
        }) { text, final, failed in
            if stops > 0 { late += 1 }

            if !text.isEmpty { latest = text }
            if !final && !failed { revisions += 1 }
            if failed || final {
                finished = true
                finalised = final && !failed
            }
        }
        defer { pipe.cancel() }
        while file.framePosition < file.length && stops == 0 {
            try file.read(into: buffer, frameCount: 1024)
            guard buffer.frameLength > 0 else { exit(2) }
            pipe.append(buffer)
            try await Task.sleep(for: .seconds(Double(buffer.frameLength) / file.processingFormat.sampleRate))
        }
        let preview = DriveWriting.meeting.format(latest, signature: "")
        pipe.finish()
        let deadline = ContinuousClock.now + .seconds(VoiceSession.finalLimit)
        while !finished && stops == 0 && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        if interrupt {
            try await Task.sleep(for:.milliseconds(350))
            guard stops == 1, revisions > 0, !finished, late == 0,
                  latest.localizedCaseInsensitiveContains("report"),
                  !latest.localizedCaseInsensitiveContains("stop") else {
                print("Meeting interruption failed. Stops",stops,"revisions",revisions,"late",late)
                exit(1)
            }
            print("Meeting segment interruption after prior audio and late caption suppression passed")
            return
        }
        if CommandLine.arguments.contains("--deadline") {
            let assistant = MeetingAssistant()
            assistant.context = "The proof is due on Friday."
            assistant.update(latest, live:true)
            let supported = assistant.answer == "From our notes, “The proof is due on Friday.”" &&
                assistant.excerpt == assistant.context && !assistant.thinking
            assistant.context = "The proof is due on Friday. The proof is due on Monday."
            assistant.update(latest, live:true)
            let withheld = assistant.excerpt.isEmpty && !assistant.answer.contains("Friday") &&
                !assistant.answer.contains("Monday") && !assistant.thinking
            assistant.reset()
            guard finalised, revisions > 0, supported, withheld, assistant.evidence == nil,
                  assistant.answer.isEmpty, assistant.context.isEmpty else {
                print("Spoken deadline check failed. Finalised", finalised, "supported", supported, "withheld", withheld)
                exit(1)
            }
            print("Spoken deadline, conflicting context and cleared answer passed")
            return
        }
        let summary = DriveWriting.meeting.format(latest, signature: "")
        let email = DriveWriting.followUp.format(latest, signature: "")
        if CommandLine.arguments.contains("--withdrawn") {
            let clean = [summary, email].allSatisfy { notes in
                notes.contains("Check this wording") && !notes.contains("Deadlines\n") &&
                !notes.localizedCaseInsensitiveContains("due on Friday") &&
                notes.localizedCaseInsensitiveContains("approved the design")
            }
            guard finalised, revisions > 0, clean, !email.contains("Suggested follow-up") else {
                print("Spoken withdrawal failed. Finalised",finalised,"review",clean)
                exit(1)
            }
            print("Spoken withdrawal and independent decision passed for notes and email")
            return
        }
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
