import Foundation

private func mic(_ id: Int, _ start: Double, _ end: Double, _ text: String) -> TimedLine {
    TimedLine(id: id, channel: .microphone, start: start, end: end, text: text)
}

private func app(_ id: Int, _ start: Double, _ end: Double, _ text: String) -> TimedLine {
    TimedLine(id: id, channel: .appAudio, start: start, end: end, text: text)
}

/// "Y" is You, "O" is Others, a star marks a turn that overlapped the other side. Turns are joined with a bar.
private func shape(_ turns: [SpeakerTurn]) -> String {
    var parts: [String] = []
    for turn in turns {
        let who = turn.speaker == .microphone ? "Y" : "O"
        parts.append(who + (turn.overlapped ? "*" : "") + ":" + turn.text)
    }
    return parts.joined(separator: " | ")
}

private struct Row {
    let name: String
    let lines: [TimedLine]
    let want: String
    var options = SpeakerTurnOptions.standard
}

func checkSpeakerTurns() {
    checkMergeTable()
    checkMergeDetails()
    checkChannelsTimeline()
    checkLabels()
    checkLabelledPresentation()
    checkOthersNeverCommands()
    checkSpeakerReviewFixes()
}

private func mergeRows() -> [Row] {
    var rows: [Row] = []
    var tight = SpeakerTurnOptions.standard
    tight.maxTurnCharacters = 20
    rows.append(Row(name: "empty input", lines: [], want: ""))
    rows.append(Row(name: "one microphone line", lines: [mic(1, 0, 1, "Hello there")], want: "Y:Hello there"))
    rows.append(Row(name: "one app audio line", lines: [app(1, 0, 1, "Hi all")], want: "O:Hi all"))
    rows.append(Row(name: "close lines of one side join",
                    lines: [mic(1, 0, 1, "One."), mic(2, 1.5, 2.5, "Two.")], want: "Y:One. Two."))
    rows.append(Row(name: "a long pause starts a new turn",
                    lines: [mic(1, 0, 1, "One."), mic(2, 5, 6, "Two.")], want: "Y:One. | Y:Two."))
    rows.append(Row(name: "a gap exactly at the pause joins",
                    lines: [mic(1, 0, 1, "One."), mic(2, 3.5, 4, "Two.")], want: "Y:One. Two."))
    rows.append(Row(name: "a gap just over the pause splits",
                    lines: [mic(1, 0, 1, "One."), mic(2, 3.6, 4, "Two.")], want: "Y:One. | Y:Two."))
    rows.append(Row(name: "sides alternate",
                    lines: [mic(1, 0, 1, "Q?"), app(2, 2, 3, "A."), mic(3, 4, 5, "Thanks.")], want: "Y:Q? | O:A. | Y:Thanks."))
    rows.append(Row(name: "app audio first",
                    lines: [app(1, 0, 1, "Start."), mic(2, 2, 3, "Reply."), app(3, 4, 5, "More.")], want: "O:Start. | Y:Reply. | O:More."))
    rows.append(Row(name: "both talking marks both turns",
                    lines: [mic(1, 0, 5, "Long point here"), app(2, 2, 3, "Wait")], want: "Y*:Long point here | O*:Wait"))
    rows.append(Row(name: "overlap with app audio first",
                    lines: [app(1, 0, 4, "Their point"), mic(2, 3, 5, "Mine")], want: "O*:Their point | Y*:Mine"))
    rows.append(Row(name: "touching is not overlap",
                    lines: [mic(1, 0, 2, "Mine"), app(2, 2, 4, "Theirs")], want: "Y:Mine | O:Theirs"))
    rows.append(Row(name: "blank lines are dropped",
                    lines: [mic(1, 0, 1, "   "), mic(2, 1, 2, "Real")], want: "Y:Real"))
    rows.append(Row(name: "inner spacing is collapsed",
                    lines: [mic(1, 0, 1, "Two   spaces\nand a break")], want: "Y:Two spaces and a break"))
    rows.append(Row(name: "out of order input is sorted",
                    lines: [mic(2, 5, 6, "Later."), app(1, 0, 1, "Earlier.")], want: "O:Earlier. | Y:Later."))
    rows.append(Row(name: "an end before its start is raised",
                    lines: [mic(1, 4, 2, "Odd"), app(2, 3, 3.5, "Other")], want: "O:Other | Y:Odd"))
    rows.append(Row(name: "a bad start time takes the last good one",
                    lines: [mic(1, 2, 3, "First."), mic(2, .nan, .nan, "Second.")], want: "Y:First. Second."))
    rows.append(Row(name: "an unknown time with no earlier line is zero",
                    lines: [app(1, .infinity, 1, "Early"), mic(2, 1, 2, "Next")], want: "O:Early | Y:Next"))
    rows.append(Row(name: "equal starts fall back to id order",
                    lines: [app(2, 1, 2, "Second"), mic(1, 1, 2, "First")], want: "Y*:First | O*:Second"))
    rows.append(Row(name: "the cap closes a turn",
                    lines: [mic(1, 0, 1, "Twelve chars"), mic(2, 1, 2, "Another one")], want: "Y:Twelve chars | Y:Another one", options: tight))
    rows.append(Row(name: "a single line over the cap is kept whole",
                    lines: [mic(1, 0, 1, "A line much longer than the cap allows")], want: "Y:A line much longer than the cap allows", options: tight))
    rows.append(Row(name: "echo led by app audio goes to Others",
                    lines: [mic(2, 1, 3, "We agreed on Friday"), app(1, 0.5, 2, "We agreed on Friday")], want: "O:We agreed on Friday"))
    rows.append(Row(name: "echo led by the microphone by 0.7 seconds or more goes to You",
                    lines: [mic(1, 0, 2, "We agreed on Friday"), app(2, 0.7, 2.5, "We agreed on Friday")], want: "Y:We agreed on Friday"))
    rows.append(Row(name: "echo led by the microphone by less than 0.7 seconds stays on the app audio side",
                    lines: [mic(1, 0, 2, "We agreed on Friday"), app(2, 0.5, 2.5, "We agreed on Friday")], want: "O:We agreed on Friday"))
    rows.append(Row(name: "echo starting together stays on the app audio side, never You",
                    lines: [mic(1, 1, 2, "We agreed on Friday"), app(2, 1, 2, "We agreed on Friday")], want: "O:We agreed on Friday"))
    rows.append(Row(name: "the same words far apart are two utterances",
                    lines: [mic(1, 0, 1, "We agreed on Friday"), app(2, 2, 3, "We agreed on Friday")], want: "Y:We agreed on Friday | O:We agreed on Friday"))
    rows.append(Row(name: "a short phrase is never an echo",
                    lines: [mic(1, 0, 1, "Thank you"), app(2, 0, 1, "Thank you")], want: "Y*:Thank you | O*:Thank you"))
    rows.append(Row(name: "a revised partial echoes the longer wording",
                    lines: [mic(1, 1, 2, "we agreed on friday"), app(2, 0.5, 3, "we agreed on friday afternoon")], want: "O:we agreed on friday afternoon"))
    rows.append(Row(name: "case and punctuation do not hide an echo",
                    lines: [app(1, 0, 1, "We agreed, on Friday!"), mic(2, 0.8, 1.8, "we agreed on friday")], want: "O:We agreed, on Friday!"))
    rows.append(Row(name: "different words are not an echo",
                    lines: [mic(1, 0, 1, "We agreed on Friday"), app(2, 0, 1, "We moved it to Monday")], want: "Y*:We agreed on Friday | O*:We moved it to Monday"))
    rows.append(Row(name: "one app line removes only one microphone echo",
                    lines: [mic(1, 0.1, 1, "send the report today please"), mic(2, 0.2, 1, "send the report today please"),
                            app(3, 0, 1, "send the report today please")], want: "O*:send the report today please | Y*:send the report today please"))
    rows.append(Row(name: "an echo then the same side continuing joins",
                    lines: [app(1, 0, 1, "Please review the plan"), mic(2, 0.5, 1.5, "Please review the plan"), app(3, 2, 3, "By Friday.")],
                    want: "O:Please review the plan By Friday."))
    rows.append(Row(name: "the other side in between ends a run",
                    lines: [mic(1, 0, 1, "Start."), app(2, 1.2, 1.6, "Yes"), mic(3, 1.8, 2.5, "Carry on.")], want: "Y:Start. | O:Yes | Y:Carry on."))
    rows.append(Row(name: "a pause after the other side is still a new turn",
                    lines: [mic(1, 0, 1, "One."), app(2, 1, 2, "Two."), mic(3, 9, 10, "Three.")], want: "Y:One. | O:Two. | Y:Three."))
    rows.append(Row(name: "interjection inside a long turn overlaps",
                    lines: [mic(1, 0, 10, "A long explanation"), app(2, 4, 5, "Mm")], want: "Y*:A long explanation | O*:Mm"))
    rows.append(Row(name: "three way exchange",
                    lines: [mic(1, 0, 2, "Open."), app(2, 1, 3, "Quick."), mic(3, 2.5, 4, "Close.")], want: "Y*:Open. | O*:Quick. | Y*:Close."))
    rows.append(Row(name: "duplicate ids on both sides still merge",
                    lines: [mic(1, 0, 1, "Mine"), app(1, 5, 6, "Theirs")], want: "Y:Mine | O:Theirs"))
    return rows
}

