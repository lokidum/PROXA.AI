import AVFoundation

@MainActor final class ReadAloud {
    private var current: Playback?
    var cancelled: (() -> Void)?
    /// Called with true when any reading starts and false when the last one ends. The wake listener uses it
    /// so Proxa's own voice is never taken for its name.
    static var onSpeech: ((Bool) -> Void)?
    private static var playing = 0
    /// True while any ReadAloud is speaking. A bubble cue shown then is a caption and is not announced as well.
    static var speaking: Bool { playing > 0 }
    /// When Proxa's own voice was last heard. A card's microphone waits for it, and a confirmation heard over it
    /// does not count (core/ApprovalEcho.swift). Every start and end is marked here, so no path can speak unmarked.
    private(set) static var ownSpeech = OwnSpeech()
    private static func began() {
        playing += 1
        guard playing == 1 else { return }
        ownSpeech.set(true, at: ProcessInfo.processInfo.systemUptime)
        onSpeech?(true)
    }
    private static func ended() {
        playing = max(0, playing - 1)
        guard playing == 0 else { return }
        ownSpeech.set(false, at: ProcessInfo.processInfo.systemUptime)
        onSpeech?(false)
    }
    /// The smoke check marks speech the way a reading does, with no sound made.
    static func markForCheck(_ on: Bool) { if on { began() } else { ended() } }

    func start(_ text: String, teaching: Bool = false, progress: @escaping (Double) -> Void, finished: @escaping () -> Void) {
        stop()
        guard !text.isEmpty else { finished(); return }
        let playback = Playback()
        current = playback
        Self.began()
        playback.progress = progress
        playback.ended = { [weak self, weak playback] completed in
            guard let self, let playback, self.current === playback else { return }
            self.current = nil
            Self.ended()
            if completed { finished() } else { self.cancelled?() }
        }
        playback.synth.delegate = playback
        playback.synth.speak(Self.utterance(text,teaching:teaching))
    }

    static let voiceKey = "proxa.learning.voiceID"

    static func installedVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en-") && !$0.voiceTraits.contains(.isNoveltyVoice) &&
            !$0.voiceTraits.contains(.isPersonalVoice)
        }.sorted {
            if ($0.language == "en-AU") != ($1.language == "en-AU") { return $0.language == "en-AU" }
            if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
            return $0.name < $1.name
        }
    }

    static func teacherVoice(_ identifier:String?) -> AVSpeechSynthesisVoice? {
        let voices = installedVoices()
        return voices.first { $0.identifier == identifier } ?? voices.first
    }

    static func utterance(_ text:String,teaching:Bool,pace:TeacherPace = .load()) -> AVSpeechUtterance {
        let line = AVSpeechUtterance(string:text)
        if teaching {
            line.voice = teacherVoice(UserDefaults.standard.string(forKey:voiceKey))
            line.rate = AVSpeechUtteranceDefaultSpeechRate * pace.factor
            line.pitchMultiplier = 1
        }
        return line
    }

    /// True while any reading is in progress. The first run's Stop practice uses it to confirm everything halted.
    var isSpeaking: Bool { current != nil }

    func pause() -> Bool {
        current?.synth.pauseSpeaking(at: .immediate) ?? false
    }

    func resume() -> Bool {
        current?.synth.continueSpeaking() ?? false
    }

    func stop() {
        guard let playback = current else { return }
        current = nil
        Self.ended()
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
