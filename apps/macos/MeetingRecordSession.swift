import AppKit
import Observation
import UniformTypeIdentifiers

/// The meeting record the review screen shows, and the buttons that act on it. Held in memory only until the
/// person chooses Save and confirms, which stores it encrypted (see `MeetingVault`), or Export Markdown and picks
/// the place. There is no log call here and no speech output: help is text for the person and never goes into
/// the call.
@MainActor @Observable final class MeetingRecordSession {
    private(set) var retention = MeetingRetention()
    private(set) var extraction = MeetingExtraction()
    private(set) var source: String?
    private(set) var help: MeetingHelpAnswer?
    var notice = ""
    var confirmingDelete = false
    /// The short confirmation before a save. Click only: no spoken word reaches it.
    var confirmingSave = false
    private(set) var saving = false
    /// The side whose name is being typed, and the text typed so far.
    var renamingChannel: MeetingChannel?
    var typedName = ""
    /// Names for the two sides of this meeting. Unlabelled unless app audio was captured too.
    private(set) var labels = SpeakerLabels()
    /// The turns shown while the meeting is live. Empty when unlabelled.
    private(set) var liveTurns: [LabelledTurn] = []
    /// The saved copy this review is tied to, if it was saved or opened from the saved list.
    private(set) var savedID: UUID?
    /// The title and times of the saved copy this review came from or made. A later save keeps them, so a re-save
    /// never wipes the title or restarts the keep time. Kept when the copy turns out to have gone, so the new
    /// save the person then confirms carries the title they saw.
    @ObservationIgnored private(set) var origin: SavedMeetingOrigin?
    /// Where saved meetings go. Nil in a diagnostic launch, which saves nothing.
    @ObservationIgnored var store: () -> MemoryStore? = { Memory.shared }
    /// The click-opened command listener is open. Shown in words and a symbol, never by colour alone.
    private(set) var listening = false
    @ObservationIgnored private(set) var capture: Voice?
    @ObservationIgnored private var tags: [MeetingChannel]?
    @ObservationIgnored private var timings: [TimedLine]?
    @ObservationIgnored private var taggedText = ""
    @ObservationIgnored private var consented = false
    @ObservationIgnored private var started = Date()

    var record: MeetingRecord? { retention.record }

    /// A new capture is starting. Forget anything held and note that the consent box was ticked to start it.
    func begin(consented: Bool, appAudio: Bool = false) {
        discard()
        self.consented = consented
        labels = SpeakerLabels(labelled: appAudio)
        started = Date()
    }

    /// The latest caption text and which input heard each line. Kept so the record can number lines the same way
    /// the Source view does. Replaced on every update, never appended.
    func captured(_ text: String, tags: [MeetingChannel]?, timings: [TimedLine]? = nil) {
        taggedText = text
        self.tags = tags
        self.timings = timings
        liveTurns = []
        guard labels.labelled, let timings else { return }
        liveTurns = MeetingTurnPresentation.live(timings, labels: labels)
    }

    /// Which lines were heard on both inputs at nearly the same moment, when the timings match the tags.
    private func unsure(for text: String) -> [Bool]? {
        guard let tags = tags(for: text), let timings, timings.count == tags.count else { return nil }
        return timings.map(\.unsure)
    }

    private func tags(for text: String) -> [MeetingChannel]? { taggedText == text ? tags : nil }