private func checkMergeTable() {
    let rows = mergeRows()
    check(rows.count >= 30, "at least thirty merge cases")
    for row in rows {
        let got = shape(SpeakerTurns.merge(row.lines, options: row.options))
        check(got == row.want, "merge: " + row.name + " (got " + got + ")")
    }
}

private func checkMergeDetails() {
    let turns = SpeakerTurns.merge([mic(7, 0, 1, "One."), mic(8, 1, 2, "Two."), app(9, 5, 6, "Three.")])
    check(turns.map(\.lineIDs) == [[7, 8], [9]], "turns keep the ids of their lines in order")
    check(turns[0].start == 0 && turns[0].end == 2 && turns[1].start == 5, "a turn spans its first start to its last end")
    let again = SpeakerTurns.merge([app(9, 5, 6, "Three."), mic(8, 1, 2, "Two."), mic(7, 0, 1, "One.")])
    check(again == turns, "input order never changes the result")
    let echoed = SpeakerTurns.resolveEchoes([mic(1, 1, 2, "We agreed on Friday"), app(2, 0.5, 2.5, "We agreed on Friday")])
    check(echoed.count == 1 && echoed[0].start == 0.5 && echoed[0].end == 2.5 && echoed[0].channel == .appAudio, "an echo keeps the earlier start and later end")
    check(SpeakerTurns.words("It's 3 o'clock, OK?") == ["it", "s", "3", "o", "clock", "ok"], "words fold case and punctuation")
    check(SpeakerTurns.isEcho(["a", "b", "c"], ["x", "a", "b", "c", "y"], minWords: 3), "a whole run inside a longer one is an echo")
    check(!SpeakerTurns.isEcho(["a", "c", "b"], ["a", "b", "c"], minWords: 3), "the same words in another order are not an echo")
    check(!SpeakerTurns.isEcho(["a", "b"], ["a", "b"], minWords: 3), "two words are too few")
    check(SpeakerTurns.merge([mic(1, 0, 1, "   ")]).isEmpty, "only blank text gives no turns")
    var huge: [TimedLine] = []
    for index in 0..<300 { huge.append(index % 2 == 0 ? mic(index, Double(index) * 4, Double(index) * 4 + 1, "Line \(index)") : app(index, Double(index) * 4, Double(index) * 4 + 1, "Reply \(index)")) }
    check(SpeakerTurns.merge(huge).count == 300, "three hundred alternating lines make three hundred turns")
    let side = SpeakerTurns.channelTurns(MeetingTranscript.excerpts("One. Two. Three.", tags: [.microphone, .microphone, .appAudio]))
    check(side.map(\.text) == ["One. Two.", "Three."], "without times, lines group by side")
}

