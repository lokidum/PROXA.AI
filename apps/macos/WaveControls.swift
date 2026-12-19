import SwiftUI

private let navy = Ink.base
private let blue = Ink.accent
private let sky = Ink.primary

private struct RailStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(width:46,height:46).contentShape(.rect)
            .background(.white.opacity(configuration.isPressed ? 0.85 : 0), in:.rect(cornerRadius:16))
            .scaleEffect(configuration.isPressed && !reduced ? 0.93 : 1)
            .animation(reduced ? nil : .snappy(duration:0.15),value:configuration.isPressed)
            .opacity(enabled ? 1 : 0.46)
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
    private var locked:Bool {
        model.guided || model.checking || state.numbersID != nil || state.imageImport != nil ||
        state.exclusive || state.phase == .approval ||
        state.phase == .working || model.active || model.continuous
    }
    private var canDim:Bool {
        !state.expanded && !model.railHovered && !solid && contrast != .increased && finish != .contrast
    }
    private var badge:WaveMark.State {
        if model.meetingLive { return .meeting }
        if state.phase == .approval { return .attention }
        if state.phase == .thinking { return .thinking }
        if state.phase == .completed { return .completed }
        if state.phase == .working { return model.plan.hasPrefix("Search") ? .researching : .driving }
        if model.recording { return .listening }
        if state.page == .drive && model.mode.teaching { return .teaching }
        return model.status == "Stopped" ? .stopped : .idle
    }
    var body: some View {
        VStack(spacing:3) {
            Button(action:owner.logo) {
                WaveMark(state:badge,level:Double(model.samples.last ?? 0)).frame(width:39,height:39)
            }
            .accessibilityLabel(state.numbersID != nil ? "Stop numbered navigation" : state.expanded ? "Collapse Proxa" : "Open Proxa")
            .help("Drag to either side of a display")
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
                Capsule().fill(navy.opacity(0.13)).frame(width:28,height:1).padding(.vertical,3)
                Button {
                    if model.continuous { owner.stop() }
                    else if model.active || model.practice || state.numbersID != nil { owner.toggle() }
                    else {
                        if state.page != .drive { owner.chooseMode(.selfDrive) }
                        if model.ready { owner.beginDrive() } else { owner.enable() }
                    }
                } label: {
                    Image(systemName: model.recording || model.meetingLive ? "mic.fill" : "mic")
                        .font(.system(size:20,weight:.medium))
                        .foregroundStyle(model.recording || model.meetingLive ? navy : .white)
                        .frame(width:42,height:42)
                        .background(model.recording || model.meetingLive ? Ink.seaGlass : Ink.accent,in:Circle())
                }.accessibilityLabel(model.meetingLive ? "Captions live" : model.continuous ? "End Drive" : model.active ? "Finish listening" : model.ready ? "Listen" : "Enable voice")
                .help(model.recording ? "Listening" : "Listen continuously")
                .disabled(state.exclusive || model.guided || model.finishing || model.checking || state.phase == .approval || state.phase == .working || state.imageImport != nil || model.recovered || !model.input.isEmpty)
                Button(action:owner.stop) {
                    StopCross().stroke(navy,style:StrokeStyle(lineWidth:2.7,lineCap:.round,lineJoin:.round))
                        .frame(width:19,height:19).frame(width:42,height:42)
                        .background(.white.opacity(0.55),in:Circle())
                }.accessibilityLabel("Stop").help("Stop everything · ⌥ Esc")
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
        .buttonStyle(RailStyle()).frame(maxWidth:.infinity,maxHeight:.infinity).glass(35)
        .onHover { model.railHovered = $0 }
        .task(id:canDim) {
            model.railDimmed = false
            guard canDim else { return }
            do { try await Task.sleep(for:.seconds(2)) } catch { return }
            guard !Task.isCancelled, canDim else { return }
            model.railDimmed = true
        }
        .opacity(model.railDimmed && canDim ? 1-min(0.65,max(0,fade)) : 1)
        .animation(reduced ? nil : .easeOut(duration:0.14),value:state.expanded)
    }
    func tool(_ symbol:String,_ label:String,active:Bool,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:19,weight:.medium))
                .foregroundStyle(active ? Ink.accent : navy)
                .frame(width:42,height:42)
                .background(active ? Ink.haze.opacity(0.33) : .clear,in:Circle())
                .overlay(alignment:.leading) {
                    if active { Capsule().fill(Ink.accent).frame(width:3,height:13) }
                }
        }.help(label).accessibilityLabel(label).accessibilityAddTraits(active ? .isSelected : [])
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
    let owner:App
    @FocusState private var cancelFocused: Bool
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
        case .drive: DrivePanel(owner:owner)
        case .preferences: ProxaSettings(owner:owner)
        case .console: Console(model:model,owner:owner)
        case .inspector: inspector
        case .compact:
            switch state.phase {
            case .idle: Color.clear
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
                if !model.pointHint.isEmpty && model.continuous {
                    PointLessonCard(owner:owner).glass(24)
                } else if model.mode == .learn && model.continuous {
                    LearningCard(owner:owner,compact:true).glass(24)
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
            WaveMark(state:model.recording ? .listening : .thinking,level:Double(model.samples.last ?? 0)).frame(width:43,height:43)
            VStack(alignment:.leading,spacing:5) {
                Text(state.phase == .held ? (owner.startedByKey ? "Release key" : "Finish now") : state.phase == .thinking ? (state.imageImport == nil ? "Thinking" : "Reading image") : model.continuous ? model.mode.shortTitle : "Listening")
                    .font(.system(size:22,weight:.semibold)).tracking(-0.6).lineLimit(1).minimumScaleFactor(0.78)
                Label(state.imageImport != nil ? "On device" : state.phase == .held ? "Mic off" : model.continuous && model.recording ? "Listening" : model.practice ? "Practice" : model.pause == .manual && !owner.startedByKey ? "Manual" : "On device",systemImage:"lock.fill")
                    .font(.system(size:14,weight:.medium)).foregroundStyle(navy.opacity(0.74))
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
            Image(systemName:"checkmark").font(.system(size:15,weight:.bold)).foregroundStyle(.white)
                .frame(width:31,height:31).background(sky,in:Circle())
            Text(state.result).font(.system(size:18,weight:.semibold)).lineLimit(2).minimumScaleFactor(0.8)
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
    func approval(_ request:Island.Request) -> some View {
        VStack(spacing:12) {
            WaveMark().frame(width:40,height:25)
            Text(request.title).font(.system(size:24,weight:.semibold)).tracking(-0.6).minimumScaleFactor(0.76).lineLimit(2).multilineTextAlignment(.center)
            ScrollView { Label(request.detail,systemImage:request.symbol).font(.system(size:16,weight:.medium)).fixedSize(horizontal:false,vertical:true) }
                .frame(height:request.isWord ? 132 : request.isLaunch ? 105 : 56).multilineTextAlignment(.center)
            if request.isLaunch && model.continuous {
                VStack(spacing:4) {
                    if model.approvalListening {
                        Label("Say “Confirm " + request.confirm.lowercased() + " now”",systemImage:"mic.fill")
                            .font(.system(size:16,weight:.semibold)).foregroundStyle(blue)
                        Text("Or say “Proxa cancel” to keep driving.")
                            .font(.system(size:14)).foregroundStyle(navy)
                    } else {
                        Label(model.approvalStatus.isEmpty ? "Mic off. Choose a button." : model.approvalStatus,
                              systemImage:"mic.slash")
                            .font(.system(size:15,weight:.medium)).foregroundStyle(navy)
                    }
                }.multilineTextAlignment(.center).frame(minHeight:46)
                    .accessibilityElement(children:.combine)
            } else if case .launchPlan(let plan) = request.action, plan.progressLabel != "Checking app" {
                HStack(spacing:8) {
                    ForEach(0..<2, id: \.self) { index in
                        Capsule().fill(index == 0 || plan.previousChrome != nil ? blue : navy.opacity(0.15))
                            .frame(width:28,height:4)
                    }
                    Text(plan.progressLabel).font(.system(size:13,weight:.medium)).monospacedDigit()
                }.accessibilityElement(children:.combine)
            } else {
                Text("Waiting for you").font(.system(size:14)).foregroundStyle(navy.opacity(0.78))
            }
            HStack(spacing:14) {
                Button {
                    guard state.request?.id == request.id else { return }
                    if request.canKeepOriginal { owner.approve(request.id,original:true) }
                    else { owner.dismissDriveRequest() }
                } label: {
                    Text(request.canKeepOriginal ? "Use original" : request.confirm == "Copy" ? "Keep draft" : "Cancel").frame(maxWidth:.infinity,minHeight:44)
                        .background(.white.opacity(0.55),in:.rect(cornerRadius:12))
                        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(blue))
                }
                .focused($cancelFocused).onAppear { cancelFocused = !request.canKeepOriginal }
                Button { owner.approve(request.id) } label: {
                    Text(request.confirm).foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:44).background(sky,in:.rect(cornerRadius:12))
                }
            }.buttonStyle(.plain).font(.system(size:16,weight:.semibold))
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity).glass(26)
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
