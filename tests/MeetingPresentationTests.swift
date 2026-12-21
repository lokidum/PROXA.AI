import Foundation

func checkMeetingPresentation() {
    checkMeetingTranscriptLines()
    checkMeetingRecordBlocks()
    checkMeetingMicRoutingTable()
}

private func checkMeetingTranscriptLines() {
    var channels = MeetingChannels()
    _ = channels.update("We agreed on Friday. Mia will send it.", from: .mic)
    let joined = channels.update("What happens on Friday?", from: .call)
    let tags = channels.channelsInOrder
    check(tags == [.microphone, .microphone, .appAudio], "channels in order")
    let lines = MeetingTranscript.lines(joined, tags: tags)
    check(lines.count == 3 && lines[2].channel == .appAudio && lines[0].channel == .microphone, "tagged lines keep their input")
    check(lines.map(\.text) == MeetingEvidence.lines(joined), "numbering matches the Source split")
    // A mismatch or no tags never invents another speaker.
    let short = MeetingTranscript.lines(joined, tags: [.appAudio])
    check(short.allSatisfy { $0.channel == .microphone }, "mismatched tags fall back to the microphone")
    check(MeetingTranscript.lines(joined, tags: nil).allSatisfy { $0.channel == .microphone && $0.speaker == nil }, "no tags")
    check(MeetingTranscript.excerpts("", tags: nil).isEmpty, "empty text has no excerpts")
    check(MeetingTranscript.excerpts(joined, tags: tags).map(\.number) == [1, 2, 3], "excerpt numbers run from 1")
    // Live help from the numbered lines, as the panel buttons call it.
    let asked = MeetingHelp.lastQuestion(MeetingTranscript.excerpts(joined, tags: tags))
    check(asked.citations == [3] && !asked.speakAloud, "help cites line 3 and is never spoken")
}

private func checkMeetingRecordBlocks() {
    var lines: [(channel: MeetingChannel, speaker: String?, text: String)] = []
    lines.append((.appAudio, nil, "When is the proof due?"))
    lines.append((.microphone, nil, "Mia will send the invoice by Monday."))
    lines.append((.microphone, nil, "Sam will book the room."))
    lines.append((.microphone, nil, "We agreed to move the launch to next Tuesday."))
    lines.append((.microphone, nil, "Correction, not Mia, Jo will send the invoice."))
    guard var record = MeetingRecord(lines: lines) else { check(false, "record builds"); return }
    let extraction = MeetingExtractor.extract(record.excerpts)
    record.adopt(extraction)
    record.add(MeetingItem(text: "Invented item", citations: []), to: .actions)
    record.add(MeetingItem(text: "Points nowhere", citations: [99]), to: .decisions)
    let blocks = MeetingRecordPresentation.blocks(record, extraction: extraction)
    check(blocks.map(\.title) == ["Decisions", "Actions", "Open questions", "Needs review", "Withdrawn"], "block order")
    let actions = blocks[1].rows
    check(actions.contains { $0.text == "Invented item" && $0.flag == MeetingRecordPresentation.unsupportedFlag && $0.numbers == "No line cited" },
          "an unsupported item is shown and flagged")
    let decisions = blocks[0].rows
    check(decisions.contains { $0.text == "Points nowhere" && ($0.flag ?? "").contains("99") }, "a missing line is flagged")
    check(decisions.contains { $0.text.contains("launch") && $0.flag == nil && $0.numbers.hasPrefix("Line") }, "a supported decision cites its line")
    check(actions.contains { ($0.detail).contains("Owner:") }, "an owner is shown with its action")
    let counted = record.summary.decisions.count + record.summary.actions.count
    check(blocks[0].rows.count + blocks[1].rows.count == counted, "nothing is dropped from decisions or actions")
    check(blocks[2].rows.contains { $0.text == "When is the proof due?" && $0.numbers == "Line 1" }, "open question cites its line")
    check(!extraction.withdrawn.isEmpty && blocks[4].rows.count == extraction.withdrawn.count, "withdrawn lines are listed")
    check(blocks[4].rows.allSatisfy { $0.detail.hasPrefix("Withdrawn or replaced by line") }, "withdrawn wording")
    // An unconfirmed owner carries the mark in the display, as in the export.
    var single = MeetingRecord(lines: [(.microphone, nil, "Paris will send the pack.")])!
    single.add(MeetingItem(text: "Paris will send the pack.", owner: "Paris", ownerConfirmed: false, deadline: "Friday", citations: [1]), to: .actions)
    let rows = MeetingRecordPresentation.blocks(single, extraction: MeetingExtraction())[1].rows
    check(rows.first?.detail == "Owner: Paris (unconfirmed). Deadline: Friday", "unconfirmed owner and deadline wording")
    check(MeetingRecordPresentation.note(MeetingExtraction()) == nil, "no note when nothing needs review")
    var flagged = MeetingExtraction()
    flagged.needsReview = true
    flagged.disputed = [2, 5]
    check((MeetingRecordPresentation.note(flagged) ?? "").contains("2, 5"), "note names disputed lines")
    var words: [String] = [MeetingRecordPresentation.unsupportedFlag, MeetingMicRouting.confirmationNotice]
    words.append(contentsOf: blocks.map(\.title))
    words.append(contentsOf: blocks.map(\.emptyNote))
    words.append(MeetingRecordPresentation.note(flagged) ?? "")
    check(!words.contains { $0.contains("\u{2013}") || $0.contains("\u{2014}") }, "no en or em dashes in meeting wording")
}

private func checkMeetingMicRoutingTable() {
    var rows: [(String, MeetingRoute?, String)] = []
    rows.append(("Proxa stop", .stop, "stop"))
    rows.append(("Proxa, summarise so far", .liveHelp, "summary help"))
    rows.append(("We met. Proxa, what did they just ask", .liveHelp, "latest sentence only"))
    rows.append(("Proxa, open Mail", .needsOnScreenConfirmation, "a goal needs the screen"))
    rows.append(("Proxa, open Mail. And more.", nil, "an earlier request is not routed again"))
    rows.append(("Proxa confirm open", nil, "confirmation is not wired"))
    rows.append(("Proxa confirm delete", nil, "delete confirmation is not wired"))
    rows.append(("Proxa, delete this meeting", nil, "delete is not wired"))
    rows.append(("Proxy settings need updating by Friday.", nil, "an alias is only captions"))
    rows.append(("The proof is due Friday.", nil, "plain speech is captions"))
    rows.append(("", nil, "empty"))
    for (text, expected, name) in rows {
        check(MeetingMicRouting.route(text)?.route == expected, "mic routing: " + name)
    }
    check(MeetingMicRouting.route("Proxa, summarise so far")?.sentence == "Proxa, summarise so far", "routes the sentence")
    // Never an agent goal, a confirmation or a delete, whatever is heard.
    for text in ["Proxa, open Mail", "Proxa confirm open", "Proxa confirm delete", "Proxa, delete this meeting", "Proxa, search for dogs"] {
        let route = MeetingMicRouting.route(text)?.route
        check(route != .agentGoal && route != .confirmation && route != .delete, "never wired to the agent: " + text)
    }
}