    /// Build the record for the text under review, once per text. The transcript is fixed. The summary is the
    /// deterministic extraction, and every item cites numbered lines.
    func prepare(source text: String) {
        if source == text, retention.record != nil { return }
        let informed = consented ? "Everyone agreed to the sources and captions (the consent box was ticked before capture)" : nil
        retention.begin(informed: informed)
        extraction = MeetingExtraction()
        notice = ""
        confirmingDelete = false
        for line in MeetingTranscript.lines(text, tags: tags(for: text), unsure: unsure(for: text)) {
            retention.append(channel: line.channel, speaker: line.speaker, text: line.text)
        }
        source = text
        // Tags that do not fit the lines mean the inputs are not known: the record is unlabelled, never all You.
        labels = MeetingTranscript.labels(labels, text: text, tags: tags(for: text))
        let fit = timings.map { $0.count == retention.record?.excerpts.count } ?? false
        let turned = (labels.labelled && fit) ? SpeakerTurns.turns(timings ?? []) : []
        let names = labels
        retention.edit { record in
            record.labels = names
            if !turned.isEmpty { record.setTurns(turned) }
        }
        guard let held = retention.record else { notice = "Nothing to show yet."; return }
        extraction = MeetingExtractor.extract(held.excerpts)
        retention.adopt(extraction)
        if retention.limitReached { notice = "The record is full. Lines after the limit are not shown." }
    }

    /// Save is two clicks. The first asks, in words that say what is kept and for how long. Nothing is written yet.
    func askSave() {
        guard record != nil else { notice = MeetingSaveRefusal.nothingToSave.message; return }
        confirmingSave = true
        confirmingDelete = false
        notice = MeetingSaveWording.confirmation(keep: currentKeep, labelled: labels.labelled)
    }

    func cancelSave() {
        confirmingSave = false
        notice = "Not saved. Nothing was written."
    }

    private var currentKeep: MeetingKeep { MeetingKeep.stored(UserDefaults.standard.string(forKey: MeetingKeep.storageKey)) }

    /// The second click. Builds the saved copy from what is on screen now and stores it encrypted. If the key or
    /// folder is unavailable the save is refused with a plain line and nothing is written, never as plain text.
    /// `edits` are the notes and email texts the person has edited. The write runs off the main thread.
    func confirmSave(edits: [SavedEdit]) {
        confirmingSave = false
        guard !saving else { return }
        switch prepareSave(edits: edits) {
        case .refused(let refusal): notice = refusal.message
        case .ready(let meeting, let memory, let again):
            saving = true
            notice = "Saving…"
            Task { [weak self] in
                let refusal = await Task.detached(priority: .utility) { MeetingVault(memory: memory).save(meeting, again: again) }.value
                self?.finishSave(meeting, refusal)
            }
        }
    }

    /// Synchronous form for the smoke check and tests. Same decisions, same store, no thread hop.
    @discardableResult
    func commitSave(edits: [SavedEdit]) -> MeetingSaveRefusal? {
        confirmingSave = false
        switch prepareSave(edits: edits) {
        case .refused(let refusal): notice = refusal.message; return refusal
        case .ready(let meeting, let memory, let again):
            let refusal = MeetingVault(memory: memory).save(meeting, again: again)
            finishSave(meeting, refusal)
            return refusal
        }
    }

    private enum Prepared { case refused(MeetingSaveRefusal), ready(SavedMeeting, MemoryStore, again: Bool) }

    private func prepareSave(edits: [SavedEdit]) -> Prepared {
        guard let held = retention.record else { return .refused(.nothingToSave) }
        guard let memory = store() else { return .refused(.storeOff) }
        guard let meeting = MeetingSavePlan.meeting(record: held, savedID: savedID, origin: origin, started: started, now: Date(),
                                                    informed: retention.informed, edits: edits) else { return .refused(.invalid) }
        return .ready(meeting, memory, again: savedID != nil)
    }

    private func finishSave(_ meeting: SavedMeeting, _ refusal: MeetingSaveRefusal?) {
        saving = false
        if let refusal {
            notice = refusal.message
            // The copy this review was tied to has gone. The next Save asks again and then saves a new copy.
            if refusal == .savedCopyGone { savedID = nil }
            return
        }
        retention.save()
        savedID = meeting.id
        if origin?.id != meeting.id { origin = SavedMeetingOrigin(meeting) }
        notice = MeetingSaveWording.saved(keep: currentKeep)
        NotificationCenter.default.post(name: .proxaSavedMeetingsChanged, object: nil)
    }

