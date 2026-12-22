import Foundation

/// Experimental, off by default: "Save power when the room is quiet" (`key`, a child of Always listen).
///
/// Always listen feeds its on-device recogniser without a break, so in a quiet room a fresh recognition task starts
/// about every 8 seconds around the clock (`WakeRetention.onTick` drops a task that heard nothing and the armer starts
/// the next at once). With this switch on, a task opens only when the sound level rises above the room's own
/// background, and the last `preRoll` seconds of sound (at least half a second) are handed to the new task first, so
/// the start of "Proxa" is not cut off. The held sound is replaced continuously in memory and never kept.
///
/// A missed wake word is an accessibility failure, and none of this has been tried with a real microphone, so it is
/// off by default and the switch says so. Stop is never gated: while there is work Stop would cancel, Proxa is
/// speaking, or a hand-off is under way, the recogniser is fed all the time exactly as with the switch off
/// (`mayStartTask`). Pure: the caller supplies the level, the duration and the clock.
struct WakeLevelGate: Equatable, Sendable {
    static let key = "proxa.wake.quiet"

    struct Settings: Equatable, Sendable {
        /// Sound kept from before an onset and handed to the new task. Never below half a second.
        var preRoll: TimeInterval = 0.6
        /// Decibels above the background that count as an onset.
        var margin: Double = 9
        /// Nothing quieter than this is an onset, whatever the background (decibels relative to full scale).
        var floor: Double = -65
        /// After the level falls back, the gate stays open this long.
        var hold: TimeInterval = 1.5
        /// The background follows a quieter room quickly...
        var fallSeconds: TimeInterval = 0.5
        /// ...a louder room slowly...
        var riseSeconds: TimeInterval = 6
        /// ...and, while the level stays above it, very slowly, so a fan that starts does not hold the gate open for ever.
        var loudRiseSeconds: TimeInterval = 30
        /// A gate with no earlier background reading starts open for this long, so speech already under way when
        /// it is built is heard rather than taken as the room's background.
        var grace: TimeInterval = 2
    }

    enum Event: Equatable, Sendable { case none, opened, closed }

    static let silence = -120.0
    /// A background measured longer ago than this is not carried into a rebuilt gate: it counts as unknown.
    static let seedFreshness: TimeInterval = 5

    /// The background to carry into a rebuilt gate: `ambient` if it was measured within `seedFreshness` of `now`.
    static func seed(ambient: Double?, measuredAt: TimeInterval?, now: TimeInterval) -> Double? {
        guard let ambient, let measuredAt, now >= measuredAt, now - measuredAt <= seedFreshness else { return nil }
        return ambient
    }

    /// The shortest pre-roll the gate will use, whatever the settings say.
    static let minimumPreRoll: TimeInterval = 0.5

    let settings: Settings
    private(set) var ambient = WakeLevelGate.silence
    private(set) var open = false
    /// True once the background is known: from a reading, or carried over from an earlier gate.
    private(set) var hasReading = false
    private var sampled = false
    private var graceUntil: TimeInterval?
    private var lastLoud: TimeInterval = 0

    /// Every gate, new or rebuilt, starts open for `grace` from its first sound, so speech already under way when
    /// it is built is heard. `seed` is the background an earlier gate measured moments ago (see `seed(ambient:)`):
    /// with it the background starts there instead of at the first sound.
    init(settings: Settings = Settings(), seed: Double? = nil) {
        self.settings = settings
        open = true
        if let seed, seed.isFinite {
            ambient = max(Self.silence, seed)
            hasReading = true
        }
    }

    var preRoll: TimeInterval { max(Self.minimumPreRoll, settings.preRoll) }

    /// Decibels relative to full scale for a root mean square level. Silence, a negative or a broken value reads as
    /// `silence`.
    static func decibels(rms: Double) -> Double {
        guard rms.isFinite, rms > 0 else { return silence }
        return max(silence, 20 * log10(rms))
    }

    /// One buffer of sound: its level in decibels, how long it lasted, and when it arrived.
    mutating func sample(level raw: Double, duration: TimeInterval, at time: TimeInterval) -> Event {
        let level = raw.isFinite ? raw : Self.silence
        let span = duration.isFinite && duration > 0 ? duration : 0
        if !sampled {
            sampled = true
            if !hasReading {
                hasReading = true
                ambient = level
            }
            graceUntil = time + settings.grace
            lastLoud = time
        }
        let loud = level >= max(settings.floor, ambient + settings.margin)
        if loud { lastLoud = time }
        // The background: quickly down, slowly up, and only very slowly while the room is loud.
        let seconds: TimeInterval
        if level < ambient { seconds = settings.fallSeconds } else if loud { seconds = settings.loudRiseSeconds } else { seconds = settings.riseSeconds }
        if seconds > 0 { ambient += (level - ambient) * min(1, span / seconds) }
        if loud && !open {
            open = true
            return .opened
        }
        // A clock that went backwards keeps the gate open.
        if let until = graceUntil {
            // A clock that went backwards ends the grace at once rather than stretching it.
            if time < until && time >= until - settings.grace { return .none }
            graceUntil = nil
            lastLoud = max(lastLoud, until)
        }
        if open && !loud && time >= lastLoud && time - lastLoud >= settings.hold {
            open = false
            return .closed
        }
        return .none
    }

    /// May the armer start a recognition task now? Always with the switch off, always when Stop could matter
    /// (work Stop would cancel, Proxa speaking, a hand-off under way), and otherwise only while the gate is open.
    static func mayStartTask(switchOn: Bool, stopMatters: Bool, levelOpen: Bool) -> Bool {
        !switchOn || stopMatters || levelOpen
    }
}

/// The last stretch of sound before an onset, oldest first. Keeps at least `keep` seconds once that much has arrived,
/// and drops the oldest piece only when what is left still covers `keep`. Generic so the check needs no audio type.
struct WakePreRoll<Item> {
    /// The most kept while holding for a task, whatever happens, so memory stays bounded.
    static var defaultCap: TimeInterval { 3 }

    let keep: TimeInterval
    let cap: TimeInterval
    private(set) var items: [Item] = []
    private var lengths: [TimeInterval] = []
    private(set) var seconds: TimeInterval = 0

    init(keep: TimeInterval, cap: TimeInterval = WakePreRoll.defaultCap) {
        self.keep = max(WakeLevelGate.minimumPreRoll, keep)
        self.cap = max(self.keep, cap)
    }

    /// `hold` is true from an onset until a task takes the sound: nothing is trimmed then except past `cap`, so a
    /// slow start of the task never loses the start of the word.
    mutating func append(_ item: Item, seconds length: TimeInterval, hold: Bool = false) {
        let span = length.isFinite && length > 0 ? length : 0
        items.append(item)
        lengths.append(span)
        seconds += span
        while let first = lengths.first, lengths.count > 1, hold ? seconds > cap : seconds - first >= keep {
            seconds -= first
            lengths.removeFirst()
            items.removeFirst()
        }
    }

    /// Back to the normal pre-roll: the oldest pieces go while what is left still covers `keep`.
    mutating func trim() {
        while let first = lengths.first, lengths.count > 1, seconds - first >= keep {
            seconds -= first
            lengths.removeFirst()
            items.removeFirst()
        }
    }

    /// Everything kept, oldest first, and the pre-roll is empty again.
    mutating func drain() -> [Item] {
        let out = items
        clear()
        return out
    }

    mutating func clear() {
        items.removeAll()
        lengths.removeAll()
        seconds = 0
    }
}
