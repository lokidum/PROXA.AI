import SwiftUI

/// A local working copy. Only the final button adds text to the temporary draft.
@MainActor struct WritePanel: View {
    let owner: App
    @Environment(\.colorSchemeContrast) private var contrast

    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }

    var body: some View {
        @Bindable var model = owner.model
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                WaveMark().frame(width: 36, height: 22).accessibilityHidden(true)
                Text(model.viewingSavedMeetings ? "Saved meetings" : model.viewingMeetingRecord ? "Meeting record" : model.viewingMeetingSource ? "Original wording" : model.writingKind.isEmpty ? "Review your draft" : model.writingKind)
                    .font(.system(size: 23, weight: .semibold)).tracking(-0.5)
                    .lineLimit(2).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Label(model.viewingSavedMeetings ? "Encrypted" : "Local template", systemImage: "lock.fill")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(palette.textPrimary)
                    .fixedSize()
            }
            if model.viewingSavedMeetings {
                SavedMeetingsView(owner: owner)
            } else {
            HStack(spacing: 8) {
                if model.meetingDraft {
                    format("Meeting notes") { owner.reformat(.meeting) }
                    format("Follow-up email") { owner.reformat(.followUp) }
                    WritingFormatChoice(hint:"Shows the original numbered sentences without changing your edits.",
                                        title:"Source", selected:model.viewingMeetingSource) {
                        owner.meetingRecords.endListening()
                        model.viewingMeetingRecord = false
                        model.viewingMeetingSource = true
                    }
                    WritingFormatChoice(hint:"Shows decisions, actions, open questions and items to check, each with its numbered lines.",
                                        title:"Record", selected:model.viewingMeetingRecord) {
                        owner.showMeetingRecord()
                    }
                } else {
                    format("Email") { owner.reformat(.email) }
                    format("Message") { owner.reformat(.message) }
                    format("Canva") { owner.reformat(.canva) }
                    format("Meeting") { owner.reformat(.meeting) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Writing format")
            if model.viewingMeetingRecord {
                recordView
            } else if model.viewingMeetingSource {
                Text("Match each number to its reference in your notes. Choose a format to return to editing.")
                    .font(.body).fixedSize(horizontal:false, vertical:true)
                let lines = MeetingEvidence.lines(model.writingSource)
                ScrollView {
                    LazyVStack(alignment:.leading, spacing:12) {
                        ForEach(lines.indices, id: \.self) { index in
                            HStack(alignment:.firstTextBaseline, spacing:8) {
                                Text("[\(index + 1)]").font(.body.monospacedDigit()).foregroundStyle(palette.accent)
                                Text(verbatim:lines[index]).font(.title3)
                            }
                            .accessibilityElement(children:.combine)
                        }
                    }.frame(maxWidth:.infinity, alignment:.leading).padding(12)
                }
                .background(palette.surfaceRaised, in:.rect(cornerRadius:12))
                Text("Read only. The original wording can include withdrawn details.").font(.callout)
            } else {
                Text(model.meetingDraft ? "Notes and email keep separate edits. Check both before sharing." :
                     "Choosing a format replaces your edits using your original words.")
                    .font(.system(size: 14)).foregroundStyle(palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text("Email signature").font(.system(size: 14, weight: .medium))
                    TextField("Optional", text: $model.signature)
                        .textFieldStyle(.roundedBorder).controlSize(.large)
                        .accessibilityLabel("Optional email signature")
                        .accessibilityHint(model.meetingDraft ? "Choose Follow-up email to sign an unedited email." : "Choose Email to apply the signature.")
                }
                Text(model.meetingDraft ? "Choose Follow-up email to sign an unedited email." : "Choose Email to apply your signature.")
                    .font(.system(size: 13)).foregroundStyle(palette.textPrimary)
                HStack {
                    Text("Edit text").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text("\(model.writing.count) characters")
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(palette.textPrimary)
                }
                TextEditor(text: $model.writing)
                    .id(model.writingKind)
                    .font(.system(size: 17))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(palette.surfaceRaised, in: .rect(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(border))
                    .accessibilityLabel("Draft text")
                Text(model.writingError.isEmpty ? (model.meetingDraft ? "Only this version will be added. Nothing is sent." :
                     "Kept in Proxa until you quit. Nothing is sent.") : model.writingError)
                    .font(.system(size: 14)).foregroundStyle(palette.textPrimary)
            }
            }
            if !model.viewingSavedMeetings {
            HStack(spacing: 8) {
                Button(action: owner.stop) {
                    Text("Cancel").frame(maxWidth: .infinity, minHeight: 48)
                }.buttonStyle(PanelActionStyle(.secondary))
                Button(action: owner.keepWriting) {
                    Label("Add to draft", systemImage: "plus")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(PanelActionStyle(.primary))
                .disabled(model.viewingMeetingSource || model.viewingMeetingRecord || model.writing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.font(.system(size: 16, weight: .semibold))
            }
        }
        .buttonStyle(.plain)
        .padding(20)
        .frame(width: 460, height: 530)
        .glass(24, adaptive: true)
    }

    private var recordView: some View {
        let session = owner.meetingRecords
        let blocks = session.record.map { MeetingRecordPresentation.blocks($0, extraction: session.extraction) } ?? []
        return VStack(alignment: .leading, spacing: 8) {
            Text("Each item cites numbered lines from Source. Unsupported items are flagged, never hidden. Nothing is saved unless you choose Save or Export Markdown.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            if let note = MeetingRecordPresentation.note(session.extraction) {
                Label(note, systemImage: "exclamationmark.triangle")
                    .font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            }
            if session.labels.labelled { namesRow(session) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if session.labels.labelled {
                        turnsBlock(session)
                    }
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(block.title).font(.headline).accessibilityAddTraits(.isHeader)
                            if block.rows.isEmpty { Text(block.emptyNote).font(.callout).foregroundStyle(palette.textSecondary) }
                            ForEach(Array(block.rows.enumerated()), id: \.offset) { _, row in
                                VStack(alignment: .leading, spacing: 2) {
                                    if let speaker = row.speaker {
                                        Text(verbatim: speaker + ":").font(.callout.weight(.semibold))
                                    }
                                    Text(verbatim: row.text).font(.body)
                                    if !row.detail.isEmpty { Text(verbatim: row.detail).font(.callout) }
                                    Text(verbatim: row.numbers).font(.callout.monospacedDigit()).foregroundStyle(palette.accent)
                                    if let flag = row.flag {
                                        Label(flag, systemImage: "exclamationmark.triangle.fill")
                                            .font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                                    }
                                }.accessibilityElement(children: .combine)
                                .accessibilityLabel(row.spoken)
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .accessibilityLabel("Meeting record")
            .background(palette.surfaceRaised, in: .rect(cornerRadius: 12))
            .frame(maxHeight: .infinity)
            if !session.notice.isEmpty {
                Text(session.notice).font(.callout).fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Record status. " + session.notice)
            }
            listenRow(session)
            Button { owner.openSavedMeetings() } label: {
                Label("Saved meetings", systemImage: "tray.full")
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(PanelActionStyle(.secondary))
            .font(.system(size: 15, weight: .semibold))
            .accessibilityHint("Opens the list of meetings you chose to save.")
            // With a save confirmation and a spoken delete confirmation on screen together, only Keep takes Return.
            let primary = MeetingConfirmDefault.choose(confirmingSave: session.confirmingSave, confirmingDelete: session.confirmingDelete)
            HStack(spacing: 8) {
                Button {
                    if session.confirmingSave { session.cancelSave() } else { session.askSave() }
                } label: {
                    Text(session.confirmingSave ? MeetingSaveWording.declineButton : "Save").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.secondary))
                .disabled(session.record == nil || session.busy)
                .accessibilityHint(session.confirmingSave ? "Does not save. Nothing is written." : "Asks you to confirm before an encrypted copy is kept on this Mac.")
                if session.confirmingSave {
                    Button { session.confirmSave(edits: owner.meetingEdits.edits(current: owner.model.writing)) } label: {
                        Text(MeetingSaveWording.confirmButton).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(PanelActionStyle(.primary))
                    .keyboardShortcut(primary == .saveMeeting ? .defaultAction : nil)
                    .accessibilityHint("Keeps an encrypted copy on this Mac. Audio is never kept.")
                }
                Button { session.exportMarkdown() } label: {
                    Text("Export Markdown").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.secondary))
                .disabled(session.record == nil)
                .accessibilityHint("Opens a save panel so you choose where. The file is plain text and is not encrypted.")
                if session.confirmingDelete {
                    Button { session.confirmingDelete = false } label: {
                        Text("Keep").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(PanelActionStyle(.secondary))
                    .keyboardShortcut(primary == .keep ? .defaultAction : nil)
                    Button { owner.deleteMeetingRecord() } label: {
                        Text("Delete now").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(PanelActionStyle(.destructive))
                    .disabled(session.busy)
                    .accessibilityHint(session.busy ? "Not available while Proxa is saving or deleting. Wait a moment."
                                       : "Deletes the transcript, summary and any saved copy. This cannot be undone.")
                } else {
                    Button { session.confirmingDelete = true } label: {
                        Text("Delete").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(PanelActionStyle(.destructive))
                    .disabled(session.record == nil || session.busy)
                    .accessibilityHint(session.busy ? "Not available while Proxa is saving or deleting. Wait a moment."
                                       : "Asks you to confirm before deleting the transcript, summary and any saved copy.")
                }
            }.font(.system(size: 15, weight: .semibold))
        }
    }

    /// Rename You and Others for this meeting. Typed or chosen. Stored with this meeting only.
    @ViewBuilder private func namesRow(_ session: MeetingRecordSession) -> some View {
        HStack(spacing: 8) {
            nameMenu(session, channel: .microphone, title: "You")
            nameMenu(session, channel: .appAudio, title: "Others")
            Spacer(minLength: 0)
        }
        .font(.system(size: 14, weight: .semibold))
        Text("Others is everyone heard on the call audio. Proxa does not tell them apart.")
            .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private func nameMenu(_ session: MeetingRecordSession, channel: MeetingChannel, title: String) -> some View {
        Menu {
            if channel == .appAudio {
                ForEach(session.nameSuggestions, id: \.self) { name in
                    Button(name) { session.rename(channel, to: name) }
                }
                Divider()
            }
            Button("Reset to " + title) { session.rename(channel, to: "") }
            Button("Type a name…") { session.typedName = ""; session.renamingChannel = channel }
        } label: {
            Label(session.labels.name(for: channel), systemImage: MeetingTurnPresentation.symbol(for: channel))
                .lineLimit(1).frame(minHeight: 36).contentShape(.rect)
        }
        .accessibilityLabel("Name for " + title.lowercased() + ", currently " + session.labels.name(for: channel))
        .popover(isPresented: Binding(get: { session.renamingChannel == channel }, set: { if !$0 { session.renamingChannel = nil } })) {
            @Bindable var typing = session
            VStack(alignment: .leading, spacing: 8) {
                Text("Name for " + title.lowercased()).font(.headline)
                TextField("Name", text: $typing.typedName).textFieldStyle(.roundedBorder).frame(width: 220)
                    .accessibilityLabel("Name for " + title.lowercased())
                    .onSubmit { session.rename(channel, to: session.typedName); session.renamingChannel = nil }
                Button("Use this name") { session.rename(channel, to: session.typedName); session.renamingChannel = nil }
                    .buttonStyle(PanelActionStyle(.primary))
            }.padding(12)
        }
    }

    /// The turns, each with a label, a shape and its numbered lines. VoiceOver reads the label first.
    @ViewBuilder private func turnsBlock(_ session: MeetingRecordSession) -> some View {
        let turns = session.record.map { MeetingTurnPresentation.turns($0) } ?? []
        if !turns.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Who said what").font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(Array(turns.enumerated()), id: \.offset) { _, turn in
                    TurnRow(turn: turn, size: 16)
                }
            }
        }
    }

    /// One click opens one short command capture. The listening state is a word and a symbol, never colour alone.
    @ViewBuilder private func listenRow(_ session: MeetingRecordSession) -> some View {
        if session.listening {
            HStack(spacing: 8) {
                Label("Listening", systemImage: "mic.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityLabel("Listening for a meeting command")
                Spacer(minLength: 8)
                Button { owner.stopRecordListen() } label: {
                    Label(MeetingReviewListen.stopLabel, systemImage: "stop.fill")
                        .frame(minWidth: 160, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.secondary))
                .accessibilityLabel(MeetingReviewListen.stopLabel)
                .accessibilityHint("Closes the microphone. Nothing is done.")
            }
            .font(.system(size: 15, weight: .semibold))
        } else {
            Button { owner.listenOnRecord() } label: {
                Label(MeetingReviewListen.buttonLabel, systemImage: "mic")
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(PanelActionStyle(.secondary))
            .font(.system(size: 15, weight: .semibold))
            .disabled(session.record == nil || owner.model.meetingLive)
            .accessibilityLabel(MeetingReviewListen.buttonLabel)
            .accessibilityHint("Opens the microphone for one command, such as Proxa, draft the follow-up email, or Proxa, delete this meeting. Say Stop to cancel.")
        }
    }

    private var border: Color {
        contrast == .increased ? palette.textPrimary : palette.separator
    }

    private func format(_ name: String, action: @escaping () -> Void) -> some View {
        let selected = owner.model.writingKind.localizedCaseInsensitiveContains(name)
        let hint = owner.model.meetingDraft ? "Shows this version and keeps your other edits." :
            "Rebuilds the text from your original words."
        return WritingFormatChoice(hint:hint, title:name, selected:selected && !owner.model.viewingMeetingSource && !owner.model.viewingMeetingRecord, action:action)
    }
}
