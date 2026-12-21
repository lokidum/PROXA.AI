import Foundation

private func listenRecord() -> MeetingRecord {
    var made = MeetingRecord(lines: [(.microphone, nil, "Mia will send the invoice by Monday.")])!
    made.add(MeetingItem(text: "Mia will send the invoice", citations: [1]), to: .actions)
    made.add(MeetingItem(text: "Move the launch to Tuesday", citations: [1]), to: .decisions)
    return made
}

private func outcome(_ heard: MeetingReviewListen.Heard, onScreen: Bool = true, live: Bool = false,
                     record: MeetingRecord?, enabled: Bool = true, carryOn: Bool = true,
                     wide: Bool = true) -> MeetingReviewListen.Outcome {
    MeetingReviewListen.outcome(heard, recordOnScreen: onScreen, meetingLive: live, record: record,
                                followUpEnabled: enabled, carryOn: carryOn, wideActions: wide)
}

func checkMeetingReviewListen() {
    checkMeetingReviewOpen()
    checkMeetingReviewOutcomes()
    checkMeetingReviewWording()
}

private func checkMeetingReviewOpen() {
    typealias Listen = MeetingReviewListen
    check(Listen.openRefusal(recordOnScreen: true, meetingLive: false, microphoneBusy: false, voiceReady: true) == nil, "a click opens with a record on screen")
    check(Listen.openRefusal(recordOnScreen: true, meetingLive: true, microphoneBusy: false, voiceReady: true) == .meetingLive, "never while a meeting is live")
    check(Listen.openRefusal(recordOnScreen: false, meetingLive: false, microphoneBusy: false, voiceReady: true) == .noRecord, "never without a record")
    check(Listen.openRefusal(recordOnScreen: true, meetingLive: false, microphoneBusy: true, voiceReady: true) == .microphoneBusy, "never over another capture")
    check(Listen.openRefusal(recordOnScreen: true, meetingLive: false, microphoneBusy: false, voiceReady: false) == .voiceNotReady, "never asks for access")
    check(Listen.openRefusal(recordOnScreen: false, meetingLive: true, microphoneBusy: true, voiceReady: false) == .meetingLive, "a live meeting is named first")
}

private func checkMeetingReviewOutcomes() {
    let held = listenRecord()
    check(outcome(.final("Proxa, delete this meeting"), record: held) == .act(.confirmDelete), "delete only asks for the click")
    check(outcome(.final("Proxa, delete this meeting"), record: held, enabled: false) == .act(.confirmDelete), "delete needs no key")
    let email = outcome(.final("Proxa, draft the follow-up email"), record: held)
    var isFollowUp = false
    var opensMail = false
    if case .act(.followUp(let goal)) = email {
        isFollowUp = goal.kind == .email
        opensMail = goal.text.hasPrefix("Open Mail and draft an email. Do not send it.")
    }
    check(isFollowUp, "the follow-up phrase becomes the reviewed goal")
    check(opensMail, "the goal names Mail and says not to send")
    checkMeetingReviewSwitches(held)
    check(outcome(.final("Proxa, draft the follow-up email"), record: held, enabled: false) == .needsKey, "the follow-up still needs its key")
    check(outcome(.final("Proxa, add those actions to Reminders"), record: held, enabled: false) == .needsKey, "reminders still need the key")
    for text in ["Proxa open Safari", "send it to everyone", "Proxa, delete this meeting note", "delete this meeting", "Proxy, draft the follow-up email", ""] {
        check(outcome(.final(text), record: held) == .notACommand, "dropped: \(text.isEmpty ? "empty" : text)")
    }
    check(outcome(.final("Proxa, delete this meeting"), live: true, record: held) == .notACommand, "a live meeting drops delete")
    check(outcome(.final("Proxa, draft the follow-up email"), live: true, record: held) == .act(.refuse(.meetingLive)), "a live meeting refuses the follow-up")
    check(outcome(.final("Proxa, delete this meeting"), onScreen: false, record: held) == .closed, "the record left the screen")
    check(outcome(.final("Proxa, delete this meeting"), record: nil) == .closed, "no record")
    check(outcome(.incomplete, record: held) == .incomplete, "incomplete text is never acted on")
    check(outcome(.stopped, record: held) == .stopped, "Stop ends the listener")
    let empty = MeetingRecord(lines: [(.microphone, nil, "Nothing decided.")])!
    check(outcome(.final("Proxa, add those actions to Reminders"), record: empty) == .act(.refuse(.nothingReviewed)), "nothing reviewed is refused")
}

/// The listener reads the same switches as the Drive hook, so a follow-up without them is refused by name.
private func checkMeetingReviewSwitches(_ held: MeetingRecord) {
    let phrase = MeetingReviewListen.Heard.final("Proxa, draft the follow-up email")
    let neither = outcome(phrase, record: held, carryOn: false, wide: false)
    let titles = MeetingVoice.missingSwitches(carryOn: false, wideActions: false)
    check(titles.count == 2, "both switch titles are known")
    check(neither == .act(.refuse(.needsSwitches(.email, titles))), "no switches: refused by name")
    let noWide = outcome(phrase, record: held, wide: false)
    check(noWide == .act(.refuse(.needsSwitches(.email, Array(titles.suffix(1))))), "Wider actions off: refused by name")
    let reminders = outcome(.final("Proxa, add those actions to Reminders"), record: held, carryOn: false)
    check(reminders == .act(.refuse(.needsSwitches(.reminders, Array(titles.prefix(1))))), "Carry on off: refused by name")
    let deleteBare = outcome(.final("Proxa, delete this meeting"), record: held, carryOn: false, wide: false)
    check(deleteBare == .act(.confirmDelete), "delete needs neither switch")
    let keyOff = outcome(phrase, record: held, enabled: false, carryOn: false, wide: false)
    check(keyOff == .needsKey, "the key is named before the switches")
}

private func checkMeetingReviewWording() {
    var texts = [MeetingReviewListen.buttonLabel, MeetingReviewListen.stopLabel, MeetingReviewListen.listeningStatus]
    texts += [MeetingReviewListen.notACommand, MeetingReviewListen.needsKey, MeetingReviewListen.incomplete, MeetingReviewListen.stopped]
    let refusals: [MeetingReviewListen.Refusal] = [.noRecord, .meetingLive, .microphoneBusy, .voiceNotReady]
    texts += refusals.map(\.message)
    for text in texts {
        check(!text.isEmpty && !text.contains("\u{2013}") && !text.contains("\u{2014}"), "plain listener wording: \(text)")
    }
    check(MeetingReviewListen.buttonLabel == "Listen for a command", "the button label")
    check(MeetingReviewListen.Outcome.notACommand.message == "Not a meeting command", "unmatched speech is reported plainly")
    check(MeetingReviewListen.Outcome.act(.confirmDelete).message == nil, "a decision speaks for itself")
}
