import SwiftUI
import Observation
import Speech
import AVFoundation

@Observable final class ConsoleState {
    enum Drawer: String, CaseIterable { case draft = "Draft", guide = "Commands", settings = "Settings" }
    var screenAccess = ScreenAccess.off
    var requestedScreenAccess = false
    var pointTitle = ""
    var pointHint = ""
    var editorPrompt = ""
    var meetingDraft = false
    var viewingMeetingSource = false
    var viewingMeetingRecord = false
    var viewingSavedMeetings = false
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
    private(set) var guideRevision = UUID()
    var mode = ProxaMode.selfDrive { didSet { if mode != oldValue { guideRevision = UUID() } } }
    var dockLeft = UserDefaults.standard.bool(forKey:"proxa.left")
    var dockHeight = UserDefaults.standard.object(forKey:"proxa.height") as? Double ?? 0.5
    var requireWake = UserDefaults.standard.bool(forKey:"proxa.requireWake")
    var pointerVisible = false
    var coachHelp = false
    var simpleGuide = false
    var driveTopic = "" { didSet { if driveTopic != oldValue { guideRevision = UUID() } } }
    var driveStep = 0 { didSet { if driveStep != oldValue { guideRevision = UUID() } } }
    var drawer: Drawer?
    var railHovered = false
    var railDimmed = false
    var vocabulary = Vocabulary()
    var wordSource = ""
    var wordSpelling = ""
    var keepWord = false
    var wordNotice = ""
    /// The one standing line about saved spellings (move not finished, store unavailable), or empty.
    var spellingNotice = ""
    var activity = [ActivityItem]()
    var wordings:DraftWordings?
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
        refreshVoiceAccess()
        accessibility = AXIsProcessTrusted()
    }

    func refreshVoiceAccess() {
        mic = AVCaptureDevice.authorizationStatus(for:.audio)
        classicSpeech = SFSpeechRecognizer.authorizationStatus()
        ready = !probing && mic == .authorized && (usesAnalyzer || classicSpeech == .authorized)
    }
}