private func checkChannelsTimeline() {
    var channels = MeetingChannels()
    var text = channels.update("We agreed on Friday.", from: .mic, at: 1)
    check(text == "We agreed on Friday.", "first line shows")
    text = channels.update("We agreed on Friday. What next?", from: .mic, at: 4)
    check(text == "We agreed on Friday.\nWhat next?" && channels.shown.map(\.start) == [1, 4], "a new line is stamped when first heard")
    text = channels.update("We agreed on Monday. What next?", from: .mic, at: 5)
    check(text == "We agreed on Monday.\nWhat next?" && channels.shown[0].start == 1 && channels.shown[0].end == 5, "a revision keeps the start and moves the end")
    text = channels.update("We agreed on Monday.", from: .call, at: 4.5)
    check(channels.shown.last?.start == 5, "a time that steps back is raised to the latest seen")
    check(text.contains("We agreed on Monday."), "the call line is shown")
    var echo = MeetingChannels()
    _ = echo.update("Please send the report today.", from: .call, at: 10)
    let once = echo.update("Please send the report today.", from: .mic, at: 10.6)
    check(once == "Please send the report today." && echo.channelsInOrder == [.appAudio], "the same words on both inputs show once, to Others when the call led")
    var mine = MeetingChannels()
    _ = mine.update("Please send the report today.", from: .mic, at: 20)
    let mineOnce = mine.update("Please send the report today.", from: .call, at: 20.8)
    check(mineOnce == "Please send the report today." && mine.channelsInOrder == [.microphone] && mine.unsureInOrder == [false], "to You when the microphone led clearly")
    var close = MeetingChannels()
    _ = close.update("Please send the report today.", from: .mic, at: 20)
    _ = close.update("Please send the report today.", from: .call, at: 20.4)
    check(close.channelsInOrder == [.appAudio] && close.unsureInOrder == [true], "unsure when the microphone led by less than 0.7 seconds")
    var late = MeetingChannels()
    _ = late.update("Please send the report today.", from: .call, at: 30)
    _ = late.update("Please send the report today.", from: .mic, at: 40)
    check(late.shown.count == 2, "the same words ten seconds apart both stay")
    var shrink = MeetingChannels()
    _ = shrink.update("One. Two.", from: .mic, at: 1)
    let shorter = shrink.update("One.", from: .mic, at: 2)
    check(shorter == "One." && shrink.shown.map(\.id) == [1], "a revision that drops a line removes it and numbers stay from one")
    var plain = MeetingChannels()
    _ = plain.update("We agreed on Friday.", from: .mic)
    _ = plain.update("What happens on Friday?", from: .call)
    check(plain.update("We agreed on Monday.", from: .mic) == "We agreed on Monday.\nWhat happens on Friday?", "no times given keeps arrival order")
    var nan = MeetingChannels()
    _ = nan.update("Hello there.", from: .mic, at: .nan)
    check(nan.shown.first?.start == 0, "a non finite time is ignored")
}

