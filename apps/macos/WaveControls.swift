import SwiftUI

private let navy = Ink.base
private let blue = Ink.accent
private let sky = Ink.primary

// Select the property wrapper on SDKs that also expose a State macro.
private typealias HoverState = SwiftUI.State<Bool>

private struct RailStyle: ButtonStyle {
    var signal = false

    func makeBody(configuration: Configuration) -> some View {
        RailFace(configuration:configuration, signal:signal)
    }

    private struct RailFace: View {
        let configuration: ButtonStyleConfiguration
        let signal: Bool
        @Environment(\.colorScheme) private var scheme
        private var palette: SurfaceTokens { SurfaceTokens(scheme:scheme) }
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var reduced
        @Environment(\.colorSchemeContrast) private var contrast
        @HoverState private var hovering = false

        var body: some View {
            let lifted = enabled && hovering && !configuration.isPressed
            let pressed = enabled && configuration.isPressed
            let motion = SurfaceTokens.press(reduced:reduced)
            configuration.label
                .frame(minWidth:44,minHeight:44)
                .background {
                    if lifted && !signal { Circle().fill(palette.surfaceRaised) }
                }
                .opacity(enabled || signal ? 1 : contrast == .increased ? 0.94 : 0.80)
                .shadow(color:navy.opacity(lifted ? 0.10 : 0),radius:2,y:1)
                .shadow(color:navy.opacity(lifted ? 0.06 : 0),radius:5,y:2)
                .brightness(pressed ? -0.06 : lifted ? 0.025 : 0)
                .scaleEffect(pressed && !reduced ? 0.97 : 1)
                .overlay {
                    if focused {
                        Circle().stroke(palette.surfaceRaised,lineWidth:4).padding(-1)
                        Circle().stroke(palette.accent,lineWidth:2).padding(-1)
                    }
                }
                .animation(motion,value:lifted)
                .animation(motion,value:pressed)
                .frame(minWidth:44,minHeight:44)
                .contentShape(.rect)
                .onHover { hovering = $0 }
        }
    }
}

