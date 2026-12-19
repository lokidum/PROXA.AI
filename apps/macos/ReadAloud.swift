import AVFoundation

@MainActor final class ReadAloud {
    private var current: Playback?
    var cancelled: (() -> Void)?

    func start(_ text: String, teaching: Bool = false, progress: @escaping (Double) -> Void, finished: @escaping () -> Void) {
        stop()
        guard !text.isEmpty else { finished(); return }
        let playback = Playback()
        current = playback
        playback.progress = progress
        playback.ended = { [weak self, weak playback] completed in
            guard let self, let playback, self.current === playback else { return }
            self.current = nil
            if completed { finished() } else { self.cancelled?() }
        }
        playback.synth.delegate = playback
        playback.synth.speak(Self.utterance(text,teaching:teaching))
    }

    static func utterance(_ text:String,teaching:Bool,pace:TeacherPace = .load()) -> AVSpeechUtterance {
        let line = AVSpeechUtterance(string:text)
        if teaching {
            line.voice = AVSpeechSynthesisVoice(language:"en-AU") ?? AVSpeechSynthesisVoice(language:"en-GB")
            line.rate = AVSpeechUtteranceDefaultSpeechRate * pace.factor
            line.pitchMultiplier = 1.025
        }
        return line
    }

    func pause() -> Bool {
        current?.synth.pauseSpeaking(at: .immediate) ?? false
    }

    func resume() -> Bool {
        current?.synth.continueSpeaking() ?? false
    }

    func stop() {
        guard let playback = current else { return }
        current = nil
        playback.progress = nil
        playback.ended = nil
        playback.synth.delegate = nil
        playback.synth.stopSpeaking(at: .immediate)
    }

    // Each utterance gets a distinct delegate and synthesiser. A delayed callback
    // from a stopped reading can never be delivered to its replacement.
    @MainActor private final class Playback: NSObject, AVSpeechSynthesizerDelegate {
        let synth = AVSpeechSynthesizer()
        var progress: ((Double) -> Void)?
        var ended: ((Bool) -> Void)?
        private var lastPosition = -1

        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                           willSpeakRangeOfSpeechString range: NSRange,
                                           utterance: AVSpeechUtterance) {
            let count = utterance.speechString.utf16.count
            let position = range.location
            guard position >= 0, position < count else { return }
            Task { @MainActor [weak self] in
                guard let self, position > lastPosition else { return }
                lastPosition = position
                progress?(Double(position) / Double(count))
            }
        }

        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                           didFinish utterance: AVSpeechUtterance) {
            Task { @MainActor [weak self] in self?.ended?(true) }
        }

        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                           didCancel utterance: AVSpeechUtterance) {
            Task { @MainActor [weak self] in self?.ended?(false) }
        }
    }
}