private func labelledRecord() -> MeetingRecord {
    var record = MeetingRecord(lines: [
        (.microphone, nil, "When is the proof due?"), (.appAudio, nil, "The proof is due on Friday."),
        (.appAudio, nil, "Mia will send the invoice by Monday."), (.microphone, nil, "We agreed to ship on Tuesday.")
    ])!
    record.labels = SpeakerLabels(labelled: true)
    let extraction = MeetingExtractor.extract(record.excerpts)
    record.adopt(extraction)
    return record
}

private func checkLabels() {
    var labels = SpeakerLabels(labelled: true)
    check(labels.name(for: .microphone) == "You" && labels.name(for: .appAudio) == "Others", "default names")
    check(labels.label(for: .appAudio) == "Others" && SpeakerLabels().label(for: .appAudio) == nil, "an unlabelled meeting has no label")
    check(labels.rename(.appAudio, to: "  Mia   Chen ") == .renamed && labels.others == "Mia Chen", "a typed name is tidied and kept")
    check(labels.rename(.appAudio, to: "") == .reset && labels.others == "Others", "empty text puts the plain name back")
    check(labels.rename(.appAudio, to: "you") != .renamed && labels.others == "Others", "Others cannot be called You, ignoring case")
    check(labels.rename(.microphone, to: "Others") != .renamed && labels.you == "You", "You cannot be called Others")
    check(labels.rename(.microphone, to: "Alex") == .renamed && labels.you == "Alex", "You can be renamed")
    check(labels.rename(.appAudio, to: "ALEX") != .renamed, "the two names must differ")
    for bad in [String(repeating: "x", count: 41), "<b>Mia</b>", "Mia\u{202E}", "Mia\u{0007}"] {
        if case .refused = labels.rename(.appAudio, to: bad) { check(true, "refused a bad name") } else { check(false, "accepted a bad name") }
    }
    check(labels.others == "Others", "a refused name changes nothing")
    check(labels.rename(.appAudio, to: "Line\nbreak") == .renamed && labels.others == "Line break", "a line break becomes a space")
    labels.rename(.appAudio, to: "")
    check(labels.isValid, "renamed labels are valid")
    let suggestions = SpeakerLabels.suggestions(owners: ["Mia", "Alex", "Others"], current: labels)
    check(suggestions.first == "Others" && suggestions.contains("Mia") && !suggestions.contains("Alex"), "suggestions skip the other side's name and repeats")
    check(!suggestions.contains(where: { $0.contains("\u{2014}") || $0.contains("\u{2013}") }), "no dashes in suggestions")
    var copy = labels
    copy.rename(.appAudio, to: "Client")
    check(copy.name(for: .microphone) == "Alex" && labels.others == "Others", "labels are values, per meeting")
}

private func checkLabelledPresentation() {
    let record = labelledRecord()
    let turns = MeetingTurnPresentation.turns(record)
    check(turns.map(\.label) == ["You", "Others", "You"], "turns carry their labels")
    check(turns[1].spoken.hasPrefix("Others: ") && turns[0].spoken.hasPrefix("You: "), "VoiceOver reads the label and a colon first")
    check(turns[0].symbol != turns[1].symbol, "the two sides differ in shape as well as text")
    check(turns[1].numbers == [2, 3], "a turn names its numbered lines")
    var renamed = record
    renamed.labels.rename(.appAudio, to: "Mia")
    check(MeetingTurnPresentation.turns(renamed)[1].spoken.hasPrefix("Mia: "), "VoiceOver reads the new name")
    var quiet = MeetingRecord(lines: [(.microphone, nil, "Just me."), (.microphone, nil, "Still me.")])!
    check(MeetingTurnPresentation.turns(quiet).count == 1 && MeetingTurnPresentation.turns(quiet)[0].label == nil, "microphone only is one unlabelled stream")
    check(MeetingTurnPresentation.turns(quiet)[0].spoken == "Just me. Still me.", "an unlabelled turn is read as it is")
    quiet.labels = SpeakerLabels(labelled: false)
    let timed = [mic(1, 0, 1, "One."), app(2, 2, 3, "Two.")]
    var rec = MeetingRecord(lines: [(.microphone, nil, "One."), (.appAudio, nil, "Two.")])!
    check(rec.setTurns(SpeakerTurns.merge(timed)), "turns that match the lines are kept")
    check(!rec.setTurns([SpeakerTurn(speaker: .microphone, start: 0, end: 1, lineIDs: [9], text: "x", overlapped: false)]), "turns naming a missing line are refused")
    check(!rec.setTurns([SpeakerTurn(speaker: .appAudio, start: 0, end: 1, lineIDs: [1], text: "x", overlapped: false)]), "a turn on the wrong side is refused")
    // Evidence labels
    let blocks = MeetingRecordPresentation.blocks(record, extraction: MeetingExtractor.extract(record.excerpts))
    let actions = blocks.first { $0.title == "Actions" }?.rows ?? []
    check(actions.first?.speaker == "Others" && actions.first?.spoken.hasPrefix("Others: ") == true, "an action carries the label of its evidence")
    let decisions = blocks.first { $0.title == "Decisions" }?.rows ?? []
    check(decisions.first?.speaker == "You", "a decision carries the label of its evidence")
    let plain = MeetingRecordPresentation.blocks(MeetingRecord(lines: [(.microphone, nil, "Mia will send the invoice by Monday.")])!,
                                                  extraction: MeetingExtraction())
    check(plain.allSatisfy { $0.rows.allSatisfy { $0.speaker == nil } }, "an unlabelled meeting shows no speaker on items")
    // Export
    let markdown = MeetingExport.markdown(record, informed: nil)
    check(markdown.contains("1. [Microphone] You: When is the proof due?"), "export labels microphone lines")
    check(markdown.contains("2. [App audio] Others: The proof is due on Friday."), "export labels app audio lines")
    check(markdown.contains("said by: Others"), "export names the speaker of an action")
    check(markdown.contains("People inside Others are not told apart."), "export says Others is not split into people")
    var named = record
    named.labels.rename(.appAudio, to: "Client *team*")
    check(MeetingExport.markdown(named, informed: nil).contains("Client \\*team\\*: "), "a typed name is escaped in the export")
    check(!MeetingExport.markdown(MeetingRecord(lines: [(.microphone, nil, "Only me.")])!, informed: nil).contains("said by"), "an unlabelled export is as before")
    check(MeetingExport.markdown(record, informed: nil, title: "Friday sync").hasPrefix("# Friday sync\n"), "a saved meeting's title heads its export")
    check(!markdown.contains("\u{2014}") && !markdown.contains("\u{2013}"), "no dashes in a labelled export")
}

