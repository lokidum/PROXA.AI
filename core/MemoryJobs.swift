import Foundation

/// Which queued memory jobs may still run, and whether any are waiting. Pure counters. The app keeps one of
/// these behind a lock next to the serial queue that does the Keychain and file work, so the main thread never
/// waits on either.
///
/// A job takes a ticket when it is queued. Forget everything bumps the forget count first, so a job queued before
/// the Forget is dropped and can never write after it. A job queued after the Forget carries the new count and runs.
/// Stop drops the jobs that have not started. A job marked `always` (the Forget itself, and the removal of a copy
/// the person asked to be forgotten) is never dropped by either.
struct MemoryJobLedger: Equatable {
    struct Ticket: Equatable {
        let forgets: Int
        let serial: Int
        let always: Bool
    }

    private(set) var forgets = 0
    private var issued = 0
    /// Queued or running jobs, by serial, with whether each is `always`.
    private var open: [Int: Bool] = [:]
    private var started = Set<Int>()
    private var cancelled = Set<Int>()
    var pending: Int { open.count }

    /// True while any job is queued or running. The panel shows a plain "Working" line.
    var working: Bool { pending > 0 }

    /// Queue a job.
    mutating func issue(always: Bool = false) -> Ticket {
        issued += 1
        open[issued] = always
        return Ticket(forgets: forgets, serial: issued, always: always)
    }

    /// Whether a job queued with this ticket may still do its work.
    func mayRun(_ ticket: Ticket) -> Bool {
        ticket.always || (ticket.forgets == forgets && !cancelled.contains(ticket.serial))
    }

    /// Whether a finished job's result may still be used. A Forget since the job was queued means the result may
    /// hold what was forgotten, so it is not delivered. Checked again when the result is about to be used.
    func mayDeliver(_ ticket: Ticket) -> Bool { ticket.always || ticket.forgets == forgets }

    /// The queue reached the job. True when it may run, and from then on Stop no longer drops it.
    mutating func start(_ ticket: Ticket) -> Bool {
        guard mayRun(ticket) else { return false }
        started.insert(ticket.serial)
        return true
    }

    /// A job ended, whether it ran or was dropped.
    mutating func finish(_ ticket: Ticket) {
        open.removeValue(forKey: ticket.serial)
        started.remove(ticket.serial)
        cancelled.remove(ticket.serial)
    }

    /// Forget everything was confirmed. Every job already queued is dropped.
    mutating func forget() { forgets += 1 }

    /// Stop. Drops every queued job that has not started, except `always` jobs.
    mutating func cancelPending() {
        for (serial, always) in open where !always && !started.contains(serial) { cancelled.insert(serial) }
    }
}
