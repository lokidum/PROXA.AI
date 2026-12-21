import AppKit
import Observation
import UniformTypeIdentifiers

/// The meeting record the review screen shows, and the buttons that act on it. Held in memory only. Nothing is
/// written unless the person chooses Export Markdown and picks the place. There is no log call here and no
/// speech output: help is text for the person and never goes into the call.
@MainActor @Observable final class MeetingRecordSession {
    private(set) var retention = MeetingRetention()
    private(set) var extraction = MeetingExtraction()
    private(set) var source: String?
    private(set) var help: MeetingHelpAnswer?
    var notice = ""
    var confirmingDelete = false
    /// The click-opened command listener is open. Shown in words and a symbol, never by colour alone.
    private(set) var listening = false
    @ObservationIgnored private(set) var capture: Voice?
    @ObservationIgnored private var tags: [MeetingChannel]?
    @ObservationIgnored private var taggedText = ""
    @ObservationIgnored private var consented = false

    var record: MeetingRecord? { retention.record }

    /// A new capture is starting. Forget anything held and note that the consent box was ticked to start it.
    func begin(consented: Bool) {
        discard()
        self.consented = consented
    }

    /// The latest caption text and which input heard each line. Kept so the record can number lines the same way
    /// the Source view does. Replaced on every update, never appended.
    func captured(_ text: String, tags: [MeetingChannel]?) {
        taggedText = text
        self.tags = tags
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
        for line in MeetingTranscript.lines(text, tags: tags(for: text)) {
            retention.append(channel: line.channel, speaker: line.speaker, text: line.text)
        }
        source = text
        guard let held = retention.record else { notice = "Nothing to show yet."; return }
        extraction = MeetingExtractor.extract(held.excerpts)
        retention.adopt(extraction)
        if retention.limitReached { notice = "The record is full. Lines after the limit are not shown." }
    }

    /// Hold a fixed copy. It is not written anywhere: the memory store has no field for transcripts by design.
    func save() {
        guard retention.record != nil else { return }
        retention.save()
        notice = "Saved a fixed copy in Proxa. It is not written to disk and is cleared when you close this review or quit."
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

    /// Clears the record, any saved copy, the help text and the capture tags. The caller closes the review.
    func discard() {
        endListening()
        retention.delete()
        extraction = MeetingExtraction()
        source = nil
        help = nil
        tags = nil
        taggedText = ""
        consented = false
        notice = ""
        confirmingDelete = false
    }

    /// The spoken delete phrase. It only shows the same click-only confirmation the Delete button shows
    /// (Keep or Delete now). Nothing is deleted by speech. False when there is no record to delete.
    @discardableResult
    func askDelete() -> Bool {
        guard record != nil else { return false }
        confirmingDelete = true
        notice = "Heard “delete this meeting”. Nothing is deleted until you choose Delete now. Keep leaves it as it is."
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
        let excerpts = MeetingTranscript.excerpts(text, tags: tags(for: text))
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
    /// What Delete now runs, from the button and from nowhere else: clear the record, any saved copy and the
    /// review. The spoken phrase never calls this.
    func deleteMeetingRecord() {
        meetingRecords.discard()
        stop()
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
