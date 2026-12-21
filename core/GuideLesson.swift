import Foundation

/// Original practice steps for a specific section of each PublisherGuide URL.
/// This lookup has no model, network, screen reader or action executor.
struct GuideLesson: Sendable {
    let guide: PublisherGuide
    let steps: [String]
    let section: String
    /// The controls each step may point at, by step number, when the lesson came from pack data. Nil means the
    /// table in `target(at:app:labels:)` below applies.
    var dataTargets: [Int: [String]]? = nil

    /// The pack that holds the fixed lessons as data (packs/apps/guided-lessons.json).
    static let dataPackID = "guided-lessons"

    private static let names: [(PublisherGuide, [String])] = [
        (.iMovie, ["imovie", "i movie"]), (.finalCut, ["final cut pro", "final cut"]),
        (.ableton, ["ableton live", "ableton", "live 12"]), (.audacity, ["audacity"]),
        (.calc, ["libreoffice calc", "libre office calc"]), (.blender, ["blender"]),
        (.flStudio, ["fl studio", "f l studio"]), (.vsCode, ["visual studio code", "vs code", "vscode"])
    ]

    private static func key(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "." }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func identify(_ phrase: String) -> (guide: PublisherGuide?, refused: Bool) {
        let padded = " " + phrase + " "
        var found: PublisherGuide?
        for (item, aliases) in names {
            for alias in aliases {
                guard let range = padded.range(of: " " + alias + " ") else { continue }
                if let found, found != item { return (nil, true) }
                if padded[padded.index(before: range.upperBound)...].contains(" " + alias + " ") { return (nil, true) }
                found = item
                var suffix = padded[range.upperBound...].split(separator: " ")
                let versioned = suffix.first == "version" || suffix.first == "v"
                if versioned { suffix.removeFirst() }
                if var first = suffix.first {
                    if first.hasPrefix("v"), first.dropFirst().first?.isNumber == true { first = first.dropFirst() }
                    if first.first?.isNumber == true || versioned {
                        guard (item == .blender && first == "5.0") || (item == .ableton && first == "12") else { return (nil, true) }
                    }
                    if ["four", "five", "ten", "eleven", "twelve", "thirteen"].contains(first),
                       item == .blender || item == .ableton {
                        guard item == .ableton && first == "twelve" else { return (nil, true) }
                    }
                } else if versioned { return (nil, true) }
                break
            }
        }
        return (found, false)
    }

    static func product(in text: String) -> PublisherGuide? {
        guard text.utf8.count <= 2048 else { return nil }
        return identify(key(text)).guide
    }

    /// A refused product is distinct from an unnamed question about the front app.
    static func allowsForeground(in text: String) -> Bool {
        guard text.utf8.count <= 2048, !text.contains("://") else { return false }
        let phrase = key(text)
        guard !identify(phrase).refused else { return false }
        let padded = " " + phrase + " "
        let foreign = ["premiere", "resolve", "capcut", "cap cut", "davinci", "excel", "google sheets",
                       "garageband", "logic pro", "photoshop", "canva", "after effects", "versus", "compare"]
        return !foreign.contains { padded.contains(" " + $0 + " ") }
    }