private let commandPhrases: [String] = [
    "Proxa stop", "Stop", "Proxa, stop listening", "Proxa confirm open", "Proxa confirm delete", "Proxa, open Mail",
    "Proxa, delete this meeting", "Proxa, draft the follow-up email", "Proxa, add those actions to Reminders",
    "Proxa, forget everything", "Proxa, summarise so far", "Proxa, what did they just ask", "Confirm", "Yes, delete it all"
]

private func checkOthersNeverCommands() {
    for phrase in commandPhrases {
        var record = MeetingRecord(lines: [(.appAudio, nil, phrase)])!
        record.labels = SpeakerLabels(labelled: true)
        record.labels.rename(.appAudio, to: "Me")
        let turns = MeetingTurnPresentation.turns(record)
        check(turns.count == 1 && turns[0].channel == .appAudio, "a call line is a turn on the app audio side: " + phrase)
        for live in [true, false] {
            check(MeetingIsolation.route(phrase, meetingLive: live, channel: turns[0].channel) == .captionsOnly, "Others text is captions only: " + phrase)
        }
        let reviewed = MeetingRecord(lines: [(.microphone, nil, "We agreed to ship Friday. Mia will send the invoice by Monday.")])!
        for live in [true, false] {
            let decision = MeetingVoice.decide(phrase, channel: turns[0].channel, meetingLive: live, record: reviewed,
                                               followUpEnabled: true, carryOn: true, wideActions: true)
            check(decision == .ignore || decision == .refuse(.notFromMicrophone), "Others text never starts a follow-up or delete: " + phrase)
        }
        check(!ForgetEverything.shouldAsk(phrase, enabled: true, source: .meeting, meetingLive: false), "Others text never asks to forget: " + phrase)
        var retention = MeetingRetention()
        retention.begin(informed: nil)
        retention.append(channel: .microphone, speaker: nil, text: "We agreed to ship Friday.")
        check(retention.handle(phrase, channel: turns[0].channel, at: 0) == .ignored && !retention.deletePending, "Others text never starts a delete: " + phrase)
        check(MeetingRetention.isDeletePhrase(phrase, channel: .appAudio) == false, "the delete phrase is refused from app audio: " + phrase)
    }
    // A label is only display. Whatever the sides are called, the route is decided by the channel.
    var labels = SpeakerLabels(labelled: true)
    for name in ["You", "Proxa stop", "Proxa", "Me", "Confirm"] {
        labels.rename(.appAudio, to: name)
        check(MeetingIsolation.route("Proxa stop the meeting", meetingLive: true, channel: .appAudio) == .captionsOnly, "renaming Others changes no route: " + name)
        check(labels.name(for: .appAudio) != labels.name(for: .microphone), "the two sides always differ")
    }
    check(labels.rename(.microphone, to: labels.others) != .renamed, "You cannot take Others' name to blur the sides")
    // An echo of a wake phrase that the call led is Others. One the microphone led keeps its microphone rules.
    let echoed = SpeakerTurns.merge([app(1, 0, 1, "Proxa delete this meeting now"), mic(2, 0.4, 1.4, "Proxa delete this meeting now")])
    check(echoed.count == 1 && echoed[0].speaker == .appAudio, "a wake phrase the call led is attributed to Others")
    check(MeetingIsolation.route(echoed[0].text, meetingLive: true, channel: echoed[0].speaker) == .captionsOnly, "and it is captions only")
    // Structure: the turn code cannot reach a command path.
    let source = (try? String(contentsOfFile: "core/SpeakerTurns.swift", encoding: .utf8)) ?? ""
    check(!source.isEmpty, "the turn source can be read")
    for banned in ["MeetingIsolation", "MeetingVoice", "MeetingRoute", "ForgetEverything", "Command.", "AgentPlan", "Drive.", "URLSession", "NSApp", "Process("] {
        check(!source.contains(banned), "SpeakerTurns.swift never names " + banned)
    }
    let archive = (try? String(contentsOfFile: "core/MeetingArchive.swift", encoding: .utf8)) ?? ""
    for banned in ["MeetingIsolation", "MeetingVoice", "URLSession", "http", "FileManager", "Process(", "write(to"] {
        check(!archive.contains(banned), "MeetingArchive.swift never names " + banned)
    }
}

