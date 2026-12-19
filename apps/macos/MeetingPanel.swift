import SwiftUI

@MainActor struct MeetingPanel: View {
    let owner: App
    @AppStorage("proxa.meeting.readingSize") private var readingSize = 18
    private var textSize: CGFloat { CGFloat(min(30, max(16, readingSize))) }
    private var model: ConsoleState { owner.model }
    private var hasText: Bool { !model.meetingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var assistant:MeetingAssistant { owner.meetingAssistant }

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
            HStack(spacing: 10) {
                WaveMark().frame(width: 36, height: 22)
                Text("Meeting").font(.system(size: 23, weight: .semibold)).tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Label(sourceStatus,
                      systemImage: model.meetingLive ? "mic.fill" : "mic.slash")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(model.meetingLive ? Ink.rose : Ink.soft)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(.white.opacity(0.78), in: Capsule())
            }
            if model.meetingLive || hasText {
                captions
            } else {
                setup
            }
            if !notice.isEmpty && !(model.compactMeeting && model.meetingLive) {
                Text(notice).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            }
            actions
            Text("Stop or ⌥ Esc discards the captions and notes.")
                .font(.system(size: 13)).foregroundStyle(Ink.soft)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .padding(model.compactMeeting ? 14 : 20)
        .frame(width: 460, height: model.compactMeeting ? 340 : 530)
        .glass(29)
    }

    private var setup: some View {
        @Bindable var model = owner.model
        return VStack(alignment: .leading, spacing: 10) {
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
                }
                .accessibilityLabel("Meeting audio source")
                .accessibilityValue(assistant.source?.localizedName ?? "Microphone only")
            }.frame(height:30)
            Text(assistant.source == nil ? "Local captions only. No audio file is saved." : "All audio from this app may be heard. Use headphones to avoid echo.")
                .font(.system(size:14)).foregroundStyle(Ink.soft).fixedSize(horizontal:false,vertical:true)
            Text("Context").font(.headline)
            contextField
            Toggle("Everyone agrees to these sources and captions", isOn: $model.meetingConsent)
                .toggleStyle(.checkbox).font(.system(size: 15, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 36)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.58), in: .rect(cornerRadius: 18))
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
            .padding(10).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(.white.opacity(0.75),in:.rect(cornerRadius:12))
            .accessibilityLabel("Meeting context, optional, up to 3000 characters")
    }

    private var guidance:some View {
        @Bindable var assistant = owner.meetingAssistant
        return VStack(alignment:.leading,spacing:6) {
            Picker("Meeting tools",selection:$assistant.section) {
                ForEach(MeetingAssistant.Section.allCases,id: \.self) { item in Text(item.rawValue).tag(item) }
            }.pickerStyle(.segmented).labelsHidden()
            if assistant.section == .context { contextField }
            else {
                ScrollView {
                    VStack(alignment:.leading,spacing:8) {
                        if assistant.section == .summary {
                            Text(model.meetingOverview.isEmpty ? "Waiting for the first caption." : model.meetingOverview)
                        } else if let evidence = assistant.evidence {
                            Text(evidence.question).bold()
                            Text(assistant.thinking ? "Checking notes on this Mac…" : "Suggested reply").font(.headline)
                            Text(assistant.answer)
                            if !assistant.excerpt.isEmpty {
                                DisclosureGroup("Related excerpt") { Text(assistant.excerpt).textSelection(.enabled) }
                            }
                        } else { Text("Questions and possible replies appear here.") }
                    }.font(.system(size:textSize)).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
                .padding(10).frame(maxHeight:.infinity)
                .background(.white.opacity(0.58),in:.rect(cornerRadius:14))
            }
        }
    }

    private var captions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if model.meetingLive {
                    Button(action:owner.openCaptions) {
                        Image(systemName:"captions.bubble").frame(width:32,height:32)
                    }.accessibilityLabel("Float meeting captions").help("Float meeting captions")
                }
                Button(action: owner.toggleCompactMeeting) {
                    Label(model.compactMeeting ? "Expand" : "Compact",
                          systemImage: model.compactMeeting ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
                        .frame(minHeight: 32)
                }
                if model.compactMeeting {
                    Button(model.showMeetingCues ? "Captions" : "Show cues") { model.showMeetingCues.toggle() }
                        .frame(minHeight: 32)
                }
                if !model.compactMeeting || !model.showMeetingCues {
                    Button { model.followCaptions.toggle() } label: {
                        Image(systemName: model.followCaptions ? "pause.circle" : "arrow.down.to.line.circle")
                            .frame(width:32,height:32)
                    }
                    .accessibilityLabel(model.followCaptions ? "Pause caption scrolling" : "Follow latest captions")
                    .help(model.followCaptions ? "Pause scrolling. Captions continue." : "Follow latest captions")
                }
                Spacer()
                Stepper("\(readingSize) pt", value: $readingSize, in: 16...30, step: 2)
                    .fixedSize()
                    .accessibilityLabel("Caption and cue size")
                    .accessibilityValue("\(readingSize) points")
            }.font(.headline).foregroundStyle(Ink.accent)
            if !model.compactMeeting || !model.showMeetingCues {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(hasText ? model.meetingText : "Listening for speech…")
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
                .background(.white.opacity(0.76), in: .rect(cornerRadius: 14))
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
        return HStack(spacing: 10) {
            Button(action: owner.stop) {
                Label(reviewing ? "Stop" : "Cancel", systemImage: reviewing ? "stop.fill" : "xmark")
                    .foregroundStyle(reviewing ? Ink.rose : Ink.base)
                    .frame(width: reviewing ? 94 : 140, height: 46)
                    .background(.white.opacity(0.8), in: .rect(cornerRadius: 14))
            }
            if reviewing {
                Button("Draft email") { owner.reviewMeeting(followUp:true) }
                    .frame(width: 116, height: 46)
                    .background(.white.opacity(0.82), in: .rect(cornerRadius: 14))
                    .disabled(!hasText)
                    .accessibilityHint("Ends capture and opens an editable follow-up. Nothing is sent.")
            }
            Button {
                if reviewing { owner.reviewMeeting() }
                else if !ready { owner.enable() }
                else if model.ready && model.meetingConsent { owner.startMeeting() }
            } label: {
                Label(title, systemImage: reviewing ? "square.and.pencil" : "mic.fill")
                    .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 46)
                    .background(Ink.primary, in: .rect(cornerRadius: 14))
            }
            .disabled(reviewing ? !hasText : !available || (ready && !model.meetingConsent))
            .accessibilityHint(reviewing ? "Ends capture and opens a summary to review." : "Requires everyone’s agreement.")
        }.font(.system(size: 16, weight: .semibold))
    }
}
