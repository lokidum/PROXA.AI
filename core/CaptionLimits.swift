import Foundation

/// When live captions of Mac audio stop on their own. Pure: the caller supplies the times, so the rule is
/// checked without a clock. Captions listen to every sound on the Mac, so they never run on forever: a long
/// silence ends them, and so does a hard limit, each with a plain notice that is shown and spoken.
enum CaptionLimits {
    /// No words recognised for this long ends the captions.
    static let silenceSeconds: TimeInterval = 300
    /// The longest one run of captions lasts, however much is said.
    static let hardLimitSeconds: TimeInterval = 3600

    enum Verdict: Equatable { case keep, silence, limit }

    /// `elapsed` is the time since captions began listening; `quiet` the time since words were last
    /// recognised, or since listening began when none have been. The hard limit wins when both apply.
    static func verdict(elapsed: TimeInterval, quiet: TimeInterval) -> Verdict {
        if elapsed >= hardLimitSeconds { return .limit }
        if quiet >= silenceSeconds { return .silence }
        return .keep
    }

    /// The notice for an automatic stop. Plain words, Australian English, no transcript text.
    static func notice(_ verdict: Verdict) -> String? {
        switch verdict {
        case .keep: return nil
        case .silence: return "Captions stopped after \(Int(silenceSeconds / 60)) minutes of silence. Start them again when you need them."
        case .limit: return "Captions stopped at the \(Int(hardLimitSeconds / 60)) minute limit. Start them again when you need them."
        }
    }
}
