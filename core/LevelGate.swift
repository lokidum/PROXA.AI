import Foundation

/// Decides which microphone levels reach the meter. Pure: the caller supplies the clock. At most one level goes
/// through every `interval` (about 20 a second), carrying the loudest level heard since the last one so a short
/// peak is not lost. A change smaller than `visibleStep` is dropped, and nothing goes through while the meter is
/// hidden. A fall to silence always goes through, so the meter never stays up after the microphone closes.
/// Only the meter uses this. Speech detection and Stop read the audio before this gate and never wait on it.
struct LevelGate {
    static let interval = 0.05
    static let visibleStep = 0.02

    private(set) var published: Double?
    private var stamp = -Double.infinity
    private var held = 0.0

    init() {}

    mutating func reset() {
        published = nil
        stamp = -Double.infinity
        held = 0
    }

    /// The level to show now, or nil when this one need not be drawn.
    mutating func offer(_ level: Double, at now: TimeInterval, visible: Bool) -> Double? {
        let value = level.isFinite ? min(1, max(0, level)) : 0
        if value == 0 {
            // Silence never publishes a louder level held from before it.
            held = 0
            guard (published ?? 0) > 0 else { return nil }
            published = 0
            stamp = now
            return 0
        }
        guard visible else { held = 0; return nil }
        held = max(held, value)
        guard now < stamp || now - stamp >= Self.interval else { return nil }
        let candidate = held
        held = 0
        if let published, abs(candidate - published) < Self.visibleStep { return nil }
        published = candidate
        stamp = now
        return candidate
    }
}
