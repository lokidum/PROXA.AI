import Foundation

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
        case nil: return error is VaultFull ? .full : .invalid
        }
    }

    private struct VaultFull: Error {}

    func archive() -> MeetingArchive { memory.loadMeetings() }

    /// Nil when saved. Otherwise nothing was written.
    func save(_ meeting: SavedMeeting) -> MeetingSaveRefusal? {
        do {
            try memory.updateMeetings { archive in
                switch archive.add(meeting) {
                case .added, .replaced: return
                case .full: throw VaultFull()
                case .invalid: throw MemoryStore.Failure.invalid
                }
            }
            return nil
        } catch { return Self.refusal(error) }
    }

    func rename(_ id: UUID, to title: String) -> Bool {
        var done = false
        do { try memory.updateMeetings { done = $0.rename(id, to: title) } } catch { return false }
        return done
    }

    @discardableResult
    func remove(_ ids: [UUID]) -> Bool {
        guard memory.hasSavedMeetings else { return true }
        do { try memory.updateMeetings { archive in for id in ids { archive.remove(id) } }; return true } catch { return false }
    }

    /// Delete every saved meeting. The file stays, empty and encrypted, until Forget everything removes it.
    func removeAll() -> Bool {
        guard memory.hasSavedMeetings else { return true }
        do { try memory.updateMeetings { $0.removeAll() }; return true } catch { return false }
    }

    /// The retention pass. It does nothing, and never asks the Keychain, when no meeting was ever saved.
    func purge(now: Date, keep: MeetingKeep) -> MeetingArchive.ExpiryReport? {
        guard memory.hasSavedMeetings else { return nil }
        var report = MeetingArchive.ExpiryReport()
        do { try memory.updateMeetings { report = $0.applyExpiry(now: now, keep: keep) } } catch { return nil }
        return report
    }
}
