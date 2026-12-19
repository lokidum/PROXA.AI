import Foundation

@main struct UnfamiliarAppCheck {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Practice Studio.app")
        let resources = app.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at:resources,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let manual = resources.appendingPathComponent("User Guide.md")
        let first = "To enable magnetic snapping, choose Snap from the Timeline menu."
        let second = "To display the rhythm grid, choose Grid from the View menu."
        try "Welcome to Practice Studio.".write(to:resources.appendingPathComponent("Getting Started.md"),atomically:true,encoding:.utf8)
        try first.write(to:manual,atomically:true,encoding:.utf8)
        let docs = resources.appendingPathComponent("Docs")
        try FileManager.default.createDirectory(at:docs,withIntermediateDirectories:true)
        try second.write(to:docs.appendingPathComponent("User Guide.md"),atomically:true,encoding:.utf8)
        let engine = GuideResearch()
        let how = "How do I align clips in Practice Studio?"
        let lesson = "Align clips\n1. Select the clips.\n2. Choose Align."
        try lesson.write(to:docs.appendingPathComponent("Getting Started.md"),atomically:true,encoding:.utf8)
        let sequence = await engine.evidence(question:how,appURL:app,appName:"Practice Studio",publisher:nil,
            authorised:{ false },current:{ true },download:{ _ in fatalError("Unexpected download") })
        precondition(sequence?.ordered == true && sequence?.passages.map(\.location) == ["Line 2","Line 3"])
        precondition(sequence?.sources == Array(repeating:"Docs/Getting Started.md",count:2))
        print("Verified ordered lesson in previously unknown app with publisher access disabled")
        let similar = await engine.evidence(question:"How do I line up my clips in Practice Studio?",appURL:app,
            appName:"Practice Studio",publisher:nil,authorised:{false},current:{true})
        precondition(similar?.ordered == true && similar?.passages == sequence?.passages && similar?.sources == sequence?.sources)
        print("On-device paraphrase matched the same verified steps and lines")
        for (question, expected) in [("How do I enable magnetic snapping?", "timeline"), ("How do I display the rhythm grid in Practice Studio?", "view")] {
            guard let evidence = await engine.evidence(question:question,appURL:app,appName:"Practice Studio",publisher:nil,authorised:{ false },current:{ true }) else { fatalError("No reference") }
            let result = await ReferenceTutor.answer(question,passages:evidence.passages)
            if case .referenced(let answer,let index,let quote) = result {
                precondition(evidence.passages.indices.contains(index) && (expected == "timeline" ? first : second).contains(quote))
                precondition(quote.lowercased().contains(expected) && answer.lowercased().contains(expected))
                precondition(evidence.issue == nil && evidence.sources[index] == (expected == "timeline" ? "User Guide.md" : "Docs/User Guide.md"))
                print("Verified fictional lesson from",evidence.sources[index],evidence.passages[index].location)
            } else { fatalError("No verified answer") }
        }
    }
}
