import Foundation

enum LessonAudio {
    static func interrupts(_ text:String) -> Bool {
        let words = text.lowercased().split { $0.isWhitespace || $0.isPunctuation }
        return VoiceSession.interrupts(text) || words.last == "stop" ||
            words.suffix(2).elementsEqual(["stop","now"]) || words.suffix(2).elementsEqual(["stop","please"])
    }

    // Once a stream overlaps playback its late final is still contaminated.
    static func discard(_ effect:VoiceSession.Effect) -> Bool {
        switch effect {
        case .run, .review: true
        default: false
        }
    }

    static func line(_ message:String) -> String {
        message.replacingOccurrences(of:#"(?i)\bstop\b"#,with:"pause",options:.regularExpression)
            .replacingOccurrences(of:#"(?i)\bwait\b"#,with:"hold on",options:.regularExpression)
            .replacingOccurrences(of:#"(?i)\bcancel\b"#,with:"dismiss",options:.regularExpression)
    }
}
