import Foundation

func checkWakeArmerPolicy() {
    checkWakeTaskEnd()
    checkWakeRestart()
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
    policy.started(at: 0)
    check(policy.ended(.utterance, at: 2) == .now, "an utterance restarts at once")
    policy.started(at: 2)
    check(policy.ended(.durationLimit, at: 60) == .now, "the duration limit restarts at once")
    policy.started(at: 60)
    check(policy.ended(.noSpeech, at: 62) == .now, "no speech restarts at once")
    check(policy.failures == 0, "none of those count as failures")

    // Errors back off, doubling and capped, then give up visibly.
    var delays: [WakeRestart] = []
    var time: TimeInterval = 100
    for _ in 0..<5 {
        policy.started(at: time)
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
        long.started(at: Double(step) * 30)
        last = long.ended(.failure, at: Double(step) * 30 + 1)
    }
    check(last == .after(8), "the delay is capped")

    // A healthy run clears the count.
    var healed = WakeRestartPolicy()
    healed.started(at: 0)
    _ = healed.ended(.failure, at: 1)
    healed.started(at: 2)
    _ = healed.ended(.failure, at: 3)
    healed.started(at: 10)
    check(healed.ended(.failure, at: 40) == .after(0.5), "a long healthy run resets the backoff")

    // Restarting too often counts as a failure even when each end looks normal.
    var spin = WakeRestartPolicy()
    var results: [WakeRestart] = []
    for step in 0..<20 {
        spin.started(at: Double(step) * 0.1)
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
        settled.started(at: time + 1)
    }
    check(outcomes.allSatisfy { $0 == .after(0.5) }, "occasional route changes after a healthy run never add up")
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
    check(WakeHandoff.nameOnly("Proxa") && WakeHandoff.nameOnly("proxa,") && WakeHandoff.nameOnly(" PROXA. "), "the name alone")
    check(!WakeHandoff.nameOnly("Proxa open") && !WakeHandoff.nameOnly("") && !WakeHandoff.nameOnly("Proxy"), "not the name alone")

    // The name alone hands over at once: release first, then start.
    var handoff = WakeHandoff()
    check(handoff.mayArm, "idle may arm")
    check(handoff.woke(heard("Proxa", at: 1)) == [.disarm, .startCapture], "the name alone releases then starts")
    check(!handoff.mayArm && handoff.phase == .handingOver, "no arming during the hand-off")
    check(handoff.woke(heard("Proxa", at: 1.1)).isEmpty, "a second wake during the hand-off does nothing")
    _ = handoff.tick(now: 1.2, captureOpen: true)
    check(handoff.phase == .capturing && !handoff.mayArm, "capturing holds the armer off")
    _ = handoff.tick(now: 5, captureOpen: false)
    check(handoff.phase == .closing && !handoff.mayArm, "a closing capture still holds the armer off")
    _ = handoff.tick(now: 5.2, captureOpen: false)
    check(!handoff.mayArm, "not before the settle")
    _ = handoff.tick(now: 5.5, captureOpen: false)
    check(handoff.mayArm, "re-arms only after the capture has fully closed and settled")

    // A capture that reopens during the settle keeps the armer off.
    var reopened = WakeHandoff()
    _ = reopened.woke(heard("Proxa", final: true, at: 1))
    _ = reopened.tick(now: 1.1, captureOpen: true)
    _ = reopened.tick(now: 2, captureOpen: false)
    _ = reopened.tick(now: 2.1, captureOpen: true)
    check(reopened.phase == .capturing, "a reopened capture keeps the armer off")

    // Woken mid-sentence: wait for a pause, then hand over.
    var settling = WakeHandoff()
    check(settling.woke(heard("Proxa open", at: 1)) == [.recycle], "mid-sentence drops the buffer and waits")
    check(settling.phase == .settling && !settling.mayArm, "settling")
    settling.heard(at: 1.4)
    check(settling.tick(now: 1.7, captureOpen: false).isEmpty, "still talking")
    check(settling.tick(now: 2.1, captureOpen: false) == [.disarm, .startCapture], "the pause hands over")

    // A sentence that never pauses is capped.
    var talker = WakeHandoff()
    _ = talker.woke(heard("Proxa open", at: 1))
    var result: [WakeHandoff.Effect] = []
    for step in 1...30 where result.isEmpty {
        let time = 1 + Double(step) * 0.1
        talker.heard(at: time)
        result = talker.tick(now: time, captureOpen: false)
    }
    check(result == [.disarm, .startCapture], "a long sentence still hands over at the cap")

    // A capture that never opens times out back to idle.
    var refused = WakeHandoff()
    _ = refused.woke(heard("Proxa", at: 1))
    _ = refused.tick(now: 2, captureOpen: false)
    check(!refused.mayArm, "waiting for the capture")
    _ = refused.tick(now: 4.5, captureOpen: false)
    check(refused.mayArm, "a refused capture returns to idle")

    // Cancel abandons a hand-off that has not started a capture.
    var blocked = WakeHandoff()
    _ = blocked.woke(heard("Proxa open", at: 1))
    check(blocked.cancel() == [.recycle] && blocked.mayArm, "cancel while settling")
    var asked = WakeHandoff()
    _ = asked.woke(heard("Proxa", at: 1))
    check(asked.cancel().isEmpty && asked.phase == .handingOver, "a capture already asked for is still waited for")
    var open = WakeHandoff()
    _ = open.woke(heard("Proxa", at: 1))
    _ = open.tick(now: 1.1, captureOpen: true)
    check(open.cancel().isEmpty && open.phase == .capturing, "an open capture is left to its own Stop")
}
