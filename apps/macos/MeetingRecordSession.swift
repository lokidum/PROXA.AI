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
    /// A save is writing for the review on screen, or Delete now is removing its saved copy. Delete and Save wait.
    var busy: Bool { saving || removing }
    private(set) var saving = false
    private(set) var removing = false
    /// Changes whenever the review on screen is replaced or cleared.
    var reviewID: Int { events.review }
    /// What each click and each end of queued store work means for this review (`core/MeetingAppEvents.swift`).
    @ObservationIgnored private var events = MeetingAppEvents()
    private func sync() { saving = events.saving; removing = events.removing }
    /// Tells the person something the review can no longer show, because it has closed. Set by the app.
    @ObservationIgnored var onAlert: (String) -> Void = { _ in }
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
        guard !busy else { return }
        switch prepareSave(edits: edits) {
        case .refused(let refusal): notice = refusal.message
        case .ready(let meeting, let memory, let again):
            guard let token = events.saveClick() else { return }
            sync()
            notice = "Saving…"
            // On the memory queue, behind anything the person asked for earlier and ahead of anything asked for later.
            // A Forget everything drops it if it has not started.
            // Always: a save the person confirmed is never dropped by Stop. A Forget or Delete all still removes it, because
            // the removal is queued behind it, and a late result is removed by the click-time mark.
            MemoryWork.shared.run(always: true, { MeetingVault(memory: memory).save(meeting, again: again) }) { [weak self] result in
                self?.finishSave(meeting, result, token: token)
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
            guard let token = events.saveClick() else { return nil }
            sync()
            let refusal = MeetingVault(memory: memory).save(meeting, again: again)
            finishSave(meeting, .some(refusal), token: token)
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

    /// A queued save ended. `result` is nil when the save was dropped (a Stop or a Forget everything) or a Forget came
    /// after it was queued, and then nothing is shown as saved.
    private func finishSave(_ meeting: SavedMeeting, _ result: MeetingSaveRefusal??, token: MeetingSaveFlow.Token) {
        let dropped = result == nil
        let refusal: MeetingSaveRefusal? = result ?? nil
        let end = events.saveEnded(token, wrote: !dropped && refusal == nil)
        sync()
        switch end {
        case .removeCopy(let forget):
            removeLateCopy(meeting.id, forget: forget)
            return
        case .keepUnlinked:
            // The person moved on to something else after choosing Save. The copy is kept and the screen is not touched.
            NotificationCenter.default.post(name: .proxaSavedMeetingsChanged, object: nil)
            return
        case .nothing:
            return
        case .review:
            break
        }
        if dropped { notice = MeetingSaveWording.notSavedStopped; return }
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

    /// A save ended after the person had asked for the meeting to be deleted. Deletion wins: the copy it wrote is
    /// removed on the memory queue. Never dropped by a Forget or a Stop, because the person asked for this copy to go.
    /// After a Forget it also leaves no file or key behind when nothing else is stored. The person is told only what
    /// is true: the copy could not be removed, or it was removed but the store could not be tidied yet.
    private func removeLateCopy(_ id: UUID, forget: Bool) {
        guard let memory = store() else { return }
        MemoryWork.shared.run(always: true, { () -> LateRemoval in
            guard MeetingVault(memory: memory).remove([id]) else { return .failed }
            guard forget else { return .done }
            do { try memory.settleAfterLateForget(); return .done }
            catch {
                // Tried again at the next launch.
                try? memory.recordPending(PendingRemoval(tidy: true))
                return .notTidied
            }
        }) { [weak self] result in
            NotificationCenter.default.post(name: .proxaSavedMeetingsChanged, object: nil)
            if let message = (result ?? .failed).message { self?.onAlert(message) }
        }
    }

    /// Delete now, click. Nothing is removed yet.
    func deleteNowClick(hasSavedCopy: Bool) -> MeetingAppEvents.DeleteNow {
        let step = events.deleteNowClick(hasSavedCopy: hasSavedCopy)
        sync()
        if step == .removeCopy { notice = "Deleting the saved copy…" }
        return step
    }

    /// Delete now, step two: remove the saved copy on the memory queue and keep the review open until it is gone.
    /// A failure never claims deletion. The removal is never dropped by a Stop or a Forget.
    func removeSavedCopy(_ id: UUID, memory: MemoryStore, done: @escaping @MainActor (MeetingAppEvents.DeleteNowEnd) -> Void) {
        let review = events.review
        let requested = Date()
        MemoryWork.shared.run(always: true, { MeetingVault(memory: memory).removeRecorded([id], requestedAt: requested, retry: true) }) { [weak self] removed in
            guard let self else { return }
            let end = self.events.deleteNowEnded(removed: removed ?? false, review: review)
            self.sync()
            done(end)
        }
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
    func discard(deleted: Bool = false) {
        events.discard(deleted: deleted)
        sync()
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

    /// Forget everything was confirmed. A save still running writes a copy the person asked to forget, and it is
    /// removed. The review is no longer tied to any saved copy and no longer says it is saving or saved.
    func forgetClicked() {
        events.forgetClick()
        sync()
        clearSavedLink()
    }

    /// Forget everything ended. Only the link is cleared: a save started after the click is an ordinary save.
    func forgetEnded() {
        events.forgetEnded()
        savedID = nil
    }

    /// Delete all on the saved list was confirmed, before the removal is queued. A save still running writes a copy the
    /// person asked to delete, and it is removed when it lands.
    func deleteAllClicked() {
        events.deleteAllClick()
        sync()
        clearSavedLink()
    }

    private func clearSavedLink() {
        savedID = nil
        notice = ""
    }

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

extension App: MeetingAlertTarget {}

@MainActor extension App {
    /// What Delete now runs, from the button and from nowhere else: clear the record, its saved copy in the
    /// encrypted store and the review. The spoken phrase never calls this. With a saved copy, the review stays open
    /// until the copy is gone. If it cannot be removed the review stays, says so, and never claims deletion.
    func deleteMeetingRecord() {
        armMeetingAlerts()
        let saved = meetingRecords.savedID
        let memory = Memory.shared
        let hasCopy = saved != nil && memory?.hasSavedMeetings == true
        switch meetingRecords.deleteNowClick(hasSavedCopy: hasCopy) {
        case .refused:
            return
        case .closeAtOnce:
            meetingRecords.discard(deleted: true)
            stop()
        case .removeCopy:
            guard let saved, let memory else { return }
            meetingRecords.removeSavedCopy(saved, memory: memory) { [weak self] end in
                guard let self else { return }
                NotificationCenter.default.post(name: .proxaSavedMeetingsChanged, object: nil)
                self.savedMeetings.refresh()
                switch end {
                case .close:
                    self.meetingRecords.discard(deleted: true)
                    self.stop()
                case .nothing: break
                case .failedOnReview: self.meetingRecords.notice = MeetingSaveWording.deleteFailed
                case .failedAlert: self.alertMeeting(MeetingSaveWording.deleteFailed)
                }
            }
        }
    }

    /// Lets a save that ends after the review has closed tell the person something it could not show on the review.
    func armMeetingAlerts() {
        meetingRecords.onAlert = { [weak self] text in self?.alertMeeting(text) }
    }

    /// A line for the person when the review that would have shown it has closed.
    func alertMeeting(_ text: String) {
        bubble.showRetryCue(text, duration: .seconds(6))
        savedMeetings.say(text)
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
        armMeetingAlerts()
        meetingRecords.prepare(source:model.writingSource)
        model.viewingMeetingSource = false
        model.viewingMeetingRecord = true
    }
}
