import Foundation

/// When Proxa itself was last speaking. One timeline for every voice Proxa has: reading aloud, a page reading, a
/// lesson and a spoken notice all go through `ReadAloud`, which keeps it.
struct OwnSpeech: Equatable, Sendable {
    /// The same tail the wake gate ignores after Proxa's own voice.
    static let tail: TimeInterval = WakeGate.Settings().echoTail

    private(set) var speaking = false
    private(set) var endedAt: TimeInterval?

    mutating func set(_ on: Bool, at time: TimeInterval) {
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
        return max(0, endedAt + Self.tail - now)
    }

    /// Whether Proxa's voice, or its echo tail, fell inside a capture opened at `start`, up to now.
    func overlaps(captureFrom start: TimeInterval) -> Bool {
        if speaking { return true }
        guard let endedAt else { return false }
        return endedAt + Self.tail > start
    }
}

/// What the words heard by a review card's own microphone mean. Stop is decided earlier, by the capture itself.
enum ApprovalAnswer: Equatable, Sendable {
    case cancel, confirm, ownVoice, noMatch

    /// `overlapped` is true when Proxa was speaking, or had only just stopped, during the capture. A confirmation
    /// then may be Proxa's own voice and never counts. Cancel keeps things as they are, so it always counts, and
    /// then also as the last two words after whatever Proxa was saying.
    static func decide(_ text: String, action: String, overlapped: Bool) -> Self {
        let words = text.lowercased().split { $0.isWhitespace || ",.!?".contains($0) }
        if words == ["proxa", "cancel"] { return .cancel }
        if overlapped, words.suffix(2) == ["proxa", "cancel"] { return .cancel }
        guard Drive.confirms(text, action: action) else { return .noMatch }
        return overlapped ? .ownVoice : .confirm
    }
}
