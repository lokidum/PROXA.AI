import SwiftUI
import AppKit
import AVFoundation
import Combine

enum ProxaMode:String,CaseIterable {
    case selfDrive = "Self-drive", assisted = "Assisted drive", guide = "Guide mode", learn = "Learning mode"
    var teaching:Bool { self == .guide || self == .learn }
    var shortTitle:String { switch self {
        case .selfDrive: "Drive on"
        case .assisted: "Assisted"
        case .guide: "Guide"
        case .learn: "Learning"
    } }
    var icon:String { switch self {
        case .selfDrive: "location.north.fill"
        case .assisted: "point.topleft.down.to.point.bottomright.curvepath"
        case .guide: "cursorarrow.rays"
        case .learn: "book"
    } }
    var detail:String { switch self {
        case .selfDrive: "Give commands and I’ll act."
        case .assisted: "Choose a goal and I’ll help."
        case .guide: "Follow along, one step at a time."
        case .learn: "Tell me what you want to learn."
    } }
}

@MainActor extension App {
    func chooseMode(_ mode:ProxaMode) {
        guard !model.continuous, !model.active, !model.checking, !model.guided, !model.recovered,
              !island.exclusive, island.numbersID == nil,
              island.phase == .idle || island.phase == .completed else { return }
        tutor.clear()
        model.mode = mode
        model.driveTopic = ""
        model.driveStep = 0
        model.coachHelp = false
        openDrive()
    }
    func dockRail(at point:CGPoint) {
        guard let screen = NSScreen.screens.first(where:{ $0.frame.contains(point) }) else { return }
        let rect = screen.visibleFrame
        let left = point.x < rect.midX
        model.dockLeft = left
        UserDefaults.standard.set(left,forKey:"proxa.left")
        let fraction = max(0,min(1,(point.y-rect.minY)/max(rect.height,1)))
        model.dockHeight = fraction
        UserDefaults.standard.set(fraction,forKey:"proxa.height")
        rail.setFrameOrigin(CGPoint(x:rect.midX-35,y:rect.midY-35))
        position()
    }
}