/// Echo attribution, re-split captions, reserved names and command routing, from the review's cases.
func checkSpeakerReviewFixes() {
    checkUnsureEcho()
    checkResplitKeepsStarts()
    checkReservedNames()
    checkUnfitTags()
    checkRoutingIgnoresLabels()
}

private func checkUnsureEcho() {
    // Call words heard through the speakers: the recogniser stamps the microphone copy a little earlier.
    let heard = SpeakerTurns.resolveEchoes([app(1, 5.0, 6.5, "Proxa stop the recording now"), mic(2, 4.8, 6.4, "Proxa stop the recording now")])
    check(heard.count == 1 && heard[0].channel == .appAudio && heard[0].unsure, "call words heard through speakers are unsure, never You")
    let tie = SpeakerTurns.resolveEchoes([mic(1, 3, 4, "Can everyone see my screen"), app(2, 3, 4, "Can everyone see my screen")])
    check(tie.count == 1 && tie[0].channel == .appAudio && tie[0].unsure, "a tie is unsure")
    let clear = SpeakerTurns.resolveEchoes([mic(1, 3, 4, "Can everyone see my screen"), app(2, 3.9, 4.5, "Can everyone see my screen")])
    check(clear.count == 1 && clear[0].channel == .microphone && !clear[0].unsure, "a clear microphone lead is You")
    let led = SpeakerTurns.resolveEchoes([app(1, 3, 4, "Can everyone see my screen"), mic(2, 3.1, 4, "Can everyone see my screen")])
    check(led.count == 1 && led[0].channel == .appAudio && !led[0].unsure, "a call lead is Others, not unsure")
    // An unsure line never joins a sure turn on either side.
    let split = SpeakerTurns.turns([app(1, 0, 1, "First point."), TimedLine(id: 2, channel: .appAudio, start: 1.2, end: 2, text: "Echoed words here.", unsure: true),
                                    app(3, 2.2, 3, "Last point.")])
    check(split.map(\.lineIDs) == [[1], [2], [3]], "an unsure line is its own turn")
    // Through the whole capture path into a record, the presentation and the export.
    var channels = MeetingChannels()
    _ = channels.update("Who owns the invoice? Mia will send the invoice by Monday.", from: .call, at: 10)
    let text = channels.update("Who owns the invoice? Mia will send the invoice by Monday.", from: .mic, at: 9.8)
    check(channels.unsureInOrder == [true, true] && channels.channelsInOrder == [.appAudio, .appAudio], "the capture marks both lines unsure")
    var record = MeetingRecord(lines: MeetingTranscript.lines(text, tags: channels.channelsInOrder, unsure: channels.unsureInOrder))!
    record.labels = SpeakerLabels(labelled: true)
    check(record.setTurns(SpeakerTurns.turns(channels.shown)), "unsure turns fit the record")
    record.adopt(MeetingExtractor.extract(record.excerpts))
    check(record.excerpts.allSatisfy { $0.speaker == SpeakerLabels.unsure } && record.label(forLine: 1) == "Unsure", "unsure lines are labelled Unsure")
    let turns = MeetingTurnPresentation.turns(record)
    check(turns.count == 1 && turns[0].label == "Unsure" && turns[0].symbol == MeetingTurnPresentation.unsureSymbol, "an unsure turn shows the word and its own shape")
    check(turns[0].symbol != MeetingTurnPresentation.symbol(for: .microphone) && turns[0].symbol != MeetingTurnPresentation.symbol(for: .appAudio), "the unsure shape differs from both sides")
    check(turns[0].spoken.hasPrefix("Unsure: "), "VoiceOver reads Unsure first")
    let live = MeetingTurnPresentation.live(channels.shown, labels: SpeakerLabels(labelled: true))
    check(live.count == 1 && live[0].label == "Unsure" && live[0].symbol == MeetingTurnPresentation.unsureSymbol, "the live captions show Unsure too")
    check(MeetingTurnPresentation.live(channels.shown, labels: SpeakerLabels()).isEmpty, "no live turns when unlabelled")
    let markdown = MeetingExport.markdown(record, informed: nil)
    check(markdown.contains("said by: Unsure"), "the export says said by: Unsure")
    check(markdown.contains("1. [Both inputs] Unsure: Who owns the invoice?"), "the transcript line says both inputs and Unsure")
    check(markdown.contains("Unsure marks words heard on both inputs"), "the export explains Unsure")
    check(!markdown.contains("You: Who owns"), "an unsure line is never exported as You")
    let renamed = { () -> MeetingRecord in var copy = record; copy.labels.rename(.appAudio, to: "Client"); return copy }()
    check(MeetingTurnPresentation.turns(renamed)[0].label == "Unsure", "renaming Others does not relabel unsure lines")
    // Help treats unsure as possibly someone else.
    let excerpt = record.excerpts[0]
    check(MeetingHelp.isOther(excerpt, selfSpeaker: nil) && MeetingHelp.isOther(MeetingExcerpt(number: 1, channel: .microphone, speaker: SpeakerLabels.unsure, text: "x"), selfSpeaker: "You"), "help treats Unsure as possibly someone else")
    check(MeetingHelp.lastQuestion(record.excerpts).citations == [1], "the last question from someone else can be an unsure line")
    // Without timings, grouping by side also keeps unsure lines apart.
    let byside = SpeakerTurns.channelTurns([MeetingExcerpt(number: 1, channel: .appAudio, speaker: nil, text: "One."),
                                            MeetingExcerpt(number: 2, channel: .appAudio, speaker: SpeakerLabels.unsure, text: "Two.")])
    check(byside.map(\.lineIDs) == [[1], [2]], "grouping by side keeps unsure lines apart")
}