    static func match(_ question: String, app: String,
                      data: AppPacks? = PackRegistry.lessonData ? AppPacks.current : nil) -> GuideLesson? {
        guard !question.isEmpty, question.utf8.count <= 2048, app.utf8.count <= 256,
              !question.contains("://") else { return nil }
        let phrase = key(question)
        let padded = " " + phrase + " "
        func has(_ choices: String...) -> Bool {
            choices.contains { padded.contains(" " + $0 + " ") }
        }
        guard allowsForeground(in: question), !has("not", "don t", "instead", "delete", "remove", "uninstall"),
              !["open ", "launch ", "type ", "dictate ", "search for ", "write "].contains(where: phrase.hasPrefix)
        else { return nil }
        let requested = identify(phrase)
        guard !requested.refused else { return nil }
        let foreground = PublisherGuide.match(app)
        guard let guide = requested.guide ?? foreground else { return nil }
        if requested.guide == nil && has("in", "using", "with", "on") {
            // A different app named in the request must not inherit the foreground lesson.
            guard has("in the timeline", "in my timeline", "in the sequencer", "in session view", "in this app") else { return nil }
        }
        if foreground == nil && identify(key(app)).refused { return nil }
        func lesson(_ section: String, _ steps: String...) -> GuideLesson {
            // Which lesson fits is decided above, in Swift. With lesson data on, its words and targets come from the
            // pack, and a lesson the pack lacks keeps the table's own.
            if let stored = data?.pack(id: dataPackID)?.lesson(guide: guide.dataKey, section: section) {
                var targets = [Int: [String]]()
                for (key, labels) in stored.targets ?? [:] { if let step = Int(key) { targets[step] = labels } }
                return GuideLesson(guide: guide, steps: stored.steps, section: section, dataTargets: targets)
            }
            return GuideLesson(guide: guide, steps: steps, section: section)
        }
        let clip = has("clip", "clips", "movie", "video", "footage", "timeline")
        let trim = has("trim", "trimming", "shorten", "extend")
        let record = has("record", "recording", "recordings")
        switch guide {
        case .iMovie:
            guard trim && clip, !has("audio", "music", "sound") else { return nil }
            return lesson("Extend or shorten a clip in the timeline by dragging",
                "In a practice project, find your clip in the timeline. Hover over the end you want to change.",
                "Drag that edge towards the centre to shorten the clip. Drag outwards to bring back available footage.",
                "Play across the cut. If the timing feels off, move the same edge a little and listen again.")
        case .finalCut:
            guard (has("ripple", "ripple edits") || (trim && clip)), !has("roll", "slip", "audio") else { return nil }
            return lesson("Drag edit points with the Select tool",
                "Try this on a practice timeline. With the Select tool, hover over the end of the first clip until the trim pointer appears.",
                "Drag the edge slightly left. The next clip moves with it, so the cut stays closed.",
                "Play across the cut. Notice that the project is now shorter too. That is a ripple edit.")
        case .ableton:
            guard record && has("clip", "clips", "session", "slot", "slots"), !has("arrangement", "overdub") else { return nil }
            return lesson("20.3.2 Recording Into Session Slots",
                "In Session View, check the track input and switch on Arm for just that track. Empty slots should show a record button.",
                "When everyone involved agrees, choose the record button in an empty slot and play a short phrase.",
                "Choose the clip’s Launch button to hear it loop. Use Clip Stop when you’re finished.")
        case .audacity:
            if has("export", "exporting") && has("wav", "mp3", "audio", "recording", "sound", "file") && !has("video", "midi") {
                return lesson("Exporting",
                    "Listen to your recording. From the File menu, choose Export Audio to make a separate playable copy.",
                    "Choose WAV for a full-quality copy or MP3 for a smaller file. Give it a fresh name and check the destination before exporting.")
            }
            guard record && (has("audio", "sound", "voice", "microphone", "mic", "tape", "vinyl", "recording") || has("record in audacity")),
                  !has("screen", "video", "system", "desktop", "internal", "loopback") else { return nil }
            return lesson("Step 1 · Recording",
                "Check your input and make sure everyone agrees to recording. Start with a few seconds of your own voice.",
                "Choose Record on the Transport toolbar, speak a short phrase, then choose Stop.",
                "Play it back to check the sound. Use Save Project from the File menu to keep an editable copy.")
        case .calc:
            guard has("sum", "total", "add up") && !has("conditional", "criteria", "if", "filtered", "colour", "average") else { return nil }
            return lesson("SUM Function · Examples",
                "In a blank practice sheet, put 2 in A1 and 3 in A2. Select the empty cell A3 for the total.",
                "Enter =SUM(A1:A2) and press Return. The colon includes both ends of the range.",
                "You should see 5. Try changing A1 to 4 and check whether the total becomes 7.")
        case .blender:
            guard has("strip", "strips", "video strip", "sequencer"), !has("mesh", "object", "geometry", "hold split") else { return nil }
            if has("split", "cut", "splitting") && !has("move", "moving") {
                return lesson("Split",
                    "In the Video Sequencer, select just the strip you want to divide. Move the playhead to a frame inside it.",
                    "Choose Split from the Strip menu. You can also press K with the pointer over the Sequencer.",
                    "Look for two neighbouring strips. You can now move either piece on its own.")
            }
            guard has("move", "moving", "reposition"), !has("split", "cut") else { return nil }
            return lesson("Move",
                "In the Video Sequencer, drag the middle of a practice strip left or right to change when it plays.",
                "Drag up or down to change channels. Leave space around the strip so you can see where it lands.")
        case .flStudio:
            guard has("step sequencer", "channel rack", "beat", "beats", "drum pattern", "kick pattern"),
                  !has("mixer", "export", "delete", "automation", "piano roll") else { return nil }
            return lesson("Using the Step Sequencer",
                "Choose a practice pattern. If the Channel Rack is hidden, press F6. Find a drum sound with a row of step buttons.",
                "On a 16-step row, turn on steps 1, 5, 9 and 13. Each group of four steps gives you one steady beat.",
                "Listen to the pattern. Try adding a step between two beats and hear how the rhythm changes.")
        case .vsCode:
            let split = has("side by side", "split editor", "split the editor", "split view")
            let palette = has("command palette", "command pallet")
            guard split != palette else { return nil }
            if split {
                return lesson("Side by side editing",
                    "Open a file. Find Split Editor near the top right of the editor and select it.",
                    "Choose a different file in the second pane. Drag the divider to give either side more room.")
            }
            return lesson("Command Palette",
                "On your Mac, press Shift, Command and P together. A search box opens for editor commands.",
                "Type a few letters of the command you want. Read the matching names and shortcuts. Press Escape to leave without running anything.")
        }
    }
}

