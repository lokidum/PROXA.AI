import Foundation

/// Teaching is pure conversation. Screen labels can anchor a hint but never become commands.
struct LearningSession {
    private(set) var goal = ""
    private(set) var heading = "Learning mode"
    private(set) var prompt = "What would you like to learn?"
    private(set) var target:String?
    private(set) var needsModel = false

    private(set) var diagram:Diagram?

    enum Diagram:Equatable {
        case pulse, taps, claps, rack, kick, snare
        case firstNote, higherNote, returnNote, pianoRoll
        case clip, timeline, trim, file, editor, output

        var description:String {
            switch self {
            case .pulse: "Count four evenly spaced beats."
            case .taps: "Tap on beats one and three. Rest on two and four."
            case .claps: "Tap, clap, tap, clap across four beats."
            case .rack: "Example Channel rack. Each row holds a different sound."
            case .kick: "Kick hits on steps 1, 5, 9 and 13 of 16."
            case .snare: "Four kick hits. Add a snare on steps 5 and 13, beats two and four."
            case .firstNote: "Hold the first note for two beats."
            case .higherNote: "Start low, then sing a higher note."
            case .returnNote: "Start low, go higher, then return to the first pitch."
            case .pianoRoll: "In the Piano roll, pitch rises upwards. Time moves to the right."
            case .clip: "Use a copy of the original clip for practice."
            case .timeline: "A clip on the timeline plays from left to right."
            case .trim: "Move the right edge to the left. The dotted section is trimmed."
            case .file: "Start with an empty practice file."
            case .editor: "In the editor, type print, open parenthesis, double quote, Hello, double quote, close parenthesis."
            case .output: "The print line produces Hello in the output area."
            }
        }
    }

    private enum Topic { case music, video, code, other }
    private struct Step {
        let simple:String
        let explanation:String
        let labels:[String]
        init(_ simple:String,_ explanation:String,_ labels:[String] = []) {
            self.simple = simple
            self.explanation = explanation
            self.labels = labels
        }
    }
    private var topic:Topic = .other
    private var index = 0
    private var clarifying = false
    private var simple = false
    private var followUp = ""
    private var recap = false

    private static func clean(_ raw:String) -> String {
        String(raw.prefix(500)).split(whereSeparator: \.isWhitespace).joined(separator:" ")
            .trimmingCharacters(in:CharacterSet(charactersIn:",.!? "))
    }

    /// Only anchored learning requests enter teaching from an active Drive session.
    static func request(_ raw:String) -> String? {
        var text = clean(raw)
        for word in ["hey","proxa","please"] {
            if let first = text.split(separator:" ").first,
               first.lowercased().trimmingCharacters(in:.punctuationCharacters) == word {
                text = clean(String(text.dropFirst(first.count)))
            }
        }
        let key = text.lowercased()
        if ["learning mode","start learning mode","teach me","i want to learn","i wanna learn","learn"].contains(key) { return "" }
        let starters = ["i want to learn ","i wanna learn ","i’d like to learn ","i'd like to learn ",
                        "i would like to learn ","can you teach me ","could you teach me ","teach me ",
                        "help me learn ","show me how to ","how do i ","how can i ","learn "]
        guard let prefix = starters.first(where:key.hasPrefix) else { return nil }
        if prefix == "teach me ", key.contains(" as ") { return nil }
        var result = clean(String(text.dropFirst(prefix.count)))
        for suffix in [" how do i do it"," how do i do that"," where do i start"] where result.lowercased().hasSuffix(suffix) {
            result = clean(String(result.dropLast(suffix.count)))
        }
        return result
    }

    mutating func respond(_ text:String, app:String, labels:[String]) {
        let answer = Self.clean(text)
        let key = answer.lowercased()
        if answer.isEmpty {
            if !goal.isEmpty { present(app:app,labels:labels) }
            return
        }
        if ["draw a diagram","show me","show a diagram","show me a diagram","show the diagram"].contains(key) {
            guard !goal.isEmpty else { return }
            followUp = ""
            recap = false
            present(app:app,labels:labels)
            return
        }
        if ["new goal","change goal","start over","new topic"].contains(key) { self = Self(); return }
        if ["suggest something","give me an idea","surprise me","i don't know","i don’t know","you choose","where should i start"].contains(key) {
            let idea:String
            switch goal.isEmpty || topic == .other ? Self.appTopic(app) : topic {
            case .video: idea = "Trim a video clip"
            case .code: idea = "Write a first line of code"
            case .music: idea = "Make a beat"
            case .other: idea = "Learn to count a beat"
            }
            begin(idea)
        } else if let requested = Self.request(answer), goal.isEmpty || !key.hasPrefix("how ") {
            self = Self()
            guard !requested.isEmpty else { return }
            begin(requested)
        } else if goal.isEmpty {
            begin(answer)
        } else {
            switch key {
            case "repeat","repeat that","repeat step","say that again": break
            case "simpler","explain simply","make it simpler": simple = true
            case "where was i","recap": recap = true
            case "next","next step","done","continue","go on":
                if clarifying { clarifying = false }
                else { index = min(steps(app).count-1,index+1) }
                clearDetail()
            case "back","previous","previous step","go back":
                index = max(0,index-1)
                clearDetail()
            default:
                if clarifying {
                    let original = topic
                    goal = String((goal + " · " + answer).prefix(500))
                    topic = Self.classify(answer)
                    if topic == .other { topic = original }
                    clarifying = false
                    clearDetail()
                } else {
                    followUp = answer
                    simple = false
                    recap = false
                }
            }
        }
        present(app:app,labels:labels)
    }

    private mutating func clearDetail() { simple = false; followUp = ""; recap = false }

