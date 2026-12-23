import AVFoundation
import CoreAudio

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
        mark(true)
        onSpeech?(true)
    }
    private static func ended() {
        playing = max(0, playing - 1)
        guard playing == 0 else { return }
        mark(false)
        onSpeech?(false)
    }
    /// The echo tail follows the sound output in use: longer for AirPlay and Bluetooth (core/ApprovalEcho.swift).
    private static func mark(_ on: Bool) {
        let tail = OwnSpeech.tail(transport: OutputRoute.transport())
        ownSpeech.set(on, at: ProcessInfo.processInfo.systemUptime, tail: tail)
    }
    /// Set by the app. Refuses a voice before any sound is made while a card is being described or is listening.
    static var mayStart: ((ReadAloud) -> Bool)?
    /// The smoke check marks speech the way a reading does, with no sound made.
    static func markForCheck(_ on: Bool) { if on { began() } else { ended() } }
    /// The smoke check starts its next part as if nothing had been said yet.
    static func forgetForCheck() { if playing == 0 { ownSpeech = OwnSpeech() } }

    /// False when a card has the floor: nothing was said, and neither `finished` nor `cancelled` is called.
    @discardableResult
    func start(_ text: String, teaching: Bool = false, progress: @escaping (Double) -> Void, finished: @escaping () -> Void) -> Bool {
        stop()
        guard !text.isEmpty else { finished(); return true }
        if let mayStart = Self.mayStart, !mayStart(self) { return false }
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
        return true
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

    // A paused reading makes no sound, so it is not marked as Proxa speaking until it goes on.
    func pause() -> Bool {
        let paused = current?.synth.pauseSpeaking(at: .immediate) ?? false
        if paused, Self.playing == 1 { Self.mark(false) }
        return paused
    }

    func resume() -> Bool {
        let resumed = current?.synth.continueSpeaking() ?? false
        if resumed { Self.mark(true) }
        return resumed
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

/// The sound output in use, read from CoreAudio. It needs no permission and opens nothing.
enum OutputRoute {
    /// The transport code of the default output device, or nil when it cannot be read.
    static func transport() -> UInt32? {
        guard let output = defaultDevice() else { return nil }
        return whole(output, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain)
    }

    /// True when the default output device says it is muted or at zero volume (core/ApprovalEcho.swift). A device
    /// that does not say, such as one with its own knob, is not silent.
    static func silent() -> Bool {
        guard let output = defaultDevice() else { return false }
        let scope = kAudioDevicePropertyScopeOutput
        let parts: [AudioObjectPropertyElement] = [kAudioObjectPropertyElementMain, 1, 2]
        var mutes: [Bool?] = []
        var volumes: [Float?] = []
        for part in parts {
            var muted: Bool?
            if let value = whole(output, kAudioDevicePropertyMute, scope, part) { muted = value != 0 }
            mutes.append(muted)
            volumes.append(level(output, kAudioDevicePropertyVolumeScalar, scope, part))
        }
        return SoundOutput.silent(mutes: mutes, volumes: volumes)
    }

    private static func whole(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector,
                              _ scope: AudioObjectPropertyScope, _ part: AudioObjectPropertyElement) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: part)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func level(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector,
                              _ scope: AudioObjectPropertyScope, _ part: AudioObjectPropertyElement) -> Float? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: part)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func defaultDevice() -> AudioDeviceID? {
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &device) == noErr,
              device != AudioDeviceID(kAudioObjectUnknown) else { return nil }
        return device
    }
}
