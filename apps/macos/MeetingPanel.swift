import SwiftUI

@MainActor struct MeetingPanel: View {
    let owner: App
    private var model: ConsoleState { owner.model }
    private var hasText: Bool { !model.meetingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
            if !model.meetingNotice.isEmpty {
                Text(model.meetingNotice).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            }
            actions
            Text("Stop or ⌥ Esc discards the captions and notes.")
                .font(.system(size: 13)).foregroundStyle(Ink.soft)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .padding(20)
        .frame(width: 460, height: 530)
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
        VStack(alignment: .leading, spacing: 9) {
            Label("Captions", systemImage: "waveform").accessibilityAddTraits(.isHeader)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(hasText ? model.meetingText : "Listening for speech…")
                            .font(.system(size: 17)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(height: 1).id("latest")
                    }
                }
                .onChange(of: model.meetingText) { _, _ in reader.scrollTo("latest", anchor: .bottom) }
            }
            .padding(12).frame(maxHeight: .infinity)
            .background(.white.opacity(0.76), in: .rect(cornerRadius: 14))
            Label("Overview and suggested questions", systemImage: "text.bubble")
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                Text(model.meetingOverview.isEmpty ? "Notes will appear as the conversation develops." : model.meetingOverview)
                    .font(.system(size: 15)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12).frame(maxHeight: .infinity)
            .background(.white.opacity(0.58), in: .rect(cornerRadius: 14))
        }.font(.system(size: 15, weight: .semibold))
    }

    private var actions: some View {
        let reviewing = model.meetingLive || hasText
        let ready = model.ready
        let title = reviewing ? "Review notes" : ready ? "Start captions" : "Enable voice"
        return HStack(spacing: 10) {
            Button(action: owner.stop) {
                Label(reviewing ? "Stop" : "Cancel", systemImage: reviewing ? "stop.fill" : "xmark")
                    .foregroundStyle(reviewing ? Ink.rose : Ink.base)
                    .frame(width: 140, height: 46)
                    .background(.white.opacity(0.8), in: .rect(cornerRadius: 14))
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
        }.font(.system(size: 16, weight: .semibold))
    }
}
