import Foundation

private func snap(_ mic: Bool, _ speech: Bool, _ ax: Bool, _ screen: Bool) -> PermissionSnapshot {
    PermissionSnapshot(microphone: mic, speech: speech, accessibility: ax, screenRecording: screen)
}

private func plain(_ text: String) -> Bool {
    let bad = ["\u{2014}", "\u{2013}", " - "]
    for mark in bad where text.contains(mark) { return false }
    return true
}

func checkPermissionChange() {
    checkPermissionDiff()
    checkPermissionContent()
    checkPermissionQueue()
    checkDriveRefusal()
}

private func checkPermissionDiff() {
    let all = snap(true, true, true, true)
    let none = snap(false, false, false, false)
    check(PermissionChange.diff(before: all, after: all).isEmpty, "no change")
    check(PermissionChange.diff(before: none, after: none).isEmpty, "none stays none")
    let lostAll = PermissionChange.diff(before: all, after: none)
    check(lostAll.lost == PermissionKind.allCases && lostAll.gained.isEmpty, "all lost in order")
    let gainedAll = PermissionChange.diff(before: none, after: all)
    check(gainedAll.gained == PermissionKind.allCases && gainedAll.lost.isEmpty, "all gained in order")
    let one = PermissionChange.diff(before: all, after: snap(true, true, false, true))
    check(one.lost == [.accessibility] && one.gained.isEmpty, "accessibility lost")
    let mic = PermissionChange.diff(before: all, after: snap(false, true, true, true))
    check(mic.lost == [.microphone], "microphone lost")
    let speech = PermissionChange.diff(before: all, after: snap(true, false, true, true))
    check(speech.lost == [.speech], "speech lost")
    let screen = PermissionChange.diff(before: all, after: snap(true, true, true, false))
    check(screen.lost == [.screenRecording], "screen recording lost")
    let swap = PermissionChange.diff(before: snap(true, true, false, true), after: snap(true, true, true, false))
    check(swap.lost == [.screenRecording] && swap.gained == [.accessibility], "one lost and one gained")
    let two = PermissionChange.diff(before: all, after: snap(false, true, false, true))
    check(two.lost == [.microphone, .accessibility], "two lost keep the fixed order")
    let regain = PermissionChange.diff(before: snap(true, true, false, false), after: all)
    check(regain.lost.isEmpty && regain.gained == [.accessibility, .screenRecording], "regained only")
}

private func checkPermissionContent() {
    for kind in PermissionKind.allCases {
        let item = PermissionRecovery.content(for: kind)
        check(item.kind == kind, "content matches kind")
        check(item.title.contains(kind.name), "title names the permission")
        check(item.settingsURL.hasPrefix("x-apple.systempreferences:com.apple.preference.security?Privacy_"), "settings url")
        check(URL(string: item.settingsURL) != nil, "settings url parses")
        check(plain(item.title) && plain(item.stopped) && plain(item.continueNote), "recovery text has no dashes")
        check(item.stopped.hasSuffix("."), "stopped ends with a full stop")
        check(item.canContinue == !item.continueNote.isEmpty, "continue note only when continuing is possible")
    }
    check(PermissionRecovery.content(for: .microphone).settingsURL.hasSuffix("Privacy_Microphone"), "mic pane")
    check(PermissionRecovery.content(for: .speech).settingsURL.hasSuffix("Privacy_SpeechRecognition"), "speech pane")
    check(PermissionRecovery.content(for: .accessibility).settingsURL == PermissionChange.accessibilityURL, "ax pane")
    check(PermissionRecovery.content(for: .screenRecording).settingsURL.hasSuffix("Privacy_ScreenCapture"), "screen pane")
    check(!PermissionRecovery.content(for: .microphone).canContinue, "no voice without the microphone")
    check(!PermissionRecovery.content(for: .speech).canContinue, "no voice without speech")
    check(PermissionRecovery.content(for: .accessibility).canContinue, "listen and write without Accessibility")
    check(PermissionRecovery.content(for: .screenRecording).canContinue, "screen recording is optional")
}