@MainActor struct WaveDock: View {
    let owner: App
    var state:Island { owner.island }
    var model:ConsoleState { owner.model }
    @AppStorage(ProxaFinish.fadeKey) private var fade = ProxaFinish.defaultFade
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme:scheme) }
    private var locked:Bool {
        model.guided || model.checking || state.numbersID != nil || state.imageImport != nil ||
        state.exclusive || state.phase == .approval ||
        state.phase == .working || model.active || model.continuous
    }
    private var canDim:Bool {
        owner.bubbleState == .idle && !state.expanded && !model.railHovered && !solid &&
        contrast != .increased && finish != .contrast
    }
    private var liveMic: Bool { model.recording || model.approvalListening || model.meetingLive }
    private var micAction: String {
        if model.meetingLive { return "Captions live" }
        if model.approvalListening { return "Listening for approval" }
        if model.continuous { return "End Drive" }
        if model.active { return "Finish listening" }
        return model.ready ? "Listen" : "Enable voice"
    }
    var body: some View {
        let status = owner.bubbleState
        let result = owner.driveBadge
        let statusDescription = result == .notice ? status.label : result == .verified ? "Done. Listening" : "Needs help. Listening"
        let presenceWord = owner.presence.shownWord.map { ". Presence: " + $0 } ?? ""
        let description = (owner.listeningRetryCue.map { "Listening. " + $0 } ?? statusDescription) + presenceWord
        VStack(spacing:4) {
            Button(action:owner.logo) {
                ProxaMarkView(state:status,level:status == .listening && !reduced ? model.samples.last ?? 0 : 0)
                    .frame(width:52,height:52)
                    .overlay(alignment:.bottomTrailing) {
                        if result != .notice {
                            Image(systemName:result == .verified ? "checkmark" : "exclamationmark")
                                .font(.caption.bold()).foregroundStyle(Ink.base)
                                .frame(width:18,height:18)
                                .background(result == .verified ? Ink.seaGlass : Ink.honey,in:Circle())
                                .overlay { Circle().stroke(Ink.base,lineWidth:1.5) }
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration:0.16), value:result)
                    .overlay(alignment:.topTrailing) {
                        // Presence shape, shown only when the display key is on. The word is in the value and help.
                        if let presence = owner.presence.shown {
                            Image(systemName:presence.symbol).font(.caption.bold()).foregroundStyle(Ink.base)
                                .frame(width:18,height:18).background(Ink.mist,in:Circle())
                                .overlay { Circle().stroke(Ink.base,lineWidth:1.5) }
                        }
                    }
                    .accessibilityHidden(true)
            }
            .buttonStyle(RailStyle(signal:true))
            .accessibilityLabel(state.numbersID != nil ? "Stop numbered navigation" : state.expanded ? "Collapse Proxa" : "Open Proxa")
            .accessibilityValue(description)
            .help(description + " · Drag to either side of a display")
            .disabled(model.guided || state.phase == .approval || state.imageImport != nil || state.exclusive || (model.continuous && state.page == .compact))
            .simultaneousGesture(DragGesture(minimumDistance:8).onEnded { _ in
                if !locked { owner.dockRail(at:NSEvent.mouseLocation) }
            })
            if state.expanded {
                tool("location.north.fill","Drive",active:!model.mode.teaching && (model.continuous || state.page == .drive)) {
                    owner.chooseMode(.selfDrive)
                }.disabled(locked)
                tool("book.closed","Guide",active:model.mode.teaching && (model.continuous || state.page == .drive)) {
                    owner.chooseMode(.learn)
                }.disabled(locked)
                tool("person.2","Meeting",active:state.page == .meeting) { owner.openMeeting() }
                    .disabled(locked || model.practice || !model.input.isEmpty || model.recovered)
                Capsule().fill(palette.separator).frame(width:28,height:1)
                Button {
                    if model.continuous { owner.stop() }
                    else if model.active || model.practice || state.numbersID != nil { owner.toggle() }
                    else {
                        if state.page != .drive { owner.chooseMode(.selfDrive) }
                        if model.ready { owner.beginDrive() } else { owner.enable() }
                    }
                } label: {
                    Image(systemName: liveMic ? "mic.fill" : "mic")
                        .font(.system(size:20,weight:.medium))
                        .foregroundStyle(liveMic ? navy : Ink.mist)
                        .frame(width:42,height:42)
                        .background(liveMic ? Ink.seaGlass : Ink.base,in:Circle())
                        .overlay { Circle().strokeBorder(liveMic ? Ink.seaGlass : Ink.haze,lineWidth:1.5) }
                }
                .buttonStyle(RailStyle(signal:liveMic))
                .accessibilityLabel(micAction)
                .accessibilityValue(liveMic ? "Microphone on" : "Microphone off")
                .help(micAction)
                .disabled(state.page == .welcome || state.exclusive || model.guided || model.finishing || model.checking || state.phase == .approval || state.phase == .working || state.imageImport != nil || model.recovered || !model.input.isEmpty)
                Button(action:owner.stop) {
                    StopCross().stroke(palette.textPrimary,style:StrokeStyle(lineWidth:2.7,lineCap:.round,lineJoin:.round))
                        .frame(width:19,height:19).frame(width:42,height:42)
                        .background(palette.surfaceRaised,in:Circle())
                        .overlay { Circle().strokeBorder(palette.textPrimary.opacity(contrast == .increased ? 1 : 0.12),lineWidth:1) }
                }.accessibilityLabel("Stop").accessibilityHint("Stops everything immediately").help("Stop everything · ⌥ Esc")
                if state.canPause {
                    tool(state.paused ? "play.fill" : "pause.fill",state.paused ? "Resume" : "Pause",active:state.paused,owner.pauseWork)
                } else {
                    tool("gearshape","Settings",active:state.page == .preferences) {
                        owner.present(.idle,page:.preferences)
                        owner.panel.makeKeyAndOrderFront(nil)
                    }.disabled(locked)
                }
            }
        }
        .buttonStyle(RailStyle())
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background {
            if state.expanded {
                RailSurface(liquid:finish == .liquid, opaque:solid || contrast == .increased || finish == .contrast)
                    .allowsHitTesting(false)
            }
        }
        .onHover { model.railHovered = $0 }
        .task(id:canDim) {
            model.railDimmed = false
            guard canDim else { return }
            do { try await Task.sleep(for:.seconds(2)) } catch { return }
            guard !Task.isCancelled, canDim else { return }
            model.railDimmed = true
        }
        .opacity(model.railDimmed && canDim ? 1-min(0.65,max(0,fade)) : 1)
        .animation(.easeOut(duration:0.18),value:model.railDimmed)
        .animation(reduced ? nil : .easeOut(duration:0.18),value:state.expanded)
    }
    func tool(_ symbol:String,_ label:String,active:Bool,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:19,weight:.medium))
                .foregroundStyle(active ? palette.selectedIcon : palette.textPrimary)
                .frame(width:40,height:40)
                .background(active ? palette.selectedFill : .clear,in:Circle())
                .overlay(alignment:.leading) {
                    if active {
                        Capsule().fill(palette.textPrimary).frame(width:3,height:12)
                            .offset(x:-7).allowsHitTesting(false)
                    }
                }
        }.buttonStyle(RailStyle(signal:active)).help(label).accessibilityLabel(label).accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct StopCross:Shape {
    func path(in r:CGRect) -> Path {
        var p = Path()
        for flip in [false,true] {
            func pt(_ x:CGFloat,_ y:CGFloat)->CGPoint { .init(x:r.width*(flip ? 1-x : x),y:r.height*y) }
            p.move(to:pt(0.06,0.06))
            p.addCurve(to:pt(0.94,0.94),control1:pt(0.33,0.22),control2:pt(0.67,0.78))
        }
        return p
    }
}

