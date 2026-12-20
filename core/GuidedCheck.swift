import Foundation

/// A practice capture can advance one step. Never send practice text to the executor.
struct GuidedCheck {
    enum Step: Equatable { case time, stop, passed }
    enum Event { case final(String), spokenStop, failed }

    private(set) var step: Step = .time
    private(set) var hasAudio = false
    private(set) var retryStop = false
    private var capture: UUID?

    var sampleName: String {
        switch step {
        case .time: "VoiceCheck"
        case .stop: retryStop ? "ShortStopCheck" : "StopCheck"
        case .passed: ""
        }
    }

    private static func validRange(_ start:TimeInterval, _ end:TimeInterval) -> Bool {
        start.isFinite && end.isFinite && start >= 0 && end >= start
    }

    // A separate utterance must not become the tail of an earlier command.
    // Leave adjacent word fragments such as “draft bus” + “stop” intact.
    struct SegmentStop {
        struct Word {
            let text: String
            let start: TimeInterval
            let end: TimeInterval
        }

        // A single result can contain both the request and a new Stop phrase.
        // Accept only complete timed runs. Never split a payload inside a run.
        private func modifiedStop(_ words:[Word]) -> String? {
            guard let last = words.last, validRange(last.start,last.end) else { return nil }
            let tokens = last.text.lowercased().split { $0.isWhitespace || $0.isPunctuation }
            guard let end = tokens.last, end == "stop" || end == "please" || end == "now" else { return nil }
            let length = tokens.count == 2 ? 1 : 2
            guard words.count >= length else { return nil }
            let tail = words.suffix(length)
            guard let first = tail.first, validRange(first.start,first.end),
                  length == 1 || first.end <= last.start else { return nil }
            let boundary:TimeInterval?
            if let previous = words.dropLast(length).last {
                guard validRange(previous.start,previous.end),
                      previous.text.contains(where:{ $0.isLetter || $0.isNumber }) else { return nil }
                boundary = previous.end
            } else { boundary = lastEnd }
            guard let boundary, first.start >= boundary + 0.35 else { return nil }
            let phrase = tail.map(\.text).joined(separator:" ")
            let parts = phrase.lowercased().split { $0.isWhitespace || $0.isPunctuation }
            guard parts == ["stop","please"] || parts == ["stop","now"] || parts == ["please","stop"] else { return nil }
            return phrase
        }

        // Only a trailing interruption qualifies. Inspect
        // volatile timing on a copy so later revisions replace it completely.
        mutating func interruption(words:[Word], combined:String, final:Bool, literalNote:Bool = false) -> String? {
            guard !delivered, let last = words.last else { return nil }
            if let phrase = modifiedStop(words) {
                delivered = true
                return phrase
            }
            if StopEvidence(last.text) == .bare && VoiceSession.interrupts(combined,literalNote:literalNote) {
                return combined
            }
            var trial = self
            if words.count > 1 {
                let previous = words[words.count - 2]
                trial.lastEnd = validRange(previous.start,previous.end) ? previous.end : nil
            }
            let stop = trial.interruption(last.text,final:final,start:last.start,end:last.end)
            if final || stop != nil { self = trial }
            return stop
        }

        private var lastEnd: TimeInterval?
        private var delivered = false

        mutating func interruption(_ segment:String, final:Bool, start:TimeInterval, end:TimeInterval) -> String? {
            guard !delivered else { return nil }
            let valid = validRange(start,end)
            if valid, let lastEnd, start >= lastEnd + 0.35, StopEvidence(segment) == .bare {
                delivered = true
                return segment
            }
            if final {
                lastEnd = valid && !segment.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? end : nil
            }
            return nil
        }
    }

    /// The secondary recogniser has no command authority. Only an exact
    /// wake interruption may leave it, once per capture.
    struct WakeGate {
        private var delivered = false

        // The monitor strips command text before signalling Stop. Keep only
        // whether earlier speech existed so tests cannot score it as standalone.
        private var earlierWords = false
        private(set) var embedded = false
        private var previousWake:(text:String,end:TimeInterval)?

