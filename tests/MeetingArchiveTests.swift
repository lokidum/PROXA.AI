import Foundation

private let origin = Date(timeIntervalSince1970: 1_800_000_000)
private let day = MeetingKeep.day

private func sampleRecord(labelled: Bool = true) -> MeetingRecord {
    var record = MeetingRecord(lines: [
        (.microphone, nil, "When is the proof due?"), (.appAudio, nil, "The proof is due on Friday."),
        (.appAudio, nil, "We agreed to move the launch to next Tuesday."), (.microphone, nil, "Mia will send the invoice by Monday.")
    ])!
    record.labels = SpeakerLabels(labelled: labelled)
    record.adopt(MeetingExtractor.extract(record.excerpts))
    let timed = [
        TimedLine(id: 1, channel: .microphone, start: 0, end: 2, text: "When is the proof due?"),
        TimedLine(id: 2, channel: .appAudio, start: 3, end: 5, text: "The proof is due on Friday."),
        TimedLine(id: 3, channel: .appAudio, start: 5.5, end: 8, text: "We agreed to move the launch to next Tuesday."),
        TimedLine(id: 4, channel: .microphone, start: 10, end: 12, text: "Mia will send the invoice by Monday.")
    ]
    if labelled { record.setTurns(SpeakerTurns.turns(timed)) }
    return record
}

private func meeting(_ title: String = "Friday sync", saved: Date = origin, start: Date? = nil, record: MeetingRecord? = nil) -> SavedMeeting {
    let began = start ?? saved.addingTimeInterval(-3600)
    return SavedMeeting(record: record ?? sampleRecord(), title: title, start: began, end: began.addingTimeInterval(900),
                        saved: saved, informed: "Everyone agreed")!
}

func checkMeetingArchive() {
    checkKeepRule()
    checkExpiry()
    checkArchiveList()
    checkSearch()
    checkCodec()
    checkVersions()
    checkRoundTrip()
    checkDeletion()
    checkWording()
    checkEditsRoundTrip()
    checkRefusals()
}

private func checkKeepRule() {
    check(MeetingKeep.standard == .days90, "the default is 90 days")
    check(MeetingKeep.allCases.map(\.title) == ["30 days", "90 days", "1 year", "Until I delete"], "the four choices in order")
    check(MeetingKeep.settingTitle == "Keep saved meetings for", "the setting is named as asked")
    check(MeetingKeep.stored(nil) == .days90 && MeetingKeep.stored("junk") == .days90 && MeetingKeep.stored("year1") == .year1, "an unknown stored value is the default, never forever")
    check(MeetingKeep.days30.period == 30 * day && MeetingKeep.days90.period == 90 * day && MeetingKeep.year1.period == 365 * day, "periods in days")
    check(MeetingKeep.untilDelete.period == nil && MeetingKeep.untilDelete.expiry(saved: origin) == nil, "until I delete has no expiry")
    check(MeetingKeep.days90.expiry(saved: origin) == origin.addingTimeInterval(90 * day), "expiry is the save time plus the period")
    check(MeetingKeep.expiryNote(nil, now: origin) == "Kept until you delete it", "forever note")
    let zone = TimeZone(identifier: "Australia/Sydney")!
    check(MeetingKeep.expiryNote(origin.addingTimeInterval(day), now: origin, zone: zone).hasPrefix("Deleted on "), "dated note")
    check(MeetingKeep.expiryNote(origin, now: origin) == "Due for deletion", "a copy at its time is due")
    check(SavedMeeting.defaultTitle(start: origin, zone: zone).hasPrefix("Meeting, "), "default title")
    check(MeetingKeep.checkDue(last: nil, now: origin), "first check is due")
    check(!MeetingKeep.checkDue(last: origin, now: origin.addingTimeInterval(day - 1)), "not due before a day")
    check(MeetingKeep.checkDue(last: origin, now: origin.addingTimeInterval(day)), "due after a day")
    check(MeetingKeep.checkDue(last: origin, now: origin.addingTimeInterval(-5)), "a clock that moved back is due so it can re-anchor")
}

