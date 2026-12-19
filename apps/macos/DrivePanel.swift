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
                "Say “Proxa, search for coastal walks”. Check the words before confirming the search.",
                "Check the results in Chrome. Say “Proxa, show grid” and choose the area with the result.",
                "Move the pointer onto the link. Say “Proxa, click” and review the target before clicking."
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
                "Open the headlines in Chrome. Review the destination before continuing.",
                "Pick a headline. Try “Proxa, show grid”, then “Proxa, grid five” for the centre of the screen.",
                "Move the pointer onto the headline with “Proxa, move right 20”. Say “Proxa, click” and review."
            ]
            case .youtube: [
                "Enter a title or start Drive and say “Proxa, search YouTube for ocean waves”.",
                "Find the title and channel you want. Say “Proxa, show grid” and choose a region with “Proxa, grid two”.",
                "Fine-tune with “Proxa, move down 20”. Say “Proxa, click” and review to open the video."
            ]
            }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                WaveMark().frame(width: 35, height: 21)
                Text("Proxa").font(.system(size: 21, weight: .semibold)).tracking(-0.7)
                Text("Drive").font(.system(size: 20)).foregroundStyle(Ink.accent)
                Spacer()
                Menu {
                    Toggle("Show coaching hints", isOn: $enabled)
                    Toggle("Keep hint in one place", isOn: $fixed)
                    Toggle("Reduce pointer motion", isOn: $reduceMotion)
                    Picker("Hint size", selection: $size) {
                        ForEach([14,16,18,20,22], id: \.self) { Text("\($0) pt").tag(Double($0)) }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3").frame(width:32,height:36)
                }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Coaching settings")
                Button(action:owner.openMeeting) {
                    Label("Meeting",systemImage:"waveform").font(.system(size:14,weight:.medium))
                        .foregroundStyle(Ink.accent).padding(.horizontal,12).frame(height:36)
                        .background(.white.opacity(0.65),in:Capsule())
                }.disabled(model.practice || !model.input.isEmpty || model.recovered)
                Button(action: owner.hide) {
                    Image(systemName: "xmark").frame(width: 40, height: 40).contentShape(.rect)
                }.accessibilityLabel("Close Drive and stop")
            }
            Text("What would you like to do?")
                .font(.system(size: 28, weight: .semibold)).tracking(-0.9)
                .lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if let topic = Topic(rawValue: model.driveTopic) {
                    guide(topic)
                } else {
                    topics
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.52), in: .rect(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.8)))
            .animation(reduced ? nil : .easeOut(duration: 0.16), value: model.driveTopic)
            HStack(spacing: 6) {
                utility(model.pointerVisible ? "Hide pointer" : "Show pointer", "cursorarrow") {
                    run(model.pointerVisible ? "Hide pointer" : "Show pointer")
                }
                utility("Show grid", "square.grid.3x3") { run("Show grid") }
                utility("Type", "keyboard") { owner.show() }
            }
            HStack(spacing: 8) {
                if model.ready {
                    Button { owner.start(handsFree:true) } label: {
                        Text("Talk once").font(.system(size:15,weight:.medium))
                            .frame(width:108,height:48).background(.white.opacity(0.6),in:.rect(cornerRadius:15))
                    }.accessibilityHint("The microphone closes after one command.")
                }
                Button {
                    if model.ready { owner.beginDrive() } else { owner.enable() }
                } label: {
                    Label(model.ready ? "Start Drive" : "Enable voice", systemImage: "mic.fill")
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Ink.primary, in: .rect(cornerRadius: 15))
                }
                .accessibilityHint("Drive listens again after each command. Say Stop to end Drive.")
            }
            .disabled(model.practice || model.recovered || !model.input.isEmpty || model.probing)
            Text(footer).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.soft)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .onChange(of: [model.driveTopic, String(model.driveStep), String(fixed), String(size), String(enabled)]) { _, _ in owner.refreshCoach() }
        .buttonStyle(.plain).padding(20).frame(width: 460, height: 530).glass(29)
    }

    private var footer: String {
        if !model.ready && model.status != "Ready" { return model.status }
        if model.practice { return "Exit practice in the command panel to use Drive." }
        if model.recovered || !model.input.isEmpty { return "Choose Type to review your pending command." }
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
                    }.padding(.horizontal, 16).frame(maxHeight: .infinity).contentShape(.rect)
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
            Text(topic.steps[step]).font(.system(size: 15)).foregroundStyle(Ink.soft)
                .fixedSize(horizontal: false, vertical: true)
            if hasSearch && step == 0 {
                TextField(topic == .chrome ? "Search terms" : "Song, artist or video", text: $entry.query)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
            }
            Spacer(minLength: 0)
            HStack {
                if step == 0 {
                    Button {
                        run(hasSearch ? (topic == .chrome ? "Search for " : "Search YouTube for ") + search : topic.launch)
                    } label: {
                        Label(topic.launch, systemImage: "arrow.up.forward")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).frame(height: 38)
                            .background(Ink.primary, in: .rect(cornerRadius: 12))
                    }.disabled(model.practice || (hasSearch && (search.isEmpty || search.count > 120)))
                } else {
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

    private func utility(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.system(size: 13, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 40).lineLimit(1).minimumScaleFactor(0.8)
                .background(.white.opacity(0.6), in: .rect(cornerRadius: 12))
        }
    }
}
