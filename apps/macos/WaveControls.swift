import SwiftUI

private let navy = Color(red:0.025,green:0.12,blue:0.25)
private let blue = Color(red:0,green:0.35,blue:0.83)
private let sky = LinearGradient(colors:[Color(red:0,green:0.66,blue:1),blue],startPoint:.topLeading,endPoint:.bottomTrailing)

private struct Frost: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) var solid
    @Environment(\.colorSchemeContrast) var contrast
    func body(content:Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.circular)
        let opaque = solid || contrast == .increased
        content
            .foregroundStyle(navy)
            .background {
                ZStack {
                    if !opaque { Rectangle().fill(.ultraThinMaterial) }
                    LinearGradient(colors:[Color(red:0.96,green:0.985,blue:1),Color(red:0.75,green:0.89,blue:1),Color(red:0.9,green:0.96,blue:1)],startPoint:.topLeading,endPoint:.bottomTrailing)
                        .opacity(opaque ? 1 : 0.73)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(contrast == .increased ? navy : .white.opacity(0.92),lineWidth:1.2).allowsHitTesting(false))
            .environment(\.colorScheme,.light)
    }
}
extension View {
    func glass(_ radius:CGFloat) -> some View { modifier(Frost(radius:radius)) }
}

private struct RailStyle: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(width:46,height:46).contentShape(.rect)
            .background(.white.opacity(configuration.isPressed ? 0.8 : 0),in:.rect(cornerRadius:15))
            .opacity(enabled ? 1 : 0.46)
    }
}

@MainActor struct WaveDock: View {
    let owner: App
    var state:Island { owner.island }
    var model:ConsoleState { owner.model }
    var body: some View {
        VStack(spacing:8) {
            Button(action:owner.logo) { WaveMark().frame(width:41,height:25) }
                .accessibilityLabel(state.expanded ? "Collapse Proxa" : "Open Proxa")
                .help(state.expanded ? "Collapse controls" : "Open Proxa")
                .disabled(model.guided || state.phase == .approval || state.imageImport != nil)
            if state.expanded {
                Button {
                    if model.ready || model.active || state.numbersID != nil { owner.toggle() }
                    else { owner.show(); owner.drawer(.settings); owner.enable() }
                } label: {
                    Image(systemName:model.active ? "mic.fill" : "mic")
                        .font(.system(size:20,weight:.semibold)).foregroundStyle(.white)
                        .frame(width:44,height:44).background(sky,in:Circle())
                        .shadow(color:blue.opacity(0.23),radius:5,y:3)
                }.accessibilityLabel(model.active ? "Finish listening" : model.ready ? "Talk to Proxa" : "Enable voice")
                    .help(model.active ? "Finish" : !model.ready ? "Enable voice" : model.failed.contains(1) ? "Talk" : "Talk · ⌥ Space")
                    .disabled(model.guided || model.finishing || model.checking || state.phase == .approval || state.imageImport != nil)
                Button(action:owner.inspect) {
                    Image(systemName:"waveform").font(.system(size:23,weight:.medium))
                        .foregroundStyle(state.page == .inspector || model.active ? blue : navy)
                }.accessibilityLabel("Toggle activity details").help("Activity details")
                    .disabled(model.guided || state.phase == .approval || state.imageImport != nil)
                Button(action:owner.show) {
                    Image(systemName:"bubble.left").font(.system(size:21,weight:.medium))
                }.accessibilityLabel("Open command panel").help("Commands and draft").disabled(state.phase == .approval)
                Rectangle().fill(navy.opacity(0.18)).frame(width:42,height:1).padding(.vertical,6)
                control(state.paused ? "play.fill" : "pause.fill",state.paused ? "Resume" : "Pause",owner.pauseWork)
                    .disabled(!state.canPause)
                control("stop.fill","Stop",owner.stop)
            }
        }.buttonStyle(RailStyle()).frame(maxWidth:.infinity,maxHeight:.infinity).glass(35)
    }
    func control(_ icon:String,_ name:String,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:16,weight:.bold)).frame(width:42,height:42)
                .background(.white.opacity(0.5),in:.rect(cornerRadius:13))
                .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(.white.opacity(0.85)))
                .shadow(color:navy.opacity(0.12),radius:4,y:3)
        }.accessibilityLabel(name).help(name)
    }
}

