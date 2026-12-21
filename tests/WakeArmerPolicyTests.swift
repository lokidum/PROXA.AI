import Foundation

func checkWakeArmerPolicy() {
    checkWakeTaskEnd()
    checkWakeRestart()
    checkWakeRestartSpread()
    checkWakeRecovery()
    checkWakeGateRelease()
    checkWakeRetention()
    checkWakeHandoff()
}

private func checkWakeTaskEnd() {
    let domain = WakeTaskEnd.assistantDomain
    check(WakeTaskEnd.classify(final: true, errorDomain: nil, errorCode: nil, age: 3) == .utterance, "a final ends the utterance")
    check(WakeTaskEnd.classify(final: false, errorDomain: nil, errorCode: nil, age: 3) == .utterance, "a clean end is an utterance")
    check(WakeTaskEnd.classify(final: false, errorDomain: domain, errorCode: 1110, age: 3) == .noSpeech, "no speech is not a failure")
    check(WakeTaskEnd.classify(final: false, errorDomain: "other", errorCode: 1, age: 55) == .durationLimit, "an old task ended on the limit")
    check(WakeTaskEnd.classify(final: false, errorDomain: "other", errorCode: 1, age: 2) == .failure, "a young task error is a failure")
    check(WakeTaskEnd.classify(final: false, errorDomain: domain, errorCode: 203, age: 2) == .failure, "other recogniser errors fail")
}

private func checkWakeRestart() {
    var policy = WakeRestartPolicy()
    // Normal ends restart at once and never count.
    check(policy.ended(.utterance, at: 2) == .now, "an utterance restarts at once")
    check(policy.ended(.durationLimit, at: 60) == .now, "the duration limit restarts at once")
    check(policy.ended(.noSpeech, at: 62) == .now, "no speech restarts at once")
    check(policy.failures == 0, "none of those count as failures")

    // Errors back off, doubling and capped, then give up visibly.
    var delays: [WakeRestart] = []
    var time: TimeInterval = 100
    for _ in 0..<5 {
        time += 1
        delays.append(policy.ended(.failure, at: time))
        time += 10
    }
    let expected: [WakeRestart] = [.after(0.5), .after(1), .after(2), .after(4), .giveUp]
    check(delays == expected, "failures back off then give up")
    check(policy.gaveUp, "the policy remembers it gave up")
    check(policy.ended(.utterance, at: time) == .giveUp, "nothing restarts after giving up")
    check(policy.routeChanged(at: time) == .giveUp, "a route change does not revive it")

    // The cap holds for long storms when the limit is raised.
    var long = WakeRestartPolicy(settings: .init(maximumFailures: 50))
    var last = WakeRestart.now
    for step in 0..<20 {
        last = long.ended(.failure, at: Double(step) * 30 + 1)
    }
    check(last == .after(8), "the delay is capped")

    // A minute with no failure clears the count, and so does any ordinary end.
    var healed = WakeRestartPolicy()
    _ = healed.ended(.failure, at: 1)
    _ = healed.ended(.failure, at: 3)
    check(healed.ended(.failure, at: 30) == .after(2), "failures close together still add up")
    check(healed.ended(.failure, at: 90) == .after(0.5), "a minute without a failure resets the backoff")
    var cleared = WakeRestartPolicy()
    _ = cleared.ended(.failure, at: 1)
    _ = cleared.ended(.failure, at: 2)
    check(cleared.ended(.utterance, at: 3) == .now && cleared.failures == 0, "an utterance clears the count")
    _ = cleared.ended(.failure, at: 4)
    check(cleared.ended(.noSpeech, at: 5) == .now && cleared.failures == 0, "no speech clears the count")

    // Restarting too often counts as a failure even when each end looks normal.
    var spin = WakeRestartPolicy()
    var results: [WakeRestart] = []
    for step in 0..<20 {
        results.append(spin.ended(.noSpeech, at: Double(step) * 0.1 + 0.05))
    }
    check(results.contains(.giveUp), "a restart storm gives up instead of spinning")
    check(results.prefix(15).allSatisfy { $0 == .now }, "the storm limit allows ordinary bursts")

    // Route changes settle briefly and flapping gives up.
    var route = WakeRestartPolicy()
    check(route.routeChanged(at: 0) == .after(0.5), "a route change waits briefly")
    var flapped = false
    for step in 1...40 where route.routeChanged(at: Double(step) * 0.05) == .giveUp { flapped = true }
    check(flapped, "a flapping route gives up")
    var settled = WakeRestartPolicy()
    var outcomes: [WakeRestart] = []
    for step in 0..<10 {
        let time = Double(step) * 60
        outcomes.append(settled.routeChanged(at: time))
    }
    check(outcomes.allSatisfy { $0 == .after(0.5) }, "occasional route changes after a healthy run never add up")
}

