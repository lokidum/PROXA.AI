import SwiftUI

struct DrivePreference:View {
    @AppStorage("proxa.compact") private var compact = false
    var body:some View {
        Toggle("Start with just the wave",isOn:$compact).toggleStyle(.switch)
            .accessibilityHint("Keep Drive available in the menu bar without opening its guide on launch.")
    }
}

@MainActor extension App {
    func reformat(_ style:DriveWriting) {
        model.writingError = ""
        model.writingKind = style.rawValue
        model.writing = style.format(model.writingSource,signature:model.signature)
    }

    func keepWriting() {
        guard island.page == .writing, writingRevision == model.revision, !model.practice, !model.guided else { return }
        let text = model.writing.trimmingCharacters(in:.whitespacesAndNewlines)
        var candidate = draft
        guard candidate.append(text) else {
            model.writingError = "Draft full. Shorten the text or copy it before closing."
            return
        }
        model.writingSource = ""
        model.writing = ""
        writingRevision = nil
        appendPhrase(text)
    }

    func closeApprovalVoice() {
        let capture = approvalVoice
        approvalVoice = nil
        model.approvalListening = false
        capture?.cancel()
        if capture != nil { report("Microphone off") }
    }

    func listenForApproval(_ request:Island.Request) {
        guard !NSWorkspace.shared.isVoiceOverEnabled, case .launchPlan = request.action, model.continuous, !voice.active,
              !model.guided, !model.practice, approvalVoice == nil else { return }
        let capture = Voice()
        let id = request.id
        let session = ticket
        let origin = appWorkspace.active
        guard let origin else { return }
        approvalVoice = capture
        capture.installed = voice.installed
        capture.report = { [weak self, weak capture] _ in
            guard let self, let capture, self.approvalVoice === capture else { return }
            self.model.approvalListening = capture.recording
            self.report(capture.recording ? "Listening for confirmation" : "Checking confirmation")
            if !capture.active { self.closeApprovalVoice() }
        }
        capture.spokenStop = { [weak self, weak capture] in
            guard let self, let capture, self.approvalVoice === capture else { return }
            self.stop()
        }
        capture.review = { [weak self, weak capture] _ in
            guard let self, let capture, self.approvalVoice === capture else { return }
            self.closeApprovalVoice()
        }
        capture.execute = { [weak self, weak capture] text in
            guard let self, let capture, self.approvalVoice === capture else { return }
            self.closeApprovalVoice()
            guard self.ticket == session, self.model.continuous, self.island.phase == .approval,
                  self.island.request?.id == id, self.appWorkspace.active == origin,
                  capture.isClosed, Drive.confirms(text,action:request.confirm) else { return }
            self.approve(id)
        }
        capture.begin(handsFree:true,limit:10)
    }
}