private struct Levels: View {
    let values:[Double]
    let flowing:Bool
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        TimelineView(.animation(minimumInterval:1/30,paused:reduce || !flowing)) { context in
            let time = reduce ? 0 : context.date.timeIntervalSinceReferenceDate * 3
            HStack(spacing:4.5) {
                ForEach(0..<11,id:\.self) { i in
                    let envelope = 1 - abs(Double(i-5)) * 0.15
                    let energy = flowing ? (0.5 + 0.28 * sin(time - Double(i)*0.68)) : values[values.count-11+i]
                    Capsule().fill(sky).frame(width:3.4,height:5 + 41 * energy * envelope)
                        .opacity(0.45 + envelope * 0.55)
                }
            }
        }.frame(width:84,height:48).accessibilityHidden(true)
    }
}

@MainActor struct ActivityCard: View {
    let owner:App
    @FocusState private var cancelFocused: Bool
    var state:Island { owner.island }
    var model:ConsoleState { owner.model }
    var body:some View {
        switch state.page {
        case .numbers:
            if let apps = state.apps { RunningAppsView(owner:owner,apps:apps,scan:state.scan).id(apps.id) }
            else if let window = state.windowNumbers { WindowNumbersView(owner:owner,window:window).id(window.id) }
            else if let id = state.numbersID, let scan = state.scan { SwitchScanView(owner:owner,id:id,scan:scan).id(id) }
            else if let id = state.numbersID { NumbersView(owner:owner,id:id).id(id) }
        case .words, .history: WordsView(owner:owner,model:model)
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
            case .working: working
            case .completed: completed
            default: live
            }
        }
    }
    var live:some View {
        HStack(spacing:15) {
            WaveMark().frame(width:46,height:29)
            VStack(alignment:.leading,spacing:5) {
                Text(state.phase == .held ? (owner.startedByKey ? "Release key" : "Finish now") : state.phase == .thinking ? (state.imageImport == nil ? "Thinking" : "Reading image") : "Listening")
                    .font(.system(size:22,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.78)
                Label(state.imageImport != nil ? "On device" : state.phase == .held ? "Mic off" : model.practice ? "Practice" : model.pause == .manual && !owner.startedByKey ? "Manual" : "On device",systemImage:"lock.fill")
                    .font(.system(size:14,weight:.medium)).foregroundStyle(navy.opacity(0.74))
            }
            Divider().frame(height:46)
            Levels(values:model.samples,flowing:state.phase == .thinking)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).glass(44)
    }
    var working:some View {
        VStack(spacing:13) {
            HStack(alignment:.top,spacing:11) {
                WaveMark().frame(width:30,height:22)
                VStack(alignment:.leading,spacing:5) {
                    Text(state.reading ? "Reading draft" : model.plan).font(.system(size:17,weight:.semibold)).lineLimit(2)
                    Text(model.status).font(.system(size:14))
                }
                Spacer(minLength:0)
            }
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.72))
                    .overlay(alignment:.leading) { Capsule().fill(sky).frame(width:proxy.size.width*state.progress) }
            }.frame(height:9).accessibilityLabel("Progress").accessibilityValue(state.progress.formatted(.percent))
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
            Text(request.title).font(.system(size:25,weight:.bold)).minimumScaleFactor(0.8).lineLimit(1)
            ScrollView { Label(request.detail,systemImage:request.symbol).font(.system(size:16,weight:.medium)).fixedSize(horizontal:false,vertical:true) }
                .frame(height:request.isWord ? 132 : 52).multilineTextAlignment(.center)
            Text("Waiting for you").font(.system(size:14)).foregroundStyle(navy.opacity(0.78))
            HStack(spacing:14) {
                Button {
                    guard state.request?.id == request.id else { return }
                    if request.canKeepOriginal { owner.approve(request.id,original:true) }
                    else { owner.stop() }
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
                Text("Proxa").font(.system(size:20,weight:.semibold))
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