/// The reviewer's case: one error every ten minutes for a day never gives up. A real storm still does.
private func checkWakeRestartSpread() {
    var spread = WakeRestartPolicy()
    var gaveUp = false
    var time: TimeInterval = 0
    for _ in 0..<(6 * 24) {
        time += 600
        if spread.ended(.failure, at: time) == .giveUp { gaveUp = true }
    }
    check(!gaveUp && spread.failures == 1, "one error every ten minutes for a day never gives up")
    var hourly = WakeRestartPolicy()
    var routeGaveUp = false
    for hour in 1...24 where hourly.routeChanged(at: Double(hour) * 3600) == .giveUp { routeGaveUp = true }
    check(!routeGaveUp, "a route change every hour never gives up")
    var storm = WakeRestartPolicy()
    var stormResults: [WakeRestart] = []
    for step in 0..<5 { stormResults.append(storm.ended(.failure, at: 10 + Double(step) * 3)) }
    check(stormResults.last == .giveUp, "five errors in a quarter of a minute still give up")
    var backwards = WakeRestartPolicy()
    _ = backwards.ended(.failure, at: 1000)
    check(backwards.ended(.failure, at: 10) == .after(1), "a clock that goes backwards forgives nothing")
    check(WakeRestartPolicy().delay(afterFailure: 1_000_000) == 8, "a huge failure count keeps the cap")
}

private func checkWakeRecovery() {
    var recovery = WakeRecovery()
    check(!recovery.waiting && !recovery.timedRetry(now: 1_000), "nothing to recover before a give-up")
    recovery.gaveUp(at: 100, armedAt: 90)
    check(recovery.waiting && !recovery.timedRetry(now: 399), "no retry before five minutes")
    check(recovery.timedRetry(now: 400) && recovery.timedRetryUsed, "one retry after five minutes")
    recovery.gaveUp(at: 410, armedAt: 400)
    check(!recovery.timedRetry(now: 10_000), "only one timed retry, never a loop")
    check(recovery.eligibilityChanged() && !recovery.waiting, "an eligibility change tries again")
    check(!recovery.eligibilityChanged(), "and only once per give-up")
    recovery.gaveUp(at: 20_000, armedAt: 19_000)
    check(!recovery.timedRetryUsed && recovery.timedRetry(now: 20_300), "ten healthy minutes earn a fresh timed retry")
    recovery.reset()
    check(recovery == WakeRecovery(), "the switch off and on clears everything")
}

private func checkWakeRetention() {
    check(WakeRetention.after(.wake) == .discard, "a wake drops the buffer")
    check(WakeRetention.after(.stop) == .discard, "Stop drops the buffer")
    check(WakeRetention.after(.sleep) == .discard && WakeRetention.after(.wakeUp) == .discard, "presence phrases drop the buffer")
    check(WakeRetention.after(.ignore(.notAddressed)) == .keep, "an ignored reading keeps the task")
    check(WakeRetention.onTick(taskAge: 1, sinceLastReading: 0.2) == .keep, "talking keeps the task")
    check(WakeRetention.onTick(taskAge: 2, sinceLastReading: 0.9) == .finish, "a pause ends the utterance")
    check(WakeRetention.onTick(taskAge: 3, sinceLastReading: nil) == .keep, "a short silent task keeps running")
    check(WakeRetention.onTick(taskAge: 8.5, sinceLastReading: nil) == .discard, "a long silent task is dropped")
    check(WakeRetention.onTick(taskAge: 9, sinceLastReading: 0.1) == .keep, "the window waits for a short quiet")
    check(WakeRetention.onTick(taskAge: 9, sinceLastReading: 0.4) == .finish, "the window ends at a short quiet")
    check(WakeRetention.onTick(taskAge: 12, sinceLastReading: 0.05) == .discard, "the hard window always drops")
}

private func heard(_ text: String, final: Bool = false, at time: TimeInterval) -> WakeHeard {
    WakeHeard(text: text, final: final, confidence: nil, at: time)
}