private func checkPermissionQueue() {
    var queue = PermissionRecoveryQueue([.microphone, .accessibility])
    check(queue.current == .microphone && queue.pending.count == 2, "first lost first")
    check(!queue.continueWithout() && queue.current == .microphone, "cannot skip the microphone")
    queue.add([.accessibility, .screenRecording])
    check(queue.pending == [.microphone, .accessibility, .screenRecording], "no duplicate pages")
    let off = snap(false, true, false, false)
    check(!queue.recheck(off) && queue.stillOff && queue.current == .microphone, "still off is reported")
    let micBack = snap(true, true, false, false)
    check(queue.recheck(micBack) && !queue.stillOff && queue.current == .accessibility, "granted page closes")
    check(queue.continueWithout() && queue.current == .screenRecording, "continue moves on")
    check(queue.recheck(snap(true, true, false, true)) && queue.isEmpty, "last page closes")
    check(!queue.continueWithout() && queue.current == nil, "empty queue is inert")
    var late = PermissionRecoveryQueue([.accessibility])
    check(late.recheck(snap(true, true, true, true)) && late.isEmpty, "regained before checking")
    let none = PermissionRecoveryQueue()
    check(none.isEmpty && none.current == nil, "starts empty")
}

private func checkDriveRefusal() {
    var seen: [String] = []
    for reason in DriveRefusal.allCases {
        let line = reason.sentence
        check(plain(line), "no dashes in a refusal")
        check(line.hasSuffix("."), "refusal ends with a full stop")
        check(line.count < 90, "refusal is short")
        check(!line.contains("Try “Proxa"), "refusal does not repeat the generic line")
        check(!seen.contains(line), "refusals differ")
        seen.append(line)
    }
    check(DriveRefusal.switchOff.sentence == "That needs the Agent switch in Settings, Experimental.", "agent switch wording")
    check(DriveRefusal.accessibilityMissing.sentence == "Proxa can listen but cannot act in other apps yet.", "access wording")
    let hint = DriveRefusal.modelPickerHint
    check(plain(hint) && hint.hasSuffix(".") && hint.count < 90, "model hint")
    check(DriveRefusal.noPlanner(apple: false, ollama: false) == .noPlannerAppleAndOllama, "both missing")
    check(DriveRefusal.noPlanner(apple: false, ollama: true) == .noPlannerApple, "apple missing")
    check(DriveRefusal.noPlanner(apple: true, ollama: false) == .noPlannerOllama, "ollama missing")
    check(DriveRefusal.noPlannerApple.sentence.contains("Apple"), "names the Apple model")
    check(DriveRefusal.noPlannerOllama.sentence.contains("Ollama"), "names Ollama")
    checkRefusalOrder()
}

private func checkRefusalOrder() {
    let fine = DriveRefusal.Facts(agentSwitchOn: true, accessibilityTrusted: true, meetingLive: false,
                                  secureTyping: false, protectedApp: false, windowCurrent: true, pairAllowed: true)
    check(DriveRefusal.reason(fine) == nil, "nothing to explain")
    var facts = fine
    facts.agentSwitchOn = false
    check(DriveRefusal.reason(facts) == .switchOff, "switch off")
    facts = fine
    facts.meetingLive = true
    check(DriveRefusal.reason(facts) == .meetingLive, "meeting live")
    facts = fine
    facts.accessibilityTrusted = false
    check(DriveRefusal.reason(facts) == .accessibilityMissing, "accessibility missing")
    facts = fine
    facts.secureTyping = true
    check(DriveRefusal.reason(facts) == .secureTyping, "secure typing")
    facts = fine
    facts.protectedApp = true
    check(DriveRefusal.reason(facts) == .protectedApp, "protected app")
    facts = fine
    facts.windowCurrent = false
    check(DriveRefusal.reason(facts) == .windowChanged, "window changed")
    facts = fine
    facts.pairAllowed = false
    check(DriveRefusal.reason(facts) == .pairNotAllowed, "pair not allowed")
    facts = fine
    facts.agentSwitchOn = false
    facts.accessibilityTrusted = false
    check(DriveRefusal.reason(facts) == .switchOff, "the switch is named first")
    facts = fine
    facts.accessibilityTrusted = false
    facts.protectedApp = true
    check(DriveRefusal.reason(facts) == .accessibilityMissing, "access before app")
}
