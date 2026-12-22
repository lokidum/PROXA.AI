import Foundation

func checkMeetingSaveFlow() {
    // Save then finish: kept and linked.
    var flow = MeetingSaveFlow()
    guard let first = flow.begin() else { check(false, "a first save starts"); return }
    check(flow.saving && flow.begin() == nil, "a second save cannot start while one runs")
    check(flow.finish(first, wrote: true) == .apply && !flow.saving && flow.abandonedCount == 0, "save then finish is kept and linked")
    check(flow.finish(first, wrote: true) == .ignore, "a double finish is ignored")

    // A failed write for the review on screen is still the caller's to report.
    flow = MeetingSaveFlow()
    if let token = flow.begin() { check(flow.finish(token, wrote: false) == .apply && !flow.saving, "a refused save for the review on screen is applied so the notice shows") }

    // Save, discard (Delete now), finish: the copy is removed.
    flow = MeetingSaveFlow()
    if let token = flow.begin() {
        flow.leave(deleted: true)
        check(!flow.saving && flow.abandonedCount == 1, "Delete now frees the review at once")
        check(flow.finish(token, wrote: true) == .removeCopy && flow.abandonedCount == 0, "save, delete, finish removes the copy that was written")
        check(flow.finish(token, wrote: true) == .ignore, "the removal is decided once")
    }

    // Save, delete, finish with nothing written: nothing to remove.
    flow = MeetingSaveFlow()
    if let token = flow.begin() {
        flow.leave(deleted: true)
        check(flow.finish(token, wrote: false) == .nothingWritten, "a refused save after a delete leaves nothing to remove")
    }

    // Save A, open B, A finishes: B is untouched and A is kept, tied to nothing.
    flow = MeetingSaveFlow()
    if let a = flow.begin() {
        flow.leave(deleted: false)
        check(!flow.saving, "opening another meeting frees the review")
        let b = flow.begin()
        check(b != nil && b != a && b?.review == a.review + 1, "a save of the new review has its own token")
        check(flow.finish(a, wrote: true) == .keepUnlinked, "A finishing is kept and linked to nothing")
        check(flow.saving, "B's save is still running after A finished")
        if let b { check(flow.finish(b, wrote: true) == .apply && !flow.saving, "B's save is applied to B") }
    }

    // Save A, open B (navigated), then Delete now on B: A stays kept because the person only moved on.
    flow = MeetingSaveFlow()
    if let a = flow.begin() {
        flow.leave(deleted: false)
        flow.leave(deleted: true)
        check(flow.finish(a, wrote: true) == .keepUnlinked, "deleting a different review does not remove A")
    }

    // A navigated save, then Forget everything: A's copy is now something the person asked to delete.
    flow = MeetingSaveFlow()
    if let a = flow.begin() {
        flow.leave(deleted: false)
        flow.forgetEverything()
        check(flow.finish(a, wrote: true) == .removeCopyAndForget, "Forget everything removes a copy still being written and leaves nothing behind")
    }

    // Forget everything while the save is on screen.
    flow = MeetingSaveFlow()
    if let a = flow.begin() {
        flow.forgetEverything()
        check(!flow.saving && flow.finish(a, wrote: true) == .removeCopyAndForget, "Forget everything during a save removes that copy and settles the store")
    }

    // Delete all on the saved list while a save runs: that copy is removed when it lands, and the file is left as Delete now leaves it.
    flow = MeetingSaveFlow()
    if let a = flow.begin() {
        flow.deleteAll()
        check(!flow.saving && flow.finish(a, wrote: true) == .removeCopy, "Delete all during a save removes that copy when it lands")
    }
    flow = MeetingSaveFlow()
    if let a = flow.begin() {
        flow.leave(deleted: false)
        flow.deleteAll()
        check(flow.finish(a, wrote: true) == .removeCopy, "Delete all also covers a save the person had navigated away from")
    }
    flow = MeetingSaveFlow()
    if let a = flow.begin() {
        flow.forgetEverything()
        flow.deleteAll()
        check(flow.finish(a, wrote: true) == .removeCopyAndForget, "Delete all never weakens a Forget")
    }
    flow = MeetingSaveFlow()
    flow.deleteAll()
    flow.forgetEverything()
    if let b = flow.begin() { check(flow.finish(b, wrote: true) == .apply, "a save started after Delete all or Forget is an ordinary save") }

    // Finish after a second save started: the old token never touches the new one.
    flow = MeetingSaveFlow()
    if let a = flow.begin() {
        flow.leave(deleted: false)
        if let b = flow.begin() {
            check(flow.finish(a, wrote: true) == .keepUnlinked && flow.saving, "the first finish leaves the second save running")
            check(flow.finish(a, wrote: true) == .ignore && flow.saving, "the first token cannot finish the second save")
            check(flow.finish(b, wrote: true) == .apply && !flow.saving, "the second save finishes on its own token")
        }
    }

    // An unknown token is ignored.
    flow = MeetingSaveFlow()
    check(flow.finish(MeetingSaveFlow.Token(review: 9, save: 9), wrote: true) == .ignore, "an unknown token is ignored")

    // Two abandoned saves are each decided on their own.
    flow = MeetingSaveFlow()
    if let a = flow.begin() {
        flow.leave(deleted: true)
        if let b = flow.begin() {
            flow.leave(deleted: false)
            check(flow.abandonedCount == 2, "two saves are left behind")
            check(flow.finish(b, wrote: true) == .keepUnlinked && flow.finish(a, wrote: true) == .removeCopy, "each abandoned save keeps what the person asked of it")
        }
    }

    // The late Forget decision.
    check(LateForget.decide(meetingsFileExists: true, meetingsEmpty: true, memoryFileExists: false) == .forgetAll, "nothing else stored: forget as Forget everything does")
    check(LateForget.decide(meetingsFileExists: true, meetingsEmpty: true, memoryFileExists: true) == .removeMeetingsFile, "other memory stored: only the empty meetings file goes")
    check(LateForget.decide(meetingsFileExists: true, meetingsEmpty: false, memoryFileExists: false) == .nothing, "meetings remain: leave them")
    check(LateForget.decide(meetingsFileExists: true, meetingsEmpty: nil, memoryFileExists: false) == .nothing, "unreadable meetings are left alone")
    check(LateForget.decide(meetingsFileExists: false, meetingsEmpty: nil, memoryFileExists: false) == .forgetAll, "no files at all but a key may remain: forget removes it")
    check(LateForget.decide(meetingsFileExists: false, meetingsEmpty: nil, memoryFileExists: true) == .nothing, "no meetings file and other memory: nothing to do")

    // Only the newest refresh is applied.
    var latest = LatestOnly()
    let slow = latest.next()
    let fast = latest.next()
    check(!latest.isLatest(slow) && latest.isLatest(fast), "a slow first read is out of date once a newer one started")
    latest.invalidate()
    check(!latest.isLatest(fast), "closing the list makes a read in flight out of date")
    let after = latest.next()
    check(latest.isLatest(after) && !latest.isLatest(slow), "a read started after the close is the latest")

    // Memory jobs: a Forget drops what was queued before it and keeps what comes after.
    var ledger = MemoryJobLedger()
    check(!ledger.working, "no jobs, no Working line")
    let correction = ledger.issue()
    let snippet = ledger.issue()
    check(ledger.working && ledger.pending == 2 && ledger.mayRun(correction), "queued jobs may run and show Working")
    ledger.forget()
    let forget = ledger.issue()
    let later = ledger.issue()
    check(!ledger.mayRun(correction) && !ledger.mayRun(snippet), "a correction learned before Forget everything is dropped")
    check(ledger.mayRun(forget) && ledger.mayRun(later), "jobs queued after the Forget still run")
    check(correction.serial < snippet.serial && snippet.serial < forget.serial && forget.serial < later.serial, "tickets keep the order jobs were queued in")
    ledger.finish(correction)
    ledger.finish(correction)
    check(ledger.pending == 3 && ledger.working, "finishing the same job twice counts once")
    ledger.finish(snippet); ledger.finish(forget); ledger.finish(later)
    check(!ledger.working && ledger.pending == 0, "Working clears when every job has ended")
    ledger.finish(later)
    check(ledger.pending == 0, "an extra finish never goes below zero")

    // The words the person sees never claim a deletion that did not happen.
    check(MeetingSaveWording.deleteFailed == "Could not delete the saved copy yet. Proxa will try again the next time it starts.", "the Delete now failure line")
    check(!MeetingSaveWording.deleteFailed.lowercased().contains("deleted") && !MeetingSaveWording.lateCopyNotRemoved.lowercased().contains("was deleted"), "failure lines never say deleted")
    for line in [MeetingSaveWording.deleteFailed, MeetingSaveWording.lateCopyNotRemoved, ForgetEverything.workingNotice] {
        check(!line.contains("\u{2014}") && !line.contains("\u{2013}"), "no dashes in the new lines")
    }
    check(ExperimentalFlags.all.first { $0.key == "proxa.meeting.routing" }?.summary.contains("once that sentence is complete") == true, "the Meeting commands description says when it acts")
}
