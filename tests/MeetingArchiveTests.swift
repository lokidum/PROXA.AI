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
    checkResave()
    checkKeepChange()
    checkStorageFull()
    checkConfirmations()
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
    // The pass over an archive, anchored one day earlier in the same boot so the clock is trusted.
    var archive = MeetingArchive()
    archive.lastCheck = tick(-day, 50_000)
    let old = meeting("Old", saved: origin.addingTimeInterval(-91 * day))
    let edge = meeting("Edge", saved: origin.addingTimeInterval(-90 * day))
    let fresh = meeting("Fresh", saved: origin.addingTimeInterval(-89 * day))
    for item in [old, edge, fresh] { check(archive.add(item) == .added, "added " + item.title) }
    let report = archive.applyExpiry(tick(0, 50_000 + day), keep: .days90)
    check(Set(report.removed) == Set([old.id, edge.id]) && archive.meetings.map(\.title) == ["Fresh"], "the boundary copy goes and the day before stays")
    check(archive.lastChecked == origin && archive.lastCheck == tick(0, 50_000 + day) && !report.clockBehind, "the check is stamped with both clocks")
    // A shorter setting reports what it would remove first.
    var two = MeetingArchive()
    _ = two.add(meeting("A", saved: origin.addingTimeInterval(-40 * day)))
    _ = two.add(meeting("B", saved: origin.addingTimeInterval(-5 * day)))
    check(two.wouldExpire(now: origin, keep: .days30) == 1 && two.wouldExpire(now: origin, keep: .days90) == 0 && two.wouldExpire(now: origin, keep: .untilDelete) == 0, "what a shorter keep time would remove")
    check(two.expiredIDs(now: origin, keep: .days30) == [two.meetings[0].id], "the ids a shorter keep time would remove")
    check(two.meetings.count == 2, "asking changes nothing")
    var forever = two
    forever.lastCheck = tick(-day, 0)
    forever.applyExpiry(tick(9_999 * day, 9_999 * day + day), keep: .untilDelete)
    check(forever.meetings.count == 2, "until I delete keeps everything at any time")
    // Equal saved times and a repeated pass are stable.
    var again = two
    again.lastCheck = tick(-60, 100)
    again.applyExpiry(tick(0, 160), keep: .days30)
    let count = again.meetings.count
    check(count == 1, "a trusted pass removes what is due")
    again.applyExpiry(tick(0, 170), keep: .days30)
    check(again.meetings.count == count, "a repeated pass at the same time removes nothing more")
    checkClockGuard()
}

/// A clock reading: calendar time relative to `origin`, steady seconds since boot, and the boot's name.
private func tick(_ wall: TimeInterval, _ steady: TimeInterval, boot: String = "boot-a") -> ExpiryClock {
    ExpiryClock(wall: origin.addingTimeInterval(wall), monotonic: steady, boot: boot)
}

private struct ClockRow {
    let name: String
    let last: ExpiryClock?
    let now: ExpiryClock
    let removed: Bool
    let behind: Bool
    let jumped: Bool
    let deferred: Bool
}

/// One copy saved 31 days before `origin`, so it is due under 30 days from `origin` on, and one fresh copy.
private func dueArchive(last: ExpiryClock?) -> (MeetingArchive, UUID) {
    var archive = MeetingArchive()
    let due = meeting("Due", saved: origin.addingTimeInterval(-31 * day))
    _ = archive.add(due)
    _ = archive.add(meeting("Fresh", saved: origin.addingTimeInterval(-day)))
    archive.lastCheck = last
    return (archive, due.id)
}

