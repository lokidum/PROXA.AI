import Foundation

func checkEditorTransport() {
    let commands: [(String,EditorTransport)] = [
        ("play preview",.play), ("pause preview",.pause), ("toggle playback",.toggle),
        ("next frame",.nextFrame), ("previous frame",.previousFrame),
        ("play the preview",.play), ("pause the preview",.pause),
        ("step forward 1 frame",.nextFrame), ("step back one frame",.previousFrame)
    ]
    for (text,expected) in commands {
        for prefix in ["Proxa", "Proxa,", "proxy", "Proxes.", "Peroxa:"] {
            let raw = "  " + prefix + "   " + text.uppercased() + "! "
            check(EditorTransport.parse(raw) == expected, "addressed playback command")
            check(!VoiceSession.interrupts(raw,driveInput:true), "playback command does not consume Stop")
        }
        for prefix in ["", "Draft ", "Proxa, make a note ", "Proxa teach me to ", "Proxa\n", "Proxa\t", "Proxa,\u{200b} "] {
            check(EditorTransport.parse(prefix + text) == nil, "no implied playback authorisation")
        }
        for suffix in [" and play preview", " then send", " Proxa stop", "\n", "\u{202E}", "!!"] {
            check(EditorTransport.parse("Proxa " + text + suffix) == nil, "reject compound or malformed playback")
        }
    }
    for raw in ["Proxa play the timeline", "Proxa pause timeline", "Stop", "Proxa stop", "Proxa pause", "Proxa play", "Proxa play/pause", "Proxa toggle",
                "Proxa next", "Proxa step forward 10 frames", "Proxa stop preview", "Proxa play preview now",
                "Proxa click Play", "Proxa! next frame", "Proxa ..next frame", "Proxa " + String(repeating:" ",count:90) + "next frame"] {
        check(EditorTransport.parse(raw) == nil, "reserve Stop and reject unclear editor commands")
    }
    check(VoiceSession.interrupts("Proxa stop",driveInput:true), "wake Stop remains an emergency")
    for (bundle,editor) in [("com.lemon.lvoverseas",EditorApp.capcut), ("com.adobe.PremierePro.27",.premiere),
                            ("com.apple.FinalCut",.finalCut), ("com.apple.iMovieApp",.iMovie)] {
        check(EditorTransport.editor(bundle:bundle) == editor, "classify supported editor")
        check(EditorTransport.editor(bundle:bundle + ".helper") == nil, "reject editor helper")
        for (label,action) in [("Play", EditorTransport.play), ("Pause",.pause), ("Play/Pause",.toggle),
                               ("Next frame",.nextFrame), ("Previous frame",.previousFrame)] {
            let matches = EditorTransport.allCases.filter { $0.matches(labels:[label,label.lowercased()],editor:editor) }
            check(matches == [action], "unique transport intent")
        }
    }
    for bundle in ["com.blackmagic-design.davinciresolve", "com.blackmagic-design.davinciresolvestudio",
                   "com.adobe.PremierePro.27\n", "com.apple.Safari", "com.lemon.lvoverseas.fake", ""] {
        check(EditorTransport.editor(bundle:bundle) == nil, "exclude unpinned and unrelated apps")
    }
    for (label,action) in [("Play-Stop Toggle",EditorTransport.toggle), ("Step Forward 1 Frame",.nextFrame),
                           ("Step Back 1 Frame",.previousFrame)] {
        check(EditorTransport.allCases.filter { $0.matches(labels:[label],editor:.premiere) } == [action], "Premiere control is unambiguous")
        check(!action.matches(labels:[label],editor:.capcut), "Premiere labels are scoped")
    }
    for action in EditorTransport.allCases {
        for labels in [[], ["Stop"], ["Play","Pause"], ["Play/Pause","Play"], ["Play","Delete"],
                       ["Play\n"], ["Play\u{200B}"], ["Play preview"], ["Play all"], ["Step Forward 5 Frames"],
                       ["Next frame","Previous frame"], ["Pause",""], ["Step Back 1 Frame","Trim"]] {
            check(!action.matches(labels:labels,editor:.premiere), "reject unsafe or contradictory labels")
        }
        check(!action.matches(labels:["Play"],editor:.resolve), "unverified publisher cannot accept transport")
    }
}
