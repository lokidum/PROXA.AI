import Foundation

/// Synchronous decisions only. The audio adapter owns the resources and clock.
struct VoiceSession {
    enum Phase: Equatable { case idle, capturing, heldFinal, finishing }
    enum Effect: Equatable {
        case none, finishInput, hold, run(String), review(String), failed(String), stop
    }
    private(set) var phase: Phase = .idle
    private(set) var id = UUID()
    private(set) var transcript = ""
    private var handsFree = false
    private var lastBuffer: TimeInterval?
    private var heardSound = false
    private var quietDuration: TimeInterval = 0
    private var lastChange: TimeInterval = 0
    private var started: TimeInterval = 0
    private var deadline: TimeInterval = 0
    static let captureLimit: TimeInterval = 35
    static let finalLimit: TimeInterval = 8

    mutating func start(handsFree: Bool, now: TimeInterval, limit: TimeInterval = Self.captureLimit) -> UUID {
        self = VoiceSession()
        phase = .capturing
        self.handsFree = handsFree
        started = now
        lastChange = now
        deadline = now + limit
        return id
    }

    mutating func cancel() { self = VoiceSession() }

    private mutating func complete(_ effect: Effect) -> Effect {
        cancel()
        return effect
    }

    private mutating func recover(_ reason: String) -> Effect {
        complete(transcript.isEmpty ? .failed(reason) : .review(transcript))
    }

    mutating func receive(_ text: String, final: Bool, failed: Bool, id: UUID, now: TimeInterval) -> Effect {
        guard id == self.id, phase == .capturing || phase == .finishing else { return .none }
        // Speech callbacks can contain the entire utterance, including
        // words after the interruption. Reserve this pair only for speech.
        let words = text.lowercased().split { $0.isWhitespace || $0.isPunctuation }
        // The Australian English sample can transcribe Proxa as Proxy.
        let interrupted = zip(words, words.dropFirst()).contains { name, action in
            (name == "proxa" || name == "proxy") && action == "stop"
        }
        if interrupted || Command.parse(text) == .stop {
            return complete(.stop)
        }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty, clean != transcript { transcript = clean; lastChange = now }
        if failed || now >= deadline || (final && clean.isEmpty) {
            return recover("No local transcript. Check speech settings.")
        }
        guard final else { return .none }
        if phase == .finishing || handsFree { return complete(.run(clean)) }
        phase = .heldFinal
        deadline = now + 8
        return .hold
    }

    mutating func audio(_ amplitude: Double, duration: TimeInterval, id: UUID, now: TimeInterval) -> Effect {
        guard id == self.id, phase == .capturing else { return .none }
        lastBuffer = now
        if amplitude > 0.004 {
            heardSound = true
            quietDuration = 0
        } else {
            quietDuration += min(0.25, max(0, duration))
        }
        // A low meter alone never completes a command. Require both a stable
        // partial and sustained quiet after sound, and only in tap mode.
        if handsFree && !transcript.isEmpty && quietDuration >= 1.4 && now - lastChange >= 1.4 {
            return release(now: now)
        }
        return .none
    }

    mutating func release(now: TimeInterval) -> Effect {
        guard phase == .capturing || phase == .heldFinal else { return .none }
        if now >= deadline { return recover("No speech captured. Try again.") }
        if phase == .heldFinal { return complete(.run(transcript)) }
        phase = .finishing
        deadline = now + Self.finalLimit
        return .finishInput
    }

    mutating func tick(id: UUID, now: TimeInterval) -> Effect {
        guard id == self.id, phase != .idle else { return .none }
        if phase == .capturing && now - (lastBuffer ?? started) >= 5 {
            return recover("No audio. Check the input device.")
        }
        if phase == .capturing && transcript.isEmpty {
            if !heardSound && now - started >= 12 { return recover("No speech heard. Check the mic level.") }
        }
        guard now >= deadline else { return .none }
        return recover(heardSound ? "No words recognised. Check English speech settings." : "No speech heard. Check the input device.")
    }
}
