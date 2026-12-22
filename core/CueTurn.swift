import Foundation

/// What VoiceOver hears at the end of one Drive turn, and how long a bubble cue stays. Pure values: the bubble
/// (apps/macos/BubbleState.swift) collects what the turn asked for and the app does what `plan` says.
///
/// Before this, `waitForDrive` announced "Drive ready" at high priority and the reason that followed went only to the
/// bubble for 2 seconds, so a person using VoiceOver heard "Drive ready" and never why. Now:
/// - a cue is announced as well as shown, and stays at least `minimum` seconds or until the next command;
/// - when a cue follows "Drive ready" in the same turn, the reason is announced at high priority and only then a
///   short "Ready" at low priority, so the reason is never cut off by the ready line;
/// - with no cue, "Drive ready" is announced exactly as before.
/// Cues are announced through the accessibility announcement path, never spoken through ReadAloud, because Drive keeps
/// the microphone open and must not hear itself.
enum CueTurn {
    static let minimum: Duration = .seconds(4)
    static let readyStatus = "Drive ready"
    static let readyAfterCue = "Ready"

    /// What a cue is, stated by the code that shows it, never guessed from its words.
    /// - `failure`: a failure, refusal, timeout or "nothing was done" line, and any other line the person must hear.
    ///   Each one is announced exactly once, in order, never dropped, and held until reading aloud ends.
    /// - `status`: the same, and it also becomes the status line (the old `spokenCue`).
    /// - `progress`: a passing line such as "Working" or "Sent to Chrome". Only the last of a turn is said, and none
    ///   while Proxa reads aloud.
    /// A caption of words being read aloud is not a cue at all: the bubble shows it and never announces it.
    enum Kind: Equatable, Sendable { case failure, status, progress }

    struct Cue: Equatable, Sendable {
        let text: String
        let kind: Kind
    }

    enum Step: Equatable, Sendable {
        /// Set the status line to this text and announce it at high priority.
        case status(String)
        /// Announce at high priority without touching the status line.
        case announce(String)
        /// Announce at low priority, queued after whatever is being said.
        case quiet(String)
        /// A cue given while Proxa reads aloud: announced at high priority (and made the status line when `status`)
        /// as soon as the reading ends.
        case later(String, status: Bool)
    }

    /// `ready` is true when the turn asked for "Drive ready". `cues` are the cues shown in the turn, oldest first.
    /// `reported` is the status line if something else set and announced it during this turn (compared with the
    /// status at the start of the turn), nil otherwise; a cue with exactly that text was announced with it and is
    /// not said again. `speaking` is true while Proxa reads aloud.
    static func plan(ready: Bool, cues: [Cue], reported: String?, speaking: Bool = false) -> [Step] {
        var seen = Set<String>()
        var told: [Cue] = []
        var later: [Step] = []
        var lastProgress: Cue?
        for cue in cues where !cue.text.isEmpty && seen.insert(cue.text).inserted {
            if cue.text == reported { continue }
            switch cue.kind {
            case .progress:
                if !speaking { lastProgress = cue }
            case .failure, .status:
                if speaking { later.append(.later(cue.text, status: cue.kind == .status)) } else { told.append(cue) }
            }
        }
        if let lastProgress { told.append(lastProgress) }
        var steps: [Step] = []
        for (i, cue) in told.enumerated() {
            let last = i == told.count - 1
            if cue.kind == .status || (last && ready) { steps.append(.status(cue.text)) } else { steps.append(.announce(cue.text)) }
        }
        steps += later
        if ready {
            // Someone else's line or a reason was the last thing said: keep it, and say ready after it.
            if told.isEmpty && later.isEmpty && reported == nil {
                steps.append(.status(readyStatus))
            } else {
                steps.append(.quiet(readyAfterCue))
            }
        }
        return steps
    }

    /// How long a cue stays: what was asked, but never less than `minimum`.
    static func visible(_ requested: Duration) -> Duration { max(requested, minimum) }
}
