import SwiftUI

@MainActor struct MeetingPanel: View {
    let owner: App
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    @AppStorage(MeetingLayout.readingKey) private var readingSize = 18
    private var textSize: CGFloat { CGFloat(min(30, max(16, readingSize))) }
    private var model: ConsoleState { owner.model }
    private var hasText: Bool { !model.meetingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var assistant:MeetingAssistant { owner.meetingAssistant }

    /// Raw words stay in the model and the record. Corrected spellings show here only, and never change a number.
    private var shownText:String { MeetingVocabulary.display(model.meetingText,with:model.vocabulary) }

    private var helpChoices:[(String,MeetingIsolation.Help)] {
        var choices:[(String,MeetingIsolation.Help)] = []
        choices.append(("Last question",.lastQuestion))
        choices.append(("Summary so far",.summary))
        choices.append(("Suggest a reply",.reply))
        return choices
    }

    /// Text-only live help. Nothing here is spoken, and nothing is sent into the call.
    private var helpRow:some View {
        HStack(spacing:6) {
            ForEach(helpChoices,id:\.0) { entry in
                Button { owner.meetingRecords.runHelp(entry.1,text:model.meetingText) } label: {
                    Text(entry.0).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth:.infinity,minHeight:44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.secondary))
                .disabled(!hasText)
                .accessibilityLabel(entry.0 + ", text only")
                .accessibilityHint("Shows an answer from the numbered captions. It is not spoken and is not sent to the call.")
            }
        }
    }

    @ViewBuilder private var helpResult:some View {
        if let help = owner.meetingRecords.help {
            VStack(alignment:.leading,spacing:4) {
                Text(help.title).font(.headline)
                ForEach(Array(help.lines.enumerated()),id:\.offset) { _,line in Text(verbatim:line) }
                Text("Text only. Not spoken or sent to the call.").font(.callout).foregroundStyle(palette.textSecondary)
            }
            .accessibilityElement(children:.combine)
            .accessibilityLabel("Live help")
            Divider()
        }
    }

    private var notice:String {
        if !model.meetingLive && !hasText {
            if model.probing { return "Checking for local speech…" }
            if !model.usesAnalyzer || owner.voice.installed == nil {
                return "Captions need macOS 26 or later and installed English speech."
            }
        }
        return model.meetingNotice
    }

    private var sourceStatus:String {
        guard model.meetingLive else { return "Mic off" }
        guard assistant.source != nil else { return "Mic live" }
        return assistant.callSoundDetected ? "Mic + call" : "Mic · waiting for call"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: model.compactMeeting ? 8 : 12) {
            HStack(spacing: 8) {
                WaveMark().frame(width: 28, height: 24).accessibilityHidden(true)
                Text("Meeting").font(.title.weight(.semibold)).tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Label(sourceStatus,
                      systemImage: model.meetingLive ? "mic.fill" : "mic.slash")
                    .font(.headline)
                    .foregroundStyle(model.meetingLive ? palette.textPrimary : palette.textSecondary)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(palette.surfaceRaised, in: Capsule())
            }
            if model.meetingLive || hasText {
                captions
            } else {
                setup
            }
            if !notice.isEmpty && !(model.compactMeeting && model.meetingLive) {
                Text(notice).font(.body)
                    .foregroundStyle(palette.textPrimary).fixedSize(horizontal: false, vertical: true)
            }
            actions
            Text("Stop or ⌥ Esc discards the captions and notes.")
                .font(.body).foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .padding(model.compactMeeting ? 16 : 20)
        .frame(width: 460)
        .frame(maxHeight: .infinity)
        .onChange(of: readingSize) { _, _ in
            if owner.island.page == .meeting { owner.position() }
        }
        .onChange(of: model.meetingLive || hasText) { _, _ in
            if owner.island.page == .meeting { owner.position() }
        }
        .glass(24, adaptive: true)
    }

    private var setup: some View {
        @Bindable var model = owner.model
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Menu {
                    Button("Microphone only") { chooseSource(nil) }
                    Divider()
                    ForEach(assistant.sources,id: \.processIdentifier) { app in
                        Button(app.localizedName ?? "Call app") { chooseSource(app) }
                    }
                    Divider()
                    Button("Refresh apps") { assistant.refreshApps() }
                } label: {
                    Label(assistant.source.map { "Mic + " + ($0.localizedName ?? "call app") } ?? "Microphone only",systemImage:"mic")
                        .lineLimit(1)
                        .frame(minHeight: 44).contentShape(.rect)
                }
                .controlSize(.large)
                .accessibilityLabel("Meeting audio source")
                .accessibilityValue(assistant.source?.localizedName ?? "Microphone only")
            }.frame(minHeight: 44)
            Text(assistant.source == nil ? "Local captions only. No audio file is saved." : "All audio from this app may be heard. Use headphones to avoid echo.")
                .font(.body).foregroundStyle(palette.textSecondary).fixedSize(horizontal:false,vertical:true)
            Button { owner.openSavedMeetings() } label: {
                Label("Saved meetings", systemImage: "tray.full").frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(PanelActionStyle(.secondary))
            .accessibilityHint("Opens meetings you chose to save. Nothing is saved unless you choose Save.")
            Text("Context").font(.headline)
            contextField
            Toggle(isOn: $model.meetingConsent) {
                Text("Everyone agrees to these sources and captions")
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44).contentShape(.rect)
            }
            .toggleStyle(.checkbox)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func chooseSource(_ app:NSRunningApplication?) {
        assistant.source = app
        model.meetingConsent = false
    }