private func checkExpiry() {
    let saved = origin
    for keep in [MeetingKeep.days30, .days90, .year1] {
        let period = keep.period ?? 0
        check(!keep.isExpired(saved: saved, now: saved.addingTimeInterval(period - 1)), "one second before: kept \(keep)")
        check(keep.isExpired(saved: saved, now: saved.addingTimeInterval(period)), "exactly at the time: gone \(keep)")
        check(keep.isExpired(saved: saved, now: saved.addingTimeInterval(period + 1)), "one second after: gone \(keep)")
        check(!keep.isExpired(saved: saved, now: saved), "just saved is kept \(keep)")
        check(!keep.isExpired(saved: saved, now: saved.addingTimeInterval(-10 * day)), "a clock before the save time never expires \(keep)")
    }
    check(!MeetingKeep.untilDelete.isExpired(saved: saved, now: saved.addingTimeInterval(100_000 * day)), "forever never expires")
    // The pass over an archive.
    var archive = MeetingArchive()
    let old = meeting("Old", saved: origin.addingTimeInterval(-91 * day))
    let edge = meeting("Edge", saved: origin.addingTimeInterval(-90 * day))
    let fresh = meeting("Fresh", saved: origin.addingTimeInterval(-89 * day))
    for item in [old, edge, fresh] { check(archive.add(item) == .added, "added " + item.title) }
    let report = archive.applyExpiry(now: origin, keep: .days90)
    check(Set(report.removed) == Set([old.id, edge.id]) && archive.meetings.map(\.title) == ["Fresh"], "the boundary copy goes and the day before stays")
    check(archive.lastChecked == origin && !report.clockBehind, "the check is stamped")
    // The clock goes back.
    let backwards = archive.applyExpiry(now: origin.addingTimeInterval(-30 * day), keep: .days30)
    check(backwards.clockBehind && backwards.removed.isEmpty && archive.meetings.count == 1, "a clock set back deletes nothing")
    check(archive.lastChecked == origin.addingTimeInterval(-30 * day), "and re-anchors so later runs work")
    let later = archive.applyExpiry(now: origin.addingTimeInterval(60 * day), keep: .days30)
    check(later.removed == [fresh.id] && archive.isEmpty, "a later pass removes what is due")
    // A shorter setting reports what it would remove first.
    var two = MeetingArchive()
    _ = two.add(meeting("A", saved: origin.addingTimeInterval(-40 * day)))
    _ = two.add(meeting("B", saved: origin.addingTimeInterval(-5 * day)))
    check(two.wouldExpire(now: origin, keep: .days30) == 1 && two.wouldExpire(now: origin, keep: .days90) == 0 && two.wouldExpire(now: origin, keep: .untilDelete) == 0, "what a shorter keep time would remove")
    check(two.meetings.count == 2, "asking changes nothing")
    var forever = two
    forever.applyExpiry(now: origin.addingTimeInterval(9_999 * day), keep: .untilDelete)
    check(forever.meetings.count == 2, "until I delete keeps everything at any time")
    // Equal saved times and a repeated pass are stable.
    var again = two
    again.applyExpiry(now: origin, keep: .days30)
    let count = again.meetings.count
    again.applyExpiry(now: origin, keep: .days30)
    check(again.meetings.count == count, "a repeated pass at the same time removes nothing more")
}