    /// Show one saved meeting as the review. Nothing is read from audio or the screen. The record is the one
    /// that was saved, with its labels, turns, summary and the person's edits.
    func load(_ saved: SavedMeeting) -> Bool {
        guard let held = saved.record() else { return false }
        discard()
        retention.begin(informed: saved.informed)
        for line in held.excerpts { retention.append(channel: line.channel, speaker: line.speaker, text: line.text) }
        var extraction = MeetingExtraction()
        extraction.summary = held.summary
        retention.adopt(extraction)
        let names = held.labels
        let turned = held.turns
        retention.edit { record in
            record.labels = names
            if !turned.isEmpty { record.setTurns(turned) }
        }
        labels = held.labels
        self.extraction = MeetingExtractor.extract(held.excerpts)
        source = held.excerpts.map(\.text).joined(separator: "\n")
        savedID = saved.id
        origin = SavedMeetingOrigin(saved)
        started = saved.start
        retention.save()
        notice = "Opened from your saved meetings."
        return true
    }

    /// Rename the two sides for this review. The labels are display only and never change which input a line came from.
    @discardableResult
    func rename(_ channel: MeetingChannel, to name: String) -> SpeakerLabels.Change {
        let change = labels.rename(channel, to: name)
        if case .refused(let reason) = change { notice = reason; return change }
        let names = labels
        retention.edit { record in record.labels = names }
        captured(taggedText, tags: tags, timings: timings)
        notice = "Names updated for this meeting. Save again to keep them."
        return change
    }

    /// Names to offer for Others: presets, then owners already in the summary.
    var nameSuggestions: [String] {
        let owners = (record?.summary.actions ?? []).filter(\.ownerConfirmed).compactMap(\.owner)
        return SpeakerLabels.suggestions(owners: owners, current: labels)
    }

    /// Explicit only. The person picks the place. The file is plain text and not encrypted.
    func exportMarkdown() {
        guard let text = retention.markdown(), let data = text.data(using: .utf8) else { notice = "Nothing to export."; return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Proxa meeting.md"
        if let markdown = UTType(filenameExtension: "md") { panel.allowedContentTypes = [markdown] }
        panel.message = "This file is plain text and is not encrypted. Save it somewhere private."
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { notice = "Export cancelled. Nothing was written."; return }
        notice = (try? MemoryStore.writeExport(data, to: url)) == nil
            ? "The file could not be saved."
            : "Exported. The file is plain text and is not encrypted."
    }

    /// Clears the record, the in-memory fixed copy, the help text and the capture tags. A copy the person saved to the
    /// store stays there until they delete it (see `App.deleteMeetingRecord`). The caller closes the review.
    func discard() {
        endListening()
        retention.delete()
        extraction = MeetingExtraction()
        source = nil
        help = nil
        tags = nil
        timings = nil
        taggedText = ""
        consented = false
        notice = ""
        confirmingDelete = false
        confirmingSave = false
        liveTurns = []
        labels = SpeakerLabels()
        savedID = nil
        origin = nil
    }

    /// The saved copy is gone (Forget everything or a delete), so this review is no longer tied to it.
    func discardSavedLink() { savedID = nil }

    /// The spoken delete phrase. It only shows the same click-only confirmation the Delete button shows
    /// (Keep or Delete now). Nothing is deleted by speech. False when there is no record to delete.
    @discardableResult
    func askDelete() -> Bool {
        guard record != nil else { return false }
        confirmingDelete = true
        notice = MeetingDeletion.spokenNotice(hasSavedCopy: savedID != nil)
        return true
    }

    /// The listener's one capture opened. It is closed by `endListening`, never left running.
    func startListening(_ voice: Voice) {
        capture?.cancel()
        capture = voice
        listening = true
    }

    /// Close the listener's capture, if any. Safe to call at any time, including on the Stop path.
    func endListening() {
        let open = capture
        capture = nil
        listening = false
        leaveWatch?.invalidate()
        leaveWatch = nil
        open?.cancel()
    }

    /// While the listener is open, a short timer that closes it once the Record view is no longer on screen.
    @ObservationIgnored var leaveWatch: Timer?

    /// A text-only answer from the numbered lines held now. Never spoken.
    func runHelp(_ kind: MeetingIsolation.Help, text: String) {
        let excerpts = MeetingTranscript.excerpts(text, tags: tags(for: text), unsure: unsure(for: text))
        switch kind {
        case .lastQuestion: help = MeetingHelp.lastQuestion(excerpts)
        case .summary: help = MeetingHelp.summaryNow(excerpts)
        case .reply: help = MeetingHelp.suggestedReply(excerpts)
        }
    }

    /// Microphone speech routed for display only. Returns a notice to show, if any.
    func heard(_ route: MeetingRoute, _ sentence: String, text: String) -> String? {
        switch route {
        case .liveHelp:
            if let kind = MeetingIsolation.help(for: sentence) { runHelp(kind, text: text) }
            return nil
        case .needsOnScreenConfirmation: return MeetingMicRouting.confirmationNotice
        default: return nil
        }
    }
}

@MainActor extension App {
    /// What Delete now runs, from the button and from nowhere else: clear the record, its saved copy in the
    /// encrypted store and the review. The spoken phrase never calls this.
    func deleteMeetingRecord() {
        let saved = meetingRecords.savedID
        meetingRecords.discard()
        stop()
        if let saved { removeSavedMeetings([saved]) }
    }

