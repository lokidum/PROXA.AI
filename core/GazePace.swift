import Foundation

/// The dwell timer's pace and the private-window answer for one dwell read, as pure decisions
/// (apps/macos/GazeFlow.swift).
///
/// Before this the dwell timer ran at 20 a second whenever dwell was on and not resting, even with the screen locked
/// or the displays asleep, and every read of the front window asked Accessibility about a private window on the main
/// thread (six reads, then a walk of up to 800 nodes with a 400 millisecond deadline).
enum GazePace {
    /// Once a second while dwell is paused for any reason, the screen is locked or the displays sleep, as the wake
    /// listener slows while a lasting blocker holds. The engine works from timestamps, so a slow tick only delays
    /// noticing that the pause has ended.
    static let pausedInterval = 1.0

    static func interval(paused: Bool, screenLocked: Bool, displaysAsleep: Bool, active: Double) -> Double {
        if paused || screenLocked || displaysAsleep { return pausedInterval }
        return active
    }

    /// May dwell read (and so ever press in) this window? Fails closed.
    /// - A browser: only on the verdict a full read kept (`WindowPrivacyCache`, taken off the main thread by
    ///   `WindowPrivacyMemo`) together with a fresh cheap read of the window's own flags, title and identifier, by the
    ///   same rule as the page stamp. A missing, expired or other-window verdict, or a fresh read that failed or
    ///   shows a private signal, refuses.
    /// - Any other app: the full answer for its window, read off the main thread. Missing refuses.
    static func mayRead(browser: Bool, kept: WindowPrivacyCache.Entry?, fresh: WindowPrivacyCache.Fresh?, fullRead: Bool?) -> Bool {
        if browser {
            guard let fresh, let kept else { return false }
            return WindowPrivacyCache.stamp(kept, fresh: fresh).issued
        }
        return fullRead == true
    }
}

/// Whether the screen is locked, for setup's voice. `live` is the session's own answer read just now (nil when
/// macOS gave no session dictionary); `cached` is the last lock or unlock notification seen. With a live answer,
/// that answer stands, so a missed unlock notification never mutes setup. Without one, the cached flag stands,
/// so an unknown state speaks only when the last notification also said unlocked.
enum ScreenLockReading {
    static let lockedKey = "CGSSessionScreenIsLocked"

    static func locked(live: Bool?, cached: Bool) -> Bool { live ?? cached }

    /// The live answer from a session dictionary: a missing key means unlocked, no dictionary means unknown.
    static func live(_ session: [String: Any]?) -> Bool? {
        guard let session else { return nil }
        if let flag = session[lockedKey] as? Bool { return flag }
        if let number = session[lockedKey] as? NSNumber { return number.boolValue }
        return false
    }
}

