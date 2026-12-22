import Foundation

/// The one serial queue for work on the encrypted memory store that the main thread must not wait for: the
/// Keychain, the file lock and the file itself. Meeting saves, removals, Delete all, Forget everything, corrections,
/// snippets, routines and exports all run here, one at a time, in the order the person asked for them. A deletion
/// queued after a save therefore runs after it. Each job returns to the main actor when it ends.
///
/// Forget everything calls `forgotten()` first. A job queued before that call is dropped if it has not started, and
/// its result is never delivered if it has: the Forget count is taken when the job is queued and compared again
/// when the result is about to be used. So a correction learned before the Forget is never written after it, and an
/// export read before it is never offered after it. A job queued after the Forget carries the new count and runs.
/// The file format, the crypto and the key handling are not touched here: every job calls the same `MemoryStore`
/// methods the main thread called before.
///
/// Nothing here logs. A job's result is returned to its caller and never printed.
final class MemoryWork: @unchecked Sendable {
    static let shared = MemoryWork()

    private let queue = DispatchQueue(label: "co.nunik.proxa.memory-work", qos: .utility)
    private let lock = NSLock()
    private var ledger = MemoryJobLedger()

    /// Any job is queued or running.
    var working: Bool {
        lock.lock(); defer { lock.unlock() }
        return ledger.working
    }

    /// Forget everything was confirmed. Every job queued before this call is dropped, and the result of one that
    /// is already running is not delivered. Call it on the main thread before queuing the Forget itself, which
    /// carries the new count and runs.
    func forgotten() {
        lock.lock(); defer { lock.unlock() }
        ledger.forget()
    }

    /// Stop. Drops every queued job that has not started. A job that is already running finishes, and a job queued
    /// with `always` (the Forget itself, and the removal of a copy the person asked to be deleted) is never dropped.
    /// Called from Stop's sequence on the main actor.
    @MainActor func cancelPending() {
        lock.lock(); defer { lock.unlock() }
        ledger.cancelPending()
    }

    /// Queue a job. `done` runs on the main actor with the job's result, or nil when the job was dropped by a Stop or
    /// a Forget, or a Forget came after it was queued. `always` jobs are never dropped and their result is always
    /// delivered: use it only for a Forget and for deletions the person asked for.
    func run<T: Sendable>(always: Bool = false, _ job: @escaping @Sendable () -> T, then done: @escaping @MainActor (T?) -> Void = { _ in }) {
        lock.lock()
        let ticket = ledger.issue(always: always)
        lock.unlock()
        queue.async { [self] in
            self.lock.lock()
            let allowed = self.ledger.start(ticket)
            self.lock.unlock()
            let result: T? = allowed ? job() : nil
            self.lock.lock()
            self.ledger.finish(ticket)
            self.lock.unlock()
            Task { @MainActor [self] in
                // Checked here, when the result is about to be used, not only when the job started.
                done(self.deliverable(ticket) ? result : nil)
            }
        }
    }

    private func deliverable(_ ticket: MemoryJobLedger.Ticket) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return ledger.mayDeliver(ticket)
    }

    /// The same, for a caller that is already in a task. A Stop cancels that task, and the caller checks
    /// `Task.isCancelled` after this returns before it uses the result.
    func value<T: Sendable>(always: Bool = false, _ job: @escaping @Sendable () -> T) async -> T? {
        await withCheckedContinuation { continuation in
            run(always: always, job) { continuation.resume(returning: $0) }
        }
    }

    /// Waits, for a short bounded time, until no job is queued or running. Used when quitting, so a deletion the
    /// person asked for is not cut off. The deletion also leaves a note on disk (`PendingRemoval`) in case the
    /// wait runs out or Proxa is force quit. Returns whether the queue is idle now: false means the wait ran out
    /// with work still going, which an ordinary quit ignores and the updater's quit does not (`UpdateQuit`).
    @discardableResult func idle() async -> Bool {
        var waited = 0
        while true {
            switch TerminationHold.decide(working: working, waitedMilliseconds: waited) {
            case .quitNow: return true
            case .giveUp: return !working
            case .wait:
                try? await Task.sleep(for: .milliseconds(50))
                waited += 50
            }
        }
    }
}
