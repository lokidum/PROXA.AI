import AppKit
import Carbon

/// Talk once (the main key outside Drive), for the fixed default commands
/// (core/TalkOnceRoute.swift). Each one runs as the same step Drive builds, through the same executor, with its
/// own checks and cards (a close window card, the zoom menu checks, the protected app refusal). The window, app
/// and focus are the ones read as the capture started, and the step is refused if any of them changed.
///
/// What is not shared with Drive: Drive's handler also requires Drive's own microphone to be live, which a single
/// capture never is. Here the step instead stays authorised only while nothing newer started and nothing stopped
/// (the ticket and the capture), and Drive is off. Only a capture the person started reaches this: the always
/// listening wake word never does (core/TalkOnceRoute.swift). Web pages and other apps that only scroll by the
/// wheel are left to Drive, which can check the pointer, and the person is told so.
@MainActor extension App {
    func runTalkOnceDefault(_ command: String, heard: String, pid: pid_t) {
        let pageRead = ExperimentalFlags.effective(PageText.key)
        guard let found = DefaultCommand.parse(command, pageReading: pageRead), let request = found.step else { return }
        // Read before anything is torn down, so a refusal leaves what is on screen as it was.
        // Setup holds the keyboard and its page: a step never runs under it and never closes it.
        if island.page == .welcome || firstRun.holdsPage {
            bubble.showRetryCue(TalkOnceRoute.busy, duration: .seconds(4), told: .status)
            return
        }
        switch talkOnceGate.decision {
        // The cue alone, as `talkOnceCue` does: it sets the status line and is announced once.
        case .busy: bubble.showRetryCue(TalkOnceRoute.busy, duration: .seconds(4), told: .status); return
        case .practice: report("Recognised in practice. Nothing ran."); return
        case .run: break
        }
        let capture = talkOnceCapture
        pointLesson.cancel()
        resetIsland()
        cancelCheck()
        voice.cancel()
        desktop.cancel()
        cancelAgentWork(clear: false)
        model.active = voice.active
        model.recording = voice.recording
        model.finishing = voice.finishing
        let id = UUID()
        ticket = id
        present(.idle, page: .inspector)
        model.heard = heard
        model.plan = command
        if IsSecureEventInputEnabled() { talkOnceCue(DriveRefusal.secureTyping.sentence); return }
        guard let origin = speechOrigin, let binding = speechScreen, let onset = talkOnceOnset,
              origin.pid != getpid(), speechScreenMatches(origin), appWorkspace.active == origin else {
            if holdForAccessibility() { return }
            talkOnceCue(TalkOnceRoute.focusAgain)
            return
        }
        if holdForAccessibility() { return }
        if DirectControl.isProtected(origin.bundle) { talkOnceCue(DefaultCommand.privateApp); return }
        let safari = SafariWeb.on
        if case .refuse(let line) = SafariWeb.route(bundle: origin.bundle, enabled: safari) { talkOnceCue(line); return }
        if case .scroll = found, SafariWeb.scrollsByWheel(bundle: origin.bundle, enabled: safari) {
            talkOnceCue(TalkOnceRoute.wheelInDrive)
            return
        }
        agentWork = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.agentWork = nil } }
            let valid: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return self.talkOnceGate.stillValid(sameTicket: self.ticket == id, sameCapture: self.talkOnceCapture == capture,
                                                    cancelled: Task.isCancelled)
            }
            if case .switchTo(let name) = found {
                let presence = await AgentApps.presence(name, origin: origin)
                guard valid() else { return }
                switch presence {
                case .notOpen(let shown)?: return self.talkOnceCue(DefaultCommand.notOpen(shown))
                case .front(let shown)?: return self.talkOnceCue(DefaultCommand.alreadyFront(shown))
                case .blocked(let why)?: return self.talkOnceCue(DriveSentences.switchBlocked(why))
                case nil: return self.talkOnceCue(DefaultCommand.noSuchApp)
                case .open?: break
                }
            }
            let viewOnly = request.op != .scroll && ScreenPrivacy.isViewOnly(request.op)
            guard valid(), let snapshot = await SnapshotReader.forAction(request.op, origin: origin, binding: binding, onset: onset, viewOnly: viewOnly),
                  valid() else {
                if valid() { self.talkOnceCue("I couldn’t verify this window") }
                return
            }
            guard var step = try? AgentStep.local(request.op, request.arguments, in: snapshot) else {
                if valid() { self.talkOnceCue("I couldn’t verify this window") }
                return
            }
            if request.op == .scroll {
                // The one focused or only native scroll area, as in Drive. The pointer is not used here.
                guard let bound = AgentReach.bindScroll(step, in: snapshot, edge: false, pointer: nil) else {
                    let several = snapshot.elements.filter { $0.role == .scrollArea && $0.source == .ax }.count > 1
                    return self.talkOnceCue(several ? ScrollEnd.askWhich : DefaultCommand.noScrollArea)
                }
                step = bound
            }
            let outcome = await self.agentExecutor.perform(step, screen: snapshot, origin: origin, binding: binding,
                                                           onset: onset, app: self, authorised: valid, source: .spoken)
            guard valid(), outcome != .cancelled else { return }
            var said = outcome.message
            if outcome == .refused, let why = self.agentExecutor.refusal { said = why }
            var verified = false
            if case .verified = outcome { verified = true }
            if case .readPage = found, verified {
                self.report(PageText.introOnly(said))
                self.finish(PageText.introOnly(said), outcome: .verified)
                return
            }
            self.talkOnceCue(said, outcome: verified ? .verified : .failed)
        }
    }

    /// What is on screen and running now, read for the gate (core/TalkOnceRoute.swift).
    var talkOnceGate: TalkOnceGate {
        TalkOnceGate(continuous: model.continuous, guided: model.guided, recovered: model.recovered, checking: model.checking,
                     meetingLive: model.meetingLive, requestShowing: island.request != nil, numbersShowing: island.numbersID != nil,
                     imageImport: island.imageImport != nil, pointerActive: pointerDriver.active, exclusive: island.exclusive,
                     paused: island.paused, reading: island.reading, undoShowing: island.undo != nil, practice: model.practice)
    }

    /// A short result: shown, announced for VoiceOver and kept as the result. Never logged.
    private func talkOnceCue(_ text: String, outcome: Island.Outcome = .failed) {
        bubble.showRetryCue(text, duration: .seconds(4))
        report(text)
        finish(text, outcome: outcome)
    }
}
