func checkGuideLessons() {
    let examples: [(PublisherGuide, String, String)] = [
        (.iMovie, "iMovie", "How do I trim a clip?"),
        (.finalCut, "Final Cut Pro", "Show me a ripple edit"),
        (.ableton, "Ableton Live 12", "Record a clip in Session View"),
        (.audacity, "Audacity", "How can I record my voice?"),
        (.calc, "LibreOffice Calc", "Help me sum a range"),
        (.blender, "Blender 5.0", "How do I split a strip?"),
        (.flStudio, "FL Studio", "Show me the Channel Rack"),
        (.vsCode, "Visual Studio Code", "Where is the command palette?")
    ]
    for (product, name, question) in examples {
        let explicit = GuideLesson.match(question + " in " + name, app: "Finder")
        let foreground = GuideLesson.match(question, app: name)
        check(explicit?.guide == product && foreground?.guide == product, "explicit and foreground lesson for " + name)
        check(explicit?.steps == foreground?.steps && (2...3).contains(explicit?.steps.count ?? 0), "short original steps")
        check(GuideLesson.product(in: "Official guide for " + name) == product, "named publisher")
        check(GuideLesson.match("What is this?", app: name) == nil, "no task evidence")
    }
    for (question, app) in [
        ("Trim a clip in Final Cut and iMovie", "Finder"), ("How do I split a strip in Blender 4.1?", "Blender"),
        ("How do I split a strip?", "Blender 4.1"), ("How do I record a clip in Ableton Live 11?", "Ableton Live 12"),
        ("How do I trim a clip in another editor?", "iMovie"), ("Split a mesh in Blender", "Blender"),
        ("Use SUM in Excel", "LibreOffice Calc"), ("How do I record a clip?", "Finder"),
        ("How do I open a folder in VS Code?", "Code"), ("Show me the FL Studio mixer", "FL Studio"),
        ("How do I record the screen in Audacity?", "Audacity"), ("Type trim a clip in iMovie", "Finder"),
        ("How do I add music in iMovie?", "iMovie"), ("How can I record in Arrangement View?", "Ableton Live 12"),
        ("How do I split a strip in Blender version 4?", "Blender"), ("How do I record a clip in Ableton Live eleven?", "Finder")
    ] { check(GuideLesson.match(question,app:app) == nil, "decline ambiguous or unrelated lesson " + question) }
    check(GuideLesson.match("Export audio as WAV in Audacity", app:"Finder")?.guide == .audacity, "audio export")
    check(GuideLesson.match("How do I move strips in Blender?", app:"Finder")?.section == "Move", "strip movement")
    check(GuideLesson.match("Show me side by side editing", app:"Code")?.guide == .vsCode, "VS Code front app alias")
    check(GuideLesson.allowsForeground(in:"How do I animate a shape?"), "unnamed foreground question")
    for phrase in ["Blender 4.1", "Ableton Live 11", "Blender 5.0 or Blender 4.1", "iMovie and Final Cut", "SUM in Excel"] {
        check(!GuideLesson.allowsForeground(in:phrase), "refuse foreground fallback for " + phrase)
    }
    check(GuideLesson.product(in:"Teach me to code") == nil, "generic code is not a product")
}