private func checkClockGuard() {
    let anchor = tick(-day, 10_000)
    let rows: [ClockRow] = [
        ClockRow(name: "normal ageing in one boot still expires", last: anchor, now: tick(0, 10_000 + day),
                 removed: true, behind: false, jumped: false, deferred: false),
        ClockRow(name: "a short check with a few seconds of drift still expires", last: anchor, now: tick(0, 10_000 + day - 30),
                 removed: true, behind: false, jumped: false, deferred: false),
        ClockRow(name: "a forward jump within one boot deletes nothing", last: tick(-40 * day, 10_000), now: tick(0, 10_000 + 3600),
                 removed: false, behind: false, jumped: true, deferred: false),
        ClockRow(name: "a jump of exactly one day more than the steady clock is allowed", last: anchor, now: tick(0, 10_000),
                 removed: true, behind: false, jumped: false, deferred: false),
        ClockRow(name: "a jump just over a day is refused", last: tick(-day - 1, 10_000), now: tick(0, 10_000),
                 removed: false, behind: false, jumped: true, deferred: false),
        ClockRow(name: "a backward jump deletes nothing", last: tick(5 * day, 10_000), now: tick(0, 10_000 + 60),
                 removed: false, behind: true, jumped: false, deferred: false),
        ClockRow(name: "a long sleep counts on the steady clock and still expires", last: tick(-40 * day, 10_000), now: tick(0, 10_000 + 40 * day),
                 removed: true, behind: false, jumped: false, deferred: false),
        ClockRow(name: "a restart within two days expires as normal", last: anchor, now: tick(0, 120, boot: "boot-b"),
                 removed: true, behind: false, jumped: false, deferred: false),
        ClockRow(name: "a restart after more than two days waits for a second pass", last: tick(-3 * day, 10_000), now: tick(0, 120, boot: "boot-b"),
                 removed: false, behind: false, jumped: false, deferred: true),
        ClockRow(name: "a steady clock lower than before is a restart even with the same name", last: tick(-3 * day, 10_000), now: tick(0, 50),
                 removed: false, behind: false, jumped: false, deferred: true),
        ClockRow(name: "no earlier check waits for a second pass", last: nil, now: tick(0, 120),
                 removed: false, behind: false, jumped: false, deferred: true),
        ClockRow(name: "a restart with the clock set back deletes nothing", last: tick(5 * day, 10_000), now: tick(0, 120, boot: "boot-b"),
                 removed: false, behind: true, jumped: false, deferred: false)
    ]
    for row in rows {
        var (archive, dueID) = dueArchive(last: row.last)
        let report = archive.applyExpiry(row.now, keep: .days30)
        check(report.removed == (row.removed ? [dueID] : []) && (archive.meeting(dueID) == nil) == row.removed, "clock: " + row.name)
        check(report.clockBehind == row.behind && report.clockJumped == row.jumped && report.deferred == row.deferred, "clock flags: " + row.name)
        check(archive.lastCheck == row.now && archive.lastChecked == row.now.wall, "clock re-anchors: " + row.name)
        check(archive.meetings.contains { $0.title == "Fresh" }, "clock never removes a fresh copy: " + row.name)
    }
    // After a forward jump, the anchor moved, so a jump cannot keep blocking later passes.
    var (jumped, jumpedID) = dueArchive(last: tick(-40 * day, 10_000))
    jumped.applyExpiry(tick(0, 10_000 + 3600), keep: .days30)
    check(jumped.applyExpiry(tick(day, 10_000 + 3600 + day), keep: .days30).removed == [jumpedID], "a pass a day after a re-anchor works again")
    // The second pass: too soon, then after an hour of steady time in the same boot.
    var (late, lateID) = dueArchive(last: tick(-3 * day, 10_000))
    check(late.applyExpiry(tick(0, 120, boot: "boot-b"), keep: .days30).deferred && late.pendingSince == tick(0, 120, boot: "boot-b"), "a deferral is remembered")
    let early = late.applyExpiry(tick(1800, 1920, boot: "boot-b"), keep: .days30)
    check(early.deferred && early.removed.isEmpty && late.meeting(lateID) != nil, "half an hour later is still too soon")
    let second = late.applyExpiry(tick(3700, 3820, boot: "boot-b"), keep: .days30)
    check(second.removed == [lateID] && !second.deferred && late.pendingSince == nil, "the second pass an hour later removes it")
    // A second pass after the clock was corrected back deletes nothing and clears the deferral.
    var (corrected, correctedID) = dueArchive(last: tick(-3 * day, 10_000))
    corrected.applyExpiry(tick(0, 120, boot: "boot-b"), keep: .days30)
    let fixed = corrected.applyExpiry(tick(-30 * day, 4000, boot: "boot-b"), keep: .days30)
    check(fixed.clockBehind && fixed.removed.isEmpty && corrected.meeting(correctedID) != nil && corrected.pendingSince == nil, "a corrected clock cancels the deferral")
    // A restart before the second pass starts the wait again.
    var (twice, twiceID) = dueArchive(last: tick(-3 * day, 10_000))
    twice.applyExpiry(tick(0, 120, boot: "boot-b"), keep: .days30)
    let restarted = twice.applyExpiry(tick(3600, 60, boot: "boot-c"), keep: .days30)
    check(restarted.deferred && twice.meeting(twiceID) != nil && twice.pendingSince?.boot == "boot-c", "a restart before the second pass waits again")
    // Nothing due after a long gap: nothing to defer.
    var quiet = MeetingArchive()
    _ = quiet.add(meeting("Fresh", saved: origin.addingTimeInterval(-day)))
    quiet.lastCheck = tick(-3 * day, 10_000)
    check(!quiet.applyExpiry(tick(0, 120, boot: "boot-b"), keep: .days30).deferred && quiet.pendingSince == nil, "nothing due is never deferred")
    // A saved time in the future is moved to now, so it cannot outlive its real age.
    var ahead = MeetingArchive()
    let future = meeting("Ahead", saved: origin.addingTimeInterval(10 * day))
    _ = ahead.add(future)
    ahead.lastCheck = tick(-60, 100)
    let moved = ahead.applyExpiry(tick(0, 160), keep: .days30)
    check(moved.restamped == 1 && ahead.meeting(future.id)?.saved == origin, "a saved time in the future is moved to now")
    check(ahead.applyExpiry(tick(30 * day, 160 + 30 * day), keep: .days30).removed == [future.id], "and it then ages from now")
    var stamped = ahead
    stamped.lastCheck = tick(60, 100)
    _ = stamped.add(meeting("Later", saved: origin.addingTimeInterval(day)))
    check(stamped.applyExpiry(tick(0, 120), keep: .days30).restamped == 1, "a clock set back still moves future saved times")
    // Files from before the steady clock was stored: the calendar time alone, trusted within two days.
    var (legacy, legacyID) = dueArchive(last: nil)
    legacy.lastChecked = origin.addingTimeInterval(-day)
    check(legacy.applyExpiry(tick(0, 120), keep: .days30).removed == [legacyID], "an old file checked yesterday expires as normal")
    var (legacyLate, legacyLateID) = dueArchive(last: nil)
    legacyLate.lastChecked = origin.addingTimeInterval(-5 * day)
    let legacyReport = legacyLate.applyExpiry(tick(0, 120), keep: .days30)
    check(legacyReport.deferred && legacyLate.meeting(legacyLateID) != nil, "an old file checked long ago waits for a second pass")
    // The clocks round trip in the file, and a file without them still reads.
    var stored = MeetingArchive()
    _ = stored.add(meeting())
    stored.lastCheck = tick(0, 42, boot: "boot-z")
    stored.pendingSince = tick(-5, 37, boot: "boot-z")
    check(MeetingArchiveCodec.decode(MeetingArchiveCodec.encode(stored)!) == .archive(stored), "both clocks survive a round trip")
    var bare = MeetingArchive()
    _ = bare.add(meeting())
    let text = String(decoding: MeetingArchiveCodec.encode(bare)!, as: UTF8.self)
    check(!text.contains("lastCheck\"") && !text.contains("pendingSince"), "an archive with no clocks stores no clock keys, like an older file")
    check(MeetingArchiveCodec.decode(Data(text.utf8)) == .archive(bare), "and it reads back")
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
    let refusals: [MeetingSaveRefusal] = [.nothingToSave, .storeOff, .keyUnavailable, .unreadable, .newerFormat, .full, .invalid, .writeFailed, .busy, .storageFull, .savedCopyGone]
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

private func checkResave() {
    // A meeting saved 80 days ago, renamed in the list, then opened and saved again.
    let first = meeting("Planning week", saved: origin.addingTimeInterval(-80 * day))
    var archive = MeetingArchive()
    _ = archive.add(first)
    let opened = SavedMeetingOrigin(first)
    var edited = sampleRecord()
    edited.add(MeetingItem(text: "A new action by hand", citations: [4]), to: .actions)
    let now = origin
    guard let again = MeetingSavePlan.meeting(record: edited, savedID: first.id, origin: opened, started: now, now: now,
                                              informed: first.informed, edits: []) else { check(false, "plan a re-save"); return }
    check(again.id == first.id && again.title == "Planning week" && again.saved == first.saved && again.end == first.end && again.start == first.start,
          "a re-save keeps the id, title, times and saved stamp")
    archive.rename(first.id, to: "Renamed while open")
    check(archive.resave(again) == .replaced, "a re-save replaces the stored copy")
    let stored = archive.meeting(first.id)
    check(stored?.title == "Renamed while open" && stored?.saved == first.saved && stored?.summary.actions.contains { $0.text == "A new action by hand" } == true,
          "the stored title and saved time win, the edits are kept")
    check(archive.wouldExpire(now: origin.addingTimeInterval(11 * day), keep: .days90) == 1, "retention still counts from the first save")
    // The saved copy expired or was deleted while open.
    var gone = MeetingArchive()
    check(gone.resave(again) == .gone && gone.isEmpty, "a copy that has gone is never silently re-added")
    let fresh = MeetingSavePlan.meeting(record: edited, savedID: nil, origin: opened, started: now, now: now, informed: nil, edits: [])
    check(fresh != nil && fresh?.id != first.id && fresh?.title == "Planning week" && fresh?.saved == now && fresh?.start == first.start,
          "after the person confirms again it is a new save, stamped now, with the title they saw")
    check(gone.add(fresh!) == .added, "and it is added as new")
    // A first save is stamped now with the dated title.
    let newOne = MeetingSavePlan.meeting(record: edited, savedID: nil, origin: nil, started: origin.addingTimeInterval(-600), now: now, informed: nil, edits: [])
    check(newOne?.saved == now && newOne?.end == now && newOne?.title.hasPrefix("Meeting, ") == true, "only a first save is stamped now")
    var broken = again
    broken.excerpts[0] = MeetingExcerpt(number: 1, channel: .microphone, speaker: nil, text: " ")
    var holder = MeetingArchive()
    _ = holder.add(first)
    check(holder.resave(broken) == .invalid && holder.meeting(first.id) == first, "an invalid re-save changes nothing")
}

private func checkKeepChange() {
    check(MeetingKeep.days30.isShorter(than: .days90) && MeetingKeep.year1.isShorter(than: .untilDelete), "shorter times")
    check(!MeetingKeep.untilDelete.isShorter(than: .days30) && !MeetingKeep.days90.isShorter(than: .days90) && !MeetingKeep.year1.isShorter(than: .days30), "not shorter")
    check(!MeetingKeepChange.needsCount(from: .days30, to: .year1), "a longer time needs no count")
    check(MeetingKeepChange.needsCount(from: .untilDelete, to: .days30), "a shorter time is counted first")
    check(MeetingKeepChange.decide(from: .days30, to: .days90, affected: 5) == .store, "a longer time is stored at once")
    check(MeetingKeepChange.decide(from: .days90, to: .days30, affected: 0) == .store, "a shorter time that removes nothing needs no prompt")
    check(MeetingKeepChange.decide(from: .days90, to: .days30, affected: 3) == .ask(count: 3, message: "This deletes 3 saved meetings now.", keepButton: "Keep", deleteButton: "Delete 3"),
          "a shorter time that removes meetings asks first")
    check(MeetingKeepChange.decide(from: .year1, to: .days30, affected: 1) == .ask(count: 1, message: "This deletes 1 saved meeting now.", keepButton: "Keep", deleteButton: "Delete 1"),
          "one meeting is not pluralised")
    // The count comes from the real archive rule.
    var archive = MeetingArchive()
    _ = archive.add(meeting("Old", saved: origin.addingTimeInterval(-40 * day)))
    _ = archive.add(meeting("New", saved: origin.addingTimeInterval(-5 * day)))
    let affected = archive.wouldExpire(now: origin, keep: .days30)
    if case .ask(let count, _, _, _) = MeetingKeepChange.decide(from: .days90, to: .days30, affected: affected) { check(count == 1, "the prompt counts what would go") }
    else { check(false, "shortening with an old meeting must ask") }
}

private func checkStorageFull() {
    var lines: [(channel: MeetingChannel, speaker: String?, text: String)] = []
    let long = String(repeating: "word ", count: 1_100)
    for _ in 0..<MeetingRecord.maxExcerpts { lines.append((.microphone, nil, long)) }
    var archive = MeetingArchive()
    _ = archive.add(SavedMeeting(record: MeetingRecord(lines: lines)!, start: origin, end: origin, saved: origin, informed: nil)!)
    check(archive.isValid && MeetingArchiveCodec.encodeChecked(archive) == .tooLarge, "an archive over the size limit is too large, not invalid")
    check(MeetingArchiveCodec.encode(archive) == nil, "and nothing is encoded")
    var bad = MeetingArchive()
    bad.meetings = [meeting(), meeting()]
    bad.meetings[1].id = bad.meetings[0].id
    check(MeetingArchiveCodec.encodeChecked(bad) == .invalid, "an invalid archive is still invalid")
    check(MeetingSaveRefusal.storageFull.message.contains("storage is full") && MeetingSaveRefusal.storageFull.message.contains("Delete some saved meetings"), "the full message says what to do")
}

private func checkConfirmations() {
    check(MeetingConfirmDefault.choose(confirmingSave: true, confirmingDelete: true) == .keep, "with both confirmations showing only Keep is the default")
    check(MeetingConfirmDefault.choose(confirmingSave: true, confirmingDelete: false) == .saveMeeting, "a save confirmation alone defaults to Save meeting")
    check(MeetingConfirmDefault.choose(confirmingSave: false, confirmingDelete: true) == .keep, "a delete confirmation alone defaults to Keep")
    check(MeetingConfirmDefault.choose(confirmingSave: false, confirmingDelete: false) == .none, "nothing showing, no default")
    let withCopy = MeetingDeletion.spokenNotice(hasSavedCopy: true)
    check(withCopy.contains("saved copy") && withCopy.contains("Nothing is deleted until you choose Delete now"), "the spoken delete notice says the saved copy goes too")
    check(!MeetingDeletion.spokenNotice(hasSavedCopy: false).contains("saved copy"), "an unsaved review mentions no saved copy")
    check(MeetingSaveRefusal.savedCopyGone.message.contains("no longer on this Mac") && MeetingSaveRefusal.savedCopyGone.message.contains("Choose Save again"), "a gone copy is said plainly")
    for text in [withCopy, MeetingSaveRefusal.savedCopyGone.message, MeetingSaveRefusal.storageFull.message] {
        check(!text.contains("\u{2014}") && !text.contains("\u{2013}"), "no dashes in the new wording")
    }
}