@MainActor struct ActivityCard: View {
    @Environment(\.colorScheme) private var scheme
    let owner:App
    var state:Island { owner.island }
    var model:ConsoleState { owner.model }
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        card
            .transition(.identity)
            .animation(reduced ? nil : .easeOut(duration:0.17),value:state.phase)
    }

    @ViewBuilder private var card: some View {
        switch state.page {
        case .numbers:
            if let apps = state.apps { RunningAppsView(owner:owner,apps:apps,scan:state.scan).id(apps.id) }
            else if let window = state.windowNumbers { WindowNumbersView(owner:owner,window:window).id(window.id) }
            else if let id = state.numbersID, let scan = state.scan { SwitchScanView(owner:owner,id:id,scan:scan).id(id) }
            else if let id = state.numbersID { NumbersView(owner:owner,id:id).id(id) }
        case .words, .history: WordsView(owner:owner,model:model)
        case .video: VideoPanel(owner:owner)
        case .meeting: MeetingPanel(owner:owner)
        case .writing: WritePanel(owner:owner)
        case .welcome:
            ScrollView {
                SetupContent(practise: { owner.chooseSetup(practise: true) },
                             skip: { owner.chooseSetup(practise: false) }, probing: model.probing,
                             extra: AnyView(VStack(alignment: .leading, spacing: 24) {
                                 AccessOfferRow(owner: owner)
                                 LoginOfferRow()
                             }))
                    .padding(24)
            }.frame(width:400, height:500).glass(24, adaptive:true)
        case .permission: PermissionRecoveryPage(owner:owner)
        case .drive: DrivePanel(owner:owner)
        case .preferences: ProxaSettings(owner:owner)
        case .console:
            if let list = model.wordings, model.drawer == .draft {
                DraftWordingCard(owner:owner,list:list).id(list.id)
            } else { Console(model:model,owner:owner) }
        case .inspector: inspector
        case .compact:
            switch state.phase {
            case .idle:
                if state.showsAccessNotice(model) { AccessNeededCard(owner:owner) }
                else if state.showsKeyboardNotice(model) { KeyboardShortcutCard(owner:owner,line:state.keyboardNotice ?? "") }
                else { Color.clear }
            case .approval:
                if let request = state.request {
                    if let route = state.route, case .switchApp = request.action {
                        AppRouteReview(owner:owner,request:request,route:route,step:state.routeStep).id(request.id)
                    }
                    else if case .plan(let review) = request.action { PlanReview(owner:owner,request:request,review:review) }
                    else if case .search(let snapshot,let index) = request.action {
                        SearchReview(owner:owner,request:request,snapshot:snapshot,index:index).id(snapshot.id)
                    }
                    else if case .image(let review) = request.action, !review.confirming {
                        ImageSelectionView(owner:owner,request:request,review:review).id(review.session)
                    }
                    else if request.isImage || request.isTransfer { TextReview(owner:owner,request:request).id(request.id) }
                    else { approval(request).id(request.id) }
                }
            case .working: working.transition(entrance)
            case .completed: completed.transition(entrance)
            default:
                if state.showsAccessNotice(model) {
                    AccessNeededCard(owner:owner)
                } else if state.showsKeyboardNotice(model) {
                    KeyboardShortcutCard(owner:owner,line:state.keyboardNotice ?? "")
                } else if let list = model.wordings, list.shown, list.ticket == owner.ticket {
                    SpokenWordingCard(owner:owner,list:list,recording:model.recording).id(list.id)
                } else if let list = state.results, model.continuous {
                    ResultCard(list:list, recording:model.recording && !owner.bubble.partial, requiresWake:model.requireWake || NSWorkspace.shared.isVoiceOverEnabled, hint:owner.listeningRetryCue, choose:owner.chooseResult)
                } else if let cue = owner.listeningRetryCue {
                    HStack(spacing:12) {
                        ProxaMarkView(state:.listening,level:reduced ? 0 : model.samples.last ?? 0)
                            .frame(width:46,height:46).accessibilityHidden(true)
                        VStack(alignment:.leading,spacing:4) {
                            Text(cue).font(.headline)
                            Text("Listening").font(.subheadline)
                        }
                    }
                    .accessibilityElement(children:.combine)
                    .frame(maxWidth:.infinity,maxHeight:.infinity).glass(44)
                } else if !model.pointHint.isEmpty && model.continuous {
                    PointLessonCard(owner:owner)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(SurfaceTokens(scheme: scheme).surfaceRaised).padding(8)
                        }
                        .glass(24, adaptive: true)
                } else if model.mode == .learn && model.continuous {
                    LearningCard(owner:owner,compact:true).glass(24, adaptive: true)
                } else if model.continuous && !model.editorPrompt.isEmpty {
                    VStack(alignment:.leading,spacing:8) {
                        Label("Choose an editor",systemImage:"mic.fill").font(.headline).foregroundStyle(Ink.accent)
                        Text(model.editorPrompt).font(.system(size:16))
                    }.padding(17).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).glass(24)
                } else if let step = owner.currentInstruction, model.recording, (!model.pointerVisible || UserDefaults.standard.object(forKey:"proxa.coach.enabled") as? Bool == false) {
                    VStack(alignment:.leading,spacing:8) {
                        Label(model.mode.shortTitle + " · Listening",systemImage:"mic.fill")
                            .font(.headline).foregroundStyle(Ink.accent)
                        Text(step).font(.system(size:16)).fixedSize(horizontal:false,vertical:true)
                    }.padding(17).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).glass(24)
                } else { live.transition(entrance) }
            }
        }
    }
    private var entrance: AnyTransition {
        reduced ? .identity : .asymmetric(insertion:.opacity.combined(with:.scale(scale:0.97,anchor:.trailing)),removal:.identity)
    }

    var live:some View {
        HStack(spacing:15) {
            ProxaMarkView(state:owner.bubbleState,level:owner.bubbleState == .listening && !reduced ? model.samples.last ?? 0 : 0)
                .frame(width:46,height:46)
                .accessibilityHidden(true)
            VStack(alignment:.leading,spacing:5) {
                Text(state.phase == .held ? (owner.startedByKey ? "Release key" : "Finish now") : state.imageImport != nil ? "Reading image" : model.continuous && model.recording ? model.mode.shortTitle : owner.bubbleState.label)
                    .font(.system(size:22,weight:.semibold)).tracking(-0.6).lineLimit(1).minimumScaleFactor(0.78)
                Label(state.imageImport != nil ? "On device" : state.phase == .held ? "Mic off" : model.continuous && model.recording ? owner.bubbleState.label : model.practice ? "Practice" : model.pause == .manual && !owner.startedByKey ? "Manual" : "On device",systemImage:"lock.fill")
                    .font(.system(size:14,weight:.medium)).foregroundStyle(navy.opacity(0.74))
                if let presence = owner.presence.shown, let word = owner.presence.shownWord {
                    Label(word,systemImage:presence.symbol)
                        .font(.system(size:14,weight:.medium)).foregroundStyle(navy.opacity(0.74))
                }
            }
            Divider().frame(height:46)
            VoiceRibbon(mode:state.phase == .thinking ? .thinking : state.phase == .held ? .held : .listening,model:model)
                .frame(width:90,height:48)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).glass(44)
    }
    var working:some View {
        VStack(spacing:13) {
            HStack(alignment:.top,spacing:11) {
                WaveMark().frame(width:30,height:22)
                VStack(alignment:.leading,spacing:5) {
                    Text(state.reading ? "Reading draft" : model.plan).font(.system(size:17,weight:.semibold)).lineLimit(2)
                    Text(model.continuous && !model.recording ? "Mic off · ⌥ Esc to stop" : model.status).font(.system(size:14))
                }
                Spacer(minLength:0)
            }
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.72))
                    .overlay(alignment:.leading) { Capsule().fill(sky).frame(width:proxy.size.width*state.progress) }
            }.frame(height:7).animation(reduced ? nil : .easeOut(duration:0.18),value:state.progress).accessibilityLabel("Progress").accessibilityValue(state.progress.formatted(.percent))
            if let run = state.planRun {
                Button { owner.revisitPlan(run.id) } label: {
                    Label("Review steps",systemImage:"list.number")
                        .frame(maxWidth:.infinity,minHeight:44)
                        .background(.white.opacity(0.65),in:.rect(cornerRadius:12))
                        .contentShape(.rect)
                }.buttonStyle(.plain).font(.headline)
            }
        }.padding(.horizontal,21).frame(maxWidth:.infinity,maxHeight:.infinity).glass(23)
    }
    var completed:some View {
        HStack(spacing:14) {
            Image(systemName:state.outcome == .verified ? "checkmark" : state.outcome == .failed ? "exclamationmark" : "info")
                .font(.headline).foregroundStyle(state.outcome == .failed ? navy : .white)
                .frame(width:31,height:31).background(state.outcome == .failed ? Ink.honey : sky,in:Circle())
                .accessibilityHidden(true)
            Text(state.result).font(.system(size:18,weight:.semibold)).lineLimit(state.result.count > 44 ? 3 : 2).minimumScaleFactor(0.8)
            if let list = model.wordings, !model.continuous {
                Button {
                    guard model.wordings?.id == list.id, state.phase == .completed else { return }
                    owner.showDraft()
                } label: { Text("Wording").frame(minWidth:70,minHeight:44).contentShape(.rect) }
                .buttonStyle(.plain).font(.headline).foregroundStyle(blue)
                .accessibilityLabel("Review other wordings")
            }
            if let undo = state.undo {
                Divider().frame(height:30).padding(.leading,10)
                let completion = state.timer
                Button {
                    guard state.timer == completion, state.phase == .completed, state.undo == undo else { return }
                    owner.run(undo == .undoDraft ? "undo draft" : "undo",pid:owner.front)
                } label: { Text("Undo").frame(minWidth:52,minHeight:44).contentShape(.rect) }
                .id(completion).font(.system(size:18,weight:.semibold)).buttonStyle(.plain).foregroundStyle(blue)
            }
        }.padding(.horizontal,15).frame(maxWidth:.infinity,maxHeight:.infinity).glass(29)
    }
    func approval(_ request: Island.Request) -> some View {
        let palette = SurfaceTokens(scheme: scheme)
        let alternate = request.canKeepOriginal ? "Use original" : request.confirm == "Copy" ? "Keep draft" : "Cancel"
        var forgetCard = false
        if case .word(.forgetMemory) = request.action { forgetCard = true }
        return VStack(spacing: 12) {
            ScrollView {
                VStack(spacing: 12) {
                    WaveMark().frame(width: 40, height: 24).accessibilityHidden(true)
                    Text(verbatim: request.title)
                        .font(.title.weight(.semibold)).tracking(-0.4)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Label {
                        Text(verbatim: forgetCard ? ForgetEverything.detail(ForgetChoice.shared.options) : request.detail).font(.body)
                    } icon: {
                        Image(systemName: request.symbol).foregroundStyle(palette.accent)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if case .word(.forgetMemory) = request.action { ForgetTicks(choice: ForgetChoice.shared) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if request.isLaunch && model.continuous {
                VStack(spacing: 4) {
                    if model.approvalListening {
                        Label("Say “Confirm " + request.confirm.lowercased() + " now”", systemImage: "mic.fill")
                            .font(.headline).foregroundStyle(palette.accent)
                        Text("Or say “Proxa cancel” to keep driving.").font(.callout)
                    } else {
                        Label(model.approvalStatus.isEmpty ? "Mic off. Choose a button." : model.approvalStatus,
                              systemImage: "mic.slash").font(.headline)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            } else if case .launchPlan(let plan) = request.action, plan.progressLabel != "Checking app" {
                HStack(spacing: 8) {
                    ForEach(0..<2, id: \.self) { index in
                        Capsule().fill(index == 0 || plan.previousChrome != nil ? palette.accent : palette.separator)
                            .frame(width: 28, height: 4).accessibilityHidden(true)
                    }
                    Text(plan.progressLabel).font(.callout.weight(.medium)).monospacedDigit()
                }.accessibilityElement(children: .combine)
            } else {
                Text("Waiting for you").font(.callout).foregroundStyle(palette.textSecondary)
            }
            ApprovalActions(alternate: alternate, confirm: request.confirm, isCancellation: !request.canKeepOriginal,
                            onAlternate: {
                guard state.request?.id == request.id else { return }
                if request.canKeepOriginal { owner.approve(request.id, original: true) }
                else { owner.dismissDriveRequest() }
            }, onConfirm: { owner.approve(request.id) })
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glass(24, adaptive: true)
    }
    var inspector:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:7) {
                WaveMark().frame(width:35,height:23)
                Text("Proxa").font(.system(size:20,weight:.semibold)).tracking(-0.6)
            }.frame(height:49)
            Divider()
            ScrollView {
                VStack(spacing:0) {
                    row("waveform","Heard",model.heard.isEmpty ? "No command yet" : model.heard)
                    Divider()
                    row("square.3.layers.3d","Plan",model.plan.isEmpty ? "Waiting for a command" : model.plan)
                    Divider()
                    row("circle.dotted","Doing",model.status)
                }
            }
            Divider()
            Text(model.failed.contains(2) ? "Choose Stop to cancel." : "Press ⌥ Esc to stop.")
                .italic().font(.system(size:13)).frame(maxWidth:.infinity,minHeight:43)
        }.padding(.horizontal,19).frame(maxWidth:.infinity,maxHeight:.infinity).glass(22)
    }
    func row(_ icon:String,_ label:String,_ value:String) -> some View {
        HStack(spacing:13) {
            Image(systemName:icon).font(.system(size:18)).frame(width:24)
            VStack(alignment:.leading,spacing:2) {
                Text(label).bold()
                Text(value).font(.system(size:label == "Heard" && !model.heard.isEmpty ? max(14,model.size-8) : 14)).fixedSize(horizontal:false,vertical:true)
            }.font(.system(size:14))
            Spacer(minLength:0)
        }.padding(.vertical,9).frame(minHeight:59)
    }
}