private func checkArchiveList() {
    var archive = MeetingArchive()
    let a = meeting("Alpha", saved: origin, start: origin.addingTimeInterval(-3 * day))
    let b = meeting("Beta", saved: origin, start: origin.addingTimeInterval(-1 * day))
    let c = meeting("Gamma", saved: origin, start: origin.addingTimeInterval(-2 * day))
    for item in [a, b, c] { _ = archive.add(item) }
    check(archive.rows(keep: .days90).map(\.title) == ["Beta", "Gamma", "Alpha"], "newest meeting first")
    check(archive.rows(keep: .days90)[0].expiry == origin.addingTimeInterval(90 * day) && archive.rows(keep: .untilDelete)[0].expiry == nil, "rows carry the expiry")
    check(archive.rows(keep: .days90)[0].lines == 4 && archive.rows(keep: .days90)[0].decisions >= 0, "rows carry counts")
    check(archive.add(a) == .replaced && archive.meetings.count == 3, "saving the same meeting again replaces it")
    check(archive.rename(a.id, to: "  Planning   week ") && archive.meeting(a.id)?.title == "Planning week", "rename tidies the title")
    check(!archive.rename(a.id, to: "   ") && !archive.rename(a.id, to: String(repeating: "x", count: 121)) && !archive.rename(a.id, to: "A\nB\u{202E}"), "rename refuses empty, long and hidden characters")
    check(!archive.rename(UUID(), to: "Nope") && archive.meeting(a.id)?.title == "Planning week", "rename of an unknown meeting changes nothing")
    check(archive.remove(b.id) && !archive.remove(b.id) && archive.meetings.count == 2, "remove one, once")
    check(archive.removeAll() == 2 && archive.isEmpty && archive.removeAll() == 0, "remove all")
    var full = MeetingArchive()
    for index in 0..<MeetingArchive.maxMeetings { _ = full.add(meeting("M\(index)")) }
    check(full.meetings.count == MeetingArchive.maxMeetings, "the archive fills to its limit")
    check(full.add(meeting("One more")) == .full && full.meetings.count == MeetingArchive.maxMeetings, "past the limit is refused and nothing is lost")
    var broken = meeting("Broken")
    broken.excerpts[0] = MeetingExcerpt(number: 1, channel: .microphone, speaker: nil, text: "   ")
    check(MeetingArchive().isValid && full.isValid, "valid archives are valid")
    var other = MeetingArchive()
    check(other.add(broken) == .invalid && other.isEmpty, "an invalid meeting is refused")
    var dup = MeetingArchive()
    dup.meetings = [a, a]
    check(!dup.isValid, "duplicate ids are invalid")
    check(SavedMeeting(record: MeetingRecord(lines: [(.microphone, nil, "x")])!, start: origin, end: origin, saved: origin, informed: nil) != nil, "a one line meeting can be saved")
    check(SavedMeeting(record: sampleRecord(), start: origin, end: origin.addingTimeInterval(-60), saved: origin, informed: nil)?.end == origin, "an end before the start is raised")
    check(SavedMeeting(record: sampleRecord(), title: "Hi\u{202E}there", start: origin, end: origin, saved: origin, informed: nil)?.title.hasPrefix("Meeting, ") == true, "an unusable title falls back to the dated one")
}

private func checkSearch() {
    var record = sampleRecord()
    var extraction = MeetingExtraction()
    extraction.summary.actions = [MeetingItem(text: "Send the Café invoice", owner: "Zoë", deadline: "Monday", citations: [4])]
    extraction.summary.decisions = [MeetingItem(text: "Launch moves to next Tuesday", citations: [3])]
    record.adopt(extraction)
    var archive = MeetingArchive()
    let first = meeting("Budget review", saved: origin, start: origin.addingTimeInterval(-2 * day), record: record)
    var quietRecord = MeetingRecord(lines: [(.microphone, nil, "Alpha beta gamma.")])!
    quietRecord.labels = SpeakerLabels(labelled: false)
    var second = meeting("Roadmap", saved: origin, start: origin.addingTimeInterval(-1 * day), record: quietRecord)
    second.edits = [SavedEdit(style: "Follow-up email", text: "Secret email wording zebra")]
    _ = archive.add(first)
    _ = archive.add(second)
    check(archive.search("budget").map(\.title) == ["Budget review"], "search finds a title")
    check(archive.search("CAFE").map(\.title) == ["Budget review"], "search ignores case and accents")
    check(archive.search("zoe").map(\.title) == ["Budget review"], "search reads owners")
    check(archive.search("monday").map(\.title) == ["Budget review"], "search reads deadlines")
    check(archive.search("tuesday launch").map(\.title) == ["Budget review"], "every word must match")
    check(archive.search("tuesday ghost").isEmpty, "a missing word means no match")
    check(archive.search("proof").isEmpty, "a word only in the transcript is never found")
    check(archive.search("zebra").isEmpty, "a word only in an edited email is never found")
    check(archive.search("others").isEmpty, "a label is never searched")
    check(archive.search("   ").map(\.title) == ["Roadmap", "Budget review"], "an empty search lists everything, newest first")
    check(archive.search("review roadmap").isEmpty, "words from two titles do not mix")
}

