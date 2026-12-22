import Foundation

/// Walks every order of the clicks and finishes the app can see (depth 8 and fewer) through the same
/// `MeetingAppEvents`, `MemoryJobLedger` and `PendingRemoval` code the app calls, with a model of the one serial
/// store queue. It asserts, at the end of every order:
///   told deleted implies nothing survives; never asked implies kept; no stuck Working; no false failure alert.
/// False models a Delete all hook that is wired but never fires (the bug the reviewer found in the confirm closure).
private var deleteAllHookFires = true

private struct AppWorld {
    enum Op: Equatable {
        case save(id: Int, token: MeetingSaveFlow.Token)
        case forget
        case removeAll
        case removeCopy(id: Int)
        case deleteNow(id: Int, review: Int)
    }
    struct Queued { var op: Op; var ticket: MemoryJobLedger.Ticket }
    struct Landed { var queued: Queued; var ran: Bool }

    var events = MeetingAppEvents()
    var ledger = MemoryJobLedger()
    var queue: [Queued] = []
    /// Jobs that have run on the queue and wait for their result to reach the main actor, in order.
    var landed: [Landed] = []
    var store = Set<Int>()
    var keyExists = false
    var nextID = 0
    /// The saved copy the review on screen is tied to.
    var linked: Int?
    /// Per save: the click index it began at, and whether the person asked for deletion since.
    var began: [Int: Int] = [:]
    var asked = Set<Int>()
    var told = Set<Int>()
    var dropped = Set<Int>()
    var clicks = 0
    var alerts = 0
    var closedOn: [Int] = []
    /// Copies a Delete now asked to remove, whatever the review on screen was by then.
    var deletedNow = Set<Int>()
    var failures: [String] = []
    var stopped = Set<Int>()

    var hasSavedCopy: Bool { linked.map { store.contains($0) } ?? false }

    mutating func issue(_ op: Op, always: Bool) {
        let ticket = ledger.issue(always: always)
        queue.append(Queued(op: op, ticket: ticket))
    }

    mutating func click() { clicks += 1 }

    /// The person chose Save.
    mutating func begin() {
        guard let token = events.saveClick() else { return }
        nextID += 1
        began[nextID] = clicks
        // Always: a save the person confirmed is never dropped by Stop. A Forget or Delete all queued behind it removes it.
        issue(.save(id: nextID, token: token), always: true)
    }

    mutating func navigate() { events.navigate(); linked = nil }

    mutating func deleteNow() {
        switch events.deleteNowClick(hasSavedCopy: hasSavedCopy) {
        case .refused: break
        case .closeAtOnce: events.discard(deleted: true); linked = nil
        case .removeCopy:
            if let id = linked { issue(.deleteNow(id: id, review: events.review), always: true) }
        }
    }

    mutating func forgetClick() {
        click()
        ledger.forget()
        events.forgetClick()
        linked = nil
        for id in began.keys { asked.insert(id) }
        issue(.forget, always: true)
    }

    mutating func deleteAllClick() {
        click()
        if deleteAllHookFires { events.deleteAllClick(); linked = nil }
        for id in began.keys { asked.insert(id) }
        issue(.removeAll, always: true)
    }

    /// Stop as the app does it: the queue's pending jobs are cancelled first (`App.interrupt`), then the review
    /// is cleared (`resetIsland`), which is navigation and not a deletion.
    mutating func stop() {
        ledger.cancelPending()
        events.discard(deleted: false)
        linked = nil
    }

    /// The queue reaches its first job.
    mutating func run() {
        guard !queue.isEmpty else { return }
        let item = queue.removeFirst()
        let allowed = ledger.start(item.ticket)
        if allowed {
            switch item.op {
            case .save(let id, _): store.insert(id); keyExists = true
            case .forget: store.removeAll(); keyExists = false
            case .removeAll: store.removeAll()
            case .removeCopy(let id): store.remove(id)
            case .deleteNow(let id, _): store.remove(id); deletedNow.insert(id)
            }
        } else if case .save(let id, _) = item.op { dropped.insert(id) }
        ledger.finish(item.ticket)
        landed.append(Landed(queued: item, ran: allowed))
    }