    private var contextField:some View {
        TextField("Purpose, people, decisions or reference notes",text:Binding(
            get:{ assistant.context },
            set:{ value in
                assistant.context = String(value.prefix(3000))
                assistant.update(model.meetingText,live:model.meetingLive)
            }),axis:.vertical)
            .lineLimit(2...4)
            .textFieldStyle(.plain).font(.system(size:16))
            .padding(12).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(palette.surface, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.separator).allowsHitTesting(false)
            }
            .accessibilityLabel("Meeting context, optional, up to 3000 characters")
    }

    private var guidance:some View {
        @Bindable var assistant = owner.meetingAssistant
        return VStack(alignment:.leading,spacing:8) {
            Picker("Meeting tools",selection:$assistant.section) {
                ForEach(MeetingAssistant.Section.allCases,id: \.self) { item in Text(item.rawValue).tag(item) }
            }.pickerStyle(.segmented).controlSize(.large).labelsHidden()
            if assistant.section != .context { helpRow }
            if assistant.section == .context { contextField }
            else {
                ScrollView {
                    VStack(alignment:.leading,spacing:8) {
                        helpResult
                        if assistant.section == .summary {
                            Text(model.meetingOverview.isEmpty ? "Waiting for the first caption." : model.meetingOverview)
                        } else if let evidence = assistant.evidence {
                            Text(assistant.thinking ? "Checking notes on this Mac…" : "Suggested reply").font(.headline)
                            Text(assistant.answer)
                            Text(evidence.question).fontWeight(.semibold)
                            if !assistant.excerpt.isEmpty {
                                DisclosureGroup("Related excerpt") { Text(assistant.excerpt).textSelection(.enabled) }
                            }
                        } else { Text("Questions and possible replies appear here.") }
                    }.font(.system(size:textSize)).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
                .padding(12).frame(maxHeight:.infinity)
                .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var captions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if model.meetingLive {
                    Button(action:owner.openCaptions) {
                        Image(systemName:"captions.bubble").frame(width: 44, height: 44).contentShape(.rect)
                    }.accessibilityLabel("Float meeting captions").help("Float meeting captions")
                }
                Button(action: owner.toggleCompactMeeting) {
                    Label(model.compactMeeting ? "Expand" : "Compact",
                          systemImage: model.compactMeeting ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
                        .frame(minHeight: 44).contentShape(.rect)
                }
                if model.compactMeeting {
                    Button { model.showMeetingCues.toggle() } label: {
                        Text(model.showMeetingCues ? "Captions" : "Show cues")
                            .frame(minHeight: 44).contentShape(.rect)
                    }
                }
                if !model.compactMeeting || !model.showMeetingCues {
                    Button { model.followCaptions.toggle() } label: {
                        Image(systemName: model.followCaptions ? "pause.circle" : "arrow.down.to.line.circle")
                            .frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .accessibilityLabel(model.followCaptions ? "Pause caption scrolling" : "Follow latest captions")
                    .help(model.followCaptions ? "Pause scrolling. Captions continue." : "Follow latest captions")
                }
                Spacer()
                Stepper("\(readingSize) pt", value: $readingSize, in: 16...30, step: 2)
                    .fixedSize()
                    .accessibilityLabel("Caption and cue size")
                    .accessibilityValue("\(readingSize) points")
            }.font(.headline).foregroundStyle(palette.accent)
            if !model.compactMeeting || !model.showMeetingCues {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(hasText ? shownText : "Listening for speech…")
                                .font(.system(size: textSize)).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Color.clear.frame(height: 1).id("latest")
                        }
                    }
                    .accessibilityLabel("Captions")
                    .onAppear { reader.scrollTo("latest", anchor: .bottom) }
                    .onChange(of: model.meetingText) { _, _ in
                        if model.followCaptions { reader.scrollTo("latest", anchor: .bottom) }
                    }
                    .onChange(of: model.followCaptions) { _, follow in
                        if follow { reader.scrollTo("latest", anchor: .bottom) }
                    }
                }
                .padding(12).frame(maxHeight: .infinity)
                .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
            }
            if !model.compactMeeting || model.showMeetingCues {
                guidance
            }
        }
    }

    private var actions: some View {
        let reviewing = model.meetingLive || hasText
        let ready = model.ready
        let available = !model.probing && model.usesAnalyzer && owner.voice.installed != nil
        let title = reviewing ? "Review" : ready || !available ? "Start captions" : "Enable voice"
        return HStack(spacing: 8) {
            Button(action: owner.stop) {
                Label(reviewing ? "Stop" : "Cancel", systemImage: reviewing ? "stop.fill" : "xmark")
                    .frame(width: reviewing ? 96 : 140, height: 48).contentShape(.rect)
            }
            .buttonStyle(PanelActionStyle(reviewing ? .destructive : .secondary))
            if reviewing {
                Button { owner.reviewMeeting(followUp:true) } label: {
                    Text("Draft email").frame(width: 116, height: 48).contentShape(.rect)
                }
                    .buttonStyle(PanelActionStyle(.secondary))
                    .disabled(!hasText)
                    .accessibilityHint("Ends capture and opens an editable follow-up. Nothing is sent.")
            }
            Button {
                if reviewing { owner.reviewMeeting() }
                else if !ready { owner.enable() }
                else if model.ready && model.meetingConsent { owner.startMeeting() }
            } label: {
                Label(title, systemImage: reviewing ? "square.and.pencil" : "mic.fill")
                    .frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect)
            }
            .buttonStyle(PanelActionStyle(.primary))
            .disabled(reviewing ? !hasText : !available || (ready && !model.meetingConsent))
            .accessibilityHint(reviewing ? "Ends capture and opens a summary to review." : "Requires everyone’s agreement.")
        }.font(.title3.weight(.semibold))
    }
}
