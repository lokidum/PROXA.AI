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

    private enum Topic { case music, video, premiereCuts, code, other }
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

    private static func withoutAddress(_ raw:String) -> String {
        var text = clean(raw)
        for word in ["hey","proxa","please"] {
            if let first = text.split(separator:" ").first,
               first.lowercased().trimmingCharacters(in:.punctuationCharacters) == word {
                text = clean(String(text.dropFirst(first.count)))
            }
        }
        return text
    }

    // Drive and Learn use the same anchored wording. Keep the original task text
    // for the lesson and leave dictionary, search and dictation prefixes alone.
    private static let taskQuestions = [
        "how do i ", "how can i ", "how to ", "steps to ", "walk me through how to ", "what are the steps to "
    ]

    private static func spokenTask(_ text:String) -> String? {
        var phrase = text
        if let courtesy = ["could you ", "can you ", "would you "].first(where:phrase.lowercased().hasPrefix) {
            phrase.removeFirst(courtesy.count)
            if phrase.lowercased().hasPrefix("please ") { phrase.removeFirst("please ".count) }
        }
        let key = phrase.lowercased()
        guard !key.hasPrefix("help me learn "),
              !(key.hasPrefix("teach me ") && key.contains(" as ")),
              let prefix = ["teach me how to ", "show me how to ", "help me "].first(where:key.hasPrefix)
        else { return nil }
        var task = String(phrase.dropFirst(prefix.count))
        if task.lowercased().hasSuffix(" please") { task.removeLast(" please".count) }
        guard task.split(separator:" ").count >= 2 else { return nil }
        return task
    }

    static func isQuestion(_ raw:String) -> Bool {
        let key = withoutAddress(raw).lowercased()
        if ["what is the time","what's the time","what’s the time","what is my current app",
            "what is the current app","what is the active app","what is the time now"].contains(key) { return false }
        if taskQuestions.contains(where:key.hasPrefix) || spokenTask(key) != nil { return true }
        return ["how does ","how do ","how is ","why ","what is ",
                "what are ","what’s ","what's ","what does ","can you explain ",
                "could you explain ","explain "].contains(where:key.hasPrefix)
    }

    /// Only anchored learning requests enter teaching from an active Drive session.
    static func request(_ raw:String) -> String? {
        let text = withoutAddress(raw)
        let key = text.lowercased()
        if let task = spokenTask(text) { return task }
        if ["draw a diagram of ","draw a diagram showing ","show me a diagram of ","draw a flowchart of ",
            "illustrate ","visualise ","visualize "].contains(where:key.hasPrefix) { return text }
        if isQuestion(text) && !taskQuestions.contains(where:key.hasPrefix) {
            return text
        }
        if ["learning mode","start learning mode","teach me","i want to learn","i wanna learn","learn"].contains(key) { return "" }
        let starters = ["i want to learn ","i wanna learn ","i’d like to learn ","i'd like to learn ",
                        "i would like to learn ","can you teach me ","could you teach me ","teach me ",
                        "help me learn ","show me how to ","learn "] + taskQuestions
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
            if !Self.isQuestion(followUp) || followUp.lowercased() == "explain more" { followUp = "" }
            recap = false
            present(app:app,labels:labels)
            return
        }
        if ["new goal","change goal","start over","new topic"].contains(key) { self = Self(); return }
        if ["suggest something","give me an idea","surprise me","i don't know","i don’t know","you choose","where should i start"].contains(key) {
            if topic == .other && !goal.isEmpty {
                followUp = answer
                present(app:app,labels:labels)
                return
            }
            let idea:String
            switch goal.isEmpty ? Self.appTopic(app) : topic {
            case .premiereCuts: idea = "Navigate cuts in Premiere Pro"
            case .video: idea = "Trim a video clip"
            case .code: idea = "Write a first line of code"
            case .music: idea = "Make a beat"
            case .other: idea = "Learn to count a beat"
            }
            begin(idea,app:app)
        } else if let requested = Self.request(answer), goal.isEmpty || !Self.isQuestion(answer) {
            self = Self()
            guard !requested.isEmpty else { return }
            begin(requested,app:app)
        } else if goal.isEmpty {
            begin(answer,app:app)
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
                if clarifying && !Self.isQuestion(answer) && !["why","how","what","tell me more"].contains(key) {
                    let earlierEditor = EditorApp.lessonSuffix(goal.lowercased())?.app ?? EditorApp.named(Self.exercise(goal))
                    goal = String((goal + " · " + answer).prefix(500))
                    topic = Self.classify(answer,editor:earlierEditor ?? EditorApp.named(app))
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

    private mutating func begin(_ value:String,app:String) {
        self = Self()
        goal = value
        topic = Self.classify(value,editor:EditorApp.named(app))
        clarifying = Self.isBroadGoal(Self.exercise(value)) || EditorApp.named(Self.exercise(value)) != nil
    }

    private static func appTopic(_ app:String) -> Topic {
        let name = app.lowercased()
        if ["fl studio","garageband","logic pro","ableton"].contains(where:name.contains) { return .music }
        if ["premiere","final cut","imovie","davinci resolve","capcut"].contains(where:name.contains) { return .video }
        if ["xcode","visual studio code","cursor","pycharm","intellij"].contains(where:name.contains) { return .code }
        return .other
    }

    // Match the whole exercise. An app name or a single word in a longer
    // question is not evidence that the learner wants a starter lesson.
    private static func exercise(_ value:String) -> String {
        var key = clean(value).lowercased()
        let prefixes = ["i would like to ","i want to ","i wanna ","i’d like to ","i'd like to ",
                        "learn to ","how to ","to ","let’s ","let's "]
        if let prefix = prefixes.first(where:key.hasPrefix) { key.removeFirst(prefix.count) }
        if let match = EditorApp.lessonSuffix(key) { return match.exercise }
        for app in ["fl studio","logic pro","garageband","ableton","imovie","premiere pro",
                    "final cut pro","davinci resolve","capcut","xcode","visual studio code","swift","python"] {
            if let suffix = [" in " + app," using " + app," with " + app].first(where:key.hasSuffix) {
                key.removeLast(suffix.count)
                break
            }
        }
        return key
    }

    private static func isBroadGoal(_ key:String) -> Bool {
        ["music","make music","produce music","making music","music production","fl studio","a song",
         "make a song","video","video editing","edit a video","code","coding","programming",
         "xcode","swift","python"].contains(key)
    }

    private static func classify(_ value:String,editor:EditorApp? = nil) -> Topic {
        let key = exercise(value)
        // Keep navigation distinct from trimming. An explicit editor in the
        // answer takes precedence over an earlier learning goal.
        let lower = value.lowercased()
        let qualified = [" in "," with "," using "].contains(where:lower.contains)
        let requested = qualified ? EditorApp.lessonSuffix(lower)?.app : editor
        if requested == .premiere, ["navigate cuts","navigate between cuts","jump between cuts",
            "move between cuts","navigate edit points","navigate between edit points",
            "jump between edit points","move between edit points","jump to the next cut",
            "go to the next edit point","go to the previous edit point"].contains(key) {
            return .premiereCuts
        }
        if EditorApp.named(key) != nil { return .video }
        if isBroadGoal(key) {
            switch key {
            case "video","video editing","edit a video": return .video
            case "code","coding","programming","xcode","swift","python": return .code
            default: return .music
            }
        }
        if ["write code","write a first line of code","write my first line of code",
            "write my first program","print hello","print hello world","hello world",
            "write a hello world program"].contains(key) { return .code }
        var subject = key
        if let action = ["trim ","shorten ","cut "].first(where:key.hasPrefix) {
            subject.removeFirst(action.count)
            if let article = ["a ","the ","my ","this "].first(where:subject.hasPrefix) {
                subject.removeFirst(article.count)
            }
            return ["video","clip","video clip","practice clip"].contains(subject) ? .video : .other
        }
        if let action = ["make ","make my first ","create ","play ","hum ","sing ","count ","write ",
                         "compose ","tap ","start with "].first(where:key.hasPrefix) {
            subject.removeFirst(action.count)
        }
        if let article = ["a ","the ","my first "].first(where:subject.hasPrefix) { subject.removeFirst(article.count) }
        if let modifier = ["simple ","basic ","short ","first "].first(where:subject.hasPrefix) {
            subject.removeFirst(modifier.count)
        }
        return ["beat","beats","drum beat","drum pattern","rhythm","melody","tune","piano melody"].contains(subject) ? .music : .other
    }

    private mutating func present(app:String,labels:[String]) {
        target = nil
        diagram = nil
        needsModel = false
        if !followUp.isEmpty {
            heading = goal
            needsModel = true
            prompt = "You asked “" + followUp + "”. " + (simple ? "Let’s use a smaller example." : "Which part should we explore first?")
            return
        }
        if clarifying {
            heading = goal
            switch topic {
            case .music: prompt = "What would you like to make first, a beat or a melody?"
            case .video, .premiereCuts: prompt = "What would you like to make or change in your video?"
            case .code: prompt = "What would you like to build? A tiny program is a good start."
            case .other: prompt = "What would you like to try first?"
            }
            return
        }
        let lesson = steps(app)
        index = min(index,lesson.count-1)
        heading = goal + " · Step " + String(index+1) + " of " + String(lesson.count)
        let step = lesson[index]
        needsModel = topic == .other
        if needsModel { heading = goal }
        prompt = (recap ? "You were learning about " + goal + ". " : "") + step.simple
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
        case .premiereCuts: visuals = [.timeline]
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
        case .premiereCuts:
            let canPoint = EditorApp.named(app) == .premiere
            return [
                Step("Find the Program Monitor in Premiere Pro.", "Open a sequence with two clips. A cut is where one clip ends and another begins.",canPoint ? ["Program Monitor"] : []),
                Step("If the buttons are missing, open Button Editor (+).", "Drag Go To Next Edit Point and Go To Previous Edit Point onto the Program Monitor toolbar, then choose OK.",canPoint ? ["Button Editor"] : []),
                Step("Target the tracks you want to preview.", "In Self Drive, say Proxa followed by “next cut” or “previous cut”. The playhead moves between cuts without trimming your clips.",canPoint ? ["Go To Next Edit Point"] : [])
            ]
        case .video:
            let active = EditorApp.named(app)
            let requested = goal.components(separatedBy:" · ").compactMap {
                EditorApp.lessonSuffix($0.lowercased())?.app ?? EditorApp.named(Self.exercise($0))
            }.last
            let editor = requested ?? active
            let first:String
            let timeline:String
            let labels:[String]
            switch editor {
            case .capcut:
                first = "In CapCut, choose Import in the Media tab."
                timeline = "Drag the clip from Media to the main track."
                labels = ["Import","Media"]
            case .premiere:
                first = "In Premiere Pro, import a clip into the Project panel."
                timeline = "Drag the clip into an empty Timeline panel to create a sequence."
                labels = ["Import","Project panel"]
            case .resolve:
                first = "In DaVinci Resolve, import a clip into the Media Pool."
                timeline = "On the Edit page, drag the clip from the Media Pool to the timeline."
                labels = ["Media Pool","Import media"]
            case .finalCut:
                first = "In Final Cut Pro, choose Import Media."
                timeline = "Drag the clip from the browser into the project’s primary storyline."
                labels = ["Import media","Import"]
            case .iMovie:
                first = "In an iMovie movie project, choose Import Media."
                timeline = "Drag the clip from My Media to the timeline."
                labels = ["Import media","Import"]
            case nil:
                first = "Choose a short practice clip in your video editor."
                timeline = "Place your practice clip on the timeline."
                labels = []
            }
            let canPoint = active != nil && active == editor
            return [
                Step(first, "Use a copy so your original stays safe.",canPoint ? labels : []),
                Step(timeline, "Time runs from left to right.",canPoint ? ["Timeline"] : []),
                Step("Trim the end of the clip.", "Drag the right edge inward and preview the shorter cut.",canPoint ? ["Trim","Play"] : [])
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
