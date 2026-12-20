import SwiftUI

@MainActor struct DrivePanel: View {
    let owner: App
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    @AppStorage("proxa.coach.fixed") private var fixed = false
    @AppStorage("proxa.coach.size") private var size = 16.0
    @AppStorage("proxa.coach.reduce") private var reduceMotion = false
    @AppStorage("proxa.coach.enabled") private var enabled = true
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    private var model: ConsoleState { owner.model }
    @Environment(\.accessibilityReduceMotion) private var reduced
    private final class Search: ObservableObject { @Published var query = "" }
    @StateObject private var entry = Search()

    enum Topic: String, CaseIterable {
        case mail, photos, news, youtube, chrome

        var title: String {
            switch self {
            case .chrome: "Search in Chrome"
            case .mail: "Write an email"
            case .photos: "Edit a photo"
            case .news: "Read the news"
            case .youtube: "Find a song or video"
            }
        }
        var icon: String {
            switch self {
            case .chrome: "magnifyingglass"
            case .mail: "envelope"
            case .photos: "photo.on.rectangle"
            case .news: "newspaper"
            case .youtube: "play.rectangle"
            }
        }
        func literalSearch(_ terms:String) -> BrowserCommand? {
            guard !terms.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  terms.count <= 120, terms.utf8.count <= 480,
                  !terms.unicodeScalars.contains(where:{
                      CharacterSet.controlCharacters.contains($0) || $0.properties.isDefaultIgnorableCodePoint
                  }) else { return nil }
            switch self {
            case .chrome: return .search(terms)
            case .youtube: return .youtube(terms)
            default: return nil
            }
        }
        var launch: String {
            switch self {
            case .chrome: "Search Google"
            case .mail: "Open Mail"
            case .photos: "Open Photos"
            case .news: "Browse news"
            case .youtube: "Search YouTube"
            }
        }
        var steps: [String] {
            switch self {
            case .chrome: [
                "Open Chrome and enter “coastal walks” in the address bar. Press Return.",
                "Scan the results. Look for the site name just above each headline.",
                "Choose a headline, or say “Do it for me” to switch to Drive."
            ]
            case .mail: [
                "Open Mail and choose the account you want to write from.",
                "Choose New Message. Enter the recipient and subject, then select the message body.",
                "Write your message. Check the address and attachments before choosing Send yourself."
            ]
            case .photos: [
                "Open your library in Photos. Your original stays untouched when you open the app.",
                "Double-click the photo you want to change, then choose Edit in the toolbar.",
                "Try Adjust or Crop. Compare the result with the original and choose Done to keep it."
            ]
            case .news: [
                "Open the headlines in Chrome. Look for a topic you want to read.",
                "Compare the date and publisher on two headlines.",
                "Choose a headline to read. Say “Do it for me” to switch to Drive."
            ]
            case .youtube: [
                "Open YouTube. Enter a song title in the search field.",
                "Compare the video title and channel name.",
                "Choose a video, or say “Do it for me” to switch to Drive."
            ]
            }
        }
    }

