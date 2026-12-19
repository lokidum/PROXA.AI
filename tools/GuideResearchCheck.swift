import Foundation

@main struct GuideResearchCheck {
    @MainActor static func main() async throws {
        let research = GuideResearch()
        let doc = LessonReference(pages:["Magnetic timeline\nDrag the clip to the magnetic timeline to align its start."],pdf:false)!
        let question = "How do I use the magnetic timeline?"
        let url = URL(fileURLWithPath:"/Applications/Example.app")
        precondition(doc.supportingPassages("How do I open a document?").isEmpty)
        precondition(doc.supportingPassages("Why is the timeline red?").isEmpty)
        precondition(doc.supportingPassages(question).first?.text.contains("Drag") == true)
        let bundled = await research.evidence(question:question,appURL:url,publisher:nil,authorised:{ false },current:{ true },
            local:{ _ in (doc,"Application guide") },download:{ _ in fatalError("Unexpected network") })
        precondition(bundled?.source == "Application guide")
        let off = await research.evidence(question:question,appURL:nil,publisher:.iMovie,authorised:{ false },
            current:{ true },download:{ _ in fatalError("No permission") })
        precondition(off == nil)
        let blocked = await research.evidence(question:question,appURL:url,publisher:.iMovie,authorised:{ true },
            current:{ false },local:{ _ in fatalError("Changed app") },download:{ _ in fatalError("Stale request") })
        precondition(blocked == nil)
        let live = await research.evidence(question:question,appURL:nil,publisher:.iMovie,authorised:{ true },
            current:{ true },download:{ guide in precondition(guide == .iMovie); return doc })
        precondition(live?.source == PublisherGuide.iMovie.url.absoluteString)
        let cached = await research.evidence(question:question,appURL:nil,publisher:.iMovie,authorised:{ true },
            current:{ true },download:{ _ in fatalError("Repeated download") })
        precondition(cached != nil)
        research.clear()
        let large = LessonReference(publisherText:(0..<4096).map { "The magnetic timeline aligns clip " + String($0) + "." }.joined(separator:"\n"),names:["test"])!
        let interrupted = Task { @MainActor in
            await research.evidence(question:question,appURL:nil,publisher:.iMovie,authorised:{ true },
                current:{ true },download:{ _ in large })
        }
        await Task.yield()
        interrupted.cancel()
        let discarded = await interrupted.value
        precondition(discarded == nil)
        research.clear()
        var allowed = true
        let revoked = await research.evidence(question:question,appURL:nil,publisher:.iMovie,authorised:{ allowed },
            current:{ true },download:{ _ in await MainActor.run { allowed = false }; return doc })
        precondition(revoked == nil)
        let stopped = await research.evidence(question:question,appURL:nil,publisher:.iMovie,authorised:{ true },
            current:{ true },download:{ _ in await research.clear(); return doc })
        precondition(stopped == nil)
        print("Automatic guide retrieval, local precedence, cache, consent, context and Stop passed")
    }
}
