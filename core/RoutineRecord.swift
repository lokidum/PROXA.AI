import Foundation

/// A saved routine plus how many times it has been replayed. The first replay is always reviewed,
/// so a routine recorded once is never run unseen. A replay counts only once a person has seen it
/// through, and the count lives in the record so it survives a restart.
struct StoredRoutine: Codable, Equatable {
    var routine: Routine
    var replays: Int

    init(routine: Routine, replays: Int = 0) {
        self.routine = routine
        self.replays = replays
    }

    /// True until one reviewed replay has completed.
    var needsReview: Bool { replays < 1 }

    var isValid: Bool { routine.isValid && (0...1_000_000).contains(replays) }

    mutating func markReplayed() { replays = min(replays + 1, 1_000_000) }
}

/// The offer to save a finished task as a routine. Pure decision only: it never saves anything.
enum RoutineSaveOffer {
    static let minimumSteps = 2

    /// Offer only after a successful multi-step task with at least two storable steps, when nothing in
    /// the task makes a replay consequential (the recorder refuses those) and the book has room.
    static func shouldOffer(taskSucceeded: Bool, turns: [Routine.Turn], book: RoutineBook) -> Bool {
        guard taskSucceeded, book.routines.count < RoutineBook.maxRoutines,
              let draft = Routine.record(name: "Saved task", bundle: nil, host: nil, turns: turns) else { return false }
        return draft.steps.count >= minimumSteps
    }
}
