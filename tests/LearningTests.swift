import Foundation

func checkLearning() {
    check(EditorApp.request("Edit a video") == .choose, "choose installed editor")
    check(EditorApp.request("Open Cap Cut") == .open(.capcut), "spoken CapCut")
    check(EditorApp.request("Edit in Da Vinci Resolve") == .open(.resolve), "spoken Resolve")
    check(EditorApp.request("Launch Adobe Premiere") == .open(.premiere), "spoken Premiere")
    check(EditorApp.request("Open Final Cut") == .open(.finalCut), "spoken Final Cut")
    check(EditorApp.request("Open i Movie") == .open(.iMovie), "spoken iMovie")
    for command in ["teach me to edit in Premiere", "type open CapCut", "stop", "open Premiere then export",
                    "open Adobe Premiere Pro 2024", "edit in /Applications/CapCut", "open CapCut.app"] {
        check(EditorApp.request(command) == nil, "avoid unintended launch")
    }
    check(EditorApp.premiere.matches(bundle:"com.adobe.PremierePro.27"),"versioned Adobe identity")
    check(!EditorApp.premiere.matches(bundle:"com.adobe.PremierePro.27.helper"),"exclude Adobe helpers")
    check(!EditorApp.iMovie.matches(bundle:"com.apple.iMovieApp.fake"),"exclude bundle suffix")
    for (editor,label) in [("CapCut","Import"), ("Adobe Premiere Pro 2027","Project panel"),
                           ("DaVinci Resolve","Media Pool"), ("Final Cut Pro","Import media"), ("iMovie","Import")] {
        var editing = LearningSession()
        editing.respond("How do I trim a clip in " + editor,app:editor,labels:[label])
        check(editing.target == label && editing.diagram == .clip,"editor import anchor")
        editing.respond("repeat",app:editor,labels:[label,label])
        check(editing.target == nil,"no duplicate editor anchors")
        editing.respond("next",app:"Finder",labels:["Timeline"])
        check(editing.target == nil && editing.diagram == .timeline,"no target outside editor")
        editing.respond("repeat",app:editor,labels:["Timeline"])
        check(editing.target == "Timeline","resume in the named editor")
        editing.respond("next",app:editor,labels:["Trim"])
        check(editing.target == "Trim" && editing.diagram == .trim,"editor trim anchor")
    }
    check(LearningSession.request("Hey, I wanna learn music, how do I do it?") == "music","spoken learning request")
    check(LearningSession.request("Proxa, teach me to trim a video.") == "to trim a video","addressed lesson")
    check(LearningSession.request("How do I make a beat?") == "make a beat","free question")
    for prefix in ["How to", "Steps to", "Walk me through how to", "What are the steps to"] {
        let phrase = prefix + " align clips?"
        check(LearningSession.request(phrase) == "align clips" && LearningSession.isQuestion(phrase),
              "enter a procedure from Drive: " + prefix)
        let addressed = "Hey, Proxa, please " + phrase
        check(LearningSession.request(addressed) == "align clips", "spoken procedure after wake phrase")
        var procedure = LearningSession()
        procedure.respond(addressed, app:"Practice", labels:[])
        check(procedure.goal == "align clips" && procedure.needsModel && procedure.target == nil,
              "forward an unfamiliar task to guide lookup")
        procedure.respond(prefix + " move tracks", app:"Practice", labels:[])
        check(procedure.goal == "align clips" && procedure.prompt.contains("move tracks"),
              "keep the original lesson during a procedural follow-up")
    }
    for (phrase, task) in [("Could you please teach me how to line up my clips?", "line up my clips"),
                           ("Could you show me how to align clips?", "align clips"),
                           ("Help me align clips", "align clips"),
                           ("Proxa, can you please help me align clips?", "align clips"),
                           ("Would you show me how to align clips please?", "align clips")] {
        check(LearningSession.request(phrase) == task && LearningSession.isQuestion(phrase),
              "polite task question enters Drive and Learn")
        var lesson = LearningSession()
        lesson.respond(phrase, app:"Practice", labels:[])
        check(lesson.goal == task && lesson.needsModel, "keep the spoken task and its qualifiers")
    }
    check(LearningSession.request("Help me learn music") == "music", "keep existing learning starter")
    for phrase in ["align clips", "could you align clips", "please open Chrome", "help me", "help me please",
                   "teach me how to line up as Align", "type help me align clips", "search for help me align clips",
                   "how to", "steps to", "walk me through how to", "search for how to align clips",
                   "type steps to align clips", "teach me steps to align clips as align",
                   "teach how to align clips as align", "I said walk me through how to align clips"] {
        check(LearningSession.request(phrase) == nil && !LearningSession.isQuestion(phrase),
              "require an anchored lesson with a task")
    }
    for phrase in ["open Chrome","new tab","search for how do I make music","type teach me piano","stop","teach me as Mia","scroll down","I said I want to learn music"] {
        check(LearningSession.request(phrase) == nil,"do not steal a command or dictation")
    }
    for request in ["Teach me to navigate cuts in Premiere Pro", "Jump between cuts in Premiere Pro",
                    "How do I move between edit points in Adobe Premiere Pro 2027?",
                    "Show me how to navigate between cuts using Premiere"] {
        var cuts = LearningSession()
        cuts.respond(request,app:"Finder",labels:["Program Monitor"])
        check(!cuts.needsModel && cuts.prompt.contains("Program Monitor") && cuts.target == nil &&
              cuts.diagram == .timeline,"teach Premiere navigation without pointing into Finder")
        cuts.respond("repeat",app:"Adobe Premiere Pro 2027",labels:["Program Monitor","Program Monitor"])
        check(cuts.target == nil,"duplicate monitor is ambiguous")
        cuts.respond("repeat",app:"Premiere Pro",labels:["Source Monitor","PROGRAM MONITOR"])
        check(cuts.target == "PROGRAM MONITOR","preserve visible monitor label")
        cuts.respond("next",app:"Premiere Pro",labels:["+","Button Editor"])
        check(cuts.target == "Button Editor" && cuts.prompt.contains("Go To Next Edit Point") &&
              cuts.prompt.contains("Go To Previous Edit Point") && cuts.diagram == nil,"explain hidden navigation buttons")
        cuts.respond("repeat",app:"CapCut",labels:["Button Editor"])
        check(cuts.target == nil,"clear old button target on editor change")
        cuts.respond("next",app:"Premiere Pro",labels:["Go To Next Edit","Go To Next Edit Point","Trim"])
        check(cuts.target == "Go To Next Edit Point" && cuts.prompt.contains("Self Drive") &&
              cuts.prompt.contains("tracks") && cuts.diagram == nil,"teach targeted navigation without a trim diagram")
        cuts.respond("repeat",app:"Premiere Pro",labels:["Go To Next Edit Point","Go To Next Edit Point"])
        check(cuts.target == nil && cuts.heading.contains("Step 3 of 3"),"no guess when edit buttons repeat")
        cuts.respond("back",app:"Premiere Pro",labels:["+"])
        check(cuts.target == nil && cuts.heading.contains("Step 2"),"a plus sign alone is ambiguous")
    }
    var cuts = LearningSession()
    cuts.respond("Teach me Premiere Pro",app:"Finder",labels:[])
    cuts.respond("Navigate cuts",app:"Premiere Pro",labels:["Program Monitor"])
    check(cuts.target == "Program Monitor","retain Premiere context after clarification")
    for other in ["Xcode","iMovie","CapCut"] {
        cuts.respond("Teach me Premiere Pro",app:"Premiere Pro",labels:[])
        cuts.respond("Navigate cuts in " + other,app:"Premiere Pro",labels:["Program Monitor"])
        check(cuts.needsModel && cuts.target == nil,"explicit follow-up overrides an earlier editor")
    }
    for task in ["Jump between cuts in iMovie","Navigate edit points in CapCut","Trim cuts in Premiere Pro",
                 "Navigate cuts in Final Cut Pro","Jump between cuts in Premiere Pro then export"] {
        var separate = LearningSession()
        separate.respond(task,app:"Premiere Pro",labels:["Program Monitor"])
        check(separate.needsModel && separate.target == nil && separate.diagram == nil,"do not hijack a different editor or task")
    }
    check(LearningSession.request("Teach me to navigate cuts in Premiere Pro") != nil,"spoken lesson entry")
    for name in ["Premiere","Adobe Premiere","Adobe Premiere Pro 2027"] {
        var active = LearningSession()
        active.respond("How do I jump between cuts?",app:name,labels:["Program Monitor"])
        check(active.target == "Program Monitor" && !active.needsModel,"frontmost Premiere supplies missing app context")
    }
    var starter = LearningSession()
    starter.respond("I wanna learn music in FL Studio",app:"FL Studio",labels:["Piano roll"])
    check(starter.prompt.contains("beat or a melody") && starter.target == nil,"clarify before pointing")
    starter.respond("I don’t know",app:"FL Studio",labels:["Channel rack"])
    check(starter.target == "Channel rack","suggest a first exercise")
    var lesson = LearningSession()
    check(lesson.goal.isEmpty && lesson.prompt.contains("learn"),"ask the goal first")
    lesson.respond("music",app:"Finder",labels:[])
    check(lesson.prompt.contains("make") && lesson.target == nil,"clarify music")
    lesson.respond("a melody",app:"FL Studio",labels:["Channel Rack"])
    check(lesson.target == "Channel Rack" && lesson.prompt.contains("Channel rack"),"visible label keeps original case")
    lesson.respond("next",app:"FL Studio",labels:["Piano roll"])
    check(lesson.target == "Piano roll","melody step")
    let detailed = lesson.prompt
    lesson.respond("repeat",app:"FL Studio",labels:["Piano roll","Piano roll"])
    check(lesson.prompt == detailed && lesson.target == nil,"repeat, no ambiguous target")
    lesson.respond("simpler",app:"FL Studio",labels:[])
    check(lesson.prompt.count < detailed.count && lesson.target == nil,"simplify and clear stale target")
    lesson.respond("",app:"Finder",labels:["Piano roll"])
    check(lesson.heading.contains("Step 2") && lesson.target == nil,"app refresh preserves position")
    lesson.respond("back",app:"FL Studio",labels:[])
    check(lesson.heading.contains("Step 1"),"previous step")
    lesson.respond("where was I?",app:"FL Studio",labels:[])
    check(lesson.prompt.contains("melody"),"recap goal")
    lesson.respond("new goal",app:"Finder",labels:[])
    check(lesson.goal.isEmpty && lesson.target == nil,"clear lesson")
    lesson.respond("suggest something",app:"Xcode",labels:["New File"])
    check(lesson.target == "New File" && !lesson.needsModel,"IDE suggestion")
    lesson.respond("teach me to trim a video",app:"iMovie",labels:[])
    lesson.respond("next",app:"iMovie",labels:["Timeline"])
    check(lesson.target == "Timeline","video lesson")
    lesson.respond("teach me astronomy",app:"Finder",labels:["Star"])
    check(lesson.goal == "astronomy" && lesson.needsModel && lesson.target == nil,"arbitrary topic")
    lesson.respond("Why does the Moon look different?",app:"Finder",labels:[])
    check(lesson.prompt.contains("Moon") && lesson.needsModel,"free response available to local tutor")
    check(lesson.diagram == nil,"no made-up diagram for an unknown topic")
    for (goal,app,expected) in [
        ("Make a beat","FL Studio",[LearningSession.Diagram.rack,.kick,.snare]),
        ("Make a beat","Finder",[.pulse,.taps,.claps]),
        ("Play a melody","FL Studio",[.rack,.pianoRoll,.returnNote]),
        ("Hum a melody","Finder",[.firstNote,.higherNote,.returnNote]),
        ("Trim video","iMovie",[.clip,.timeline,.trim]),
        ("Write code","Xcode",[.file,.editor,.output])
    ] {
        var sample = LearningSession()
        for (step,diagram) in expected.enumerated() {
            sample.respond(step == 0 ? goal : "next",app:app,labels:[])
            check(sample.diagram == diagram && !diagram.description.isEmpty,"accessible diagram for step")
        }
        sample.respond("Explain more",app:app,labels:[])
        check(sample.diagram == nil,"do not imply an unrelated answer has a diagram")
        sample.respond("draw a diagram",app:app,labels:[])
        check(sample.diagram == expected.last && !sample.needsModel,"restore diagram without advancing")
        sample.respond("show me",app:app,labels:[])
        check(sample.diagram == expected.last,"show the current example again")
    }
    for question in ["Why does the Moon change shape?", "What is a QR code?", "How does a motor work?",
                     "Can you explain video captions?", "What’s a beat in poetry?", "How do I beat procrastination?"] {
        check(LearningSession.request(question) != nil && LearningSession.isQuestion(question),"recognise direct learning question")
    }
    for command in ["what time is it","what is the time","what’s the time","what app","what is the current app",
                    "show dictionary","teach me as Mia","teach chrome as Chrome","open Music",
                    "search for why does the moon change shape","type what is a QR code","find how does this work"] {
        check(LearningSession.request(command) == nil,"reserved Drive commands stay outside learning")
    }
    for goal in ["beat procrastination","tune my bicycle","bicycle tune","python habitat","QR code",
                 "add captions to a video","make a music video","write Python tests","coding a game",
                 "edit video captions in iMovie","why is the beat uneven","learn about a song","music theory",
                 "create a song in an unfamiliar app","write a book","how does a piano work"] {
        var open = LearningSession()
        open.respond(goal,app:"FL Studio",labels:["Channel rack","Piano roll","Timeline","New File"])
        check(open.needsModel && open.diagram == nil && open.target == nil,"model handles unrecognised exercise " + goal)
    }
    var conversation = LearningSession()
    conversation.respond("I want to learn music",app:"FL Studio",labels:[])
    conversation.respond("What is a melody?",app:"FL Studio",labels:["Piano roll"])
    check(conversation.goal == "music" && conversation.needsModel && conversation.prompt.contains("melody"),"clarification follow-up")
    conversation.respond("a simple melody",app:"FL Studio",labels:["Channel rack"])
    check(conversation.diagram == .rack && conversation.target == "Channel rack","return to music choice")
    let goal = conversation.goal
    for question in ["Why?", "What is pitch?", "How does this work?", "Can you explain that?", "Explain more"] {
        conversation.respond(question,app:"FL Studio",labels:["Channel rack"])
        check(conversation.goal == goal && conversation.needsModel && conversation.target == nil && conversation.diagram == nil,"keep follow-up on topic")
    }
    conversation.respond("next",app:"FL Studio",labels:["Piano roll"])
    check(conversation.diagram == .pianoRoll,"resume original exercise after question")
    conversation.respond("teach me video editing",app:"iMovie",labels:[])
    conversation.respond("Add captions",app:"iMovie",labels:["Import"])
    check(conversation.needsModel && conversation.diagram == nil,"clarification must not force video trimming")
    conversation.respond("suggest something",app:"Xcode",labels:["New File"])
    check(conversation.needsModel && conversation.goal.contains("captions"),"keep open topic when suggesting a step")
    conversation.respond("How do I start?",app:"Finder",labels:[])
    check(conversation.goal.contains("captions"),"preserve open goal")
    for phrase in ["Draw a diagram of how pedals drive a bike wheel","Illustrate gravity","Visualise a plant growing","Show me a diagram of the water cycle"] {
        check(LearningSession.request(phrase) != nil,"direct diagram request")
        var visual = LearningSession()
        visual.respond(phrase,app:"Finder",labels:[])
        check(visual.needsModel && visual.diagram == nil,"direct diagram goes to tutor")
    }
    var pitch = LearningSession()
    for turn in ["make a beat","What is frequency?","draw a diagram"] {
        pitch.respond(turn,app:"Finder",labels:[])
    }
    check(pitch.needsModel && pitch.prompt.contains("frequency"),"illustrate the conceptual follow-up")
    check(Command.parse("what is the current app") == .front && Command.parse("what is the time") == .time,"reserved questions have handlers")
    var trim = LearningSession()
    trim.respond("How do I trim a video in iMovie?",app:"iMovie",labels:["Import"])
    check(trim.diagram == .clip && !trim.needsModel,"precise trimming exercise")
}
