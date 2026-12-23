import Foundation

/// When Proxa itself was last speaking. One timeline for every voice Proxa has: reading aloud, a page reading, a
/// lesson and a spoken notice all go through `ReadAloud`, which keeps it.
struct OwnSpeech: Equatable, Sendable {
    /// The same tail the wake gate ignores after Proxa's own voice.
    static let nearTail: TimeInterval = WakeGate.Settings().echoTail
    /// AirPlay and Bluetooth speakers play sound later than the Mac sends it, about two seconds for AirPlay.
    static let farTail: TimeInterval = 2.5

    /// The tail for the output device in use, from its CoreAudio transport code: 'airp', 'blue' and 'blea' are
    /// AirPlay, Bluetooth and Bluetooth Low Energy. Any other or unknown device has the near tail.
    static func tail(transport: UInt32?) -> TimeInterval {
        let far: [UInt32] = [0x6169_7270, 0x626C_7565, 0x626C_6561]
        guard let transport, far.contains(transport) else { return nearTail }
        return farTail
    }

    private(set) var speaking = false
    private(set) var endedAt: TimeInterval?
    private(set) var tail: TimeInterval = OwnSpeech.nearTail

    /// `tail` is the one for the output device now. A device changed while Proxa spoke keeps the longer of the two.
    mutating func set(_ on: Bool, at time: TimeInterval, tail now: TimeInterval = OwnSpeech.nearTail) {
        tail = on && !speaking ? now : max(tail, now)
        if on {
            speaking = true
        } else if speaking {
            speaking = false
            endedAt = time
        }
    }

    /// How long until a microphone may open without hearing Proxa. Nil while Proxa is speaking.
    func wait(at now: TimeInterval) -> TimeInterval? {
        if speaking { return nil }
        guard let endedAt else { return 0 }
        return max(0, endedAt + tail - now)
    }

    /// Whether Proxa's voice, or its echo tail, fell inside a capture opened at `start`, up to now.
    func overlaps(captureFrom start: TimeInterval) -> Bool {
        if speaking { return true }
        guard let endedAt else { return false }
        return endedAt + tail > start
    }
}

/// What the words heard by a review card's own microphone mean. Stop is decided earlier, by the capture itself.
enum ApprovalAnswer: Equatable, Sendable {
    case cancel, confirm, ownVoice, noMatch

    /// The wake name in any spelling the recogniser gives it, then "cancel".
    static func isCancel(_ words: [String]) -> Bool {
        words.count == 2 && Drive.wakeNames.contains(words[0]) && words[1] == "cancel"
    }

    /// `overlapped` is true when Proxa was speaking, or had only just stopped, during the capture. A confirmation
    /// then may be Proxa's own voice and never counts. Cancel keeps things as they are, so it always counts: on its
    /// own at any time, and when overlapped also as the first two or the last two words heard.
    static func decide(_ text: String, action: String, overlapped: Bool) -> Self {
        let words = plainWords(text)
        if isCancel(words) { return .cancel }
        if overlapped {
            if isCancel(Array(words.prefix(2))) || isCancel(Array(words.suffix(2))) { return .cancel }
        }
        guard Drive.confirms(text, action: action) else { return .noMatch }
        return overlapped ? .ownVoice : .confirm
    }
}

/// What Drive's main microphone does with words heard while Proxa itself was speaking, or in the echo after it. They
/// may be Proxa's own: a page read aloud can say "Proxa, open ...". Nothing that acts or asks for a card counts.
enum DriveEcho: Equatable, Sendable {
    /// Said when words that start with the wake name were not acted on.
    static let missedLine = "Proxa was speaking. Please say it again."

    case stop, reading(PageText.Voice), ignore

    /// The reading controls that count over Proxa's own voice. They only move the reading.
    static let controls: [(words: [String], voice: PageText.Voice)] = [
        (["pause", "reading"], .pause), (["resume", "reading"], .resume), (["skip", "ahead"], .skipAhead),
        (["go", "back"], .back), (["go", "back", "a", "paragraph"], .back)
    ]

    /// Stop in every form Drive takes, the wake name then "cancel" at the start or the end, and the wake name then a
    /// reading control as the last words heard. Page text that ends in exactly those words can move its own reading,
    /// and nothing else. Everything else is ignored.
    static func decide(_ text: String) -> Self {
        if Command.parse(text) == .stop || VoiceSession.interrupts(text, driveInput: true) { return .stop }
        let words = plainWords(text)
        if ApprovalAnswer.isCancel(Array(words.prefix(2))) || ApprovalAnswer.isCancel(Array(words.suffix(2))) { return .stop }
        for control in controls where words.count > control.words.count && Array(words.suffix(control.words.count)) == control.words {
            if Drive.wakeNames.contains(words[words.count - control.words.count - 1]) { return .reading(control.voice) }
        }
        return .ignore
    }
}

/// Whether the sound output can be heard, from what CoreAudio says of the default output device. A device does not
/// have to say: an unknown mute or volume is not silence.
enum SoundOutput {
    /// `mutes` and `volumes` are the main control first, then the left and right channels. Nil is not known.
    static func silent(mutes: [Bool?], volumes: [Float?]) -> Bool {
        if let main = mutes.first, main == true { return true }
        if let main = volumes.first, let level = main, level <= 0 { return true }
        let quiet: [Bool] = mutes.dropFirst().compactMap { $0 }
        if !quiet.isEmpty, !quiet.contains(false) { return true }
        // A main volume that is up decides. Without one, every channel that says its volume must be at zero.
        if let main = volumes.first, main != nil { return false }
        let levels: [Float] = volumes.dropFirst().compactMap { $0 }
        guard let loudest = levels.max() else { return false }
        return loudest <= 0
    }

    /// Speech failed or was cut short, for a reason other than the sound being off.
    static let unreadLine = "Proxa could not read this card aloud. Check it on screen."
    static let offLine = "Sound is off, so use the buttons or keys."
}

/// The words of a phrase in lower case, without the marks a recogniser puts between them.
private func plainWords(_ text: String) -> [String] {
    let parts = text.lowercased().split(whereSeparator: { (letter: Character) -> Bool in letter.isWhitespace || ",.!?".contains(letter) })
    return parts.map { String($0) }
}
