import Foundation

/// Each new command invalidates older work, even on the desktop queue.
final class CancellationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var current = UUID()
    @discardableResult func renew() -> UUID {
        lock.lock()
        defer { lock.unlock() }
        current = UUID()
        return current
    }
    /// The token now current, without renewing it: a later `accepts` fails once anything renews the gate.
    func peek() -> UUID {
        lock.lock()
        defer { lock.unlock() }
        return current
    }
    func accepts(_ token: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return current == token
    }
}

struct DocumentState: Equatable {
    let count: Int
    let selection: NSRange
    init?(_ count: Int, _ selection: NSRange) {
        guard count >= 0, selection.location >= 0, selection.location <= count,
              selection.length >= 0, selection.length <= count - selection.location else { return nil }
        self.count = count
        self.selection = selection
    }
}