    /// The record the person can see, or nil. Both the review page and its Record view must be showing.
    var meetingRecordOnScreen: MeetingRecord? {
        island.page == .writing && model.viewingMeetingRecord ? meetingRecords.record : nil
    }

    /// Speech heard in Drive while the meeting record may be on screen. True when it was handled here.
    /// False means "not ours": the caller carries on as before. Only microphone speech reaches Drive, so the
    /// channel is the microphone. Meeting and call audio never come through this path.
    /// A follow-up goes to the existing agent loop with its normal gates and review cards. Nothing here sends.
    func handleMeetingVoice(_ raw: String, channel: MeetingChannel = .microphone) -> Bool {
        let decision = MeetingVoice.decide(raw, channel: channel, meetingLive: model.meetingLive,
                                           record: meetingRecordOnScreen, followUpEnabled: MeetingVoice.followUpEnabled,
                                           carryOn: MeetingVoice.carryOnEnabled, wideActions: MeetingVoice.wideActionsEnabled)
        guard decision != .ignore else { return false }
        applyMeetingVoice(decision, raw: raw, fromDrive: true)
        return true
    }

    /// Carry out a meeting voice decision. Shared by the Drive hook and the Record view's own listener, so both
    /// take exactly the same gates. Delete only shows the click-only confirmation. A follow-up goes to the
    /// existing agent loop with its normal review cards. Nothing here sends, posts or deletes.
    func applyMeetingVoice(_ decision: MeetingVoiceDecision, raw: String, fromDrive: Bool) {
        switch decision {
        case .ignore:
            return
        case .confirmDelete:
            meetingRecords.askDelete()
            if fromDrive { rearmDrive() }
        case .refuse(let reason):
            if let message = reason.message {
                if fromDrive { bubble.showRetryCue(message) } else { meetingRecords.notice = message.hasSuffix(".") ? message : message + "." }
            }
            if fromDrive { rearmDrive() }
        case .followUp(let goal):
            guard startAgentLoop(goal.task, raw: raw, shown: goal.text) else {
                if fromDrive { bubble.showRetryCue("I can’t start that here"); rearmDrive() } else { meetingRecords.notice = "I can’t start that here." }
                return
            }
            // Starting a loop returns Drive to its idle card. Keep the record on screen.
            present(.idle, page: .writing)
            if goal.omitted > 0 { bubble.showRetryCue("\(goal.omitted) items left out. Check the record", duration: .seconds(4)) }
        }
    }

    /// Build the record for the text under review and show it in the review panel.
    func showMeetingRecord() {
        guard island.page == .writing, model.meetingDraft, !model.practice, !model.guided else { return }
        meetingRecords.prepare(source:model.writingSource)
        model.viewingMeetingSource = false
        model.viewingMeetingRecord = true
    }
}
