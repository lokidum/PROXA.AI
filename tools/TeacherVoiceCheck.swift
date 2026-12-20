import AVFoundation

// Render a fictional instruction to memory only. No speaker output or microphone.
@main struct TeacherVoiceCheck {
    @MainActor static func main() {
        let line = ReadAloud.utterance("Take your time. Let's try four evenly spaced beats.",teaching:true,pace:.natural)
        let voices = ReadAloud.installedVoices()
        precondition(ReadAloud.teacherVoice("missing")?.identifier == voices.first?.identifier)
        for voice in voices {
            precondition(ReadAloud.teacherVoice(voice.identifier)?.identifier == voice.identifier)
            precondition(!voice.voiceTraits.contains(.isPersonalVoice) && !voice.voiceTraits.contains(.isNoveltyVoice))
        }
        precondition(line.pitchMultiplier == 1)
        print("Teacher quality",line.voice?.quality.rawValue ?? 0)
        let rates = TeacherPace.allCases.map { ReadAloud.utterance("Practice",teaching:true,pace:$0).rate }
        precondition(rates[0] < rates[1] && rates[1] < rates[2])
        precondition(ReadAloud.utterance("Draft",teaching:false,pace:.gentle).rate == AVSpeechUtteranceDefaultSpeechRate)
        precondition(line.rate < AVSpeechUtteranceDefaultSpeechRate)
        for diagram in [LearningSession.Diagram.pulse,.taps,.claps,.kick,.snare,.firstNote,.higherNote,.returnNote,.pianoRoll] {
            guard let sample = MusicExample(diagram:diagram),
                  let player = try? AVAudioPlayer(data:sample.wave(),fileTypeHint:AVFileType.wav.rawValue)
            else { preconditionFailure("Music decoding failed") }
            precondition(!player.isPlaying && player.numberOfChannels == 1 && abs(player.duration-sample.duration) < 0.001)
        }
        print("All nine music examples decoded without playback")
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
