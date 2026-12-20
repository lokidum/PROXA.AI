import Foundation

func checkEditorTransport() {
    let commands: [(String,EditorTransport)] = [
        ("next edit",.nextEdit), ("previous edit",.previousEdit),
        ("next cut",.nextEdit), ("previous cut",.previousEdit),
        ("next edit point",.nextEdit), ("previous edit point",.previousEdit),
        ("go to the next cut",.nextEdit), ("go to the previous cut",.previousEdit),
        ("go to next edit point",.nextEdit), ("go to previous edit point",.previousEdit),
        ("go to the next edit point",.nextEdit), ("go to the previous edit point",.previousEdit),
        ("go to mark in",.goToIn), ("go to mark out",.goToOut),
        ("go to in point",.goToIn), ("go to out point",.goToOut),
        ("go to the in point",.goToIn), ("go to the out point",.goToOut),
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
                "Proxa cut", "Proxa add edit", "Proxa mark in", "Proxa mark out", "Proxa set in point",
                "Proxa next edit point on any track", "Proxa go to previous selected edit point",
                "Proxa go to the employment", "Proxa go to that point", "Proxa go to point", "Proxa next edit then trim", "Proxa go to in", "Proxa out point", "Proxa next cut and delete",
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
    let navigation: [(String,EditorTransport)] = [
        ("Go To Next Edit Point",.nextEdit), ("Go To Previous Edit Point",.previousEdit),
        ("Go To In Point",.goToIn), ("Go To Out Point",.goToOut)
    ]
    for (label,action) in navigation {
        let labels = [label,label.lowercased(),label.uppercased()]
        check(EditorTransport.allCases.filter { $0.matches(labels:labels,editor:.premiere) } == [action], "unique timeline control")
        for editor in [EditorApp.capcut,.finalCut,.iMovie,.resolve] {
            check(!action.matches(labels:[label],editor:editor), "timeline control belongs to Premiere")
        }
        for unsafe in ["Go To Next Edit","Go To Previous Edit","Go To Next Edit Point on Any Track",
                       "Go To Previous Selected Edit Point","Add Edit","Mark In","Mark Out","Clear In Point",
                       "Ripple Trim Next Edit to Playhead","Next Cut","Go To In","Go To Out",label+"\n",label+"\u{200B}"] {
            check(!action.matches(labels:[unsafe],editor:.premiere), "reject similar or unsafe navigation label")
            check(!action.matches(labels:[label,unsafe],editor:.premiere), "all navigation labels must agree")
        }
    }
    for action in EditorTransport.allCases {
        check(action.isTimelineNavigation == navigation.contains { $0.1 == action }, "timeline actions require dedicated scope")
        for labels in [[], ["Stop"], ["Play","Pause"], ["Play/Pause","Play"], ["Play","Delete"],
                       ["Play\n"], ["Play\u{200B}"], ["Play preview"], ["Play all"], ["Step Forward 5 Frames"],
                       ["Next frame","Previous frame"], ["Pause",""], ["Step Back 1 Frame","Trim"]] {
            check(!action.matches(labels:labels,editor:.premiere), "reject unsafe or contradictory labels")
        }
        check(!action.matches(labels:["Play"],editor:.resolve), "unverified publisher cannot accept transport")
    }
}