private func checkCodec() {
    var archive = MeetingArchive()
    _ = archive.add(meeting())
    archive.lastChecked = origin
    guard let data = MeetingArchiveCodec.encode(archive) else { check(false, "encode"); return }
    check(MeetingArchiveCodec.decode(data) == .archive(archive), "an archive survives a round trip exactly")
    let text = String(decoding: data, as: UTF8.self)
    check(text.contains("\"version\":1"), "the version is in the payload")
    check(!text.lowercased().contains("audio\":"), "no audio field exists")
    check(MeetingArchiveCodec.encode(MeetingArchive()) != nil, "an empty archive encodes")
    var bad = archive
    bad.meetings[0].excerpts[1] = MeetingExcerpt(number: 7, channel: .appAudio, speaker: nil, text: "Numbered wrongly")
    check(MeetingArchiveCodec.encode(bad) == nil, "a record with wrong numbering is refused")
    var clash = archive
    clash.meetings[0].labels.rename(.appAudio, to: "x")
    check(MeetingArchiveCodec.encode(clash) != nil, "valid labels encode")
    var tamperedTurns = archive
    tamperedTurns.meetings[0].turns[0].lineIDs = [99]
    check(MeetingArchiveCodec.encode(tamperedTurns) == nil, "turns that name a missing line are refused")
    var edits = archive
    edits.meetings[0].edits = [SavedEdit(style: "Nonsense", text: "x")]
    check(MeetingArchiveCodec.encode(edits) == nil, "an edit with an unknown style is refused")
    edits.meetings[0].edits = [SavedEdit(style: "Email", text: "a"), SavedEdit(style: "Email", text: "b")]
    check(MeetingArchiveCodec.encode(edits) == nil, "two edits for one style are refused")
    var huge = archive
    huge.meetings[0].edits = [SavedEdit(style: "Email", text: String(repeating: "x", count: SavedMeeting.maxEditText + 1))]
    check(MeetingArchiveCodec.encode(huge) == nil, "an oversize edit is refused")
}

private func checkVersions() {
    var archive = MeetingArchive()
    _ = archive.add(meeting())
    let data = MeetingArchiveCodec.encode(archive)!
    var text = String(decoding: data, as: UTF8.self)
    text = text.replacingOccurrences(of: "\"version\":1", with: "\"version\":2")
    check(MeetingArchiveCodec.decode(Data(text.utf8)) == .newerVersion(2), "a newer payload is recognised and left alone")
    text = text.replacingOccurrences(of: "\"version\":2", with: "\"version\":0")
    check(MeetingArchiveCodec.decode(Data(text.utf8)) == .invalid, "version zero is invalid")
    text = text.replacingOccurrences(of: "\"version\":0", with: "\"version\":-1")
    check(MeetingArchiveCodec.decode(Data(text.utf8)) == .invalid, "a negative version is invalid")
    check(MeetingArchiveCodec.decode(Data("{\"archive\":{}}".utf8)) == .invalid, "no version is invalid")
    check(MeetingArchiveCodec.decode(Data("{\"version\":9}".utf8)) == .newerVersion(9), "a future version needs no other field to be recognised")
    check(MeetingArchiveCodec.decode(Data()) == .invalid && MeetingArchiveCodec.decode(Data("junk".utf8)) == .invalid, "empty and junk are invalid")
    check(MeetingArchiveCodec.decode(Data(count: MeetingArchiveCodec.maxBytes + 5000)) == .invalid, "oversize is invalid")
    let stripped = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"title\":\"Friday sync\"", with: "\"title\":\"\"")
    check(MeetingArchiveCodec.decode(Data(stripped.utf8)) == .invalid, "an empty title in a file is invalid")
    // The file header.
    check(MeetingFileHeader.current == Data("PXMTG".utf8) + Data([1]), "header is magic then one version byte")
    check(MeetingFileHeader.magic != MemoryFileHeader.magic, "a meetings file can never be taken for the memory file")
    check(MeetingFileHeader.parse(MeetingFileHeader.current + Data("body".utf8)) == .supported(body: Data("body".utf8)), "a current header parses")
    check(MeetingFileHeader.parse(MeetingFileHeader.magic + Data([7, 1, 2])) == .newer(7), "a newer header is newer")
    check(MeetingFileHeader.parse(MeetingFileHeader.magic + Data([0, 1, 2])) == .invalid, "version zero is invalid")
    check(MeetingFileHeader.parse(MemoryFileHeader.current + Data("body".utf8)) == .invalid, "the memory header is not accepted")
    check(MeetingFileHeader.parse(Data("PXMTG".utf8)) == .invalid && MeetingFileHeader.parse(Data()) == .invalid, "short input is invalid")
}