private func checkWakeHandoff() {
    // Every wake waits for real quiet with the armer still holding the microphone.
    var handoff = WakeHandoff()
    check(handoff.mayArm, "idle may arm")
    check(handoff.woke(heard("Proxa", at: 1)) == [.recycle], "the name alone drops the buffer and waits")
    check(handoff.phase == .settling && !handoff.mayArm, "settling")
    check(handoff.woke(heard("Proxa", at: 1.1)).isEmpty, "a second wake while settling does nothing")
    check(handoff.tick(now: 1.5, captureOpen: false).isEmpty, "not before the quiet")
    check(handoff.tick(now: 1.6, captureOpen: false) == [.disarm, .startCapture], "real quiet releases then starts")
    check(!handoff.mayArm && handoff.phase == .handingOver, "no arming during the hand-off")
    _ = handoff.tick(now: 1.7, captureOpen: true)
    check(handoff.phase == .capturing && !handoff.mayArm, "capturing holds the armer off")
    _ = handoff.tick(now: 5, captureOpen: false)
    check(handoff.phase == .closing && !handoff.mayArm, "a closing capture still holds the armer off")
    _ = handoff.tick(now: 5.2, captureOpen: false)
    check(!handoff.mayArm, "not before the settle")
    _ = handoff.tick(now: 5.5, captureOpen: false)
    check(handoff.mayArm, "re-arms only after the capture has fully closed and settled")

    // The reviewer's case: two name-only partials before a pause never hand over at once.
    var twice = WakeHandoff()
    _ = twice.woke(heard("Proxa", at: 0))
    twice.heard(at: 0.1)
    check(twice.tick(now: 0.2, captureOpen: false).isEmpty && twice.phase == .settling, "two name-only partials wait")
    // A final also waits.
    var final = WakeHandoff()
    check(final.woke(heard("Proxa open Safari", final: true, at: 1)) == [.recycle], "a final also waits for quiet")

    // A capture that reopens during the settle keeps the armer off.
    var reopened = WakeHandoff()
    _ = reopened.woke(heard("Proxa", final: true, at: 1))
    _ = reopened.tick(now: 2, captureOpen: false)
    _ = reopened.tick(now: 2.1, captureOpen: true)
    _ = reopened.tick(now: 3, captureOpen: false)
    _ = reopened.tick(now: 3.1, captureOpen: true)
    check(reopened.phase == .capturing, "a reopened capture keeps the armer off")

    // Woken mid-sentence: wait for a pause, then hand over.
    var settling = WakeHandoff()
    check(settling.woke(heard("Proxa open", at: 1)) == [.recycle], "mid-sentence drops the buffer and waits")
    settling.heard(at: 1.4)
    check(settling.tick(now: 1.7, captureOpen: false).isEmpty, "still talking")
    check(settling.tick(now: 2.1, captureOpen: false) == [.disarm, .startCapture], "the pause hands over")

    checkWakeHandoffTalker()

    // A capture that never opens times out back to idle.
    var refused = WakeHandoff()
    _ = refused.woke(heard("Proxa", at: 1))
    _ = refused.tick(now: 2, captureOpen: false)
    check(!refused.mayArm, "waiting for the capture")
    _ = refused.tick(now: 5.5, captureOpen: false)
    check(refused.mayArm, "a refused capture returns to idle")

    // Cancel abandons a hand-off that has not started a capture.
    var blocked = WakeHandoff()
    _ = blocked.woke(heard("Proxa open", at: 1))
    check(blocked.cancel() == [.recycle] && blocked.mayArm, "cancel while settling")
    var asked = WakeHandoff()
    _ = asked.woke(heard("Proxa", at: 1))
    _ = asked.tick(now: 2, captureOpen: false)
    check(asked.cancel().isEmpty && asked.phase == .handingOver, "a capture already asked for is still waited for")
    asked.abandon()
    check(asked.mayArm, "a capture refused for a blocker is not waited for")
    var open = WakeHandoff()
    _ = open.woke(heard("Proxa", at: 1))
    _ = open.tick(now: 2, captureOpen: false)
    _ = open.tick(now: 2.1, captureOpen: true)
    check(open.cancel().isEmpty && open.phase == .capturing, "an open capture is left to its own Stop")

    // Clocks that jump.
    var jump = WakeHandoff()
    _ = jump.woke(heard("Proxa open", at: 1000))
    check(jump.tick(now: 10, captureOpen: false).isEmpty && jump.phase == .settling, "a clock that goes backwards starts nothing")
    check(jump.tick(now: 1_000_000, captureOpen: false) == [.disarm, .startCapture], "a long silence is quiet")
}

/// The reviewer's case: a talker who never pauses. No capture ever opens, and the wake is dropped.
private func checkWakeHandoffTalker() {
    var talker = WakeHandoff()
    _ = talker.woke(heard("Proxa delete", at: 0))
    var effects: [WakeHandoff.Effect] = []
    var opened = false
    var time = 0.0
    while time < 10 {
        time += 0.25
        talker.heard(at: time)
        let out = talker.tick(now: time, captureOpen: false)
        if out.contains(.startCapture) { opened = true }
        effects += out
    }
    check(!opened, "a talker who never pauses never opens a capture")
    check(effects == [.recycle] && talker.mayArm, "the wake is dropped silently and listening goes on")
}

/// The reviewer's case: a release while Proxa speaks must not wipe the echo guard.
private func checkWakeGateRelease() {
    let context = WakeContext(machine: PresenceMachine(state: .ready), busy: false, sleepPhrasesLive: false)
    var gate = WakeGate()
    gate.proxaSpeech(true, at: 10)
    gate.newUtterance()
    let during = gate.consider(heard("Proxa open Safari", final: true, at: 12), context)
    check(during == .ignore(.ownSpeech), "after a release Proxa's own speech still never wakes")
    gate.proxaSpeech(false, at: 13)
    gate.newUtterance()
    check(gate.consider(heard("Proxa open Safari", final: true, at: 13.5), context) == .ignore(.ownSpeech), "the echo tail survives a release")
    check(gate.consider(heard("Proxa open Safari", final: true, at: 15), context) == .wake, "after the tail a real wake works")
}