private func checkResplitKeepsStarts() {
    // The review's case: "Bravo two here." first heard at t=1 must keep t=1 when a line is inserted before it at t=60.
    var channels = MeetingChannels()
    _ = channels.update("Alpha one. Bravo two here.", from: .call, at: 1)
    _ = channels.update("Alpha one. Charlie three now. Bravo two here.", from: .call, at: 60)
    let byText = Dictionary(uniqueKeysWithValues: channels.shown.map { ($0.text, $0.start) })
    check(byText["Bravo two here."] == 1, "a re-split never moves Bravo from t=1 to t=60")
    check(byText["Alpha one."] == 1 && byText["Charlie three now."] == 60, "an inserted line is stamped when first heard")
    // Two sentences merged into one keep the first start.
    var merged = MeetingChannels()
    _ = merged.update("We can ship. On Friday maybe.", from: .mic, at: 2)
    _ = merged.update("We can ship on Friday maybe.", from: .mic, at: 9)
    check(merged.shown.count == 1 && merged.shown[0].start == 2 && merged.shown[0].end == 9, "a merged line keeps the earlier start")
    // A line split in two: the first part keeps its start, the new part is new.
    var split = MeetingChannels()
    _ = split.update("Send the deck to Mia and the budget to Sam.", from: .mic, at: 3)
    _ = split.update("Send the deck to Mia. And the budget to Sam.", from: .mic, at: 7)
    check(split.shown.map(\.start) == [3, 7], "a split keeps the first part's start")
    // A line dropped from the middle removes only that line.
    var dropped = MeetingChannels()
    _ = dropped.update("One thing. Two things. Three things.", from: .call, at: 1)
    _ = dropped.update("Three things.", from: .call, at: 4)
    _ = dropped.update("One thing. Three things.", from: .call, at: 5)
    check(dropped.shown.first { $0.text == "Three things." }?.start == 1, "the surviving line keeps its start")
    // The matching rule itself.
    check(MeetingChannels.match(["A b c.", "D e f."], ["A b c.", "X y z.", "D e f."]) == [0, nil, 1], "equal text matches in order")
    check(MeetingChannels.match(["we agreed on"], ["we agreed on friday"]) == [0], "a partial that grew is the same line")
    check(MeetingChannels.match(["We agreed on Friday."], ["We agreed on Monday."]) == [0], "a revised word is the same line")
    check(MeetingChannels.match(["Totally different words."], ["Nothing alike here."]) == [nil], "unrelated text is a new line")
    check(MeetingChannels.match(["Yes.", "Later words here."], ["Later words here.", "Yes."]) == [1, nil], "order is kept, so no line takes an earlier start")
    check(MeetingChannels.match([], ["New."]) == [nil] && MeetingChannels.match(["Old."], []).isEmpty, "empty sides")
}

private func checkReservedNames() {
    var labels = SpeakerLabels(labelled: true)
    for name in ["Me", " myself ", "YOU", "  you  ", "mE"] {
        if case .refused = labels.rename(.appAudio, to: name) { check(labels.others == "Others", "Others cannot be called " + name) }
        else { check(false, "Others took a name kept for the microphone: " + name) }
    }
    for name in ["Unsure", " unsure "] {
        if case .refused = labels.rename(.appAudio, to: name) { check(true, "Others cannot be called Unsure") } else { check(false, "Others took Unsure") }
        if case .refused = labels.rename(.microphone, to: name) { check(true, "You cannot be called Unsure") } else { check(false, "You took Unsure") }
    }
    check(labels.rename(.microphone, to: "Me") == .renamed && labels.you == "Me", "the microphone side may be called Me")
    check(labels.rename(.appAudio, to: "Mia") == .renamed, "Others may take an ordinary name")
    check(!SpeakerLabels.suggestions(owners: ["Me", "Myself", "Unsure", "Zoe"], current: SpeakerLabels(labelled: true)).contains { ["me", "myself", "unsure"].contains($0.lowercased()) }, "suggestions never offer reserved names")
}

