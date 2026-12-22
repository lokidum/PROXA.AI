import SwiftUI
import AppKit

/// The panel never sends words to Drive, the tutor, history or meeting notes.
@MainActor @Observable final class LiveCaptions {
    enum Phase { case off, consent, starting, listening, meeting, failed, ended }
    private(set) var phase = Phase.off
    private(set) var text = ""
    /// Who is talking now, as a label and a shape, when the meeting has both sides. Never colour alone.
    private(set) var turn:LabelledTurn?
    private(set) var status = ""
    private var generation = UUID()
    /// When listening began, and when words were last recognised (system uptime). Times only, never text.
    @ObservationIgnored private var listeningSince = 0.0
    @ObservationIgnored private var lastWords = 0.0
    /// True only in the smoke launch, which must never speak.
    @ObservationIgnored private var silent = false
    @ObservationIgnored private var work: Task<Void,Never>?
    @ObservationIgnored private var clear: Task<Void,Never>?
    @ObservationIgnored private var releaseAudio: (() -> Void)?
    @ObservationIgnored private weak var owner: App?
    let window = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)

    static func requested(_ input:String) -> Bool {
        ["live captions","start live captions","show live captions","caption this video","caption a video",
         "caption video","open video captions","caption mac audio","turn on live captions"].contains(Command.normal(input))
    }

    func show(_ app:App, meeting:Bool = false) {
        stop()
        owner = app
        phase = meeting ? .meeting : .consent
        status = meeting ? "Meeting" : "Live captions"
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { stop(); return }
        let width = min(760,frame.width - 24)
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView:CaptionView(session:self))
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(.init(x:frame.midX-width/2,y:frame.minY+44,width:width,height:168),display:true)
        window.orderFrontRegardless()
        if meeting { mirror(app.model.meetingText) }
    }

    func mirror(_ transcript:String, turn:LabelledTurn? = nil) {
        guard phase == .meeting else { return }
        update(transcript, id:generation, turn:turn)
    }

    private func update(_ transcript:String, id:UUID, turn:LabelledTurn? = nil) {
        guard generation == id, phase == .listening || phase == .meeting else { return }
        if !transcript.isEmpty { lastWords = ProcessInfo.processInfo.systemUptime }
        text = transcript.suffix(240).split(whereSeparator: \.isWhitespace).joined(separator:" ")
        self.turn = turn.map { LabelledTurn(label:$0.label,channel:$0.channel,symbol:$0.symbol,text:text,numbers:[],overlapped:$0.overlapped) }
        clear?.cancel()
        clear = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(6)) } catch { return }
            guard self?.generation == id else { return }
            self?.text = ""
            self?.turn = nil
        }
    }

    /// After the captions ended on their own (silence or the hour limit) or failed: back to the consent screen,
    /// with its text and its Start button, and nothing more. Capture starts only when the person presses Start.
    func startAgain() {
        guard phase == .ended || phase == .failed else { return }
        invalidate()
        text = ""
        turn = nil
        phase = .consent
        status = ""
    }

    func start() {
        guard phase == .consent, let owner, !owner.voice.active, !owner.model.continuous,
              !owner.model.practice, !owner.island.exclusive, owner.island.phase == .idle else { return }
        phase = .starting
        status = "Checking on-device speech…"
        let id = generation
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            work = Task { [weak self] in
                let locale = await Voice.preferredLocale()
                guard let self, self.generation == id, !Task.isCancelled else { return }
                guard let locale else { fail("Install English speech recognition on this Mac."); return }
                let audio = MeetingAudio()
                releaseAudio = { audio.stop() }
                do {
                    try audio.startMac(locale:locale,firstSound:{ [weak self] in
                        guard let self, self.generation == id else { return }
                        self.status = "Mac audio · Mic off"
                    },caption:{ [weak self] in self?.update($0,id:id) },ended:{ [weak self] _ in
                        guard let self, self.generation == id else { return }
                        self.fail("Transcription ended. Close and restart live captions.")
                    })
                } catch {
                    if generation == id { fail("Check System Audio Recording access in Privacy & Security, then restart captions.") }
                    return
                }
                guard generation == id else { audio.stop(); return }
                phase = .listening
                status = "Mac audio · Mic off · Waiting for sound"
                listeningSince = ProcessInfo.processInfo.systemUptime
                lastWords = listeningSince
                while !Task.isCancelled {
                    do { try await Task.sleep(for:.seconds(1)) } catch { return }
                    guard generation == id else { return }
                    if !audio.healthy { fail("Mac audio disconnected. Close and start again."); return }
                    let now = ProcessInfo.processInfo.systemUptime
                    let verdict = CaptionLimits.verdict(elapsed:now - listeningSince,quiet:now - lastWords)
                    if let notice = CaptionLimits.notice(verdict) { end(notice); return }
                }
            }
            return
        }
        #endif
        fail("Mac audio captions need macOS 26 and an on-device speech model.")
    }

    private func invalidate() {
        generation = UUID()
        work?.cancel()
        work = nil
        clear?.cancel()
        clear = nil
        releaseAudio?()
        releaseAudio = nil
        text = ""
        turn = nil
    }

    private func fail(_ reason:String) {
        invalidate()
        phase = .failed
        status = reason
    }

    /// Captions stop on their own, after silence or at the hard limit. The audio is released first, then the
    /// notice stays on screen, is announced to VoiceOver and is spoken (unless VoiceOver is reading it).
    private func end(_ notice:String) {
        invalidate()
        phase = .ended
        status = notice
        NSAccessibility.post(element:window,notification:.announcementRequested,
                             userInfo:[.announcement:notice,.priority:NSAccessibilityPriorityLevel.high.rawValue])
        if !silent, !NSWorkspace.shared.isVoiceOverEnabled, let owner {
            owner.speech.start(notice,progress:{ _ in },finished:{})
        }
    }

    func stop() {
        invalidate()
        phase = .off
        status = ""
        window.orderOut(nil)
        window.contentView = nil
        owner = nil
    }

    func smoke(_ app:App) {
        show(app)
        precondition(phase == .consent && releaseAudio == nil && !window.isKeyWindow && window.frame.height == 168)
        stop()
        show(app,meeting:true)
        let id = generation
        mirror("Proxa stop")
        precondition(phase == .meeting && text == "Proxa stop")
        mirror(String(repeating:"hello ",count:4000)+"open Chrome")
        precondition(text.count <= 240 && text.hasSuffix("open Chrome"))
        mirror("Revised")
        precondition(text == "Revised")
        app.stop()
        update("Stale",id:id)
        precondition(phase == .off && text.isEmpty && !window.isVisible)
        // The automatic stop: audio released, notice kept, no words kept.
        show(app)
        silent = true
        phase = .listening
        text = "words"
        end(CaptionLimits.notice(.silence) ?? "")
        precondition(phase == .ended && releaseAudio == nil && text.isEmpty && status.contains("silence"))
        precondition(CaptionView.closeLabel(.ended) == "Close" && CaptionView.closeLabel(.listening) == "Stop captions")
        // Start again goes back to the consent step, never straight to listening when a check fails.
        startAgain()
        precondition(phase == .consent && releaseAudio == nil && work == nil)
        stop()
        silent = false
        precondition(phase == .off)
    }
}

