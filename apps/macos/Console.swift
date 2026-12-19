import SwiftUI
import Observation
import Speech
import AVFoundation

@Observable final class ConsoleState {
    enum Drawer: String, CaseIterable { case draft = "Draft", guide = "Commands", settings = "Settings" }
    var pointTitle = ""
    var pointHint = ""
    var editorPrompt = ""
    var meetingDraft = false
    var compactMeeting = false
    var followCaptions = true
    var showMeetingCues = false
    var meetingConsent = false
    var meetingLive = false
    var meetingText = ""
    var meetingOverview = ""
    var meetingNotice = ""
    var writingError = ""
    var writing = ""
    var writingKind = ""
    var writingSource = ""
    var signature = ""
    var approvalListening = false
    var approvalStatus = ""
    var continuous = false
    var historyEnabled = true
    var mode = ProxaMode.selfDrive
    var dockLeft = UserDefaults.standard.bool(forKey:"proxa.left")
    var dockHeight = UserDefaults.standard.object(forKey:"proxa.height") as? Double ?? 0.5
    var requireWake = UserDefaults.standard.bool(forKey:"proxa.requireWake")
    var pointerVisible = false
    var coachHelp = false
    var simpleGuide = false
    var driveTopic = ""
    var driveStep = 0
    var drawer: Drawer?
    var railHovered = false
    var railDimmed = false
    var vocabulary = Vocabulary()
    var wordSource = ""
    var wordSpelling = ""
    var keepWord = false
    var wordNotice = ""
    var activity = [ActivityItem]()
    var revision = UUID()
    var status = "Ready"
    var heard = ""
    var plan = ""
    var input = ""
    var recovered = false
    var active = false
    var recording = false
    var finishing = false
    var engineName = "Checking offline speech…"
    var usesAnalyzer = false
    var probing = true
    var mic: AVAuthorizationStatus = .notDetermined
    var classicSpeech = SFSpeechRecognizerAuthorizationStatus.notDetermined
    var ready = false
    var practice = false
    var guided = false
    var check = GuidedCheck()
    var signalDetected = false
    var speakerTest = false
    var micLabel: String {
        switch mic {
        case .authorized: return "Mic allowed"
        case .denied: return "Mic settings"
        case .restricted: return "Mic restricted"
        default: return "Enable mic"
        }
    }
    var checking = false
    var accessibility = false
    var draft = Draft()
    var failed = [UInt32]()
    var samples = Array(repeating: 0.0, count: 53)
    var focus = 0
    var size = 22.0
    var pause = VoiceSession.Pause.standard
    func refresh() {
        mic = AVCaptureDevice.authorizationStatus(for:.audio)
        classicSpeech = SFSpeechRecognizer.authorizationStatus()
        ready = !probing && mic == .authorized && (usesAnalyzer || classicSpeech == .authorized)
        accessibility = AXIsProcessTrusted()
    }
}

private struct Surface: ButtonStyle {
    var fill = Color.white.opacity(0.66)
    var ink = Ink.base
    @Environment(\.isEnabled) var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) var contrast
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if ink == .white {
                    RoundedRectangle(cornerRadius:15).fill(Ink.primary)
                } else {
                    RoundedRectangle(cornerRadius:15).fill(fill)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(
                contrast == .increased || finish == .contrast ? Ink.base : Color.white.opacity(0.82)))
            .shadow(color: Ink.accent.opacity(ink == .white ? 0.2 : 0.055), radius: 5, y: 2)
            .scaleEffect(configuration.isPressed && !reduced ? 0.975 : 1)
            .animation(reduced ? nil : .snappy(duration:0.15),value:configuration.isPressed)
            .brightness(configuration.isPressed ? -0.12 : 0)
            .opacity(enabled ? 1 : 0.56)
            .contentShape(.rect)
    }
}