private func checkUnfitTags() {
    let text = "When is the proof due? The proof is due on Friday."
    let labelled = SpeakerLabels(labelled: true)
    check(!MeetingTranscript.fits(text, tags: [.appAudio]) && !MeetingTranscript.fits(text, tags: nil), "tags that do not fit are known not to fit")
    check(MeetingTranscript.fits(text, tags: [.microphone, .appAudio]), "fitting tags fit")
    check(!MeetingTranscript.labels(labelled, text: text, tags: [.appAudio]).labelled, "tags that do not fit leave the record unlabelled")
    check(MeetingTranscript.labels(labelled, text: text, tags: [.microphone, .appAudio]).labelled, "fitting tags keep the labels")
    var record = MeetingRecord(lines: MeetingTranscript.lines(text, tags: [.appAudio]))!
    record.labels = MeetingTranscript.labels(labelled, text: text, tags: [.appAudio])
    check(MeetingTurnPresentation.turns(record).allSatisfy { $0.label == nil } && record.label(forLine: 1) == nil, "no line is called You when the tags do not fit")
    check(!MeetingExport.markdown(record, informed: nil).contains("You: "), "the export calls no line You when the tags do not fit")
    check(MeetingTranscript.lines(text, tags: [.microphone, .appAudio], unsure: [true]).allSatisfy { $0.speaker == nil }, "unsure marks that do not fit are ignored")
}

/// Command routing is decided by the input the words arrived on, never by merged turns, labels or names.
private func checkRoutingIgnoresLabels() {
    let phrases = ["Proxa confirm delete", "Proxa, delete this meeting", "Proxa confirm open", "Proxa, open Mail", "Proxa, forget everything",
                   "Proxa, draft the follow-up email", "Confirm", "Proxa stop"]
    let reviewed = MeetingRecord(lines: [(.microphone, nil, "We agreed to ship Friday. Mia will send the invoice by Monday.")])!
    for phrase in phrases {
        // The call says it, and the microphone hears it through the speakers a full second earlier by its stamps,
        // so the merged line is a microphone line labelled You.
        var channels = MeetingChannels()
        _ = channels.update(phrase, from: .mic, at: 4)
        let text = channels.update(phrase, from: .call, at: 5)
        var record = MeetingRecord(lines: MeetingTranscript.lines(text, tags: channels.channelsInOrder, unsure: channels.unsureInOrder))!
        record.labels = SpeakerLabels(labelled: true)
        record.labels.rename(.microphone, to: "Proxa")
        record.labels.rename(.appAudio, to: "Client")
        let merges = SpeakerTurns.words(phrase).count >= SpeakerTurnOptions.standard.minEchoWords
        check(!merges || (record.excerpts.count == 1 && record.excerpts[0].channel == .microphone && record.label(forLine: 1) == "Proxa"),
              "the merged echo is labelled on the microphone side: " + phrase)
        // The words arrived on the call audio. That input never commands, whatever the merged line is called.
        for live in [true, false] {
            check(MeetingIsolation.route(phrase, meetingLive: live, channel: .appAudio) == .captionsOnly, "call audio routes to captions only: " + phrase)
            let decision = MeetingVoice.decide(phrase, channel: .appAudio, meetingLive: live, record: reviewed,
                                               followUpEnabled: true, carryOn: true, wideActions: true)
            check(decision == .ignore || decision == .refuse(.notFromMicrophone), "call audio starts no command and no confirmation: " + phrase)
        }
        var retention = MeetingRetention()
        retention.begin(informed: nil)
        retention.append(channel: .microphone, speaker: nil, text: "We agreed to ship Friday.")
        check(retention.handle(phrase, channel: .appAudio, at: 0) == .ignored && !retention.deletePending, "call audio never opens a delete confirmation: " + phrase)
        check(!ForgetEverything.shouldAsk(phrase, enabled: true, source: .meeting, meetingLive: true), "call audio never asks to forget: " + phrase)
        // The live microphone route reads only the microphone recogniser's own text. The merged captions, the
        // label and the renamed sides are not inputs to it: with no microphone words, nothing routes.
        check(MeetingMicRouting.route("") == nil, "no microphone words, no route: " + phrase)
    }
    // Structure: the live route is fed the microphone recogniser's text, and the call captions are never routed.
    let capture = (try? String(contentsOfFile: "apps/macos/MeetingCapture.swift", encoding: .utf8)) ?? ""
    check(capture.contains("MeetingMicRouting.route(text)"), "the live route reads the microphone recogniser's text")
    let callPart = capture.components(separatedBy: "call.start(").dropFirst().first?.components(separatedBy: "},ended:").first ?? "x route"
    check(!callPart.contains("route") && !callPart.contains("MeetingVoice") && !callPart.contains("handle("), "the call captions are never routed")
    for banned in ["channels.shown", "channelsInOrder", "labels", "LabelledTurn"] {
        check(!(capture.components(separatedBy: "MeetingMicRouting.route(").dropFirst().first?.prefix(40).contains(banned) ?? true), "the live route never reads " + banned)
    }
}
