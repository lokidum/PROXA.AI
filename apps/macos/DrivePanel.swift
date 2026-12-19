import SwiftUI

@MainActor struct DrivePanel: View {
    let owner: App
    @AppStorage("proxa.coach.fixed") private var fixed = false
    @AppStorage("proxa.coach.size") private var size = 16.0
    @AppStorage("proxa.coach.reduce") private var reduceMotion = false
    @AppStorage("proxa.coach.enabled") private var enabled = true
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
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                ProxaWordmark(size:30)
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
            if model.mode != .learn {
                Text(model.mode.teaching ? "How would you like to learn?" : "Who’s driving?")
                .font(.system(size:27,weight:.semibold)).tracking(-0.75)
            }
            HStack(spacing:10) {
                ForEach(ProxaMode.allCases.filter { $0.teaching == model.mode.teaching },id:\.self) { mode in
                    Button {
                        if model.mode != mode { owner.pointLesson.cancel(); owner.tutor.clear() }
                        model.mode = mode
                        owner.position()
                        model.driveTopic = ""
                        model.driveStep = 0
                        model.coachHelp = false
                    } label: {
                        VStack(alignment:.leading,spacing:6) {
                            HStack {
                                Image(systemName:mode.icon).font(.system(size:19,weight:.medium))
                                Spacer()
                                if mode == model.mode { Image(systemName:"checkmark.circle.fill") }
                            }.foregroundStyle(Ink.accent).frame(height:22)
                            Text(mode.rawValue).font(.system(size:16,weight:.semibold))
                            if model.mode != .learn {
                                Text(mode.detail).font(.system(size:13)).foregroundStyle(Ink.soft).lineLimit(2)
                            }
                        }.padding(14).frame(maxWidth:.infinity,minHeight:model.mode == .learn ? 76 : 108,alignment:.topLeading)
                        .background(mode == model.mode ? Ink.haze.opacity(0.26) : .white.opacity(0.53),in:.rect(cornerRadius:18))
                        .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(mode == model.mode ? Ink.accent : .white.opacity(0.7),lineWidth:1.3))
                        .contentShape(.rect)
                    }.accessibilityAddTraits(mode == model.mode ? .isSelected : [])
                }
            }
            Group {
                if !model.pointHint.isEmpty {
                    PointLessonCard(owner:owner)
                } else if model.mode == .learn {
                    LearningCard(owner:owner)
                } else if model.mode == .selfDrive {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Try saying").font(.system(size:14,weight:.medium)).foregroundStyle(Ink.soft)
                        ForEach(["Open Chrome","New tab","I want to learn music"],id:\.self) { example in
                            HStack(spacing:12) {
                                Image(systemName:"waveform").foregroundStyle(Ink.accent).frame(width:22)
                                Text("“" + (model.requireWake ? "Proxa, " : "") + example + "”").font(.system(size:16,weight:.medium))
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
            .background(.white.opacity(0.52),in:.rect(cornerRadius:19))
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
                        .font(.system(size:19)).frame(width:48,height:48).background(.white.opacity(0.6),in:.rect(cornerRadius:15))
                }.accessibilityLabel(model.pointerVisible ? "Hide pointer" : "Show pointer")
            }.disabled(model.practice || model.recovered || !model.input.isEmpty || model.probing)
            Text(footer).font(.system(size:13,weight:.medium)).foregroundStyle(Ink.soft)
                .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity)
        }
        .onChange(of: [model.driveTopic, String(model.driveStep), String(fixed), String(size), String(enabled)]) { _, _ in owner.refreshCoach() }
        .buttonStyle(.plain).padding(22).frame(width:460,height:model.mode == .learn ? 626 : 530).glass(29)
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
                            .foregroundStyle(Ink.accent).frame(width: 28)
                        Text(topic.title).font(.system(size: 16, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Ink.soft)
                    }.padding(.horizontal, 16).frame(minHeight:44).contentShape(.rect)
                }
            }
        }
    }

    private func guide(_ topic: Topic) -> some View {
        let step = min(max(0, model.driveStep), topic.steps.count - 1)
        let hasSearch = topic == .youtube || topic == .chrome
        let search = entry.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Button {
                    model.driveTopic = ""
                    model.driveStep = 0
                    entry.query = ""
                } label: {
                    Label("All tasks", systemImage: "chevron.left").frame(minHeight: 28)
                }.foregroundStyle(Ink.accent)
                Spacer()
                Text("Step \(step + 1) of \(topic.steps.count)").monospacedDigit().foregroundStyle(Ink.soft)
            }.font(.system(size: 13, weight: .medium))
            Label(topic.title, systemImage: topic.icon).font(.system(size: 19, weight: .semibold))
            Text(model.mode == .learn ? topic.lessons[step] : topic.steps[step]).font(.system(size: 15)).foregroundStyle(Ink.soft)
                .fixedSize(horizontal: false, vertical: true)
            if hasSearch && step == 0 && !model.mode.teaching {
                TextField(topic == .chrome ? "Search terms" : "Song, artist or video", text: $entry.query)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
            }
            Spacer(minLength: 0)
            HStack {
                if step == 0 && !model.mode.teaching {
                    Button {
                        run(hasSearch ? (topic == .chrome ? "Search for " : "Search YouTube for ") + search : topic.launch)
                    } label: {
                        Label(topic.launch, systemImage: "arrow.up.forward")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).frame(height: 38)
                            .background(Ink.primary, in: .rect(cornerRadius: 12))
                    }.disabled(model.practice || (hasSearch && (search.isEmpty || search.count > 120)))
                } else if step > 0 {
                    Button("Back") { owner.navigateCoach("back") }.frame(height: 38)
                }
                Spacer()
                Button(step == topic.steps.count - 1 ? "Done" : "Next") {
                    owner.navigateCoach(step == topic.steps.count - 1 ? "dismiss" : "next")
                    if model.driveTopic.isEmpty { entry.query = "" }
                }.frame(height: 38)
            }.font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.accent)
        }.padding(16)
    }

    private func run(_ text: String) { owner.run(text, pid: owner.front) }

}
