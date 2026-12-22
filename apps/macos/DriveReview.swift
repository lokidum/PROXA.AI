import SwiftUI

struct DrivePreference:View {
    @AppStorage("proxa.compact") private var compact = false
    var body:some View {
        Toggle("Start with just the logo",isOn:$compact).toggleStyle(.switch)
            .accessibilityHint("Keep Drive available in the menu bar without opening its guide on launch.")
    }
}

@MainActor extension App {
    func reformat(_ style:DriveWriting) {
        model.viewingMeetingSource = false
        model.viewingMeetingRecord = false
        model.viewingSavedMeetings = false
        savedMeetings.clear()
        model.writingError = ""
        model.writingKind = style.rawValue
        let template = style.format(model.writingSource,signature:model.signature)
        if model.meetingDraft && (style == .meeting || style == .followUp) {
            model.writing = meetingEdits.select(style, current:model.writing, template:template)
        } else {
            model.writing = template
        }
    }

    func keepWriting() {
        guard island.page == .writing, !model.viewingMeetingSource, !model.viewingMeetingRecord, writingRevision == model.revision, !model.practice, !model.guided else { return }
        let text = model.writing.trimmingCharacters(in:.whitespacesAndNewlines)
        var candidate = draft
        guard candidate.append(text) else {
            model.writingError = "Draft full. Shorten the text or copy it before closing."
            return
        }
        meetingEdits = MeetingEdits()
        meetingRecords.discard()
        model.meetingDraft = false
        model.writingSource = ""
        model.writing = ""
        writingRevision = nil
        appendPhrase(text)
    }

    func approvalOriginChanged(_ identity:AppIdentity?) {
        guard approvalVoice != nil || approvalRetry != nil else { return }
        guard let origin = approvalOrigin, identity == origin, appWorkspace.active == origin else {
            stop()
            return
        }
    }

    func closeApprovalVoice(reportClosure:Bool = true) {
        approvalOrigin = nil
        approvalRetry?.cancel()
        approvalRetry = nil
        let capture = approvalVoice
        approvalVoice = nil
        model.approvalListening = false
        model.approvalStatus = ""
        capture?.cancel()
        if reportClosure && capture != nil { report("Microphone off") }
    }

    func listenForApproval(_ request:Island.Request) {
        guard request.spokenApproval, model.continuous else { return }
        closeApprovalVoice()
        guard let origin = appWorkspace.active, !NSWorkspace.shared.isVoiceOverEnabled else {
            model.approvalStatus = "Mic off. Choose a button."
            return
        }
        let scope = ApprovalScope(ticket:ticket, requestID:request.id, origin:origin, deadline:island.deadline)
        beginApproval(scope, failures:0)
    }

    private struct ApprovalScope {
        let ticket: UUID
        let requestID: UUID
        let origin: AppIdentity
        let deadline: TimeInterval
    }

    private func currentApproval(_ scope:ApprovalScope) -> Island.Request? {
        guard ticket == scope.ticket, model.continuous, !voice.active, !model.guided, !model.practice,
              island.phase == .approval, let request = island.request, request.id == scope.requestID,
              request.spokenApproval, island.deadline == scope.deadline else { return nil }
        if case .launchPlan(let plan) = request.action {
            guard island.launchPlan == plan, plan.deadline == scope.deadline else { return nil }
        }
        guard ProcessInfo.processInfo.systemUptime < scope.deadline else { expireRequest(); return nil }
        guard appWorkspace.active == scope.origin else { stop(); return nil }
        guard !NSWorkspace.shared.isVoiceOverEnabled else { closeApprovalVoice(); return nil }
        return request
    }

    private func beginApproval(_ scope:ApprovalScope, failures:Int) {
        guard approvalVoice == nil, currentApproval(scope) != nil else { return }
        let capture = Voice()
        configureApproval(capture,scope:scope,failures:failures)
        // Healthy quiet sessions roll over at eleven seconds. Never extend the request deadline.
        capture.begin(handsFree:true,limit:15)
    }

    private var approvalUnavailableMessage: String {
        model.failed.contains(2) ? "Mic unavailable. Choose a button." : "Mic unavailable. Choose a button or press ⌥ Esc."
    }

