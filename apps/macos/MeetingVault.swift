import Darwin
import Foundation

extension ExpiryClock {
    /// The real clocks for the expiry pass: the calendar, steady seconds since boot that keep counting through
    /// sleep (CLOCK_MONOTONIC_RAW, the same source as mach_continuous_time), and this boot's session name.
    static func current() -> ExpiryClock {
        let steady = Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
        return ExpiryClock(wall: Date(), monotonic: steady, boot: bootName())
    }

    /// The kernel's name for this boot. Changes at every restart. If it cannot be read, a steady clock lower
    /// than the last one still shows a restart.
    static func bootName() -> String {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0, size <= 128 else { return "unknown" }
        var bytes = [CChar](repeating: 0, count: size + 1)
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 else { return "unknown" }
        return String(cString: bytes)
    }
}

/// Saved meetings, held in the encrypted memory store as their own kind. Every call is synchronous and
/// touches the Keychain, so callers run it off the main thread. Nothing here writes a plain file, sends
/// anything or logs a word of a meeting. If the key or folder is unavailable, a save is refused.
struct MeetingVault: Sendable {
    let memory: MemoryStore

    /// Why a store call failed, in the person's terms.
    static func refusal(_ error: Error) -> MeetingSaveRefusal {
        switch error as? MemoryStore.Failure {
        case .unavailable: return .keyUnavailable
        case .unreadable: return .unreadable
        case .newer: return .newerFormat
        case .invalid: return .invalid
        case .io: return .writeFailed
        case .busy: return .busy
        case .tooLarge: return .storageFull
        case nil:
            if error is VaultFull { return .full }
            return error is CopyGone ? .savedCopyGone : .invalid
        }
    }

    private struct VaultFull: Error {}
    private struct CopyGone: Error {}

    func archive() -> MeetingArchive { memory.loadMeetings() }

    /// Nil when saved. Otherwise nothing was written. `again` is a save of a review tied to a saved copy: the
    /// stored title and times are kept (see `MeetingArchive.resave`), and if the copy has gone nothing is added.
    func save(_ meeting: SavedMeeting, again: Bool = false) -> MeetingSaveRefusal? {
        do {
            try memory.updateMeetings { archive in
                switch again ? archive.resave(meeting) : archive.add(meeting) {
                case .added, .replaced: return
                case .full: throw VaultFull()
                case .gone: throw CopyGone()
                case .invalid: throw MemoryStore.Failure.invalid
                }
            }
            return nil
        } catch { return Self.refusal(error) }
    }

    func rename(_ id: UUID, to title: String) -> Bool {
        var done = false
        do { try memory.updateMeetings(onlyIfPresent: true) { done = $0.rename(id, to: title) } } catch { return false }
        return done
    }

    @discardableResult
    func remove(_ ids: [UUID]) -> Bool {
        // The check for a meetings file is made under the store's lock, so a Forget that just ran is never undone.
        do { try memory.updateMeetings(onlyIfPresent: true) { archive in for id in ids { archive.remove(id) } }; return true } catch { return false }
    }

    /// Delete now and delete from the list: a note of the deletion is written first, so a quit or a crash before it
    /// finishes is carried out at the next launch, and cleared when it is done. Ids only, no title or text. The note
    /// carries the time of the click, so a meeting saved after it is never taken by it. When the removal fails and
    /// `retry` is false the person is told nothing changed, so the note is cleared and the message stays true. With
    /// `retry` (Delete now) the note stays, and the message says it will be tried again at the next launch.
    func removeRecorded(_ ids: [UUID], requestedAt: Date = Date(), retry: Bool = false) -> Bool {
        let note = PendingRemoval(ids: ids, requestedAt: requestedAt)
        let noted = memory.hasSavedMeetings && (try? memory.recordPending(note)) != nil
        let done = remove(ids)
        if noted, done || !retry { try? memory.clearPending(note) }
        return done
    }

    /// Delete all, with the same note first.
    func removeAllRecorded(requestedAt: Date = Date()) -> Bool {
        let note = PendingRemoval(allMeetings: true, requestedAt: requestedAt)
        let noted = memory.hasSavedMeetings && (try? memory.recordPending(note)) != nil
        let done = removeAll()
        if noted { try? memory.clearPending(note) }
        return done
    }

    /// Delete every saved meeting. The file stays, empty and encrypted, until Forget everything removes it.
    func removeAll() -> Bool {
        do { try memory.updateMeetings(onlyIfPresent: true) { $0.removeAll() }; return true } catch { return false }
    }

    /// The retention pass, with the clock guard. It does nothing, and never asks the Keychain, when no meeting
    /// was ever saved.
    func purge(clock: ExpiryClock, keep: MeetingKeep) -> MeetingArchive.ExpiryReport? {
        guard memory.hasSavedMeetings else { return nil }
        var report = MeetingArchive.ExpiryReport()
        do { try memory.updateMeetings(onlyIfPresent: true) { report = $0.applyExpiry(clock, keep: keep) } } catch { return nil }
        return report
    }

    /// How many saved meetings a shorter keep time would delete now. Nil when they cannot be read.
    func affected(now: Date, keep: MeetingKeep) -> Int? {
        guard memory.hasSavedMeetings else { return 0 }
        guard case .available = memory.meetingStatus else { return nil }
        return memory.loadMeetings().wouldExpire(now: now, keep: keep)
    }

    /// After the person chose "Delete N" for a shorter keep time: remove what is past that time now, re-read
    /// under the lock. Returns how many went, or nil when nothing could be changed.
    func removeExpired(now: Date, keep: MeetingKeep) -> Int? {
        guard memory.hasSavedMeetings else { return 0 }
        var removed = 0
        do {
            try memory.updateMeetings(onlyIfPresent: true) { archive in
                let ids = archive.expiredIDs(now: now, keep: keep)
                for id in ids { archive.remove(id) }
                removed = ids.count
            }
        } catch { return nil }
        return removed
    }
}
