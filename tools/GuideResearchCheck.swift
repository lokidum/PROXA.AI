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