    private func retryApproval(_ scope:ApprovalScope, failures:Int, message:String) {
        closeApprovalVoice()
        guard currentApproval(scope) != nil else { return }
        guard failures <= 2 else {
            model.approvalStatus = approvalUnavailableMessage
            report(model.approvalStatus)
            return
        }
        model.approvalStatus = message
        let delay = failures == 0 ? 160 : failures == 1 ? 500 : 1_500
        approvalOrigin = scope.origin
        approvalRetry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for:.milliseconds(delay)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.approvalRetry = nil
            self.beginApproval(scope,failures:failures)
        }
    }

    private func configureApproval(_ capture:Voice, scope:ApprovalScope, failures:Int) {
        approvalOrigin = scope.origin
        approvalVoice = capture
        capture.installed = voice.installed
        capture.report = { [weak self, weak capture] _ in
            guard let self, let capture, self.approvalVoice === capture else { return }
            guard capture.active else {
                self.closeApprovalVoice()
                self.model.approvalStatus = self.approvalUnavailableMessage
                return
            }
            self.model.approvalListening = capture.recording
            self.model.approvalStatus = capture.recording ? "Listening for confirmation" : "Mic off. Checking confirmation…"
            self.report(self.model.approvalStatus)
        }
        capture.spokenStop = { [weak self, weak capture] in
            guard let self, let capture, self.approvalVoice === capture else { return }
            self.stop()
        }
        capture.renewSilence = { [weak self, weak capture] in
            guard let self, let capture, self.approvalVoice === capture else { return }
            self.retryApproval(scope,failures:0,message:"Mic off. Listening again shortly…")
        }
        capture.recoverEmptyDrive = { [weak self, weak capture] in
            guard let self, let capture, self.approvalVoice === capture else { return false }
            self.retryApproval(scope,failures:failures+1,message:"Mic off. Retrying the microphone…")
            return true
        }
        capture.review = { [weak self, weak capture] _ in
            guard let self, let capture, self.approvalVoice === capture else { return }
            self.retryApproval(scope,failures:0,message:"Incomplete phrase. Please try again.")
        }
        capture.execute = { [weak self, weak capture] text in
            guard let self, let capture, self.approvalVoice === capture else { return }
            guard let request = self.currentApproval(scope), capture.isClosed else {
                if self.approvalVoice === capture { self.closeApprovalVoice() }
                return
            }
            let words = text.lowercased().split { $0.isWhitespace || ",.!?".contains($0) }
            if words == ["proxa","cancel"] {
                self.dismissDriveRequest()
            } else if Drive.confirms(text,action:request.confirm) {
                self.approve(request.id)
            } else {
                self.retryApproval(scope,failures:0,message:"No match. Please try again.")
            }
        }
    }

    // Exercise real callbacks without starting an audio engine or dispatching a launch.
    func checkApprovalRenewal() {
        let previous = appWorkspace
        let fake = SampleWorkspace()
        appWorkspace = fake
        defer { stop(); appWorkspace = previous }
        guard let target = LaunchTarget.resolve("TextEdit") else { preconditionFailure("Missing TextEdit") }
        func stage(failures:Int = 0) -> Voice {
            stop()
            let plan = LaunchPlan(target:target,browser:nil,deadline:ProcessInfo.processInfo.systemUptime+60,previousChrome:nil)
            reviewLaunch(plan)
            model.continuous = true
            let scope = ApprovalScope(ticket:ticket,requestID:island.request!.id,origin:fake.origin,deadline:plan.deadline)
            let capture = Voice()
            configureApproval(capture,scope:scope,failures:failures)
            return capture
        }
        guard !NSWorkspace.shared.isVoiceOverEnabled else { return }
        let duplicate = stage()
        approvalOriginChanged(fake.origin)
        precondition(approvalVoice === duplicate && model.continuous)
        duplicate.renewSilence?()
        approvalOriginChanged(fake.origin)
        precondition(approvalRetry != nil && model.continuous)
        approvalOriginChanged(fake.candidates[0])
        duplicate.execute("Proxa confirm open")
        precondition(approvalRetry == nil && approvalOrigin == nil && !model.continuous && island.queued == nil)
        let unknown = stage()
        approvalOriginChanged(nil)
        unknown.execute("Proxa confirm open")
        precondition(!model.continuous && island.request == nil && island.queued == nil)
        _ = stage()
        fake.active = fake.candidates[0]
        approvalOriginChanged(fake.origin)
        precondition(!model.continuous && approvalVoice == nil)
        fake.active = fake.origin
        let quiet = stage()
        let deadline = island.deadline
        quiet.renewSilence?()
        precondition(approvalRetry != nil && approvalVoice == nil && island.deadline == deadline)
        quiet.execute("Proxa confirm open")
        precondition(island.queued == nil)
        stop()
        precondition(approvalRetry == nil && !model.continuous)
        stage().review("Proxa confirm open")
        precondition(approvalRetry != nil && island.queued == nil)
        stage().execute("Proxa confirm search")
        precondition(approvalRetry != nil && island.queued == nil)
        let shortcuts = model.failed
        model.failed = [2]
        let failure = stage(failures:2)
        precondition(failure.recoverEmptyDrive?() == true && approvalRetry == nil && approvalVoice == nil)
        precondition(island.request?.adaptiveReview == true && model.approvalStatus == "Mic unavailable. Choose a button.")
        model.failed = []
        precondition(approvalUnavailableMessage.contains("⌥ Esc"))
        model.failed = shortcuts
        stage().execute("Proxa cancel")
        precondition(island.request == nil && model.continuous && driveTask != nil)
        let changed = stage()
        fake.active = fake.candidates[0]
        changed.execute("Proxa confirm open")
        precondition(island.queued == nil && !model.continuous)
        fake.active = fake.origin
        let stale = stage()
        expireRequest()
        stale.execute("Proxa confirm open")
        precondition(island.request == nil && island.queued == nil && driveTask != nil)
        stage().spokenStop?()
        precondition(approvalVoice == nil && !model.continuous && driveTask == nil)
        stage().execute("Confirm search now")
        precondition(approvalRetry != nil && island.queued == nil)
        stage().execute("Confirm open now.")
        precondition(island.phase == .working && island.queued != nil && approvalVoice == nil)
        stage().execute("Proxa confirm open")
        precondition(island.phase == .working && island.queued != nil && approvalVoice == nil)
        stop()
        precondition(island.queued == nil && fake.attempts == 0)
        print("Approval silence, retries, exact confirmation, cancellation, origin and expiry passed")
    }
}
