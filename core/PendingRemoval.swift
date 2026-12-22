import Foundation

/// A small note, kept in the store folder, of a deletion the person asked for that may not have finished when
/// Proxa quit or crashed. It holds ids and flags only: no title, no text. At the next launch, before anything
/// reads the store, the store applies it and clears what it did. Mode 0600, written before the work starts.
struct PendingRemoval: Codable, Equatable, Sendable {
    /// Forget everything. With `keepSpellings` the saved spellings are sealed again under a new key.
    var forgetAll = false
    var keepSpellings = false
    /// Delete all saved meetings.
    var allMeetings = false
    /// Specific saved copies: Delete now, or one meeting deleted from the list.
    var ids: [UUID] = []
    /// A late removal finished but the store could not be tidied (files and key after a Forget).
    var tidy = false
    /// When the person asked. At launch only a saved meeting whose saved time is not after this is removed, so a
    /// meeting saved after the request is never taken by a note from before it.
    var requestedAt = Date.distantPast

    /// At most this many ids are written. More than this is a Delete all in effect.
    static let idLimit = 200
    static let byteLimit = 16_384

    var isEmpty: Bool { !forgetAll && !allMeetings && ids.isEmpty && !tidy }

    /// Both notes together. Forgetting everything includes the rest. The later request time wins.
    func merged(with other: PendingRemoval) -> PendingRemoval {
        var out = self
        out.requestedAt = max(requestedAt, other.requestedAt)
        if other.forgetAll {
            // If either Forget asked for the spellings to go, they go.
            out.keepSpellings = out.forgetAll ? (out.keepSpellings && other.keepSpellings) : other.keepSpellings
            out.forgetAll = true
        }
        out.allMeetings = out.allMeetings || other.allMeetings
        out.tidy = out.tidy || other.tidy
        if !out.allMeetings { for id in other.ids where !out.ids.contains(id) { out.ids.append(id) } }
        if out.allMeetings || out.ids.count > Self.idLimit { out.ids = []; out.allMeetings = true }
        return out
    }

    /// What is left after `done` was carried out. A Forget that was done covers the rest only if it was this Forget.
    func removing(completed done: PendingRemoval) -> PendingRemoval {
        // A later request than the one that finished is still waiting.
        guard done.requestedAt >= requestedAt else { return self }
        var out = self
        if done.forgetAll && out.forgetAll && out.keepSpellings == done.keepSpellings { out.forgetAll = false; out.keepSpellings = false }
        if done.forgetAll { out.allMeetings = false; out.ids = []; out.tidy = false }
        if done.allMeetings { out.allMeetings = false; out.ids = [] }
        if done.tidy { out.tidy = false }
        out.ids.removeAll { done.ids.contains($0) }
        if !out.forgetAll { out.keepSpellings = false }
        return out
    }

    enum Step: Equatable {
        case forgetAll(keepSpellings: Bool, before: Date)
        case removeAllMeetings(before: Date)
        case removeMeetings([UUID], before: Date)
        case tidy
    }

    /// What the next launch does, in order. A Forget covers everything else.
    var steps: [Step] {
        if forgetAll { return [.forgetAll(keepSpellings: keepSpellings, before: requestedAt)] }
        var found: [Step] = []
        if allMeetings { found.append(.removeAllMeetings(before: requestedAt)) } else if !ids.isEmpty { found.append(.removeMeetings(ids, before: requestedAt)) }
        if tidy { found.append(.tidy) }
        return found
    }

    var encoded: Data? { try? JSONEncoder().encode(self) }

    /// Nil for anything that is not exactly this note, or is too large.
    static func decode(_ data: Data) -> PendingRemoval? {
        guard !data.isEmpty else { return nil }
        guard data.count <= byteLimit, let note = try? JSONDecoder().decode(PendingRemoval.self, from: data),
              note.ids.count <= idLimit else { return nil }
        return note
    }
}

/// What a quit does while memory work is still running. The app holds the quit for a short, bounded time so a
/// deletion the person asked for is not cut off, then lets it go.
enum TerminationHold {
    enum Action: Equatable { case quitNow, wait, giveUp }

    static let limitMilliseconds = 3_000

    static func decide(working: Bool, waitedMilliseconds: Int) -> Action {
        guard working else { return .quitNow }
        return waitedMilliseconds >= limitMilliseconds ? .giveUp : .wait
    }
}

/// What a late removal (a copy a save wrote after the person asked for deletion) did, in the person's words.
enum LateRemoval: Equatable, Sendable {
    /// The copy is gone and the store is as it should be.
    case done
    /// The copy is gone but the store could not be tidied. It is tried again next launch.
    case notTidied
    /// The copy could not be removed.
    case failed

    static func decide(removed: Bool, tidied: Bool?) -> LateRemoval {
        guard removed else { return .failed }
        return tidied == false ? .notTidied : .done
    }

    /// The line for the person, or nil when there is nothing to say.
    var message: String? {
        switch self {
        case .done: return nil
        case .notTidied: return MeetingSaveWording.lateCopyNotTidied
        case .failed: return MeetingSaveWording.lateCopyNotRemoved
        }
    }
}

/// Something that can tell the person a line when no review is open to show it. The app implements it.
@MainActor protocol MeetingAlertTarget: AnyObject {
    func alertMeeting(_ text: String)
}
