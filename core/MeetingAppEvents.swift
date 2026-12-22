import Foundation

/// The calls the app makes around a meeting review, in the order and at the moments it really makes them: some at
/// the click, some when the queued work ends. The session holds one of these and runs the actions it returns.
/// The test drives the same calls in every order, so the app and the test cannot disagree about when a call happens.
///
/// All store work goes through one serial queue in the order the person asked for it, so a deletion queued after a
/// save runs after it. What is left here is deciding what each end of that work means for the review on screen.
struct MeetingAppEvents: Equatable {
    private(set) var flow = MeetingSaveFlow()
    /// Delete now is removing the saved copy.
    private(set) var removing = false

    var saving: Bool { flow.saving }
    /// Save, Delete and Delete now wait while this is true.
    var busy: Bool { flow.saving || removing }
    /// Changes whenever the review on screen is replaced or cleared.
    var review: Int { flow.review }

    enum SaveEnd: Equatable {
        /// This review asked for the save and is still on screen. Link the copy if it was written, and say so.
        case review
        /// The person asked for deletion meanwhile. Remove the copy that was written.
        case removeCopy(forget: Bool)
        /// The person moved on. The copy is kept and tied to nothing.
        case keepUnlinked
        case nothing
    }

    /// Save, second click. Nil while a save or removal is running.
    mutating func saveClick() -> MeetingSaveFlow.Token? {
        guard !removing else { return nil }
        return flow.begin()
    }

    /// The queued save ended. `wrote` is true only when the copy now exists.
    mutating func saveEnded(_ token: MeetingSaveFlow.Token, wrote: Bool) -> SaveEnd {
        switch flow.finish(token, wrote: wrote) {
        case .apply: return .review
        case .removeCopy: return .removeCopy(forget: false)
        case .removeCopyAndForget: return .removeCopy(forget: true)
        case .keepUnlinked: return .keepUnlinked
        case .nothingWritten, .ignore: return .nothing
        }
    }

    /// Another review replaced this one, or it was closed. Nothing was asked to be deleted.
    mutating func navigate() { flow.leave(deleted: false) }

    /// The review on screen was cleared. `deleted` is true when the person asked for it to be deleted. Called by
    /// the app for Delete now, after the copy is gone or when there was none.
    mutating func discard(deleted: Bool) { flow.leave(deleted: deleted) }

    enum DeleteNow: Equatable { case refused, closeAtOnce, removeCopy }

    /// Delete now, click. With no saved copy the review is cleared at once (the app calls `discard(deleted: true)`).
    /// With one, it stays until the copy is gone.
    mutating func deleteNowClick(hasSavedCopy: Bool) -> DeleteNow {
        guard !busy else { return .refused }
        guard hasSavedCopy else { return .closeAtOnce }
        removing = true
        return .removeCopy
    }

    enum DeleteNowEnd: Equatable {
        /// Removed, and this review is still on screen: clear it (`discard(deleted: true)`) and close.
        case close
        /// Removed after the person had moved on: nothing else is closed.
        case nothing
        /// Not removed and the review is still on screen: say so on it. Never claim deletion.
        case failedOnReview
        /// Not removed and the review has gone: say so another way.
        case failedAlert
    }

    /// Delete now's removal ended. `review` is `review` as it was at the click.
    mutating func deleteNowEnded(removed: Bool, review at: Int) -> DeleteNowEnd {
        removing = false
        let same = flow.review == at
        guard removed else { return same ? .failedOnReview : .failedAlert }
        return same ? .close : .nothing
    }

    /// Forget everything, click. Every save still running is a save of something the person asked to forget.
    mutating func forgetClick() { flow.forgetEverything() }

    /// Forget everything ended. It changes nothing here: a save the person started after the click is an ordinary
    /// save and must not be marked forgotten. The app only clears the link to the saved copy.
    mutating func forgetEnded() {}

    /// Delete all, click, before the removal is queued.
    mutating func deleteAllClick() { flow.deleteAll() }

    /// Delete all ended. Nothing changes here, for the same reason.
    mutating func deleteAllEnded() {}
}