struct Console: View {
    @Bindable var model: ConsoleState
    let owner: App
    @FocusState private var editing: Bool
    @Environment(\.colorScheme) private var scheme
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    private var strong: Bool { finish == .contrast || contrast == .increased }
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
        VStack(spacing:10) {
            HStack(spacing:4) {
                Button(action: owner.openDrive) {
                    HStack(spacing: 4) {
                        WaveMark().frame(width: 28, height: 24).accessibilityHidden(true)
                        Text("Drive").font(.title.weight(.semibold)).tracking(-0.5)
                    }.frame(minHeight: 44).contentShape(.rect)
                }.buttonStyle(.plain)
                    .accessibilityLabel("Proxa Drive").disabled(model.active || model.guided || model.checking)
                Spacer()
                if model.practice && !model.guided && !model.active && !model.checking {
                    Button {
                        model.practice = false
                        if model.drawer != .settings { owner.practiceChanged() }
                    } label: { Text("Exit practice").frame(minHeight: 44) }.buttonStyle(PanelActionStyle(.quiet))
                } else {
                    Label(model.recording ? (model.practice ? "Practice · mic on" : "Mic on") : (model.practice ? "Practice" : "On device"), systemImage:model.recording ? "mic.fill" : "lock.fill")
                        .font(.callout.weight(.medium)).foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 8).frame(minHeight: 28).background(palette.surfaceRaised, in: Capsule())
                }
                if !model.guided {
                    Button(action:owner.openScan) {
                        Image(systemName:"switch.2").font(.system(size:19)).frame(width:44,height:44).contentShape(.rect)
                    }.accessibilityLabel("Scan panels").buttonStyle(PanelActionStyle(.quiet)).help("Scan panels · Space selects")
                        .disabled(model.active || model.practice || model.checking || owner.island.phase == .working)
                    Button(action:owner.openNumbers) {
                        Image(systemName:"number.square").font(.system(size:19)).frame(width:44,height:44).contentShape(.rect)
                    }.accessibilityLabel("Show numbers").buttonStyle(PanelActionStyle(.quiet)).help("Show numbered Proxa panels")
                        .disabled(model.active || model.practice || model.checking || owner.island.phase == .working)
                }
                Button { owner.hide() } label: {
                    Image(systemName:"xmark").frame(width:44,height:44).contentShape(.rect)
                }.accessibilityLabel("Hide Proxa and stop").buttonStyle(PanelActionStyle(.quiet)).help("Hide Proxa and stop")
            }
            if model.guided {
                rehearsalView
            } else {
                VStack(spacing:6) {
                    if model.recovered {
                        Label("Review the transcript, then press Run", systemImage: "text.magnifyingglass")
                            .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        Text("Check the text below. Nothing has run yet.")
                            .font(.body).foregroundStyle(palette.textSecondary).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if model.heard.isEmpty {
                        if model.recording {
                            VoiceRibbon(mode:.listening,model:model).frame(width:210,height:36)
                        } else if model.status == "Ready" {
                            VoiceRibbon(mode:.ready,model:model).frame(width:176,height:40)
                        }
                        Text(model.status == "Ready" ? "Ready when you are" : model.status)
                            .font(.system(size:model.status == "Ready" ? min(32, model.size+4) : model.size,weight:.semibold)).tracking(-0.75).multilineTextAlignment(.center)
                            .lineLimit(3).minimumScaleFactor(0.68)
                        if model.status == "Ready" {
                            Text(model.practice ? "Practice mode · actions off" : model.drawer == .draft && model.ready ? "Talk once runs commands. Dictate note adds text." : "Try “Open Chrome” or type a command.").font(.system(size:14)).foregroundStyle(palette.textSecondary)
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
                        if !model.plan.isEmpty { Text(model.plan).font(.system(size:13)).foregroundStyle(palette.textSecondary) }
                        Text(model.status).font(.system(size:14,weight:.medium)).foregroundStyle(palette.accent).multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 96, idealHeight: 124, maxHeight: ConsoleLayout.captionHeight(model.size))
                .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
                HStack(spacing:10) {
                    Button { if model.ready { owner.toggle() } else { owner.enable() } } label: {
                        HStack(spacing:7) {
                            Image(systemName:model.active ? "checkmark" : "mic.fill")
                            Text(primary)
                            if !model.active && model.ready && !model.failed.contains(1) {
                                Text("⌥ Space").font(.system(size:12,weight:.medium))
                            }
                        }.frame(maxWidth: .infinity, minHeight: 48)
                    }.buttonStyle(PanelActionStyle(.primary)).disabled(model.finishing || model.checking || model.probing)
                    Button { owner.stop() } label: {
                        HStack(spacing:7) {
                            Image(systemName:"stop.fill")
                            Text("Stop")
                            Text(model.failed.contains(2) ? "" : "⌥ Esc").font(.system(size:12))
                        }.frame(width: 148, height: 48)
                    }.buttonStyle(PanelActionStyle(.destructive))
                }.font(.headline)
                HStack(spacing:8) {
                    Image(systemName:"text.cursor").foregroundStyle(editing ? palette.accent : palette.textSecondary).accessibilityHidden(true)
                    TextField("Type a command",text:$model.input,prompt:Text("Type a command").foregroundStyle(palette.textSecondary))
                        .font(.system(size:16)).textFieldStyle(.plain).focused($editing).onSubmit { owner.submit() }
                        .disabled(model.active).accessibilityLabel("Command").onChange(of:model.focus) { editing = true }
                    if !model.input.isEmpty {
                        Button { model.input = ""; model.recovered = false; editing = true } label: {
                            Image(systemName:"xmark.circle.fill").frame(width:44,height:44).contentShape(.rect)
                        }.buttonStyle(PanelActionStyle(.quiet)).accessibilityLabel("Clear command").disabled(model.active)
                    }
                    Button { owner.submit() } label: {
                        Label("Run",systemImage:"return").frame(minWidth:58,minHeight:44).contentShape(.rect)
                    }.buttonStyle(PanelActionStyle(.quiet)).disabled(model.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                .padding(.leading, 12).padding(.trailing, 4).frame(height: 48)
                .background(palette.surfaceRaised, in: .rect(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(editing ? palette.accent : strong ? palette.textPrimary : palette.separator,
                                      lineWidth: editing || strong ? 2 : 1)
                        .allowsHitTesting(false)
                }
            }
            if !model.failed.isEmpty {
                Text("Shortcut unavailable · " + model.failed.map { $0 == 1 ? "⌥ Space" : "⌥ Esc" }.joined(separator:", ") + ". Use the panel.")
                    .font(.callout).foregroundStyle(palette.stopText)
            }
            if model.guided {
                if model.ready && !model.active && model.check.step != .passed {
                    Button { owner.beginRehearsal(speaker:true) } label: {
                        Label(model.check.step == .time ? "Test mic with spoken time sample" : "Test mic with spoken Stop sample",
                              systemImage:"speaker.wave.2").frame(maxWidth:.infinity,minHeight:44)
                    }.buttonStyle(PanelActionStyle(.secondary)).help("Plays through speakers in practice mode. No commands will run.")
                } else {
                    Text("Practice only. Commands won’t run.")
                        .font(.system(size:14,weight:.medium)).foregroundStyle(palette.textSecondary).frame(height:44)
                }
            } else {
                HStack(spacing:0) {
                    tab(.draft,"doc.text")
                    ConsoleTab(title: "Words", icon: "character.book.closed", selected: false) { owner.openWords() }
                        .disabled(model.active || model.checking)
                    tab(.guide,"command")
                    tab(.settings,"slider.horizontal.3")
                }.disabled(model.active).background(palette.surfaceRaised, in: .rect(cornerRadius: 12, style: .continuous))
                if let drawer = model.drawer {
                    // Replace just the drawer. Never cross-fade controls from two pages.
                    detail(drawer)
                        .id(drawer)
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 72, maxHeight: .infinity, alignment: .topLeading)
                        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
                        .clipped()
                        .transition(.identity)
                        .layoutPriority(-1)
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .frame(width: 460).frame(maxHeight: .infinity)
        .glass(24, adaptive: true)
        .tint(palette.accent)
        .onChange(of: model.size) { _, _ in
            if owner.island.page == .console { owner.position() }
        }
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
                    .foregroundStyle(palette.accent)
                Rectangle().fill(palette.separator).frame(height:1)
                Label("2   Spoken Stop",systemImage:passed ? "checkmark.circle.fill" : "stop.circle")
                    .foregroundStyle(first ? palette.textSecondary : palette.accent)
            }.font(.system(size:14,weight:.semibold)).frame(height:24)
            VStack(spacing:6) {
                if model.recording {
                    VoiceRibbon(mode:.listening,model:model).frame(width:170,height:26)
                }
                Text(passed ? "Both checks passed" : model.speakerTest && model.recording ? "Testing the microphone" : model.recording ? "Say “" + phrase + "”" : first ? "Microphone check" : "Spoken Stop check")
                    .font(.system(size:min(32,model.size+3),weight:.semibold))
                    .multilineTextAlignment(.center)
                Text(model.status).foregroundStyle(palette.textSecondary)
                    .font(.system(size:15)).multilineTextAlignment(.center)
            }.padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 112)
                .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
            HStack(spacing:10) {
                Button {
                    if model.active { owner.rehearsal?.release() }
                    else if passed { owner.closeRehearsal() }
                    else if canStart { owner.beginRehearsal() }
                    else { owner.enable() }
                } label: {
                    Label(action,systemImage:passed || model.active ? "checkmark" : "mic.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(PanelActionStyle(.primary)).disabled(model.finishing || model.speakerTest)
                Button(action:owner.stop) {
                    Label("Stop",systemImage:"stop.fill")
                        .frame(width: 140, height: 44)
                }.buttonStyle(PanelActionStyle(.destructive))
            }.font(.headline)
            Text(model.recording ? "Mic on · up to 15 seconds" : "Mic off · no recording saved")
                .font(.system(size:13,weight:.medium)).foregroundStyle(model.recording ? palette.accent : palette.textSecondary)
                .frame(height:24)
        }.frame(height:240)
    }

    private func tab(_ drawer: ConsoleState.Drawer, _ icon:String) -> some View {
        ConsoleTab(title: drawer.rawValue, icon: icon, selected: model.drawer == drawer) {
            owner.drawer(model.drawer == drawer ? nil : drawer)
        }
    }

    private func wideButton(_ title: String, systemImage: String? = nil,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let systemImage { Label(title, systemImage: systemImage) }
                else { Text(title) }
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }.buttonStyle(PanelActionStyle(.secondary))
    }

    private var draftHeader: some View {
        HStack {
            Button(action:owner.beginNote) {
                Label(model.ready ? "Dictate note" : "Voice access",systemImage:"mic.fill").padding(.horizontal,8).frame(minHeight:44).contentShape(.rect)
            }.buttonStyle(PanelActionStyle(.secondary))
                .disabled(!owner.canBeginNote)
                .accessibilityHint(model.ready ? "Dictate one local note. Commands become text. Say Proxa stop to cancel." : "Check microphone and speech access. Recording starts separately.")
            Spacer()
            Button { owner.run("insert draft",pid:owner.front) } label: {
                Text("Insert in TextEdit").frame(minHeight:44).contentShape(.rect)
            }.buttonStyle(PanelActionStyle(.quiet))
                .disabled(!model.draft.hasText || model.practice || model.active || model.recovered || model.checking || owner.island.imageImport != nil)
            Spacer()
            Button(action:owner.chooseImage) {
                Label("Read image",systemImage:"text.viewfinder").frame(minHeight:44).contentShape(.rect)
            }.buttonStyle(PanelActionStyle(.quiet))
                .disabled(model.practice || model.active || model.recovered || model.checking || owner.island.imageImport != nil)
        }
    }

    private var draftContent: some View {
        Text(model.draft.text.isEmpty ? "Dictate a note without saying “Draft”. Notes clear on quit." : model.draft.text)
            .font(.system(size:model.size)).frame(maxWidth:.infinity,alignment:.leading)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    private var draftActions: some View {
        HStack {
            wideButton("Undo",action:owner.undoPhrase).disabled(!model.draft.canUndo)
            wideButton("Redo",action:owner.redoPhrase).disabled(!model.draft.canRedo)
            wideButton("Read aloud",action:owner.readPhrase).disabled(!model.draft.hasText)
            wideButton("Copy",action:owner.copyDraft).disabled(!model.draft.hasText)
        }.disabled(model.practice || model.active)
    }

    @ViewBuilder private func detail(_ drawer:ConsoleState.Drawer) -> some View {
        switch drawer {
        case .draft:
            GeometryReader { space in
                if space.size.height >= 148 {
                    VStack(spacing: 8) {
                        draftHeader
                        ScrollViewReader { proxy in
                            ScrollView {
                                draftContent
                                Color.clear.frame(height: 1).id("last")
                            }.onChange(of: model.draft.text, initial: true) {
                                proxy.scrollTo("last", anchor: .bottom)
                            }
                        }
                        draftActions
                    }
                } else {
                    // At short heights keep the actions reachable in a single scroll area.
                    ScrollView {
                        VStack(spacing: 8) {
                            draftHeader
                            draftContent
                            draftActions
                        }
                    }
                }
            }
        case .guide:
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    section("Voice", "Click Talk once, speak and pause. Or hold ⌥ Space and release to run. While listening, say “stop”, “wait” or “cancel”. Say “Proxa stop” even midway through a phrase. Escape stops work in this panel. When nothing is running, Escape instead closes a sheet or window that has its own Cancel. Option Escape always stops.")
                    section("Default commands", "These work with every experimental switch off. Start each with “Proxa,”. Say “Proxa, help” for a short version.")
                    ForEach(DefaultCommand.lines(pageReading:ExperimentalFlags.effective(PageText.key)), id: \.title) { line in section(line.title, line.text) }
                    section(DefaultCommand.needsSwitchTitle, DefaultCommand.switchLines().joined(separator:" · "))
                    section("Writing", "Write an email … · Write a message … · Canva prompt … · Meeting notes …")
                    section("Drive", "Choose Drive to keep listening. The wake word is optional in Settings. Say “Stop” to end the session.")
                    section("Video playback", "Proxa, toggle playback · Proxa, play preview · Proxa, pause preview · Proxa, next frame · Proxa, previous frame")
                    section("Pointer", "Show grid · grid five · move right 60 · click · drag up 100 · pointer here · next screen · hide pointer")
                    section("Explore", "Open Mail · Open Photos · Browse news · Search YouTube for ocean waves")
                    section("Canva", "Open Canva templates · Open Canva poster templates · Open Canva presentation templates · Open Canva Instagram post templates")
                    section("Canva choices", "Show templates · Open template two · Proxa, open template about art exhibition · Hide templates")
                    section("Canva editing", "Proxa, customise this template · Proxa, show Canva text · Proxa, add a heading · Proxa, add a text box")
                    section("Canva edits", "Proxa, change Canva text from coastal walks to ocean views · Proxa, undo Canva edit")
                    section("Canva downloads", "Proxa, download Canva as PNG · Proxa, download Canva as PDF Standard")
                    section("Canva dictation", "Proxa, add a heading saying coastal walks · Proxa, add a text box saying open on Sunday")
                    section("Premiere Pro", "Proxa, next cut · Proxa, previous cut · Proxa, go to In point · Proxa, go to Out point. To find the controls, say “Proxa, teach me to navigate cuts in Premiere Pro”.")
                    section("On screen", "Proxa, what can I do here? · Where is Search? · Point to Import")
                    section("Find in apps", "Search for shopping · Proxa, open Notes and search for coastal walks · Find rent in Notes")
                    section("Two steps", "Proxa, open Notes then search Google for coastal walks · Proxa, open Preview then open Canva poster templates")
                    section("Chrome", "Open Chrome · Chrome open new tab search Canva open link. Drive sends searches directly.")
                    section("Draft plans", "Create a plan draft good morning then new line then draft welcome back. Review the steps before running. One Undo removes the whole addition.")
                    section("Chrome results", "Show results · Proxa, open result about coastal walks · Open result two · Hide results")
                    section("Wording choices", "Proxa, show wordings · Proxa, use wording one · Proxa, keep wording")
                    section("Self Drive notes", "Proxa, make a note meeting on Tuesday · Proxa, change Tuesday to Thursday · Proxa, undo draft · Proxa, restore draft · Proxa, replace last word with Friday · Proxa, replace last two words with bus stop · Proxa, replace last phrase with bus stop")
                    section("Draft", "Read image · Draft Hello Nunik · new line · undo draft · redo draft · Proxa, clear the draft · read draft · show draft · hide draft")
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
                    UpdateSettings()
                    HStack {
                        Label(model.engineName,systemImage:"waveform").font(.headline)
                        Spacer()
                        wideButton(model.micLabel,action:owner.enableMic)
                            .frame(width:138)
                            .disabled(model.mic == .authorized || model.probing || model.active)
                    }
                    if !model.usesAnalyzer && !model.probing {
                        wideButton(model.classicSpeech == .authorized ? "Speech allowed" :
                                model.classicSpeech == .denied ? "Open Speech Recognition settings" :
                                model.classicSpeech == .restricted ? "Speech restricted" : "Allow Speech Recognition",
                               action:owner.enableClassic)
                            .disabled(model.classicSpeech == .authorized || model.active)
                    }
                    wideButton("Check microphone and spoken Stop",systemImage:"mic.badge.plus",action:owner.openRehearsal)
                        .disabled(model.checking || model.active || model.probing)
                    wideButton(model.checking ? "Checking…" : "Check a sample · microphone off",action:owner.checkSpeech)
                        .disabled(model.checking || model.active || model.probing)
                    VStack(alignment:.leading,spacing:6) {
                        Picker("Talk pauses",selection:$model.pause) {
                            ForEach(VoiceSession.Pause.allCases,id:\.self) { value in Text(value.rawValue).tag(value) }
                        }.pickerStyle(.segmented).disabled(model.active)
                        Text(model.pause == .manual ? "Choose Finish within 35 seconds. Stop works at any time." :
                                "Finish after " + (model.pause == .longer ? "3.5" : "1.4") + " seconds of quiet. Hold ⌥ Space for manual control.")
                            .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal:false,vertical:true)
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
                    wideButton(model.accessibility ? "Desktop access granted" : "Allow desktop control",action:owner.access)
                        .disabled(model.accessibility || model.practice)
                    HStack {
                        wideButton("Clear captions",action:owner.clear)
                        wideButton("Quit Proxa",action:owner.quit)
                    }
                }.padding(2)
            }
        }
    }

    private func section(_ title:String,_ words:String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.headline).foregroundStyle(palette.accent)
            Text(words).font(.system(size:15)).fixedSize(horizontal:false,vertical:true)
        }
    }
}