    /// The result of the oldest finished job reaches the main actor.
    mutating func land() {
        guard !landed.isEmpty else { return }
        let item = landed.removeFirst()
        let delivered = ledger.mayDeliver(item.queued.ticket)
        switch item.queued.op {
        case .save(let id, let token):
            let wrote = item.ran && delivered
            switch events.saveEnded(token, wrote: wrote) {
            case .review:
                if wrote { linked = id }
            case .removeCopy:
                issue(.removeCopy(id: id), always: true)
                told.insert(id)
            case .keepUnlinked, .nothing: break
            }
        case .forget, .removeAll:
            events.forgetEnded()
            events.deleteAllEnded()
        case .removeCopy:
            break
        case .deleteNow(let id, let review):
            let removed = item.ran && !store.contains(id)
            switch events.deleteNowEnded(removed: removed, review: review) {
            case .close: events.discard(deleted: true); linked = nil; closedOn.append(id)
            case .nothing: break
            case .failedOnReview, .failedAlert: alerts += 1
            }
        }
    }

    mutating func drain() {
        while !queue.isEmpty || !landed.isEmpty {
            if !queue.isEmpty { run() }
            while !landed.isEmpty { land() }
        }
    }

    /// The violation classes found once everything has ended.
    func violations() -> [String] {
        var found: [String] = []
        if events.busy || ledger.working { found.append("stuck Working") }
        if alerts > 0 { found.append("false failure alert") }
        for id in began.keys {
            if asked.contains(id) {
                if store.contains(id) { found.append("deletion asked but the copy survives") }
            } else if !store.contains(id) && !deletedNow.contains(id) {
                found.append("a save nobody asked to delete was lost")
            }
        }
        for id in closedOn where store.contains(id) { found.append("told deleted but the copy survives") }
        if let id = linked, !store.contains(id) { found.append("review shows Saved but the copy is gone") }
        return found
    }
}

private enum Step: CaseIterable {
    case begin, navigate, deleteNow, forgetClick, deleteAllClick, stop, run, land
}

private func apply(_ step: Step, _ world: inout AppWorld) {
    switch step {
    case .begin: world.begin()
    case .navigate: world.navigate()
    case .deleteNow: world.deleteNow()
    case .forgetClick: world.forgetClick()
    case .deleteAllClick: world.deleteAllClick()
    case .stop: world.stop()
    case .run: world.run()
    case .land: world.land()
    }
}

