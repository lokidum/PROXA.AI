import Foundation

@main struct GuideResearchCheck {
    @MainActor static func main() async throws {
        let research = GuideResearch()
        precondition(GuideResearch.localQuestion("How do I edit in Studio?",app:"Studio") == "how do i edit")
        for phrase in ["How do I edit in Studio 3?", "What is Studio?", "How do I edit in Other Studio?"] {
            precondition(GuideResearch.localQuestion(phrase,app:"Studio") == phrase)
        }
        let doc = LessonReference(pages:["Magnetic timeline\nDrag the clip to the magnetic timeline to align its start."],pdf:false)!
        let question = "How do I use the magnetic timeline?"
        let url = URL(fileURLWithPath:"/Applications/Example.app")
        precondition(doc.supportingPassages("How do I open a document?").isEmpty)
        precondition(doc.supportingPassages("Why is the timeline red?").isEmpty)
        precondition(doc.supportingPassages(question).first?.text.contains("Drag") == true)
        let bundled = await research.evidence(question:question,appURL:url,publisher:nil,authorised:{ false },current:{ true },
            local:{ _ in .init(documents:[(doc,"Application guide")],incomplete:false) },download:{ _ in fatalError("Unexpected network") })
        precondition(bundled?.sources.first == "Application guide")
        func localCheck(_ question:String,_ texts:[String],partial:Bool = false) async -> GuideResearch.Evidence? {
            let docs = texts.enumerated().map { (LessonReference(pages:[$0.element],pdf:false)!, "Guide \($0.offset).md") }
            return await research.evidence(question:question,appURL:url,publisher:PublisherChapter(.blender),authorised:{ true },current:{ true },
                local:{ _ in .init(documents:docs,incomplete:partial) },download:{ _ in fatalError("Unexpected network fallback") })
        }
        let how = "How do I align clips?"
        let align = "Align clips\n1. Select the clips.\n2. Choose Align."
        let sequence = await localCheck(how,["Unrelated",align])
        precondition(sequence?.ordered == true && sequence?.sources == ["Guide 1.md","Guide 1.md"])
        precondition(sequence?.passages.map(\.text) == ["1. Select the clips.","2. Choose Align."])
        let duplicate = await localCheck(how,[align,align])
        precondition(duplicate?.issue == .alternatives && duplicate?.ordered == false)
        let unsafe = align + "\n3. Choose Delete."
        for docs in [[unsafe],[align,unsafe],[unsafe,align]] {
            let rejection = await localCheck(how,docs)
            precondition(rejection?.issue == .rejected && rejection?.passages.isEmpty == true)
        }
        let unfinished = await localCheck(how,[align],partial:true)
        precondition(unfinished?.issue == .incomplete && unfinished?.ordered == false)
        let remote = await research.evidence(question:how,appURL:nil,publisher:PublisherChapter(.iMovie),
            authorised:{ true },current:{ true },download:{ _ in LessonReference(pages:[align],pdf:false)! })
        precondition(remote?.ordered == true && remote?.publisher == true && remote?.sources.count == 2)
        research.clear()
        print("Ordered app and publisher steps, duplicate manuals and incomplete sources passed")
        let lineUp = "Show me how to line up my clips in Practice Studio"
        let group = "Group clips\n1. Select the clips.\n2. Choose Group."
        let noAI:TaskMatcher.Select = { _,_ in fatalError("Unexpected semantic match") }
        func semantic(_ question:String,_ texts:[String],_ selector:@escaping TaskMatcher.Select) async -> GuideResearch.Evidence? {
            let docs = texts.enumerated().map { (LessonReference(pages:[$0.element],pdf:false)!, "Help \($0.offset)") }
            return await research.evidence(question:question,appURL:url,appName:"Practice Studio",publisher:nil,
                authorised:{false},current:{true},select:selector,
                local:{ _ in .init(documents:docs,incomplete:false) },download:{_ in fatalError("Unexpected network")})
        }
        let exact = await semantic(how,[align],noAI)
        precondition(exact?.ordered == true)
        let matched = await semantic(lineUp,[group,align]) { task,titles in
            precondition(task == "line up clips" && titles == ["group clips","align clips"])
            return 2
        }
        precondition(matched?.sources == ["Help 1","Help 1"] && matched?.passages == sequence?.passages)
        for id in [Int.min,-1,0,2,Int.max] {
            let invalid = await semantic(lineUp,[align]) { _,_ in id }
            precondition(invalid?.issue == .uncertain && invalid?.passages.isEmpty == true)
        }
        let wrong = await semantic("How do I line up shapes?",[align],noAI)
        precondition(wrong == nil)
        let repeated = await semantic(lineUp,[align,align],noAI)
        precondition(repeated?.issue == .alternatives)
        let bad = await semantic(lineUp,[align,unsafe],noAI)
        precondition(bad?.issue == .rejected)
        let late = await semantic(lineUp,[align]) { _,_ in await research.clear(); return 1 }
        precondition(late == nil)
        precondition(TaskMatcher.compatible("put clips into group",with:"group clips"))
        precondition(!TaskMatcher.compatible("put selected clips into group",with:"group clips"))
        let wrongAction = await semantic(lineUp,[group,align]) { _,_ in 1 }
        precondition(wrongAction?.issue == .uncertain)
        for scope in ["muted clips","clips in Another Editor","clips on the timeline","clips in reverse"] {
            let drift = await semantic("How do I line up " + scope + "?",[align]) { _,_ in 1 }
            precondition(drift?.issue == .uncertain && drift?.passages.isEmpty == true)
        }
        let constrained = await semantic("How do I line up clips vertically?",[align]) { _,_ in 1 }
        precondition(constrained?.issue == .uncertain)
        precondition(!TaskMatcher.compatible("turn off grid",with:"enable grid"))
        precondition(!TaskMatcher.compatible("make captions bigger",with:"shrink captions"))
        precondition(!TaskMatcher.compatible("help with clips",with:"align clips"))
        print("Local heading IDs, literal sources, scope, abstention, competing guides and stale AI results passed")
        let chapter = PublisherChapter(.iMovie)
        let online = await research.evidence(question:"How do I line up my clips in iMovie?",appURL:nil,
            publisher:chapter,authorised:{true},current:{true},select:{ _,_ in 1 },
            download:{ _ in LessonReference(pages:[align],pdf:false)! })
        precondition(online?.publisher == true && online?.ordered == true && online?.sources.first == chapter.url.absoluteString)
        var consent = true
        let withdrawn = await research.evidence(question:"How do I line up clips?",appURL:nil,publisher:chapter,
            authorised:{consent},current:{true},select:{ _,_ in await MainActor.run { consent = false }; return 1 },
            download:{_ in fatalError("Unexpected repeat download")})
        precondition(withdrawn == nil)
        research.clear()
        precondition(!TaskMatcher.compatible("make captions louder",with:"make captions quieter"))
        let aliasResult = await research.evidence(question:"How do I line up clips in Blender?",appURL:nil,
            publisher:PublisherChapter(.blender),authorised:{true},current:{true},select:{ task,_ in
                precondition(task == "line up clips")
                return 1
            },download:{ _ in LessonReference(publisherText:align,names:["blender 5 0","blender"])! })
        precondition(aliasResult?.publisher == true && aliasResult?.ordered == true)
        research.clear()
        let rotation = "Rotate clips\n1. Select the clips.\n2. Choose Rotate."
        let fallback = await research.evidence(question:"How do I rotate clips?",appURL:url,
            publisher:chapter,authorised:{true},current:{true},select:noAI,
            local:{_ in .init(documents:[(LessonReference(pages:[group],pdf:false)!,"Other")],incomplete:false)},
            download:{ _ in LessonReference(pages:[rotation],pdf:false)! })
        precondition(fallback?.publisher == true && fallback?.ordered == true)
        research.clear()
        let fifth = await localCheck("What is the rhythm tempo?",[
            "The rhythm tempo is 120 beats per minute.",
            "The rhythm tempo is shown on screen.",
            "The rhythm tempo is adjustable from the editor.",
            "The rhythm tempo is part of a project.",
            "The rhythm tempo is 90 beats per minute."])
        precondition(fifth?.issue == .conflict && fifth?.sources == ["Guide 0.md","Guide 4.md"])
        precondition(fifth?.excerpts.contains("90 beats") == true && fifth?.excerpts.contains("120 beats") == true)
        let negative = await localCheck("How do I enable magnetic snapping?",["Enable magnetic snapping before editing.","Do not enable magnetic snapping before editing."])
        precondition(negative?.issue == .conflict)
        let keys = await localCheck("How do I use the rhythm grid?",["Press Command G for the rhythm grid.","Press Command R for the rhythm grid."])
        precondition(keys?.issue == .conflict)
        for (question,left,right) in [
            ("What is the recording gain?","The recording gain is −6 dB.","The recording gain is +6 dB."),
            ("How do I enable magnetic snapping?","You can enable magnetic snapping.","You cannot enable magnetic snapping."),
            ("How do I enable magnetic snapping?","You can enable magnetic snapping.","You can’t enable magnetic snapping."),
            ("How do I display the rhythm grid?","Press Command-G to display the rhythm grid.","Press Command-R to display the rhythm grid."),
            ("How do I display the rhythm grid?","Press Command G to display the rhythm grid.","Press Command Shift G to display the rhythm grid."),
            ("How do I display the rhythm grid?","Press ⌘G to display the rhythm grid.","Press ⌥G to display the rhythm grid."),
            ("How do I display the rhythm grid?","Press F5 to display the rhythm grid.","Press F7 to display the rhythm grid.")
        ] {
            let conflict = await localCheck(question,[left,left,left,left,right])
            precondition(conflict?.issue == .conflict && conflict?.sources.last == "Guide 4.md",left)
        }
        let alias = await localCheck("How do I display the rhythm grid?",["Press Command-G to display the rhythm grid.","Press ⌘G to display the rhythm grid."])
        precondition(alias?.issue == nil && alias?.passages.count == 2)
        let clipped = LessonReference(pages:[String(repeating:"No relevant text.\n",count:513)],pdf:false)!
        let clippedWeb = await research.evidence(question:question,appURL:nil,publisher:PublisherChapter(.audacity),authorised:{ true },
            current:{ true },download:{ _ in clipped })
        precondition(clippedWeb?.issue == .incomplete && clippedWeb?.publisher == true)
        research.clear()
        let partial = await localCheck(question,["A note about unrelated features."],partial:true)
        precondition(partial?.issue == .incomplete && partial?.passages.isEmpty == true)
        let cross = await localCheck("What is the magnetic timeline?",["The magnetic timeline has four channels.","The magnetic timeline is an editing surface."])
        precondition(cross?.sources.first == "Guide 1.md" && cross?.issue == nil)
        let unique = await localCheck(question,["Drag the clip to the magnetic timeline to align its start.","Drag the clip to the magnetic timeline to align its start."])
        precondition(unique?.passages.count == 1)
        let blockedRead = await research.evidence(question:question,appURL:url,publisher:PublisherChapter(.iMovie),authorised:{ true },current:{ true },
            local:{ _ in throw LessonFile.Failure.timeout },download:{ _ in fatalError("Unexpected download after timeout") })
        precondition(blockedRead?.issue == .incomplete)
        print("Multi-file ranking, per-file citations, conflicts, partial reads and isolation passed")
        let off = await research.evidence(question:question,appURL:nil,publisher:PublisherChapter(.iMovie),authorised:{ false },
            current:{ true },download:{ _ in fatalError("No permission") })
        precondition(off == nil)
        let blocked = await research.evidence(question:question,appURL:url,publisher:PublisherChapter(.iMovie),authorised:{ true },
            current:{ false },local:{ _ in fatalError("Changed app") },download:{ _ in fatalError("Stale request") })
        precondition(blocked == nil)
        let live = await research.evidence(question:question,appURL:nil,publisher:PublisherChapter(.iMovie),authorised:{ true },
            current:{ true },download:{ guide in precondition(guide == PublisherChapter(.iMovie)); return doc })
        precondition(live?.sources.first == PublisherGuide.iMovie.url.absoluteString)
        let cached = await research.evidence(question:question,appURL:nil,publisher:PublisherChapter(.iMovie),authorised:{ true },
            current:{ true },download:{ _ in fatalError("Repeated download") })
        precondition(cached != nil)
        research.clear()
        let large = LessonReference(publisherText:(0..<4096).map { "The magnetic timeline aligns clip " + String($0) + "." }.joined(separator:"\n"),names:["test"])!
        let interrupted = Task { @MainActor in
            await research.evidence(question:question,appURL:nil,publisher:PublisherChapter(.iMovie),authorised:{ true },
                current:{ true },download:{ _ in large })
        }
        await Task.yield()
        interrupted.cancel()
        let discarded = await interrupted.value
        precondition(discarded == nil)
        research.clear()
        var allowed = true
        let revoked = await research.evidence(question:question,appURL:nil,publisher:PublisherChapter(.iMovie),authorised:{ allowed },
            current:{ true },download:{ _ in await MainActor.run { allowed = false }; return doc })
        precondition(revoked == nil)
        let stopped = await research.evidence(question:question,appURL:nil,publisher:PublisherChapter(.iMovie),authorised:{ true },
            current:{ true },download:{ _ in await research.clear(); return doc })
        precondition(stopped == nil)
        print("Automatic guide retrieval, local precedence, cache, consent, context and Stop passed")
    }
}