extension GuideLesson {
    func diagram(at step:Int) -> LearningSession.Diagram? {
        switch guide {
        case .iMovie,.finalCut: return step == 0 ? .timeline : step == 1 ? .trim : nil
        case .flStudio: return step == 0 ? .rack : .kick
        case .blender: return step == 0 ? .timeline : nil
        default: return nil
        }
    }

    func target(at step:Int,app:String,labels:[String]) -> String? {
        guard PublisherGuide.match(app) == guide, steps.indices.contains(step) else { return nil }
        if let dataTargets {
            let visible = labels.filter { (dataTargets[step] ?? []).contains($0) }
            return visible.count == 1 ? visible[0] : nil
        }
        let candidates:[String] = switch guide {
        case .iMovie,.finalCut: step == 0 ? ["Timeline"] : step == 2 ? ["Play"] : []
        case .flStudio: step == 0 ? ["Channel rack"] : step == 1 ? ["Kick"] : ["Play"]
        case .audacity: section == "Exporting" ? [] : step == 1 ? ["Record"] : step == 2 ? ["Play"] : []
        case .vsCode: section == "Side by side editing" && step == 0 ? ["Split Editor"] : []
        default: []
        }
        let visible = labels.filter { candidates.contains($0) }
        return visible.count == 1 ? visible[0] : nil
    }
}

extension GuideLesson {
    /// Never infer permission for network lookup from the foreground application or conversation history.
    static func chapter(for text:String) -> PublisherChapter? {
        guard allowsForeground(in:text), let guide = product(in:text) else { return nil }
        return PublisherChapter.select(guide,question:text)
    }
}

extension PublisherGuide {
    /// The lowercase name a lesson in pack data uses for this guide.
    var dataKey: String {
        switch self {
        case .iMovie: "imovie"
        case .finalCut: "final-cut"
        case .ableton: "ableton"
        case .audacity: "audacity"
        case .calc: "calc"
        case .blender: "blender"
        case .flStudio: "fl-studio"
        case .vsCode: "vs-code"
        }
    }
}