@MainActor struct ProxaSettings:View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    let owner:App
    @AppStorage("proxa.coach.reduce") private var reduced = false
    @AppStorage(ReadAloud.voiceKey) private var voiceID = ""
    @AppStorage(TeacherPace.key) private var lessonPace = TeacherPace.natural
    @AppStorage("proxa.learning.voice") private var lessonVoice = true
    @AppStorage(GuideResearch.key) private var automaticGuides = false
    @AppStorage("proxa.learning.vision") private var vision = false
    @AppStorage("proxa.coach.fixed") private var fixed = false
    @AppStorage("proxa.coach.enabled") private var hints = true
    @AppStorage("proxa.coach.size") private var size = 16.0
    var body:some View {
        @Bindable var model = owner.model
        VStack(spacing:12) {
            HStack {
                Text("Settings").font(.title.weight(.semibold)).tracking(-0.5).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action:owner.hide) { Image(systemName:"xmark").frame(width:44,height:44) }
                    .buttonStyle(PanelActionStyle(.quiet)).accessibilityLabel("Close settings")
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    AppearanceSettings()
                    VStack(spacing:0) {
                        row("Dictionary","book") { owner.openWords() }
                        Divider()
                        row("History","clock.arrow.circlepath") { owner.openWords(history:true) }
                        Divider()
                        row("Commands and draft","text.bubble") { owner.show() }
                    }.padding(.horizontal, 16).background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
                    group("Drive") {
                        Toggle("Require “Proxa” before commands",isOn:$model.requireWake)
                            .onChange(of:model.requireWake) { _,value in UserDefaults.standard.set(value,forKey:"proxa.requireWake") }
                        Toggle("Dock on the left",isOn:$model.dockLeft)
                            .onChange(of:model.dockLeft) { _,value in
                                UserDefaults.standard.set(value,forKey:"proxa.left")
                                owner.position()
                            }
                        DrivePreference()
                    }
                    group("Teaching") {
                        Toggle("Speak lesson replies",isOn:$lessonVoice)
                            .onChange(of:lessonVoice) { _,enabled in if !enabled { owner.tutor.silence(resuming:owner) } }
                        Text("Uses an installed voice. For typed lessons with VoiceOver, Proxa uses announcements instead.").font(.caption).foregroundStyle(palette.textSecondary)
                        TeacherVoicePicker(voiceID:$voiceID).disabled(!lessonVoice)
                        Picker("Teacher pace",selection:$lessonPace) {
                            ForEach(TeacherPace.allCases,id:\.self) { pace in Text(pace.rawValue).tag(pace) }
                        }.pickerStyle(.segmented)
                        Toggle("Check publisher guides automatically",isOn:$automaticGuides)
                            .onChange(of:automaticGuides) { _, enabled in if !enabled { owner.tutor.clear() } }
                        Text("Name an app and a topic to let Proxa choose one article from Apple, Blender, Image-Line, Ableton, Audacity, LibreOffice or Microsoft. The site sees your IP, topic and request time. Questions and screen content stay on this Mac.")
                            .font(.caption).foregroundStyle(palette.textSecondary).fixedSize(horizontal:false,vertical:true)
                    }
                    group("Permissions") {
                        permissionControls
                    }
                    group("Pointer and captions") {
                        Toggle("Show Proxa pointer",isOn:Binding(get:{ model.pointerVisible },set:{ visible in
                            UserDefaults.standard.set(!visible,forKey:"proxa.pointer.hidden")
                            if visible { owner.showPointerAtLaunch() }
                            else { owner.pointer.hide(); model.pointerVisible = false }
                        }))
                        .disabled(owner.pointerDriver.active || owner.island.request != nil)
                        .frame(minHeight:44)
                        Toggle("Show coaching hints",isOn:$hints)
                        Toggle("Keep hints in one place",isOn:$fixed)
                        Toggle("Reduce pointer motion",isOn:$reduced)
                        Stepper("Hint size · \(Int(size)) pt",value:$size,in:14...22,step:2)
                        Stepper("Command captions · \(Int(model.size)) pt",value:$model.size,in:20...48,step:2)
                    }
                    GazeSettingsView(owner:owner)
                    AlwaysOnSettings(onForget:{ owner.presentForgetCard() },spellingNotice:model.spellingNotice,onStartAgain:{ owner.startFirstRunAgain() })
                    DiagnosticsSettings()
                    PackSettings()
                    ExperimentalSettings(onModelChanged:{ owner.agentLoop.router = PlannerRouter(); owner.guideLoop.router = PlannerRouter() })
                    row("Voice, permissions and accessibility","accessibility") { owner.show();owner.drawer(.settings) }
                }.padding(.trailing, 4)
            }
        }.padding(20).frame(width:400,height:530).buttonStyle(.plain).glass(24, adaptive: true)
        .onAppear(perform: refreshAccess)
        .onChange(of: vision) { _, _ in refreshAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshAccess()
        }
        // The floating panel can become key without activating the app.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification, object: owner.panel)) { _ in
            refreshAccess()
        }
    }

    private func refreshAccess() {
        owner.model.refresh()
        owner.model.screenAccess = ScreenAccess.status(enabled: vision, supported: ScreenAccess.supported,
                                           accessibility: owner.model.accessibility,
                                           preflight: CGPreflightScreenCaptureAccess)
        if owner.model.screenAccess != .needsScreenRecording { owner.model.requestedScreenAccess = false }
    }

    private func requestScreenAccess() {
        refreshAccess()
        guard vision, owner.model.screenAccess == .needsScreenRecording else { return }
        owner.model.requestedScreenAccess = true
        _ = CGRequestScreenCaptureAccess()
        refreshAccess()
    }

    @ViewBuilder private var permissionControls: some View {
        let model = owner.model
        Toggle("Read creative app controls visually", isOn: $vision)
            .disabled(!ScreenAccess.supported)
        Text(owner.model.screenAccess.detail)
            .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        if owner.model.screenAccess == .needsScreenRecording {
            if owner.model.requestedScreenAccess {
                Text("In System Settings, open Privacy & Security, then Screen Recording. Allow Proxa and reopen it if prompted.")
                    .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                row("Open Screen Recording settings", "gearshape") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } else {
                row("Request Screen Recording", "display", requestScreenAccess)
            }
        }
        if model.accessibility {
            Label("Accessibility allowed", systemImage: "checkmark.circle")
        } else {
            row("Allow Accessibility", "accessibility", owner.access)
        }
        switch model.mic {
        case .authorized:
            Label("Microphone allowed", systemImage: "checkmark.circle")
        case .restricted:
            Label("Microphone restricted by this Mac", systemImage: "lock")
        default:
            row(model.mic == .denied ? "Open microphone settings" : "Allow microphone", "mic", owner.enableMic)
                .disabled(model.active || model.probing || model.checking)
        }
        row("Check permissions again", "arrow.clockwise", refreshAccess)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toggleStyle(.switch)
        .padding(16)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func row(_ text:String,_ icon:String,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            HStack(spacing:12) {
                Image(systemName:icon).frame(width:24).foregroundStyle(palette.accent)
                Text(text).font(.body.weight(.medium)).foregroundStyle(palette.textPrimary)
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(palette.textSecondary)
            }.frame(minHeight:48).contentShape(.rect)
        }.buttonStyle(PanelActionStyle(.quiet))
    }
}