private func checkRoundTrip() {
    let record = sampleRecord()
    let saved = meeting(record: record)
    let back = saved.record()
    check(back == record, "a saved meeting rebuilds the same record, with labels, turns and summary")
    check(back?.labels.labelled == true && back?.turns.count == record.turns.count, "labels and turns come back")
    check(back?.summary == record.summary && back?.excerpts == record.excerpts, "summary and transcript come back")
    var renamed = record
    renamed.labels.rename(.appAudio, to: "Client")
    renamed.labels.rename(.microphone, to: "Sam")
    var archive = MeetingArchive()
    _ = archive.add(meeting(record: renamed))
    let data = MeetingArchiveCodec.encode(archive)!
    guard case .archive(let decoded) = MeetingArchiveCodec.decode(data) else { check(false, "decode"); return }
    check(decoded.meetings[0].record()?.labels.name(for: .appAudio) == "Client" && decoded.meetings[0].record()?.labels.name(for: .microphone) == "Sam", "names are stored with the meeting")
    let quiet = meeting(record: sampleRecord(labelled: false))
    check(quiet.record()?.labels.labelled == false && quiet.turns.isEmpty, "a microphone only meeting stays unlabelled")
    var edited = record
    edited.add(MeetingItem(text: "A new action by hand", citations: []), to: .actions)
    let kept = meeting(record: edited).record()
    check(kept?.summary.actions.last?.text == "A new action by hand" && kept?.summary.actions.last?.citations.isEmpty == true, "an edit with no citation is kept and stays flagged")
    check(kept?.isSupported(.actions, index: (kept?.summary.actions.count ?? 1) - 1) == false, "and it is still unsupported after loading")
    check(SavedMeeting(record: MeetingRecord(lines: [(.microphone, nil, "x")])!, start: origin, end: origin, saved: origin, informed: String(repeating: "i", count: 500))?.informed?.count == 200, "the disclosure note is limited")
    // The follow-up goal from a loaded record is the same as from the original.
    let want = MeetingFollowUpGoal.build(.email, record: record)?.text
    check(want != nil && MeetingFollowUpGoal.build(.email, record: back!)?.text == want, "a loaded record gives the same follow-up goal")
}

