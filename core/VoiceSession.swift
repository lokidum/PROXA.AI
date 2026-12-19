import Foundation

/// Synchronous decisions only. The audio adapter owns the resources and clock.
struct VoiceSession {
    enum Pause: String, CaseIterable {
        case standard = "Standard", longer = "Longer", manual = "Manual"
        var limits: (quiet:Double, background:Double)? {
            switch self {
            case .standard: (1.4,2.2)
            case .longer: (3.5,4.3)
            case .manual: nil
            }
        }
    }
    private var pause = Pause.standard
    enum Phase: Equatable { case idle, capturing, heldFinal, finishing }
    enum Effect: Equatable {
        case none, finishInput, hold, run(String), review(String), failed(String), stop
    }
    private(set) var phase: Phase = .idle
    private(set) var id = UUID()
    private(set) var transcript = ""
    private var guidedTime = false
    private var handsFree = false
    private var lastBuffer: TimeInterval?
    private var heardSound = false
    private var quietDuration: TimeInterval = 0
    private var background = BackgroundPause()
    private var lastChange: TimeInterval = 0
    private var started: TimeInterval = 0
    private var deadline: TimeInterval = 0
    static let captureLimit: TimeInterval = 35
    static let finalLimit: TimeInterval = 8

    mutating func start(handsFree: Bool, now: TimeInterval, limit: TimeInterval = Self.captureLimit, pause: Pause = .standard, guidedTime: Bool = false) -> UUID {
        self = VoiceSession()
        phase = .capturing
        self.guidedTime = guidedTime && handsFree && pause != .manual
        self.handsFree = handsFree
        self.pause = pause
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
        guard id == self.id, phase != .idle else { return .none }
        // Speech callbacks can contain the entire utterance, including
        // words after the interruption. Reserve this pair only for speech.
        let words = text.lowercased().split { $0.isWhitespace || $0.isPunctuation }
        // Australian English rendered the name as Proxy alone and Proxes mid-command.
        let interrupted = zip(words, words.dropFirst()).contains { name, action in
            (name == "proxa" || name == "proxy" || name == "proxes") && action == "stop"
        }
        if interrupted || Command.parse(text) == .stop {
            return complete(.stop)
        }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A recogniser can queue another callback before the tap closes.
        // A duplicate must not extend the release window. A correction or
        // failure makes the held command unsafe to run on key release.
        let changed = !clean.isEmpty && clean != transcript
        if changed { transcript = clean; lastChange = now }
        if phase == .heldFinal {
            if changed || failed || now >= deadline || (final && clean.isEmpty) {
                return recover("Check the transcript before running.")
            }
            return .none
        }
        if failed || now >= deadline || (final && clean.isEmpty) {
            return recover("No local transcript. Check speech settings.")
        }
        guard final else { return .none }
        if phase == .finishing || (handsFree && pause != .manual) { return complete(.run(clean)) }
        phase = .heldFinal
        deadline = now + 8
        return .hold
    }

    mutating func audio(_ amplitude: Double, duration: TimeInterval, id: UUID, now: TimeInterval) -> Effect {
        guard id == self.id, phase == .capturing else { return .none }
        lastBuffer = now
        let elapsed = min(0.25, max(0, duration))
        if handsFree { background.observe(amplitude, duration:elapsed) }
        if amplitude > 0.004 {
            heardSound = true
            quietDuration = 0
        } else {
            quietDuration += elapsed
        }
        // Only end the audio stream. The recogniser must still supply a final.
        let stable = now - lastChange
        // The practice phrase has a known endpoint even in a noisy room.
        // Closing input only requests a final. It never accepts a partial.
        if guidedTime, stable >= 0.85, Command.parse(transcript) == .time {
            return release(now:now)
        }
        if handsFree, !transcript.isEmpty, let limits = pause.limits,
            (quietDuration >= limits.quiet && stable >= limits.quiet) ||
            (background.steadyDuration >= limits.background && stable >= limits.background) {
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
        if guidedTime, phase == .capturing, !transcript.isEmpty, now >= deadline - 1, now < deadline {
            return release(now:now)
        }
        guard now >= deadline else { return .none }
        return recover(heardSound ? "No words recognised. Check English speech settings." : "No speech heard. Check the input device.")
    }
}


/// A steady fan can keep every buffer above the absolute silence threshold.
/// Require a sustained louder passage followed by a narrow, low RMS band.
/// Dynamic low-level speech, a single click and a steady signal alone do not qualify.
private struct BackgroundPause {
    private var loudDuration: TimeInterval = 0
    private var heardLouderPassage = false
    private var minimum = Double.infinity
    private var maximum = 0.0
    private(set) var steadyDuration: TimeInterval = 0

    mutating func observe(_ rms: Double, duration: TimeInterval) {
        loudDuration = rms >= 0.04 ? loudDuration + duration : 0
        if loudDuration >= 0.08 { heardLouderPassage = true }
        guard heardLouderPassage, rms > 0.004, rms <= 0.010 else {
            steadyDuration = 0
            return
        }
        if steadyDuration == 0 || max(maximum,rms) > min(minimum,rms) * 1.35 {
            minimum = rms
            maximum = rms
            steadyDuration = 0
        } else {
            minimum = min(minimum,rms)
            maximum = max(maximum,rms)
        }
        steadyDuration += duration
    }
}
