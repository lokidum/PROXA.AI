import Foundation

func checkLearning() {
    check(LearningSession.request("Hey, I wanna learn music, how do I do it?") == "music","spoken learning request")
    check(LearningSession.request("Proxa, teach me to trim a video.") == "to trim a video","addressed lesson")
    check(LearningSession.request("How do I make a beat?") == "make a beat","free question")
    for phrase in ["open Chrome","new tab","search for how do I make music","type teach me piano","stop","teach me as Mia","scroll down","I said I want to learn music"] {
        check(LearningSession.request(phrase) == nil,"do not steal a command or dictation")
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
}