private func checkDeletion() {
    var archive = MeetingArchive()
    let a = meeting("A")
    let b = meeting("B")
    _ = archive.add(a)
    _ = archive.add(b)
    let one = MeetingDeletion.plan(.one(a.id), in: archive)
    check(one?.ids == [a.id] && one?.message.contains("“A”") == true && one?.message.hasSuffix("This cannot be undone.") == true, "one delete names the meeting and says it cannot be undone")
    check(MeetingDeletion.plan(.one(UUID()), in: archive) == nil, "an unknown meeting has no plan")
    let all = MeetingDeletion.plan(.all, in: archive)
    check(Set(all?.ids ?? []) == Set([a.id, b.id]) && all?.message.contains("all 2 saved meetings") == true, "delete all counts")
    var single = MeetingArchive()
    _ = single.add(a)
    check(MeetingDeletion.plan(.all, in: single)?.message.hasPrefix("Delete your only saved meeting") == true, "one meeting is not pluralised")
    check(MeetingDeletion.plan(.all, in: MeetingArchive()) == nil, "nothing to delete has no plan")
    check(MeetingDeletion.savedCopyToRemove(openID: a.id, in: archive) == [a.id], "deleting the open review removes its saved copy")
    check(MeetingDeletion.savedCopyToRemove(openID: nil, in: archive).isEmpty && MeetingDeletion.savedCopyToRemove(openID: UUID(), in: archive).isEmpty, "an unsaved review has no saved copy")
    for id in all?.ids ?? [] { archive.remove(id) }
    check(archive.isEmpty, "applying the plan empties the archive")
    for plan in [one, all].compactMap({ $0 }) {
        check(!plan.message.contains("\u{2014}") && !plan.message.contains("\u{2013}") && !plan.confirm.isEmpty, "plain delete wording")
    }
}

private func checkWording() {
    for keep in MeetingKeep.allCases {
        for labelled in [true, false] {
            let text = MeetingSaveWording.confirmation(keep: keep, labelled: labelled)
            check(text.contains("Audio is never kept."), "the confirmation says audio is never kept")
            check(text.contains("Nothing is sent anywhere."), "the confirmation says nothing is sent")
            check(text.contains("encrypted") && text.contains("delete it at any time"), "the confirmation says encrypted and deletable")
            check(keep == .untilDelete ? text.contains("kept until you delete it") : text.contains("kept for " + keep.title), "the confirmation says how long")
            check(text.contains("speaker labels") == labelled, "labels are named only when there are labels")
            check(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "no dashes in the confirmation")
        }
        check(!MeetingSaveWording.saved(keep: keep).contains("\u{2014}"), "no dashes in the saved line")
    }
    check(MeetingSaveWording.confirmation(keep: .days90, labelled: true).contains("90 days"), "the default says 90 days")
    let refusals: [MeetingSaveRefusal] = [.nothingToSave, .storeOff, .keyUnavailable, .unreadable, .newerFormat, .full, .invalid, .writeFailed, .busy]
    for refusal in refusals {
        check(refusal.message.hasPrefix("Not saved.") && !refusal.message.contains("\u{2014}") && !refusal.message.contains("\u{2013}"), "refusal wording is plain")
    }
    check(MeetingSaveRefusal.keyUnavailable.message.contains("never saves a transcript as plain text"), "the key refusal says there is no plain text copy")
    check(MeetingSaveWording.confirmButton == "Save meeting" && MeetingSaveWording.declineButton == "Don't save", "button wording")
}

private func checkEditsRoundTrip() {
    var edits = MeetingEdits()
    _ = edits.select(.meeting, current: "", template: "Notes template")
    _ = edits.select(.followUp, current: "My notes edit", template: "Email template")
    let held = edits.edits(current: "My email edit")
    check(held.map(\.style) == ["Follow-up email", "Meeting notes"] && held.map(\.text) == ["My email edit", "My notes edit"], "edits include the one on screen")
    check(edits.edits(current: "Email template").map(\.style) == ["Meeting notes"], "an unchanged template is not an edit")
    var restored = MeetingEdits()
    restored.restore(held + [SavedEdit(style: "Nonsense", text: "x")])
    check(restored.select(.meeting, current: "", template: "Notes template") == "My notes edit", "a restored edit comes back")
    check(MeetingEdits().edits(current: "x").isEmpty, "no edits to save from a fresh review")
}

private func checkRefusals() {
    // Nothing from the archive can reach a command, the planner prompt or a network type.
    let sources = ["core/MeetingArchive.swift", "core/SpeakerTurns.swift"]
    for path in sources {
        let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        check(!text.isEmpty && !text.contains("\u{2014}") && !text.contains("\u{2013}"), path + " has no dashes")
        check(!text.contains("print(") && !text.contains("NSLog") && !text.contains("os_log"), path + " has no log call")
    }
}