extension DrivePanel.Topic {
    var lessons:[String] {
        switch self {
        case .chrome: ["A tab holds one web page. Open a new tab to keep your current page.", "The address bar accepts web addresses and search words. Try a local landmark.", "Check the site name before following a result. Which result belongs to the official site?"]
        case .mail: ["The To field names the person who receives the email.", "A short subject helps someone find the message later. Try a three-word subject.", "A draft stays with you. Review the address and attachments before sending."]
        case .photos: ["Your library holds your photos. Choose one to practise on.", "Crop changes what fits in the frame. Try moving a corner.", "Compare your edit with the original. Cancel to leave it unchanged."]
        case .news: ["A headline summarises a story. Look for its date and publisher.", "Compare two accounts of the same event. What do they agree on?", "Find the original source of a claim before sharing it."]
        case .youtube: ["A channel is a collection of videos from one creator.", "Search with a song title and artist. Check the channel name.", "Try turning captions on with the CC button. Use the same button to turn them off."]
        }
    }
}

extension DrivePanel.Topic {
    static func goal(_ phrase:String) -> Self? {
        let goals:[String:Self] = [
            "write an email":.mail,"send an email":.mail,"edit a photo":.photos,
            "read the news":.news,"find a song":.youtube,"find a video":.youtube,
            "search in chrome":.chrome,"search the web":.chrome
        ]
        for start in ["help me ","i want to ","i need to "] where phrase.hasPrefix(start) {
            return goals[String(phrase.dropFirst(start.count))]
        }
        return goals[phrase]
    }
}

@MainActor private struct TeacherVoicePicker:View {
    @Binding var voiceID:String
    private let voices = ReadAloud.installedVoices()

    private func title(_ voice:AVSpeechSynthesisVoice) -> String {
        let quality = voice.quality == .default ? "" : " · High quality"
        return voice.name + " · " + voice.language + quality
    }

    var body:some View {
        Picker("Teacher voice",selection:$voiceID) {
            Text("Automatic").tag("")
            ForEach(voices,id:\.identifier) { voice in
                Text(title(voice)).tag(voice.identifier)
            }
            if !voiceID.isEmpty && !voices.contains(where:{ $0.identifier == voiceID }) {
                Text("Unavailable, using automatic").tag(voiceID)
            }
        }.frame(minHeight:44)
    }
}
