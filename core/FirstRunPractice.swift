import Foundation

/// Say-the-name practice. The person says "Proxa" three times. Each try is judged by the same wake gate that
/// judges the always listening armer, on the recognised text only. The text is judged and dropped: nothing
/// here stores it, logs it or sends it anywhere, and nothing here can reach a command. The only output of a
/// try is a verdict.
struct NamePractice: Equatable {
    static let needed = 3
    /// Tips appear once this many tries have been missed.
    static let tipsAfter = 2
    static let tips = ["Try a quieter room.", "Move a little closer to the microphone.", "Say it a little slower."]
    /// Proxa has one wake name and no setting to change it, so the practice offers no other name.
    static let fixedNameNote = "Proxa answers to one name only, so there is no other name to choose."

    enum Miss: String, Equatable { case silent, unclear, wrongStart }
    enum Verdict: Equatable { case heard, notHeard(Miss) }

    private(set) var heard = 0
    private(set) var misses = 0
    private(set) var last: Verdict?

    var complete: Bool { heard >= Self.needed }
    var showsTips: Bool { misses >= Self.tipsAfter }
    var tries: Int { heard + misses }

    /// The wake gate's decision on one final reading, in a calm room with Proxa ready and idle.
    static func judge(_ text: String, confidence: Double? = nil) -> Verdict {
        var gate = WakeGate()
        let reading = WakeHeard(text: text, final: true, confidence: confidence, at: 0)
        let decision = gate.consider(reading, WakeContext())
        if decision == .wake { return .heard }
        if decision == .ignore(.empty) { return .notHeard(.silent) }
        if decision == .ignore(.lowConfidence) { return .notHeard(.unclear) }
        return .notHeard(.wrongStart)
    }

    @discardableResult
    mutating func record(_ text: String, confidence: Double? = nil) -> Verdict {
        let verdict = Self.judge(text, confidence: confidence)
        if verdict == .heard { heard += 1 } else { misses += 1 }
        last = verdict
        return verdict
    }

    /// A capture that ended with no result at all (silence, a closed microphone, an error). It is a miss.
    mutating func recordNothing() { _ = record("") }

    /// The words shown and spoken for the last try, never including what was heard.
    var feedback: String {
        guard let last else { return "Say Proxa, once for each try." }
        switch last {
        case .heard:
            let left = max(0, Self.needed - heard)
            return left == 0 ? "Heard. That is \(Self.needed) of \(Self.needed). The name works." : "Heard. \(heard) of \(Self.needed). \(left) to go."
        case .notHeard(let why):
            return Self.missWords(why) + (showsTips ? " " + Self.tips.joined(separator: " ") : "")
        }
    }

    static func missWords(_ why: Miss) -> String {
        switch why {
        case .silent: return "Not heard. I did not hear anything."
        case .unclear: return "Not heard. I heard something, but not clearly."
        case .wrongStart: return "Not heard. I did not hear the name Proxa first."
        }
    }

    mutating func reset() { self = NamePractice() }
}

/// Stop practice. A harmless demo counts slowly (and speaks the numbers when speech is on). The person stops
/// it by voice, with the Stop key or with a switch. The native side runs the real Stop path and reports how
/// long it took from the recognised word, or the key press, until everything had halted. This struct only
/// keeps the score. It never judges by a timer: a Stop that did not halt everything does not count.
struct StopPractice: Equatable {
    static let needed = 2
    /// Slower than this gets a calm note. It still counts, because Stop did work.
    static let slowMillis = 1000

    enum Phase: Equatable { case idle, demo, stopping }

    private(set) var phase = Phase.idle
    private(set) var successes = 0
    private(set) var failures = 0
    private(set) var count = 0
    private(set) var lastMillis: Int?
    private(set) var lastHalted: Bool?

    var complete: Bool { successes >= Self.needed }
    var demoRunning: Bool { phase == .demo }

    @discardableResult
    mutating func start() -> Bool {
        guard phase == .idle else { return false }
        phase = .demo
        count = 0
        lastMillis = nil
        lastHalted = nil
        return true
    }

    mutating func tick() {
        guard phase == .demo else { return }
        count += 1
    }

    /// Stop was asked for while the demo ran. False when no demo was running, so a stray Stop scores nothing.
    @discardableResult
    mutating func stopRequested() -> Bool {
        guard phase == .demo else { return false }
        phase = .stopping
        return true
    }

    /// The real Stop path finished. `everythingHalted` is the native check that the demo, its speech and the
    /// practice capture are all closed.
    mutating func halted(millis: Int, everythingHalted: Bool) {
        guard phase == .stopping else { return }
        phase = .idle
        lastMillis = max(0, millis)
        lastHalted = everythingHalted
        if everythingHalted { successes += 1 } else { failures += 1 }
    }

    /// The demo ended for another reason (the practice page closed). Nothing is scored.
    mutating func abandon() {
        phase = .idle
    }

    /// Back to the start of a try, keeping the tries already scored. A sleep or lock during the demo comes here.
    mutating func rewind() {
        phase = .idle
        count = 0
        lastMillis = nil
        lastHalted = nil
    }

    mutating func reset() { self = StopPractice() }

    static let explanation = "Stop always works, even in the middle of a sentence. Say Stop, press Option Escape, or use your switch."

    var feedback: String {
        switch phase {
        case .demo: return "The demo is counting. Say Stop, press Option Escape, or use your switch."
        case .stopping: return "Stopping."
        case .idle:
            guard let halted = lastHalted, let millis = lastMillis else { return "Choose Start practice. A slow count begins, then you stop it." }
            if !halted { return "Stop did not halt everything this time, so it did not count. Try again." }
            var line = "Stopped. Everything halted \(millis) milliseconds after Stop."
            if millis > Self.slowMillis { line += " That was slower than usual. Stop still worked." }
            if complete { line += " That is \(Self.needed) of \(Self.needed). Stop works." }
            else { line += " \(successes) of \(Self.needed). Once more." }
            return line
        }
    }
}
