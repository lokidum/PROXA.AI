func checkPublisherChapters() {
    for (guide,paths) in ChapterIndex.paths {
        check(paths == paths.sorted() && Set(paths).count == paths.count,"reviewable chapter order")
        check(!paths.isEmpty,"at least one chapter per index")
        for path in paths {
            let chapter = PublisherChapter(guide,path:path)
            check(chapter?.valid == true && chapter?.url.host == guide.url.host,"approved chapter path \(path)")
        }
    }
    for path in ["https://evil.test/noise_reduction.html","../noise_reduction.html","/noise_reduction.html",
                 "bad%2fpath.html","noise_reduction.html#data","evil@host:443.html","a/../b.html","bad\\path.html",
                 "noise_reduction.html?q=secret","è.html","..html","a//b.html","x.html\n","invalid..html"] {
        for guide in [PublisherGuide.blender,.audacity,.ableton] {
            check(PublisherChapter.address(guide,path:path) == nil,"invalid chapter \(path)")
        }
    }
    check(PublisherChapter(.audacity,path:"not_in_the_index.html") == nil,"valid syntax does not authorise a route")
    check(PublisherChapter(.iMovie,path:"noise_reduction.html") == nil,"reject cross-product chapter")
    let examples = [
        ("How do I remove background noise in Audacity?","noise_reduction.html"),
        ("What is noise reduction in Audacity?","noise_reduction.html"),
        ("How do I use reverb in Audacity?","reverb.html"),
        ("What is automation in Ableton Live 12?","automation/"),
        ("What is stem separation in Ableton Live 12?","stem-separation/"),
        ("How do I use the mixer in Ableton?","the-mixer/"),
        ("What are keyframes in Blender 5.0?","animation/keyframes/introduction.html")
    ]
    for (question,path) in examples {
        check(GuideLesson.chapter(for:question)?.path == path,"choose chapter \(question)")
    }
    for question in ["How do I add a camera in Blender?", "How do I add a cube in Blender?",
        "What is noise reduction in Audacity? Don’t go online", "What is SUM in LibreOffice Calc offline?",
        "What is noise reduction?","How do I use automation in Ableton 11?",
        "How do I use reverb in Audacity or Blender?","What is reverb and compressor in Audacity?",
        "What is the manual for Audacity?","What are keyframes in Blender 4.1?",
        "Compare Audacity and Ableton Live 12","What is reverb in Audacity https://example.org",
        "What is reverb in Audacity and GarageBand?","What is my favourite colour in Blender?"] {
        check(GuideLesson.chapter(for:question) == nil,"no network route \(question)")
    }
    let chapter = PublisherChapter(.blender,path:"animation/keyframes/introduction.html")!
    check(chapter.tutorQuestion("What are keyframes in Blender 5.0?") == "What are keyframes?","only remove verified product suffix")
    for original in ["What are keyframes in Blender 4.1?", "What are keyframes in Blender 5.0 with tracking?"] {
        check(chapter.tutorQuestion(original) == original,"preserve version and task qualifiers")
    }
    check(GuideLesson.chapter(for:"How do I use the minimap in VS Code?")?.guide == .vsCode,"retain original guide")
    let contexts = [
        ("bevel", "bevel selected edges", "modeling/meshes/editing/edge/bevel.html", "bevel modifier", "modeling/modifiers/generate/bevel.html"),
        ("subdivide", "subdivide a bone", "animation/armatures/bones/editing/subdivide.html", "subdivide selected edges", "modeling/meshes/editing/edge/subdivide.html"),
        ("shrinkwrap", "shrinkwrap constraint", "animation/constraints/relationship/shrinkwrap.html", "shrinkwrap modifier", "modeling/modifiers/deform/shrinkwrap.html"),
        ("mask", "mask strip", "video_editing/edit/montage/strips/mask.html", "mask modifier", "modeling/modifiers/generate/mask.html")
    ]
    for (topic, first, a, second, b) in contexts {
        let question = "What is " + topic + " in Blender?"
        let choices = PublisherChapter.candidates(.blender,question:question)
        check(Set(choices.compactMap(\.path)) == [a,b], "distinct relevant alternatives for " + topic)
        check(Set(choices.map(\.choiceLabel)).count == 2, "speakable choices for " + topic)
        check(PublisherChapter.select(.blender,question:question) == nil, "never resolve a tie automatically")
        for (task, path) in [(first,a),(second,b)] {
            check(GuideLesson.chapter(for:"How do I use " + task + " in Blender 5.0?")?.path == path, "context for " + task)
        }
    }
    for phrase in ["How do I use a cube?", "How do I use a camera?", "What is a float curve?",
                   "What is a transform gizmo?", "What is selecting?", "What is the bevel modifier offline?",
                   "How does the mask modifier work without online lookup?"] {
        check(PublisherChapter.candidates(.blender,question:phrase).isEmpty, "decline unsafe or unsupported context " + phrase)
    }
    check(GuideLesson.chapter(for:"What is the cube in Blender geometry nodes?")?.path ==
          "modeling/geometry_nodes/mesh/primitives/cube.html", "geometry context")
    check(GuideLesson.chapter(for:"What is the Bevel shader node in Blender?")?.path ==
          "render/shader_nodes/input/bevel.html", "shader context")
    check(PublisherChapter.candidates(.blender,question:"Use the bevel in shader nodes and geometry nodes").isEmpty,
          "conflicting node contexts")
}