        mutating func interruption(_ segment:String, final:Bool, start:TimeInterval, end:TimeInterval) -> String? {
            guard !delivered else { return nil }
            let words = segment.split { $0.isWhitespace || $0.isPunctuation }
            let canJoin = previousWake.map {
                validRange(start,end) && start >= $0.end && start < $0.end + 1.2
            } ?? false
            // A short modifier may arrive in the same revision as Stop.
            // Strip it before signalling, but never award standalone credit.
            if words.count >= 2, let last = words.last?.lowercased(), last == "please" || last == "now" {
                let stem = words.dropLast()
                let joined = stem.count == 1 && canJoin
                if stem.last?.lowercased() == "stop",
                   joined || stem.dropLast().last?.lowercased() == "proxa" {
                    delivered = true
                    embedded = true
                    return "Proxa stop"
                }
            }
            let candidate = if let previousWake, canJoin, StopEvidence(segment) == .bare {
                previousWake.text + " " + segment
            } else { segment }
            if StopEvidence(candidate) == .wake {
                delivered = true
                embedded = earlierWords || (previousWake != nil && StopEvidence(segment) == .wake)
                return candidate
            }
            // Dictation can combine the interrupted command and its wake phrase
            // in one result. Only the reserved suffix may leave this monitor.
            if words.count > 2, words.suffix(2).map({ $0.lowercased() }) == ["proxa", "stop"] {
                delivered = true
                embedded = true
                return words.suffix(2).joined(separator: " ")
            }
            if final {
                if previousWake != nil { earlierWords = true }
                if let last = words.last, last.lowercased() == "proxa", validRange(start,end) {
                    if words.count > 1 { earlierWords = true }
                    previousWake = (words.count == 1 ? segment : String(last), end)
                } else {
                    if !words.isEmpty { earlierWords = true }
                    previousWake = nil
                }
            }
            return nil
        }
    }

    enum StopSource: Sendable {
        case primary, separatedStop, monitor, monitorSuffix
        var reader:String {
            switch self {
            case .primary, .separatedStop: "primary"
            case .monitor, .monitorSuffix: "wake monitor"
            }
        }
        var embedded:Bool { self == .separatedStop || self == .monitorSuffix }
    }

    // File checks must distinguish literal recognition from a safe cancellation.
    enum StopEvidence: Equatable {
        case bare, wake, recognisedVariant, driveVariant, other

        init(_ text:String) {
            let words = text.lowercased().split { $0.isWhitespace || $0.isPunctuation }
            if words == ["stop"] { self = .bare }
            else if words == ["proxa","stop"] { self = .wake }
            else if words.count == 3 && VoiceSession.driveCancellation(words) { self = .driveVariant }
            else if GuidedCheck.confirmsStop(text) { self = .recognisedVariant }
            else { self = .other }
        }
    }

    // Cancellation is deliberately broader than evidence of a spoken Stop.
    static func confirmsStop(_ phrase:String) -> Bool {
        let words = phrase.lowercased().split { $0.isWhitespace || $0.isPunctuation }.joined(separator:" ")
        return ["stop","stop now","please stop","stop please","proxa stop","proxy stop",
                "proxes stop","peroxa stop","prox a stop","prox ah stop","pro xa stop","pro ksa stop","pro is stop"].contains(words)
    }

    static func stopFeedback(_ phrase:String) -> String {
        let words = phrase.lowercased().split { $0.isWhitespace || $0.isPunctuation }
        if words.contains("stop") { return "Heard Stop with other words. Say just “Stop”." }
        if words.contains("proxa") || words.contains("proxy") || words.contains("proxes") {
            return "Heard the name but missed Stop. Say just “Stop”."
        }
        return "Stop wasn’t clear. Try saying just “Stop”."
    }
    var active: Bool { capture != nil }

    mutating func begin() -> UUID? {
        guard !active, step != .passed else { return nil }
        let id = UUID()
        capture = id
        hasAudio = false
        return id
    }

    mutating func audio(_ id: UUID) {
        if capture == id { hasAudio = true }
    }

    /// True means this event belonged to the current capture, even on a miss.
    @discardableResult
    mutating func receive(_ event: Event, id: UUID) -> Bool {
        guard capture == id else { return false }
        capture = nil
        retryStop = step == .stop
        guard hasAudio else { return true }
        switch (step, event) {
        case (.time, .final(let phrase)) where Command.parse(phrase) == .time: step = .stop
        case (.stop, .spokenStop): step = .passed; retryStop = false
        default: break
        }
        return true
    }

    mutating func cancel() {
        capture = nil
        hasAudio = false
    }
}
