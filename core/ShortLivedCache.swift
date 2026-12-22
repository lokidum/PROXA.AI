import Foundation

/// One value kept for a very short time. Pure: the caller supplies the clock. A value is served only while it is
/// younger than `lifetime`, and never when the clock has gone backwards. `invalidate()` forgets it at once, and a
/// failed load stores nothing. Used for the on-screen window list, where a recheck that guards a press or a release
/// must never be handed an older copy (apps/macos/WindowList.swift).
struct ShortLivedCache<Value> {
    let lifetime: TimeInterval
    private var stored: (value: Value, at: TimeInterval)?

    init(lifetime: TimeInterval) { self.lifetime = lifetime }

    var isEmpty: Bool { stored == nil }

    /// The stored value when it is still fresh at `now`, otherwise nil.
    func fresh(at now: TimeInterval) -> Value? {
        guard let stored, now >= stored.at, now - stored.at < lifetime else { return nil }
        return stored.value
    }

    mutating func store(_ value: Value, at now: TimeInterval) { stored = (value, now) }

    mutating func invalidate() { stored = nil }

    /// The fresh value, or one `load` reads and stores. A load that returns nil is not stored.
    mutating func value(at now: TimeInterval, load: () -> Value?) -> Value? {
        if let hit = fresh(at: now) { return hit }
        stored = nil
        guard let loaded = load() else { return nil }
        stored = (loaded, now)
        return loaded
    }
}
