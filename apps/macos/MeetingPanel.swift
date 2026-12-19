import SwiftUI

@MainActor struct MeetingPanel: View {
    let owner: App
    @AppStorage("proxa.meeting.readingSize") private var readingSize = 18
    private var textSize: CGFloat { CGFloat(min(30, max(16, readingSize))) }
    private var model: ConsoleState { owner.model }
    private var hasText: Bool { !model.meetingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: model.compactMeeting ? 8 : 12) {
            HStack(spacing: 10) {
                WaveMark().frame(width: 36, height: 22)
                Text("Meeting notes").font(.system(size: 23, weight: .semibold)).tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Label(model.meetingLive ? "Live" : "Mic off",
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
            if !model.meetingNotice.isEmpty && !(model.compactMeeting && model.meetingLive) {
                Text(model.meetingNotice).font(.system(size: 14, weight: .medium))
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
        return VStack(alignment: .leading, spacing: 15) {
            Text("Before you start").font(.system(size: 20, weight: .semibold))
            detail("mic", "Only your microphone", "Proxa hears the room. It does not capture system audio or record a file.")
            detail("lock", "On this Mac", "Speech becomes captions and suggested questions. It cannot run commands.")
            detail("waveform", "Short gaps are possible", "Check names, decisions and dates before keeping your notes.")
            Spacer(minLength: 0)
            Toggle("Everyone has agreed to live transcription", isOn: $model.meetingConsent)
                .toggleStyle(.checkbox).font(.system(size: 15, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 36)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.58), in: .rect(cornerRadius: 18))
    }

    private func detail(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Ink.accent).font(.system(size: 17))
                .frame(width: 24, height: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(text).font(.system(size: 14)).foregroundStyle(Ink.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }

    private var captions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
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
                Text("Check cues against numbered excerpts").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    Text(model.meetingOverview.isEmpty ? "Notes will appear as the conversation develops." : model.meetingOverview)
                        .font(.system(size: textSize)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12).frame(maxHeight: .infinity)
                .background(.white.opacity(0.58), in: .rect(cornerRadius: 14))
            }
        }
    }

    private var actions: some View {
        let reviewing = model.meetingLive || hasText
        let ready = model.ready
        let title = reviewing ? "Summary" : ready ? "Start captions" : "Enable voice"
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
            .disabled(reviewing ? !hasText : ready && !model.meetingConsent)
            .accessibilityHint(reviewing ? "Ends capture and opens a summary to review." : "Requires everyone’s agreement.")
        }.font(.system(size: 16, weight: .semibold))
    }
}
