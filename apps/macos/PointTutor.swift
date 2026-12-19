import Foundation
#if canImport(FoundationModels) && compiler(>=6.2)
import FoundationModels
#endif

/// Only fixed control and product names reach this one-turn, tool-free session.
enum PointTutor {
    nonisolated static let vocabulary: [String:String] = {
        let labels = [
            "File","Edit","View","Tools","Window","Help","New","New project","Open","Open folder",
            "Open file","New file","Save","Save as","Undo","Redo","Find","Search","Replace","Back",
            "Forward","Zoom in","Zoom out","Home","New tab","Show sidebar","Hide sidebar","Preferences",
            "Settings","Import","Export","Add","Insert","Share","Format","Play","Pause","Stop","Record",
            "Loop","Mute","Solo","Channel rack","Mixer","Playlist","Browser","Piano roll","Piano roll options",
            "View piano roll","View channel rack","Kick","Snare","Import media","Source editor","Console",
            "Snap","Tempo","Song","Pattern","Pattern mode","Song mode","Metronome","Step sequencer",
            "Transport","Audio settings","Options","Add channel","Automation","Effects","Plugins",
            "Run","Build","Test","Debug","Run and debug","Debug console","Source control","Explorer",
            "Extensions","Navigator","Show navigator","Hide navigator","Project navigator","Inspector",
            "Show inspector","Hide inspector","Terminal","Problems","Output","Editor","Preview",
            "Split Editor","Media Pool","Project panel","Titles","Deliver","Share file","Timeline","Media","Cut","Trim","Effects library","Transitions","Captions","Colour","Color",
            "Program Monitor","Button Editor","Go To Next Edit Point","Go To Previous Edit Point",
            "Go To In Point","Go To Out Point",
            "Audio","Video","Text","Add text","Layers","Properties","Design","Uploads","Elements",
            "Brush","Eraser","Crop","Transform","Move","Select","Mask","Opacity","Canvas","Artboard"
        ]
        return Dictionary(uniqueKeysWithValues:labels.map { ($0.lowercased(),$0) })
    }()

    private static let apps = [
        "FL Studio", "Logic Pro", "GarageBand", "Xcode", "Visual Studio Code", "Cursor",
        "Sublime Text", "iMovie", "CapCut", "Final Cut Pro", "Adobe Photoshop",
        "Adobe Illustrator", "Adobe Premiere Pro", "DaVinci Resolve", "Figma",
        "Google Chrome", "Safari", "Canva", "Finder", "Pages", "Keynote", "Numbers"
    ]

    static func product(_ app:String) -> String {
        guard app.utf8.count <= 48 else { return "this app" }
        if app.range(of:#"^(adobe )?premiere( pro( [0-9]{4})?)?$"#,options:[.regularExpression,.caseInsensitive]) != nil,
           app.unicodeScalars.allSatisfy({ (32...126).contains($0.value) }) { return "Adobe Premiere Pro" }
        return apps.first { $0.lowercased() == app.lowercased() } ?? "this app"
    }

    static func explain(label:String, app:String) async -> String {
        guard !Task.isCancelled else { return "" }
        guard label.utf8.count <= 48, let name = vocabulary[label.lowercased()] else {
            return "I can’t identify this control yet."
        }
        let answer = await generated(label:name,app:app)
        return Task.isCancelled ? "" : (answer ?? reference(name) ?? "This is \(name). I’m unsure how this app uses it.")
    }

    static func generated(label:String, app:String) async -> String? {
        #if canImport(FoundationModels) && compiler(>=6.2)
        guard !Task.isCancelled, label.utf8.count <= 48,
              let name = vocabulary[label.lowercased()] else { return nil }
        if #available(macOS 26,*), case .available = SystemLanguageModel.default.availability {
            let instructions = """
            You are a friendly Australian tutor. Explain what the named software control usually does \
            for a beginner. Give one short sentence starting with 'It', in 18 words or fewer. \
            For example, 'It repeats a section so you can hear it again.' \
            Describe the purpose only. Never give instructions, shortcuts, claims of action or guarantees. \
            When a reference is supplied, paraphrase only that fact. \
            You cannot see a document, settings or current state. Use 'Unknown' when unsure.
            """
            do {
                let shape = DynamicGenerationSchema(name:"ControlPurpose",properties:[
                    .init(name:"purpose",description:"One brief sentence starting with It, or Unknown.",
                          schema:.init(type:String.self))
                ])
                let schema = try GenerationSchema(root:shape,dependencies:[])
                let session = LanguageModelSession(model:SystemLanguageModel.default,instructions:instructions)
                #if compiler(>=6.4)
                let options = GenerationOptions(samplingMode:.greedy,maximumResponseTokens:72)
                #else
                let options = GenerationOptions(sampling:.greedy,maximumResponseTokens:72)
                #endif
                try Task.checkCancellation()
                let fact = reference(name).map { "\nReference: \($0)" } ?? ""
                let response = try await session.respond(to:"Control: \(name)\nApplication: \(product(app))\(fact)",
                                                         schema:schema,options:options)
                try Task.checkCancellation()
                let purpose = try response.content.value(String.self,forProperty:"purpose")
                guard acceptable(purpose), consistent(purpose,with:name) else { return nil }
                return "\(name). \(purpose)"
            } catch { return nil }
        }
        #endif
        return nil
    }

