import SwiftUI
import AppKit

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
    let owner:App
    @AppStorage("proxa.coach.reduce") private var reduced = false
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
                Text("Settings").font(.system(size:25,weight:.semibold)).tracking(-0.5)
                Spacer()
                Button(action:owner.hide) { Image(systemName:"xmark").frame(width:44,height:44) }
                    .accessibilityLabel("Close settings")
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
                    }.padding(.horizontal,14).background(.white.opacity(0.6),in:.rect(cornerRadius:17))
                    VStack(alignment:.leading,spacing:14) {
                        Toggle("Require “Proxa” before commands",isOn:$model.requireWake)
                            .onChange(of:model.requireWake) { _,value in UserDefaults.standard.set(value,forKey:"proxa.requireWake") }
                        Toggle("Dock on the left",isOn:$model.dockLeft)
                            .onChange(of:model.dockLeft) { _,value in
                                UserDefaults.standard.set(value,forKey:"proxa.left")
                                owner.position()
                            }
                        Toggle("Speak lesson replies",isOn:$lessonVoice)
                            .onChange(of:lessonVoice) { _,enabled in if !enabled { owner.tutor.silence(resuming:owner) } }
                        Text("Uses an installed voice. For typed lessons with VoiceOver, Proxa uses announcements instead.").font(.caption).foregroundStyle(Ink.soft)
                        Picker("Teacher pace",selection:$lessonPace) {
                            ForEach(TeacherPace.allCases,id:\.self) { pace in Text(pace.rawValue).tag(pace) }
                        }.pickerStyle(.segmented)
                        Toggle("Check publisher guides automatically",isOn:$automaticGuides)
                            .onChange(of:automaticGuides) { _, enabled in if !enabled { owner.tutor.clear() } }
                        Text("Name an app and a topic to let Proxa choose one article from Apple, Blender, Image-Line, Ableton, Audacity, LibreOffice or Microsoft. The site sees your IP, topic and request time. Questions and screen content stay on this Mac.")
                            .font(.caption).foregroundStyle(Ink.soft).fixedSize(horizontal:false,vertical:true)
                        Toggle("Read creative app controls visually",isOn:$vision)
                        Text("Guide and Learn can read toolbar controls locally with Screen Recording permission. Pointer questions use a small crop. No images are saved.").font(.caption).foregroundStyle(Ink.soft)
                        Toggle("Show coaching hints",isOn:$hints)
                        Toggle("Keep hints in one place",isOn:$fixed)
                        Toggle("Reduce pointer motion",isOn:$reduced)
                        Stepper("Hint size · \(Int(size)) pt",value:$size,in:14...22,step:2)
                        Stepper("Command captions · \(Int(model.size)) pt",value:$model.size,in:20...48,step:2)
                        DrivePreference()
                    }.toggleStyle(.switch).padding(14).background(.white.opacity(0.55),in:.rect(cornerRadius:17))
                    row("Voice, permissions and accessibility","accessibility") { owner.show();owner.drawer(.settings) }
                }.padding(.trailing,6)
            }
        }.padding(20).frame(width:400,height:530).buttonStyle(.plain).glass(27)
    }

    private func row(_ text:String,_ icon:String,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            HStack(spacing:12) {
                Image(systemName:icon).frame(width:24).foregroundStyle(Ink.accent)
                Text(text).font(.system(size:15,weight:.medium))
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(Ink.soft)
            }.frame(minHeight:48).contentShape(.rect)
        }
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
