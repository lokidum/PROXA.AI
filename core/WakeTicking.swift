import Foundation

/// How often the wake listener's own timer runs, and when it counts a quiet spell as long. Pure: the facts and
/// the times come from the caller. While listening is blocked for a reason that lasts (the screen locked or the
/// displays asleep, a live meeting, Low Power Mode when the person chose to pause there) the half-second timer is stopped, and a
/// slow safety check stays so a missed notification can never leave listening off for good.
enum WakeTicking {
    enum Rate: Equatable {
        /// The key is off: no timer at all.
        case off
        /// Every half second, with a tolerance.
        case fast
        /// Every ten seconds, with a wide tolerance, while a lasting blocker holds.
        case slow
    }

    static let fastSeconds = 0.5
    static let fastTolerance = 0.15
    static let slowSeconds = 10.0
    static let slowTolerance = 5.0

    static func rate(_ facts: WakeEligibility) -> Rate {
        guard facts.keyOn else { return .off }
        if facts.screenLocked || facts.systemSleeping || facts.meetingLive || facts.lowPowerMode { return .slow }
        return .fast
    }
}

/// The one notice shown and spoken when the person's own choice, "Pause Always listen in Low Power Mode", pauses
/// listening. Nothing else pauses listening for idleness: a person who cannot touch the Mac must never be stranded.
enum WakeListenerNotice {
    static let lowPower = "Always listen is paused in Low Power Mode. It listens again when Low Power Mode ends."
    /// The off-by-default setting, in UserDefaults.
    static let pauseKey = "proxa.wake.pauseLowPower"
    static let pauseTitle = "Pause Always listen in Low Power Mode"
}