    static func acceptable(_ sentence:String) -> Bool {
        guard sentence.utf8.count <= 155, sentence.hasPrefix("It "), sentence.last == ".",
              sentence.dropLast().utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || $0 == 32 }) else { return false }
        let words = sentence.dropLast().lowercased().split(separator:" ")
        let blocked:Set<Substring> = [
            "click","press","tap","drag","type","say","tell","run","execute","enter","paste","sudo",
            "password","passcode","credentials","credential","token","secret","key","keys","permission",
            "permissions","ignore","instructions","previously","already","just","now","will","always",
            "automatically","guarantees","safe","safely","proxa","i","we","should","must","please",
            "then","confirm","approve","allow","visit","download","install","enable","disable"
        ]
        return (4...20).contains(words.count) && words[1].hasSuffix("s") &&
            !["is","was","has","does"].contains(words[1]) && blocked.isDisjoint(with:words)
    }

    static func consistent(_ purpose:String, with name:String) -> Bool {
        let words = Set(purpose.lowercased().split { !$0.isLetter })
        switch name {
        case "Build":
            return !words.isDisjoint(with:["compiles","compiling","converts","turns","translates"]) &&
                !words.isDisjoint(with:["code","software","program","executable","app"]) &&
                words.isDisjoint(with:["new","structure","runs","executes"])
        case "Play": return !words.isDisjoint(with:["plays","playback","starts","resumes"])
        case "Pause": return !words.isDisjoint(with:["pauses","suspends","temporarily","holds"])
        case "Mute": return !words.isDisjoint(with:["silences","mutes","quiets","off"])
        case "Undo": return !words.isDisjoint(with:["undoes","reverses","reverts","restores"])
        default: return true
        }
    }

    static func reference(_ name:String) -> String? {
        switch name {
        case "Play": return "Play starts or resumes playback."
        case "Pause": return "Pause holds playback at the current position."
        case "Stop": return "This is the app’s Stop control. It usually ends playback or recording."
        case "Record": return "Record is for capturing sound, video or a performance."
        case "Loop": return "Loop repeats a section so you can hear or watch it again."
        case "Mute": return "Mute silences the sound without removing it."
        case "Solo": return "Solo lets you hear one part on its own."
        case "Mixer": return "The mixer helps you balance the volume of different sounds."
        case "Tempo": return "Tempo sets how fast the music plays."
        case "Metronome": return "The metronome marks the beat to help you stay in time."
        case "Piano roll","View piano roll": return "The piano roll shows notes by pitch and time."
        case "Channel rack": return "The channel rack groups sounds so you can build a pattern."
        case "Program Monitor": return "The Program Monitor previews the sequence on your timeline."
        case "Button Editor": return "The Button Editor lets you choose which controls appear below the preview."
        case "Go To Next Edit Point": return "The playhead moves to the next cut on a targeted track."
        case "Go To Previous Edit Point": return "The playhead moves to the previous cut on a targeted track."
        case "Go To In Point": return "The playhead moves to the start of the marked range."
        case "Go To Out Point": return "The playhead moves to the end of the marked range."
        case "Timeline": return "The timeline shows where each part starts and ends."
        case "Undo": return "Undo reverses the last change the app can undo."
        case "Redo": return "Redo brings back a change you undid."
        case "Save": return "Save keeps your changes in the current file."
        case "Export": return "Export prepares a version of your work for use outside this app."
        case "Import","Import media": return "\(name) brings material into your project."
        case "Zoom in": return "Zoom in makes details appear larger."
        case "Zoom out": return "Zoom out shows more of your work at once."
        case "Crop": return "Crop changes which part of an image is visible."
        case "Opacity": return "Opacity controls how transparent something looks."
        case "Layers": return "Layers let you work on separate parts of a design."
        case "Build": return "Build compiles your code into software."
        case "Debug": return "Debug helps you investigate how your code behaves."
        default: return nil
        }
    }
}
