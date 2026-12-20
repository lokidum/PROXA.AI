import Foundation

/// Decide when a Drive turn can take a snapshot of its destination. This
/// works on audio time, independent of the display meter and ASR latency.
struct SpeechOnset {
    enum Event: Equatable { case none, began, sustained, discard }
    private var voiced = 0.0
    private var quiet = 0.0
    private(set) var hasText = false
    private(set) var uncertain = false

    mutating func sample(rms:Double, duration:TimeInterval) -> Event {
        guard !hasText, !uncertain, rms.isFinite, duration.isFinite,
              duration > 0, duration <= 0.25 else { return .none }
        if rms >= 0.0015 {
            let first = voiced == 0
            let crossing = voiced < 0.08 && voiced + duration >= 0.08
            voiced += duration
            quiet = 0
            return first ? .began : crossing ? .sustained : .none
        }
        guard voiced > 0, voiced < 0.08 else { return .none }
        quiet += duration
        guard quiet >= 0.35 else { return .none }
        // Discard a short isolated noise. A delayed caption must never
        // acquire the window that happens to be frontmost when it arrives.
        voiced = 0
        quiet = 0
        return .discard
    }

    mutating func caption() {
        hasText = true
        if voiced == 0 { uncertain = true }
    }
}
