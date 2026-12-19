import AVFoundation

// Render a fictional instruction to memory only. No speaker output or microphone.
@main struct TeacherVoiceCheck {
    @MainActor static func main() {
        let line = ReadAloud.utterance("Take your time. Let's try four evenly spaced beats.",teaching:true)
        precondition(line.rate < AVSpeechUtteranceDefaultSpeechRate)
        let synth = AVSpeechSynthesizer()
        let samples = Samples()
        synth.write(line) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            samples.add(pcm.frameLength)
        }
        let deadline = Date().addingTimeInterval(18)
        while !samples.finished && Date() < deadline {
            RunLoop.current.run(until:Date().addingTimeInterval(0.04))
        }
        precondition(samples.finished && samples.frames > 1000)
        print("Teacher speech rendered in memory",line.voice?.language ?? "default",samples.frames,"frames")
    }
    private final class Samples: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        private var ended = false
        func add(_ length:AVAudioFrameCount) {
            lock.withLock {
                if length == 0 { ended = true }
                count += Int(length)
            }
        }
        var frames:Int { lock.withLock { count } }
        var finished:Bool { lock.withLock { ended } }
    }
}
