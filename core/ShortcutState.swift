/// Converts shortcut events to edges. Stop wins over a held pedal, including
/// repeats after cancellation and the stale release of the cancelled hold.
struct ShortcutState {
    enum Action: Equatable { case begin, finish, stop }
    private enum Talk { case idle, held, blockedUntilRelease }
    private var talk: Talk = .idle
    private var stopping = false

    /// True while the talk key is held down. Stop releases it.
    var holding: Bool { talk == .held }

    mutating func interrupt() {
        if talk == .held { talk = .blockedUntilRelease }
    }

    /// Sleep and session changes can swallow either key-up. The caller
    /// revokes active work before resetting, so a late release is harmless.
    mutating func reset() {
        self = ShortcutState()
    }

    mutating func event(id: UInt32, down: Bool) -> Action? {
        switch id {
        case 2:
            // A missed release must never make the next Stop ineffective.
            // Repeated Stop is safe, repeated push-to-talk is not.
            stopping = down
            if down {
                interrupt()
                return .stop
            }
        case 1:
            if down {
                guard talk == .idle else { return nil }
                talk = stopping ? .blockedUntilRelease : .held
                return stopping ? nil : .begin
            }
            defer { talk = .idle }
            return talk == .held ? .finish : nil
        default:
            break
        }
        return nil
    }
}