struct Console: View {
    @Bindable var model: ConsoleState
    let owner: App
    @FocusState private var editing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    private var primary: String {
        if model.finishing { return "Finishing…" }
        if model.active { return model.recording ? "Finish" : "Run command" }
        if model.probing { return "Checking…" }
        if model.mic == .denied { return "Mic settings" }
        if model.mic == .authorized && !model.usesAnalyzer && model.classicSpeech == .denied { return "Speech settings" }
        return model.ready ? (model.practice ? "Practise" : "Talk once") : "Enable voice"
    }
    var body: some View {
        VStack(spacing:12) {
            HStack(spacing:6) {
                WaveMark().frame(width: 36, height: 21)
                Button("Drive",action:owner.openDrive)
                    .font(.system(size: 21, weight: .semibold)).tracking(-0.7).buttonStyle(.plain)
                    .accessibilityLabel("Proxa Drive").disabled(model.active || model.guided || model.checking)
                Spacer()
                if model.practice && !model.guided && !model.active && !model.checking {
                    Button("Exit practice") {
                        model.practice = false
                        if model.drawer != .settings { owner.practiceChanged() }
                    }.buttonStyle(.bordered).controlSize(.small)
                } else {
                Label(model.recording ? (model.practice ? "Practice · mic on" : "Mic on") : (model.practice ? "Practice" : "On device"), systemImage:model.recording ? "mic.fill" : "lock.fill")
                    .font(.system(size:12,weight:.medium)).foregroundStyle(model.recording ? Ink.accent : Ink.soft)
                }
                if !model.guided {
                    Button(action:owner.openScan) {
                        Image(systemName:"switch.2").font(.system(size:19)).frame(width:44,height:44).contentShape(.rect)
                    }.accessibilityLabel("Scan panels").buttonStyle(.plain).help("Scan panels · Space selects")
                        .disabled(model.active || model.practice || model.checking || owner.island.phase == .working)
                    Button(action:owner.openNumbers) {
                        Image(systemName:"number.square").font(.system(size:19)).frame(width:44,height:44).contentShape(.rect)
                    }.accessibilityLabel("Show numbers").buttonStyle(.plain).help("Show numbered Proxa panels")
                        .disabled(model.active || model.practice || model.checking || owner.island.phase == .working)
                }
                Button { owner.hide() } label: {
                    Image(systemName:"xmark").frame(width:44,height:44).contentShape(.rect)
                }.accessibilityLabel("Hide Proxa and stop").buttonStyle(.plain).help("Hide Proxa and stop")
            }
            .padding(.trailing,-10)
            if model.guided {
                rehearsalView
            } else {
            VStack(spacing:6) {
                if model.heard.isEmpty {
                    if model.recording {
                        VoiceRibbon(mode:.listening,model:model).frame(width:210,height:36)
                    } else if model.status == "Ready" {
                        VoiceRibbon(mode:.ready,model:model).frame(width:176,height:40)
                    }
                    Text(model.status == "Ready" ? "Ready when you are" : model.status)
                        .font(.system(size:model.status == "Ready" ? min(32, model.size+4) : model.size,weight:.semibold)).tracking(-0.75).multilineTextAlignment(.center)
                        .lineLimit(3).minimumScaleFactor(0.68)
                    if model.status == "Ready" {
                        Text(model.practice ? "Practice mode · actions off" : "Try “Open Chrome” or type a command.").font(.system(size:14)).foregroundStyle(Ink.soft)
                    }
                } else {
                    if model.recording { VoiceRibbon(mode:.listening,model:model).frame(width:170,height:25) }
                    ScrollViewReader { proxy in
                        ScrollView {
                            Text(model.heard).font(.system(size:model.size,weight:.medium))
                                .multilineTextAlignment(.center).frame(maxWidth:.infinity).textSelection(.enabled)
                            Color.clear.frame(height:1).id("end")
                        }.onChange(of:model.heard) { proxy.scrollTo("end",anchor:.bottom) }
                    }
                    if !model.plan.isEmpty { Text(model.plan).font(.system(size:13)).foregroundStyle(Ink.soft) }
                    Text(model.status).font(.system(size:14,weight:.medium)).foregroundStyle(Ink.accent).multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth:.infinity).frame(height:124)
            HStack(spacing:10) {
                Button { if model.ready { owner.toggle() } else { owner.enable() } } label: {
                    HStack(spacing:7) {
                        Image(systemName:model.active ? "checkmark" : "mic.fill")
                        Text(primary)
                        if !model.active && model.ready && !model.failed.contains(1) {
                            Text("⌥ Space").font(.system(size:12,weight:.medium)).opacity(0.78)
                        }
                    }
                }.buttonStyle(Surface(fill:Ink.accent,ink:.white)).disabled(model.finishing || model.checking || model.probing)
                Button { owner.stop() } label: {
                    HStack(spacing:7) {
                        Image(systemName:"stop.fill").foregroundStyle(Ink.rose)
                        Text("Stop")
                        Text(model.failed.contains(2) ? "" : "⌥ Esc").font(.system(size:12))
                    }
                }.buttonStyle(Surface()).frame(width:154)
            }
            HStack(spacing:8) {
                Image(systemName:"text.cursor").foregroundStyle(editing ? Ink.accent : Ink.soft).accessibilityHidden(true)
                TextField("Type a command",text:$model.input,prompt:Text("Type a command").foregroundStyle(Ink.soft))
                    .font(.system(size:16)).textFieldStyle(.plain).focused($editing).onSubmit { owner.submit() }
                    .disabled(model.active).accessibilityLabel("Command").onChange(of:model.focus) { editing = true }
                if !model.input.isEmpty {
                    Button { model.input = ""; model.recovered = false; editing = true } label: {
                        Image(systemName:"xmark.circle.fill").frame(width:44,height:44).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityLabel("Clear command").disabled(model.active)
                }
                Button { owner.submit() } label: {
                    Label("Run",systemImage:"return").frame(minWidth:58,minHeight:44).contentShape(.rect)
                }.buttonStyle(.plain).foregroundStyle(Ink.accent).disabled(model.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal,13).frame(height:48)
            .background(.white.opacity(editing ? 0.86 : 0.56),in:.rect(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(editing ? Ink.accent : Ink.soft.opacity(contrast == .increased ? 0.85 : 0.18),lineWidth:editing ? 1.4 : 1))
            }
            if !model.failed.isEmpty {
                Text("Shortcut busy: " + model.failed.map { $0 == 1 ? "⌥ Space" : "⌥ Esc" }.joined(separator:", ") + ". Use the panel.")
                    .font(.callout).foregroundStyle(Ink.rose)
            }
            if model.guided {
                if model.ready && !model.active && model.check.step != .passed {
                    Button { owner.beginRehearsal(speaker:true) } label: {
                        Label(model.check.step == .time ? "Test mic with spoken time sample" : "Test mic with spoken Stop sample",
                              systemImage:"speaker.wave.2").frame(maxWidth:.infinity,minHeight:44)
                    }.buttonStyle(Surface()).help("Plays through speakers in practice mode. No commands will run.")
                } else {
                    Text("Practice only. Commands won’t run.")
                        .font(.system(size:14,weight:.medium)).foregroundStyle(Ink.soft).frame(height:44)
                }
            } else {
            HStack(spacing:0) {
                tab(.draft,"doc.text")
                Button { owner.openWords() } label: {
                    Label("Words",systemImage:"character.book.closed").font(.system(size:13,weight:.medium))
                        .frame(maxWidth:.infinity,minHeight:44).contentShape(.rect)
                }.buttonStyle(.plain).foregroundStyle(Ink.soft).disabled(model.active || model.checking)
                tab(.guide,"command")
                tab(.settings,"slider.horizontal.3")
            }.background(.white.opacity(0.28),in:.rect(cornerRadius:15))
            if let drawer = model.drawer {
                Divider()
                detail(drawer).frame(height:190)
                    .transition(reduced ? .identity : .asymmetric(insertion:.opacity.combined(with:.offset(y:-5)),removal:.identity))
            }
            }
        }
        .padding(.horizontal,20).padding(.top,10).padding(.bottom,12)
        .frame(width:460)
        .glass(29)
        .animation(reduced ? nil : .easeOut(duration:0.16),value:model.drawer)
        .foregroundStyle(Ink.base).tint(Ink.accent).environment(\.colorScheme, .light)
    }

    private var rehearsalView: some View {
        let passed = model.check.step == .passed
        let first = model.check.step == .time
        let phrase = first ? "What time is it?" : model.check.retryStop ? "Stop" : "Proxa stop"
        let canStart = model.ready
        let action = passed ? "Done" : model.active ? "Finish" : canStart ? (first ? "Start mic check" : "Start Stop check") : (model.mic == .denied ? "Mic settings" : "Enable voice")
        return VStack(spacing:12) {
            HStack(spacing:10) {
                Label("1   Microphone",systemImage:first ? "mic.fill" : "checkmark.circle.fill")
                    .foregroundStyle(Ink.accent)
                Rectangle().fill(Ink.soft.opacity(0.3)).frame(height:1)
                Label("2   Spoken Stop",systemImage:passed ? "checkmark.circle.fill" : "stop.circle")
                    .foregroundStyle(first ? Ink.soft : Ink.accent)
            }.font(.system(size:14,weight:.semibold)).frame(height:24)
            VStack(spacing:6) {
                if model.recording {
                    VoiceRibbon(mode:.listening,model:model).frame(width:170,height:26)
                }
                Text(passed ? "Both checks passed" : model.speakerTest && model.recording ? "Testing the microphone" : model.recording ? "Say “" + phrase + "”" : first ? "Microphone check" : "Spoken Stop check")
                    .font(.system(size:min(32,model.size+3),weight:.semibold))
                    .multilineTextAlignment(.center)
                Text(model.status).foregroundStyle(Ink.soft)
                    .font(.system(size:15)).multilineTextAlignment(.center)
            }.frame(height:112)
            HStack(spacing:10) {
                Button {
                    if model.active { owner.rehearsal?.release() }
                    else if passed { owner.closeRehearsal() }
                    else if canStart { owner.beginRehearsal() }
                    else { owner.enable() }
                } label: {
                    Label(action,systemImage:passed || model.active ? "checkmark" : "mic.fill")
                }.buttonStyle(Surface(fill:Ink.accent,ink:.white)).disabled(model.finishing || model.speakerTest)
                Button(action:owner.stop) {
                    Label("Stop",systemImage:"stop.fill")
                }.buttonStyle(Surface()).frame(width:140)
            }
            Text(model.recording ? "Mic on · up to 15 seconds" : "Mic off · no recording saved")
                .font(.system(size:13,weight:.medium)).foregroundStyle(model.recording ? Ink.accent : Ink.soft)
                .frame(height:24)
        }.frame(height:240)
    }

    private func tab(_ drawer: ConsoleState.Drawer, _ icon:String) -> some View {
        Button { owner.drawer(model.drawer == drawer ? nil : drawer) } label: {
            Label(drawer.rawValue,systemImage:icon).font(.system(size:13,weight:.medium))
                .frame(maxWidth:.infinity,minHeight:44).contentShape(.rect)
                .background(Ink.blue.opacity(model.drawer == drawer ? 0.14 : 0),in:.rect(cornerRadius:12))
        }.buttonStyle(.plain).foregroundStyle(model.drawer == drawer ? Ink.accent : Ink.soft)
            .accessibilityAddTraits(model.drawer == drawer ? .isSelected : [])
    }

    @ViewBuilder private func detail(_ drawer:ConsoleState.Drawer) -> some View {
        switch drawer {
        case .draft:
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Text("Cleared on quit").foregroundStyle(Ink.soft)
                    Spacer()
                    Button { owner.run("insert draft",pid:owner.front) } label: {
                        Text("Insert in TextEdit").frame(minHeight:44).contentShape(.rect)
                    }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                        .disabled(!model.draft.canUndo || model.practice || model.active || model.recovered || model.checking || owner.island.imageImport != nil)
                    Spacer()
                    Button(action:owner.chooseImage) {
                        Label("Read image",systemImage:"text.viewfinder").frame(minHeight:44).contentShape(.rect)
                    }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                        .disabled(model.practice || model.active || model.recovered || model.checking || owner.island.imageImport != nil)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(model.draft.text.isEmpty ? "Say “Draft” followed by your words." : model.draft.text)
                            .font(.system(size:model.size)).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
                        Color.clear.frame(height:1).id("last")
                    }.onChange(of:model.draft.text,initial:true) { proxy.scrollTo("last",anchor:.bottom) }
                }
                HStack {
                    Button("Undo",action:owner.undoPhrase).disabled(!model.draft.canUndo)
                    Button("Redo",action:owner.redoPhrase).disabled(!model.draft.canRedo)
                    Button("Read aloud",action:owner.readPhrase).disabled(!model.draft.canUndo)
                    Button("Copy",action:owner.copyDraft).disabled(!model.draft.canUndo)
                }.buttonStyle(Surface()).disabled(model.practice)
            }
        case .guide:
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    section("Voice", "Click Talk once, speak and pause. Or hold ⌥ Space and release to run. While listening, say “stop”, “wait” or “cancel”. Say “Proxa stop” even midway through a phrase. Escape stops work in this panel.")
                    section("Writing", "Write an email … · Write a message … · Canva prompt … · Meeting notes …")
                    section("Drive", "Choose Drive to keep listening. The wake word is optional in Settings. Say “Stop” to end the session.")
                    section("Pointer", "Show grid · grid five · move right 60 · click · drag up 100 · pointer here · next screen · hide pointer")
                    section("Explore", "Open Mail · Open Photos · Browse news · Search YouTube for ocean waves")
                    section("Canva", "Open Canva templates · Open Canva poster templates · Open Canva presentation templates.")
                    section("Chrome", "Open Chrome · Chrome open new tab search Canva open link. Drive sends searches directly.")
                    section("Draft plans", "Create a plan draft good morning then new line then draft welcome back. Review the steps before running. One Undo removes the whole addition.")
                    section("Draft", "Read image · Draft Hello Nunik · new line · undo draft · redo draft · read draft · show draft · hide draft")
                    section("Switch in order", "Switch to Preview then Finder. Use two to four running apps. Review each switch separately.")
                    section("Running apps", "Show running apps · choose Finder · review the switch. Say “scan running apps” and press Space to review the highlighted app.")
                    section("Navigation", "Scan panels · Space selects the highlighted row. Show numbers · choose two · hide numbers. For TextEdit, say “show window controls”, then start Talk again and say “choose the zoom button” or “choose minimise”. Say “scan window controls” to highlight each available control. Space opens review.")
                    section("Words", "Teach new nick as Nunik · save spelling new nick as Nunik · change Tuesday to Thursday · forget new nick · show vocabulary · show activity")
                    section("Mac", "Time · current app · clear captions · open or switch to " + Command.apps.values.sorted().joined(separator:", "))
                    section("Insert draft", "Place the caret in TextEdit without selecting text. Say “insert draft” and review the full text before choosing Insert. Your draft stays in Proxa.")
                    section("Find text", "Find the meeting in the text editor. Review the match, use Previous or Next, then Select. This changes only the selection.")
                    section("TextEdit", "Open the text editor · type Hello · undo · select all · go to start or end · scroll up or down · scroll to top or bottom · press zoom or minimise")
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        case .settings:
            ScrollView {
                VStack(spacing:10) {
                    DrivePreference()
                    AppearanceSettings()
                    HStack {
                        Label(model.engineName,systemImage:"waveform").font(.headline)
                        Spacer()
                        Button(model.micLabel,action:owner.enableMic)
                            .buttonStyle(Surface()).frame(width:138)
                            .disabled(model.mic == .authorized || model.probing || model.active)
                    }
                    if !model.usesAnalyzer && !model.probing {
                        Button(model.classicSpeech == .authorized ? "Speech allowed" :
                                model.classicSpeech == .denied ? "Open Speech Recognition settings" :
                                model.classicSpeech == .restricted ? "Speech restricted" : "Allow Speech Recognition",
                               action:owner.enableClassic)
                            .buttonStyle(Surface()).disabled(model.classicSpeech == .authorized || model.active)
                    }
                    Button("Check microphone and spoken Stop",systemImage:"mic.badge.plus",action:owner.openRehearsal)
                        .buttonStyle(Surface(fill:Ink.accent.opacity(0.12),ink:Ink.accent))
                        .disabled(model.checking || model.active || model.probing)
                    Button(model.checking ? "Checking…" : "Check a sample · microphone off",action:owner.checkSpeech)
                        .buttonStyle(Surface()).disabled(model.checking || model.active || model.probing)
                    VStack(alignment:.leading,spacing:6) {
                        Picker("Talk pauses",selection:$model.pause) {
                            ForEach(VoiceSession.Pause.allCases,id:\.self) { value in Text(value.rawValue).tag(value) }
                        }.pickerStyle(.segmented).disabled(model.active)
                        Text(model.pause == .manual ? "Choose Finish within 35 seconds. Stop works at any time." :
                                "Finish after " + (model.pause == .longer ? "3.5" : "1.4") + " seconds of quiet. Hold ⌥ Space for manual control.")
                            .font(.callout).foregroundStyle(Ink.soft).fixedSize(horizontal:false,vertical:true)
                    }
                    Toggle("Practice mode · no command actions",isOn:$model.practice)
                        .toggleStyle(.switch).disabled(model.active || model.checking)
                        .onChange(of:model.practice) { owner.practiceChanged() }
                    Divider()
                    HStack {
                        Text("Caption size").font(.headline)
                        Spacer()
                        Stepper("\(Int(model.size)) pt",value:$model.size,in:20...48,step:2)
                            .accessibilityLabel("Caption size").accessibilityValue("\(Int(model.size)) points")
                    }
                    Button(model.accessibility ? "Desktop access granted" : "Allow desktop control",action:owner.access)
                        .buttonStyle(Surface()).disabled(model.accessibility || model.practice)
                    HStack {
                        Button("Clear captions",action:owner.clear)
                        Button("Quit Proxa",action:owner.quit)
                    }.buttonStyle(Surface())
                }.padding(2)
            }
        }
    }

    private func section(_ title:String,_ words:String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.headline).foregroundStyle(Ink.accent)
            Text(words).font(.system(size:15)).fixedSize(horizontal:false,vertical:true)
        }
    }
}