func checkMeetingAppEvents() {
    // Each state is checked once and its subtree is counted once (memoised on the state and the steps left), so
    // the count is exactly the number of step sequences of length 0 to 8, while the work is the number of distinct states.
    func explore(depth: Int) -> (orders: Int, states: Int, classes: [String: Int]) {
        var classes: [String: Int] = [:]
        var memo: [String: Int] = [:]
        var states = Set<String>()
        func walk(_ world: AppWorld, _ left: Int) -> Int {
            let key = String(describing: world) + "|\(left)"
            if let known = memo[key] { return known }
            var done = world
            done.drain()
            if states.insert(String(describing: world)).inserted {
                for name in Set(done.violations()) { classes[name, default: 0] += 1 }
            }
            var total = 1
            if left > 0 {
                for step in Step.allCases {
                    var next = world
                    apply(step, &next)
                    total += walk(next, left - 1)
                }
            }
            memo[key] = total
            return total
        }
        return (walk(AppWorld(), depth), states.count, classes)
    }
    deleteAllHookFires = true
    let full = explore(depth: 8)
    check(full.classes.isEmpty, "every order of clicks, finishes, deliveries and Stop keeps the deletion promise (\(full.classes))")
    check(full.orders > 100_000 && full.states > 100, "the app event orders were all walked (\(full.orders) orders, \(full.states) states)")
    print("app event orders: \(full.orders), distinct states: \(full.states), violations by class: \(full.classes.isEmpty ? "none" : "\(full.classes)")")
    // A Delete all hook that never fires must be caught: the same walk, with the hook off, finds violations.
    deleteAllHookFires = false
    let broken = explore(depth: 7)
    check(broken.classes["review shows Saved but the copy is gone"] ?? 0 > 0, "a Delete all hook that never fires is caught by the walk (\(broken.classes))")
    deleteAllHookFires = true

    // The real confirm path: the hook is told whether this is Delete all from a value read before the plan is
    // cleared. A source pin, because the model cannot see a hook that is wired but reads state that was cleared.
    let list = (try? String(contentsOfFile: "apps/macos/SavedMeetings.swift", encoding: .utf8)) ?? ""
    if let readPlan = list.range(of: "let all = plan.isAll"), let fire = list.range(of: "click(all)"),
       let clear = list.range(of: "pendingDelete = nil", range: list.range(of: "func confirmDelete")!.lowerBound..<list.endIndex) {
        check(readPlan.lowerBound < fire.lowerBound, "Delete all is read from the plan before the hook is called")
        check(clear.lowerBound < fire.lowerBound, "the plan is cleared before the hook, so the hook must be given the value")
    } else { check(false, "the confirm path reads the plan and calls the hook") }
    check(!list.contains("pendingDelete?.isAll"), "the confirm closure does not read the plan after it was cleared")
    check(list.contains("if all { owner.meetingRecords.deleteAllClicked() }"), "the Delete all hook is wired to the review")
    let session = (try? String(contentsOfFile: "apps/macos/MeetingRecordSession.swift", encoding: .utf8)) ?? ""
    check(session.contains("MemoryWork.shared.run(always: true, { MeetingVault(memory: memory).save("), "a confirmed save is queued so Stop cannot drop it")

    // The two calls the reviewer found: Forget ending must not mark a newer save forgotten, and Delete all must be
    // known at the click, not when the removal returns.
    var world = AppWorld()
    world.forgetClick()
    world.begin()
    world.run(); world.land()
    world.run(); world.land()
    check(world.store.contains(1) && world.linked == 1, "a save started after the Forget click is kept and linked")

    world = AppWorld()
    world.begin()
    world.run()
    world.deleteAllClick()
    world.land()
    world.drain()
    check(world.store.isEmpty && world.violations().isEmpty, "Save, Delete all clicked, save lands: ends empty")

    // Pending removal: the note and the launch decision.
    let id = UUID()
    var note = PendingRemoval(ids: [id])
    check(note.steps == [.removeMeetings([id], before: .distantPast)] && !note.isEmpty, "a note for one copy removes that copy at launch")
    note = note.merged(with: PendingRemoval(allMeetings: true))
    check(note.steps == [.removeAllMeetings(before: .distantPast)], "Delete all covers the single copies")
    note = note.merged(with: PendingRemoval(forgetAll: true, keepSpellings: true))
    check(note.steps == [.forgetAll(keepSpellings: true, before: .distantPast)], "Forget covers everything else")
    let t1 = Date(timeIntervalSince1970: 1_000), t2 = Date(timeIntervalSince1970: 2_000)
    check(PendingRemoval(allMeetings: true, requestedAt: t2).removing(completed: PendingRemoval(allMeetings: true, requestedAt: t1)).allMeetings, "a later request is not cleared by an earlier one that finished")
    check(PendingRemoval(allMeetings: true, requestedAt: t1).merged(with: PendingRemoval(ids: [id], requestedAt: t2)).requestedAt == t2, "merged notes keep the later request time")
    check(PendingRemoval.decode(Data()) == nil, "empty bytes are a damaged note")
    check(note.removing(completed: PendingRemoval(forgetAll: true, keepSpellings: true)).isEmpty, "a finished Forget clears the note")
    check(!note.removing(completed: PendingRemoval(forgetAll: true, keepSpellings: false)).isEmpty, "a Forget that kept spellings is not cleared by one that removed them")
    var many = PendingRemoval()
    for _ in 0..<(PendingRemoval.idLimit + 5) { many = many.merged(with: PendingRemoval(ids: [UUID()])) }
    check(many.allMeetings && many.ids.isEmpty, "too many ids become Delete all")
    check(PendingRemoval.decode(Data("not json".utf8)) == nil && PendingRemoval.decode(Data(count: PendingRemoval.byteLimit + 1)) == nil, "a damaged or oversized note is refused")
    check(note.encoded.flatMap(PendingRemoval.decode) == note, "the note round trips")
    check(String(decoding: note.encoded ?? Data(), as: UTF8.self).contains("title") == false, "the note holds no title or text field")

    // Quit holds.
    check(TerminationHold.decide(working: false, waitedMilliseconds: 0) == .quitNow, "idle quits at once")
    check(TerminationHold.decide(working: true, waitedMilliseconds: 100) == .wait, "working waits")
    check(TerminationHold.decide(working: true, waitedMilliseconds: TerminationHold.limitMilliseconds) == .giveUp, "the wait is bounded")

    // Late removal wording.
    check(LateRemoval.decide(removed: true, tidied: nil) == .done && LateRemoval.done.message == nil, "removed and nothing to tidy says nothing")
    check(LateRemoval.decide(removed: true, tidied: false) == .notTidied && LateRemoval.notTidied.message == MeetingSaveWording.lateCopyNotTidied, "removed but not tidied says so")
    check(LateRemoval.decide(removed: false, tidied: nil) == .failed && LateRemoval.failed.message == MeetingSaveWording.lateCopyNotRemoved, "not removed says so")

    // The ledger: a result is not delivered when a Forget came after the job was queued.
    var ledger = MemoryJobLedger()
    let early = ledger.issue()
    ledger.forget()
    let late = ledger.issue()
    let always = ledger.issue(always: true)
    check(!ledger.mayDeliver(early) && ledger.mayDeliver(late) && ledger.mayDeliver(always), "a result queued before a Forget is not delivered after it")
}
