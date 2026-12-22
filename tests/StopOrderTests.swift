import Foundation

/// The order Stop works in, and the bounds on Accessibility work that could hold it up. The order is pinned from
/// the source because the real calls need a desktop; what a person must time on a real Mac is in docs/ManualTests.md.
private func body(of marker: String, in text: String) -> String {
    guard let start = text.range(of: marker) else { return "" }
    var depth = 0
    var opened = false
    var end = start.upperBound
    var index = start.upperBound
    while index < text.endIndex {
        let c = text[index]
        if c == "{" { depth += 1; opened = true }
        if c == "}" { depth -= 1; if opened && depth == 0 { end = index; break } }
        index = text.index(after: index)
    }
    return String(text[start.upperBound..<end])
}

private func before(_ a: String, _ b: String, in text: String) -> Bool {
    guard let x = text.range(of: a), let y = text.range(of: b) else { return false }
    return x.lowerBound < y.lowerBound
}

func checkStopOrder() {
    let budget = AXBudget(start: 100, limit: 0.400)
    check(!budget.expired(at: 100) && !budget.expired(at: 100.399), "the walk may run for 400 ms")
    check(budget.expired(at: 100.400) && budget.expired(at: 101), "the walk is over at 400 ms")
    check(AXBudget.systemWideSeconds == 0.25 && AXBudget.focusCheckSeconds == 0.05 && AXBudget.inspectorWalkSeconds == 0.400,
          "the Accessibility bounds are 0.25 s, 0.05 s and 400 ms")

    let main = (try? String(contentsOfFile: "apps/macos/main.swift", encoding: .utf8)) ?? ""
    let interrupt = body(of: "private func interrupt(_ message: String)", in: main)
    check(!interrupt.isEmpty, "the Stop path is found")
    check(before("stopSequence.urgent(", "gaze.cancel(.stop)", in: interrupt), "Stop ends listening before anything else")
    check(before("stopSequence.urgent(", "stopSequence.menus {", in: interrupt), "listening and the agent end before menus close")
    check(interrupt.contains("wasListening"), "the Stop record still knows whether it was listening")
    check(interrupt.contains("if !model.guided { voice.cancel() }") && interrupt.contains("if guided { cancelRehearsalAudio() }"),
          "a guided Stop keeps its own order")
    check(!interrupt.contains("UpdateController"), "the updater is not told from inside the interrupt")
    check(main.contains("interrupt(\"Stopped\"); stopSequence.updater { UpdateController.shared.stop(keepingReady: keepUpdate) }"),
          "the updater is told last")
    // Setup's Stop practice keeps a verified update waiting; the choice is read before the interrupt ends the
    // practice, and every other Stop discards it as before.
    if let keep = main.range(of: "let keepUpdate = SetupGate.stopKeepsUpdate(UpdateController.shared.state, practiceOnly: firstRun.practising && setupBlocker == nil)"),
       let told = main.range(of: "interrupt(\"Stopped\"); stopSequence.updater") {
        check(keep.lowerBound < told.lowerBound, "whether Stop keeps the update is read before the interrupt")
    } else {
        check(false, "Stop reads whether it comes from setup's practice")
    }
    let updater = (try? String(contentsOfFile: "apps/macos/UpdateController.swift", encoding: .utf8)) ?? ""
    check(updater.contains("func stop(keepingReady: Bool = false) {\n        if keepingReady, state == .readyToInstall { return }\n        forgetConfirmation()\n        engine.cancel()"),
          "only a waiting update is kept, and only when asked")
    check(!main.contains("presence.stopPressed(); UpdateController.shared.stop(); interrupt"), "the updater is never ahead of the interrupt")
    check(main.contains("AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(),Float(AXBudget.systemWideSeconds))"),
          "the system-wide Accessibility timeout is set at launch")

    let executor = (try? String(contentsOfFile: "apps/macos/AgentExecutor.swift", encoding: .utf8)) ?? ""
    let halt = body(of: "func halt()", in: executor)
    let cancel = body(of: "    func cancel()", in: executor)
    check(halt.contains("pointerMac.cancel()") && halt.contains("gate.renew()") && halt.contains("running = nil"),
          "halt stops the pointer, renews the gate and drops the step")
    check(!halt.contains("closeHold"), "halt never waits on another app")
    check(cancel.contains("halt()") && cancel.contains("pointerMac.closeHold(.stop)") && before("halt()", "closeHold", in: cancel),
          "cancel halts, then closes menus")

    let native = (try? String(contentsOfFile: "apps/macos/AgentPointerNative.swift", encoding: .utf8)) ?? ""
    let focus = body(of: "private static func focusIsSafe", in: native)
    check(focus.contains("AXUIElementSetMessagingTimeout(app,Float(AXBudget.focusCheckSeconds))"), "the focus check has a 50 ms timeout")
    let walk = body(of: "private static func inspectorField", in: native)
    check(walk.contains("AXBudget.inspectorWalkSeconds") && walk.contains("guard !timedOut else { return nil }"),
          "the inspector walk has 400 ms and refuses when it runs out")

    // Stop is never removed: the voice word, the button, the menu item and the global shortcut still reach it.
    check(main.contains("Command.parse(text) == .stop { stop(); return }"), "the spoken Stop still reaches stop()")
    check(main.contains("@objc func clear() { interrupt(\"Ready\") }"), "Clear still interrupts")
    check(main.contains("stop()"), "stop() is still called")

    check(AXBudget.rightFirst([10, 400, nil, 400, 250]) == [1, 3, 4, 0, 2], "the inspector side (right) is walked first, unread positions last")
    check(AXBudget.rightFirst([]) == [] && AXBudget.rightFirst([nil, nil]) == [0, 1], "no positions keeps the order")
    checkStopSequence()
}

/// Behaviour, through the seam: what each call does is recorded, and the order is read back.
private func checkStopSequence() {
    var log = [String]()
    let sequence = StopSequence()
    sequence.urgent(voiceCancel: { log.append("voice") }, agentHalt: { log.append("agent") })
    log.append("other work")
    sequence.menus { log.append("menus") }
    log.append("more other work")
    sequence.updater { log.append("updater") }
    check(log == ["voice", "agent", "other work", "menus", "more other work", "updater"], "Stop runs voice, agent, menus, updater in that order")
    check(sequence.order == [.voiceCancel, .agentHalt, .closeMenus, .updaterStop] && sequence.violations == 0, "the recorded order is the right one")

    // A slow menu close cannot hold up listening or the agent: both had ended before it started.
    var ended = [String]()
    let slow = StopSequence()
    slow.urgent(voiceCancel: { ended.append("voice") }, agentHalt: { ended.append("agent") })
    slow.menus { check(ended == ["voice", "agent"], "listening and the agent had ended before the menu close began") }

    // Out of order is counted, so a check or a debug build can see it.
    let early = StopSequence()
    early.urgent(voiceCancel: {}, agentHalt: {})
    early.updater {}
    check(early.violations == 1, "an updater stop before menus is a violation")
    let none = StopSequence()
    none.menus {}
    check(none.violations == 1, "menus before listening and the agent have ended is a violation")
    // A new Stop starts again from the top.
    sequence.urgent(voiceCancel: {}, agentHalt: {})
    check(sequence.order == [.voiceCancel, .agentHalt], "a new Stop starts a new order")
}