    var body: some View {
        let inStep = Topic(rawValue: model.driveTopic) != nil && model.mode != .selfDrive
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:12) {
                ProxaWordmark(size: 30, letteringColour: palette.textPrimary)
                Spacer()
                if !model.mode.teaching {
                    Button(action:owner.openCaptions) {
                        Image(systemName:"captions.bubble").frame(width:44,height:44)
                    }.accessibilityLabel("Live captions").help("Caption Mac audio")
                        .disabled(model.practice || model.recovered || !model.input.isEmpty)
                }
                Button { owner.show() } label: {
                    Image(systemName:"keyboard").frame(width:44,height:44)
                }.accessibilityLabel("Type a command").help("Commands and draft")
                Button(action:owner.hide) {
                    Image(systemName:"xmark").frame(width:44,height:44)
                }.accessibilityLabel("Close and stop")
            }.font(.system(size:18,weight:.medium))
            if model.mode != .learn && !inStep {
                Text(model.mode.teaching ? "How would you like to learn?" : "Who’s driving?")
                .font(.system(size:27,weight:.semibold)).tracking(-0.75)
            }
            HStack(spacing:12) {
                ForEach(ProxaMode.allCases.filter { $0.teaching == model.mode.teaching },id:\.self) { mode in
                    ModeChoice(title: mode.rawValue, detail: mode.detail, icon: mode.icon,
                               selected: mode == model.mode, compact: model.mode == .learn || inStep,
                               highContrast: finish == .contrast, reduceMotion: reduceMotion) {
                        if model.mode != mode { owner.pointLesson.cancel(); owner.tutor.clear() }
                        model.mode = mode
                        owner.position()
                        model.driveTopic = ""
                        model.driveStep = 0
                        model.coachHelp = false
                    }
                }
            }
            Group {
                if !model.pointHint.isEmpty {
                    PointLessonCard(owner:owner)
                } else if model.mode == .learn {
                    LearningCard(owner:owner)
                } else if model.mode == .selfDrive {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Try saying").font(.system(size:14,weight:.medium)).foregroundStyle(palette.textSecondary)
                        let wake = model.requireWake ? "Proxa, " : ""
                        ForEach([wake + "Open Chrome","Proxa, make a note meeting on Tuesday",wake + "I want to learn music"],id:\.self) { example in
                            HStack(spacing:12) {
                                Image(systemName:"waveform").foregroundStyle(palette.accent).frame(width:22)
                                Text("“" + example + "”").font(.system(size:16,weight:.medium))
                            }
                        }
                    }.padding(.horizontal,18)
                } else if let topic = Topic(rawValue:model.driveTopic) {
                    ScrollView { guide(topic) }
                } else {
                    VStack(alignment:.leading,spacing:0) {
                        Text(model.mode.teaching ? "Choose a lesson" : "What would you like to do?")
                            .font(.system(size:15,weight:.semibold)).padding(.horizontal,16).padding(.vertical,10)
                        ScrollView { topics }
                    }
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
            .background(palette.surfaceRaised,in:.rect(cornerRadius:16,style:.continuous))
            HStack(spacing:10) {
                Button {
                    if model.ready {
                        if model.mode == .learn && !owner.tutor.input.isEmpty {
                            let pointing = PointQuestion.matches(owner.tutor.input)
                            owner.tutor.respond(owner.tutor.input,owner:owner,submitted:true)
                            if pointing { return }
                        }
                        owner.beginDrive()
                    } else { owner.enable() }
                } label: {
                    Label(model.ready ? (model.mode == .learn ? "Talk to Proxa" : model.mode.teaching ? (model.driveTopic.isEmpty ? "Ask about a control" : "Start lesson") : "Start Drive") : "Enable voice",systemImage:"mic.fill")
                        .font(.system(size:17,weight:.semibold)).foregroundStyle(.white)
                        .frame(maxWidth:.infinity,minHeight:48).background(Ink.primary,in:.rect(cornerRadius:15))
                }.disabled(owner.tutor.library.busy)
                .accessibilityHint(model.mode.teaching ? "Listen for lesson questions until Stop." : "Listen until Stop. Ordinary commands run immediately in Drive.")
                Button { run(model.pointerVisible ? "Hide pointer" : "Show pointer") } label: {
                    Image(systemName:model.pointerVisible ? "cursorarrow.slash" : "cursorarrow")
                        .font(.system(size:19)).frame(width:48,height:48).background(palette.surfaceRaised,in:.rect(cornerRadius:16,style:.continuous))
                }.accessibilityLabel(model.pointerVisible ? "Hide pointer" : "Show pointer")
            }.disabled(model.practice || model.recovered || !model.input.isEmpty || model.probing)
            Text(footer).font(.system(size:13,weight:.medium)).foregroundStyle(palette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity)
        }
        .onChange(of: [model.driveTopic, String(model.driveStep), String(fixed), String(size), String(enabled)]) { _, _ in owner.refreshCoach() }
        .buttonStyle(.plain).padding(22).frame(width:460,height:model.mode == .learn ? 626 : 530).glass(24, adaptive: true)
    }

    private var pointerPrompt:String {
        model.requireWake ? "Point at a button and ask “Proxa, what’s this?”" : "Point at a button and ask “What’s this?”"
    }

    private var footer: String {
        if !model.ready && model.status != "Ready" { return model.status }
        if model.practice { return "Exit practice in the command panel to use Drive." }
        if model.recovered || !model.input.isEmpty { return "Choose Type to review your pending command." }
        if model.mode == .learn {
            if owner.tutor.library.attached { return "“Show source” · “Read aloud” · “Remove file”" }
            if owner.tutor.pages.count > 1 { return "Say “More”, “Previous part” or “Repeat”" }
            if let diagram = owner.tutor.session.diagram, MusicExample(diagram:diagram) != nil {
                return "Try “Play the example” or “Speak slower”"
            }
            return pointerPrompt
        }
        if model.mode.teaching { return pointerPrompt }
        return "Apps and searches run directly · Say Stop or press ⌥ Esc"
    }

    private var topics: some View {
        VStack(spacing: 0) {
            ForEach(Topic.allCases, id: \.self) { topic in
                if topic != .mail { Divider().padding(.leading, 57) }
                Button {
                    model.driveStep = 0
                    model.coachHelp = false
                    model.driveTopic = topic.rawValue
                } label: {
                    HStack(spacing: 13) {
                        Image(systemName: topic.icon).font(.system(size: 19, weight: .medium))
                            .foregroundStyle(palette.accent).frame(width: 28)
                        Text(topic.title).font(.system(size: 16, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(palette.textSecondary)
                    }.padding(.horizontal, 16).frame(minHeight:44).contentShape(.rect)
                }
            }
        }
    }

    private func guide(_ topic: Topic) -> some View {
        let step = min(max(0, model.driveStep), topic.steps.count - 1)
        let hasSearch = topic == .youtube || topic == .chrome
        let search = entry.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    model.driveTopic = ""
                    model.driveStep = 0
                    entry.query = ""
                } label: {
                    Label("All tasks", systemImage: "chevron.left").frame(minHeight: 44).contentShape(.rect)
                }.foregroundStyle(palette.accent)
                Spacer()
                Text("Step \(step + 1) of \(topic.steps.count)").monospacedDigit().foregroundStyle(palette.textSecondary)
            }.font(.system(size: 13, weight: .medium))
            Label(topic.title, systemImage: topic.icon).font(.system(size: 19, weight: .semibold))
            Text(model.mode == .learn ? topic.lessons[step] : topic.steps[step]).font(.system(size: 15)).foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if hasSearch && step == 0 && !model.mode.teaching {
                TextField(topic == .chrome ? "Search terms" : "Song, artist or video", text: $entry.query)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
            }
            Spacer(minLength: 0)
            HStack {
                if step == 0 && !model.mode.teaching {
                    Button {
                        if hasSearch { owner.reviewGuideQuery(search,topic:topic) }
                        else { run(topic.launch) }
                    } label: {
                        Label(topic.launch, systemImage: "arrow.up.forward")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).frame(minWidth: 44, minHeight: 44)
                            .background(Ink.primary, in: .rect(cornerRadius: 12))
                    }.disabled(model.practice || (hasSearch && topic.literalSearch(search) == nil))
                } else if step > 0 {
                    Button { owner.navigateCoach("back") } label: { Text("Back").frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
                }
                Spacer()
                Button {
                    owner.navigateCoach(step == topic.steps.count - 1 ? "dismiss" : "next")
                    if model.driveTopic.isEmpty { entry.query = "" }
                } label: {
                    Text(step == topic.steps.count - 1 ? "Done" : "Next")
                        .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
            }.font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.accent)
        }.padding(12)
    }

    private func run(_ text: String) { owner.run(text, pid: owner.front) }

}
