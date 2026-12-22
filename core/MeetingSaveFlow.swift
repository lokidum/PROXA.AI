import Foundation

/// Which review a write belongs to, and what to do with the copy a slow write leaves behind. Pure state with no
/// store and no thread: the session asks it before it starts a write and again when the write ends.
///
/// The rule is that the person's last word wins. If they chose Delete now, or Forget everything, while a save was
/// still running, the copy that save then writes is removed. If they only opened another meeting or closed the
/// review, the copy is kept (they did choose Save) and is tied to nothing on screen.
struct MeetingSaveFlow: Equatable {
    /// One save of one review. A new review or a new save makes a different token.
    struct Token: Equatable, Hashable {
        let review: Int
        let save: Int
    }

    /// What the person did to the review a save belonged to, after they asked for the save.
    enum Fate: Equatable {
        case navigated
        /// Delete now, or Delete all on the saved list.
        case deleted
        /// Forget everything. Stronger than `deleted`: nothing is to be left behind, not even an empty file or the key.
        case forgotten
    }

    enum Outcome: Equatable {
        /// The review that asked for this save is still the one on screen. Link it and mark it saved.
        case apply
        /// The person asked for deletion while the save ran. Remove the copy that was just written.
        case removeCopy
        /// The person chose Forget everything while the save ran. Remove the copy, and then leave no meetings file
        /// and no key behind if nothing else is stored (see `LateForget`).
        case removeCopyAndForget
        /// The person moved on. The copy stays, tied to nothing on screen.
        case keepUnlinked
        /// An abandoned save that wrote nothing. There is nothing to keep or remove.
        case nothingWritten
        /// Not a save this flow is waiting for: a second finish, or an unknown token.
        case ignore
    }

    private(set) var review = 0
    private var saveCount = 0
    private var inFlight: Token?
    private var abandoned: [Token: Fate] = [:]

    /// A save of the review on screen is running.
    var saving: Bool { inFlight != nil }
    /// Saves that were left behind and have not finished yet.
    var abandonedCount: Int { abandoned.count }

    /// Start a save. Nil while one is already running for this review.
    mutating func begin() -> Token? {
        guard inFlight == nil else { return nil }
        saveCount += 1
        let token = Token(review: review, save: saveCount)
        inFlight = token
        return token
    }

    /// The review on screen was cleared. `deleted` is true when the person asked for it to be deleted.
    mutating func leave(deleted: Bool) {
        review += 1
        if let token = inFlight {
            abandoned[token] = deleted ? .deleted : .navigated
            inFlight = nil
        }
    }

    /// Forget everything: every save still running is now a save of something the person asked to forget.
    mutating func forgetEverything() {
        review += 1
        if let token = inFlight { abandoned[token] = .forgotten; inFlight = nil }
        for token in abandoned.keys { abandoned[token] = .forgotten }
    }

    /// Delete all on the saved list: every save still running is a copy the person asked to delete. A save that
    /// is already marked as forgotten stays forgotten.
    mutating func deleteAll() {
        leave(deleted: true)
        for (token, fate) in abandoned where fate != .forgotten { abandoned[token] = .deleted }
    }

    /// A write ended. `wrote` is true when the copy now exists in the store.
    mutating func finish(_ token: Token, wrote: Bool) -> Outcome {
        if inFlight == token {
            inFlight = nil
            return .apply
        }
        guard let fate = abandoned.removeValue(forKey: token) else { return .ignore }
        guard wrote else { return .nothingWritten }
        switch fate {
        case .navigated: return .keepUnlinked
        case .deleted: return .removeCopy
        case .forgotten: return .removeCopyAndForget
        }
    }
}

/// After a copy written during a Forget everything has been removed, whether anything is left to clean up. Pure.
/// The store applies it under its own locks.
enum LateForget {
    enum Action: Equatable {
        /// Saved meetings remain, or could not be read. Leave everything as it is.
        case nothing
        /// Other memory exists, so the key must stay. Remove only the empty meetings file.
        case removeMeetingsFile
        /// Nothing else is stored. Do exactly what Forget everything does: remove the files and the key.
        case forgetAll
    }

    static func decide(meetingsFileExists: Bool, meetingsEmpty: Bool?, memoryFileExists: Bool) -> Action {
        guard meetingsFileExists else { return memoryFileExists ? .nothing : .forgetAll }
        guard meetingsEmpty == true else { return .nothing }
        return memoryFileExists ? .removeMeetingsFile : .forgetAll
    }
}

/// Only the newest of several overlapping reads may be applied. A read that started earlier and ends later is
/// dropped, so a slow first read cannot bring back a meeting a later read already showed as deleted.
struct LatestOnly: Equatable {
    private(set) var current = 0

    /// Start a read. Every earlier read is out of date from now on.
    mutating func next() -> Int {
        current += 1
        return current
    }

    func isLatest(_ token: Int) -> Bool { token == current }

    /// Make every read still running out of date, for example when the list closes.
    mutating func invalidate() { current += 1 }
}