private struct CaptionView:View {
    let session:LiveCaptions
    @AppStorage("captionReadingSize") private var size = 26

    /// The words, with the label and shape of who is talking first when the meeting has both sides.
    @ViewBuilder private var captionBody:some View {
        let words = session.text.isEmpty ? "…" : session.text
        if let turn = session.turn, let label = turn.label, !session.text.isEmpty {
            VStack(spacing:4) {
                Label(label,systemImage:turn.symbol)
                    .font(.system(size:16,weight:.semibold)).foregroundStyle(.white)
                    .padding(.horizontal,10).padding(.vertical,3)
                    .overlay { TurnShape(channel:turn.channel).stroke(.white,lineWidth:1.5) }
                Text(words)
                    .font(.system(size:CGFloat(size),weight:.medium))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7).truncationMode(.head)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(turn.spoken)
        } else {
            Text(words)
                .font(.system(size:CGFloat(size),weight:.medium))
                .multilineTextAlignment(.center).lineLimit(2).truncationMode(.head)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }
    }

    /// What the close button is called. Once captions have ended or failed there is nothing left to stop.
    static func closeLabel(_ phase:LiveCaptions.Phase) -> String {
        switch phase {
        case .meeting: return "Hide floating captions"
        case .ended, .failed: return "Close"
        default: return "Stop captions"
        }
    }

    var body:some View {
        VStack(spacing:8) {
            HStack(spacing:12) {
                Image(systemName:"captions.bubble.fill").foregroundStyle(.cyan)
                Text(session.status).font(.headline)
                Spacer()
                if session.phase == .meeting || session.phase == .listening {
                    Stepper("\(size) pt",value:$size,in:18...32,step:2)
                        .accessibilityLabel("Caption size").accessibilityValue("\(size) points")
                }
                Button(action:session.stop) {
                    Image(systemName:"xmark").frame(width:36,height:36)
                }.buttonStyle(.plain).accessibilityLabel(Self.closeLabel(session.phase))
            }
            if session.phase == .consent {
                Text("Caption sound from all apps, including calls and notifications. Your mic stays off. Get everyone’s agreement before captioning a call.")
                    .font(.system(size:16)).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                Button("Start Mac audio captions",action:session.start).buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                captionBody
                if session.phase == .ended || session.phase == .failed {
                    Button("Start again",action:session.startAgain).buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
        }
        .padding(.horizontal,22).padding(.vertical,12)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .foregroundStyle(.white).background(Color(red:0.04,green:0.07,blue:0.13).opacity(0.96),in:.rect(cornerRadius:22))
        .environment(\.colorScheme,.dark)
    }
}

@MainActor extension App {
    @objc func openCaptions() {
        if model.meetingLive { subtitles.show(self,meeting:true); return }
        guard !island.exclusive, !model.guided, !model.recovered, !model.practice,
              !model.checking, model.input.isEmpty, island.request == nil, island.imageImport == nil,
              island.numbersID == nil, !pointerDriver.active, island.phase != .working,
              island.phase != .approval, panel.attachedSheet == nil else { return }
        stop()
        subtitles.show(self)
    }
}
