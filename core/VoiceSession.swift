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
    private var driveInput = false
    private var literalNote = false
    private var fastEndpoint = false
    private var requiresReview = false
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

    mutating func start(handsFree: Bool, now: TimeInterval, limit: TimeInterval = Self.captureLimit, pause: Pause = .standard, guidedTime: Bool = false, drive: Bool = false, literalNote: Bool = false) -> UUID {
        self = VoiceSession()
        phase = .capturing
        self.guidedTime = guidedTime && handsFree && pause != .manual
        driveInput = drive
        self.literalNote = literalNote && !drive
        fastEndpoint = drive && handsFree && pause == .standard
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

    // Only the reserved wake phrase interrupts a longer utterance. A short
    // command ending in Stop can also be a mistranscribed app name. Never
    // infer that from a payload, including a still-incomplete command.
    static func containsWakeStop(_ words: [Substring]) -> Bool {
        for i in words.indices where words[i] == "stop" && i > 0 {
            let name = words[i-1]
            if name == "proxa" || name == "proxy" || name == "proxes" || name == "peroxa" { return true }
            if i >= 2 {
                let first = words[i-2]
                if first == "prox" && (name == "a" || name == "ah") { return true }
                if first == "pro" && (name == "xa" || name == "ksa" || name == "is") { return true }
            }
        }
        return false
    }

    // The fast Australian recogniser can split the generated wake phrase.
    // This variant may revoke Drive only. It is never a wake word or a match
    // for the microphone check, and does not change meeting behaviour.
    static func driveCancellation(_ words: [Substring]) -> Bool {
        words.indices.contains { i in
            i >= 2 && words[i] == "stop" && words[i-1] == "is" && words[i-2] == "proro"
        }
    }

    static func interrupts(_ text: String, driveInput:Bool = false, literalNote:Bool = false) -> Bool {
        let words = text.lowercased().split { $0.isWhitespace || $0.isPunctuation }
        if containsWakeStop(words) || (driveInput && driveCancellation(words)) { return true }
        // ASCII tokens already match the command parser. Foundation can trim
        // additional Unicode scalars at the edges, including zero-width space.
        if text.utf8.allSatisfy({ $0 < 128 }) {
            if Command.isStop(words) { return true }
        } else {
            let normalised = Command.normal(text.trimmingCharacters(in: .whitespacesAndNewlines))
            if Command.isStop(normalised: normalised) { return true }
        }
        // A note has no command prefix. Preserve literal endings like “bus stop”
        // while keeping explicit Stop aliases and reserved wake phrases above.
        if literalNote && !driveInput { return false }
        guard (2...3).contains(words.count), words.last == "stop",
              Command.parse(text) == nil else { return false }
        // Only the fallback needs payload context. Keep the original utterance
        // for emergency recognition and for the eventual command or draft.
        let payload = Drive.addressed(text) ?? text
        guard DriveWriting.parse(payload,bundle:nil) == nil,
              let first = payload.lowercased().split(whereSeparator:{ $0.isWhitespace || $0.isPunctuation }).first
        else { return false }
        switch first {
        case "draft", "type", "dictate", "plan", "create", "teach", "change",
             "save", "forget", "find", "search", "google", "chrome", "open":
            return false
        default: return true
        }
    }

    mutating func receive(_ text: String, final: Bool, failed: Bool, id: UUID, now: TimeInterval, inputBroken:Bool = false) -> Effect {
        guard id == self.id, phase != .idle else { return .none }
        if Self.interrupts(text,driveInput:driveInput,literalNote:literalNote) { return complete(.stop) }
        if inputBroken || inputStalled(now) { requiresReview = true }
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
        if requiresReview { return complete(.review(clean)) }
        if phase == .finishing || (handsFree && pause != .manual) { return complete(.run(clean)) }
        phase = .heldFinal
        deadline = now + 8
        return .hold
    }

    mutating func audio(_ amplitude: Double, duration: TimeInterval, id: UUID, now: TimeInterval) -> Effect {
        guard id == self.id, phase == .capturing else { return .none }
        // A resumed buffer can arrive before the watchdog. Drain for Stop
        // before replacing the timestamp that proves an input gap.
        if inputStalled(now) { return release(now:now) }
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
        // Endpointing only requests a final. Variable-length queries and dictation
        // retain the user's pause allowance, as do all longer-pause sessions.
        if fastEndpoint, quietDuration >= 0.30, stable >= 0.25, ActionPolicy.shortCommand(transcript) {
            return release(now:now)
        }
        if handsFree, !transcript.isEmpty, let limits = pause.limits,
            (quietDuration >= limits.quiet && stable >= limits.quiet) ||
            (background.steadyDuration >= limits.background && stable >= limits.background) {
            return release(now: now)
        }
        // In a noisy room neither quiet detector may settle. Ask for a
        // final rather than waiting the full 35 seconds. A stationary text
        // hypothesis does not prove a pause, so even the final needs review.
        if handsFree, !guidedTime, !transcript.isEmpty, let limits = pause.limits,
           stable >= limits.background + 1.8 {
            requiresReview = true
            return release(now: now)
        }
        return .none
    }

    // Quiet speech can yield a transcript below the sound meter threshold.
    // A discontinuity can split a held command as easily as a Drive command.
    static let gapLimit:TimeInterval = 1.2

    mutating func inputInterrupted(id:UUID, now:TimeInterval) -> Effect {
        guard id == self.id, phase == .capturing else { return .none }
        requiresReview = true
        return release(now:now)
    }

    func inputStalled(_ now: TimeInterval) -> Bool {
        guard phase == .capturing, let lastBuffer else { return false }
        return now - lastBuffer >= Self.gapLimit
    }

    mutating func release(now: TimeInterval) -> Effect {
        if inputStalled(now) { requiresReview = true }
        guard phase == .capturing || phase == .heldFinal else { return .none }
        if now >= deadline { return recover("No speech captured. Try again.") }
        if phase == .heldFinal { return complete(.run(transcript)) }
        phase = .finishing
        deadline = now + Self.finalLimit
        return .finishInput
    }

    func canRenewSilence(now:TimeInterval) -> Bool {
        guard let lastBuffer else { return false }
        return handsFree && phase == .capturing && transcript.isEmpty && (!heardSound || quietDuration >= 0.8) &&
            now - lastBuffer < 1 && now - started >= 11 && now < deadline
    }

    mutating func tick(id: UUID, now: TimeInterval) -> Effect {
        guard id == self.id, phase != .idle else { return .none }
        // A device can disappear just after a spoken interruption. Drain the
        // recogniser for Stop, but never run an ordinary final after audio loss.
        if inputStalled(now), now < deadline {
            return release(now:now)
        }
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