    private mutating func begin(_ value:String) {
        self = Self()
        goal = value
        topic = Self.classify(value)
        let key = value.lowercased()
        clarifying = ["music","music production","fl studio","video","video editing","code","coding","programming","xcode","swift"].contains(key)
        if topic == .music && !["beat","melody","tune","drum","piano","rhythm"].contains(where:key.contains) {
            clarifying = true
        }
    }

    private static func appTopic(_ app:String) -> Topic {
        let name = app.lowercased()
        if ["fl studio","garageband","logic pro","ableton"].contains(where:name.contains) { return .music }
        if ["premiere","final cut","imovie","davinci resolve","capcut"].contains(where:name.contains) { return .video }
        if ["xcode","visual studio code","cursor","pycharm","intellij"].contains(where:name.contains) { return .code }
        return .other
    }

    private static func classify(_ value:String) -> Topic {
        let words = Set(value.lowercased().split { !$0.isLetter }.map(String.init))
        if !words.isDisjoint(with:["video","timeline","clip","footage","film","premiere"]) { return .video }
        if !words.isDisjoint(with:["music","beat","beats","melody","tune","tunes","song","piano","drum","drums","rhythm"]) { return .music }
        if !words.isDisjoint(with:["code","coding","swift","python","programming","developer","ide"]) { return .code }
        return appTopic(value)
    }

    private mutating func present(app:String,labels:[String]) {
        target = nil
        diagram = nil
        needsModel = false
        if clarifying {
            heading = goal
            switch topic {
            case .music: prompt = "What would you like to make first, a beat or a melody?"
            case .video: prompt = "What would you like to make or change in your video?"
            case .code: prompt = "What would you like to build? A tiny program is a good start."
            case .other: prompt = "What would you like to try first?"
            }
            return
        }
        let lesson = steps(app)
        index = min(index,lesson.count-1)
        heading = goal + " · Step " + String(index+1) + " of " + String(lesson.count)
        let step = lesson[index]
        needsModel = topic == .other || !followUp.isEmpty
        let question = followUp.isEmpty ? "" : "You asked “" + followUp + "”. "
        prompt = (recap ? "You were learning about " + goal + ". " : "") + question + step.simple
        if !simple { prompt += " " + step.explanation }
        guard !needsModel else { return }
        let melody = ["melody","piano","tune"].contains(where:goal.lowercased().contains)
        let visuals:[Diagram]
        switch topic {
        case .music where app.lowercased().contains("fl studio"):
            visuals = melody ? [.rack,.pianoRoll,.returnNote] : [.rack,.kick,.snare]
        case .music:
            visuals = melody ? [.firstNote,.higherNote,.returnNote] : [.pulse,.taps,.claps]
        case .video: visuals = [.clip,.timeline,.trim]
        case .code: visuals = [.file,.editor,.output]
        case .other: visuals = []
        }
        if visuals.indices.contains(index) { diagram = visuals[index] }
        for name in step.labels {
            let matches = labels.filter { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
            if matches.count == 1 { target = matches.first; break }
        }
    }

    private func steps(_ app:String) -> [Step] {
        let fl = app.lowercased().contains("fl studio")
        let melody = ["melody","piano","tune"].contains(where:goal.lowercased().contains)
        switch topic {
        case .music where fl:
            return [
                Step("Look for the Channel rack.", "It holds the sounds in a pattern. Choose a sound in a practice project.",["Channel rack","View channel rack"]),
                melody ? Step("Look for Piano roll for that sound.", "It places pitch vertically and time horizontally.",["Piano roll","View piano roll"]) :
                    Step("Try four evenly spaced kick hits.", "In a 16-step pattern, use steps 1, 5, 9 and 13 on the kick row.",["Kick"]),
                melody ? Step("Try three notes in the Piano roll.", "Try a low note, a higher note, then the first note again.",["Piano roll"]) :
                    Step("Play the pattern and count along.", "Try adding a snare on beats two and four.",["Play"])
            ]
        case .music:
            return melody ? [
                Step("Hum one note.", "Hold it for two beats."),
                Step("Hum a higher note.", "Notice how the pitch changes."),
                Step("Return to the first note.", "Repeat the three notes to make a short melody.")
            ] : [
                Step("Count one, two, three, four.", "Keep the gaps even. This is your pulse."),
                Step("Tap on one and three.", "Try counting all four beats while tapping only twice."),
                Step("Clap on two and four.", "Alternate tapping and clapping to build your first rhythm.")
            ]
        case .video:
            let editor = Self.appTopic(app) == .video
            return [
                Step("Choose a short practice clip.", "Use a copy so your original stays safe.",editor ? ["Import media","Import"] : []),
                Step("Find the timeline.", "Place your practice clip there. Time runs from left to right.",editor ? ["Timeline"] : []),
                Step("Trim the end of the clip.", "Drag the right edge inward and preview the shorter cut.",editor ? ["Trim","Play"] : [])
            ]
        case .code:
            let editor = Self.appTopic(app) == .code
            return [
                Step("Open a blank practice file in your editor.", "The editor is where you write instructions.",editor ? ["New File","New file…"] : []),
                Step("Try a line that displays a greeting.", "In Swift or Python, type print(\"Hello\") in the practice file.",editor ? ["Editor","Source editor"] : []),
                Step("Look for the output area.", "A successful run of just that line displays Hello.",editor ? ["Console","Output"] : [])
            ]
        case .other:
            return [
                Step("What would you like to understand or make?", "Tell me one small example from your topic."),
                Step("Try describing the first step.", "Which part would you like explained?"),
                Step("Explain the idea in your own words.", "What would you try differently next time?")
            ]
        }
    }
}
