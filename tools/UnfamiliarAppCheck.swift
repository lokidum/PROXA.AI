import Foundation

@main struct UnfamiliarAppCheck {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Practice Studio.app")
        let resources = app.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at:resources,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let manual = resources.appendingPathComponent("User Guide.md")
        let source = "To enable magnetic snapping, choose Snap from the Timeline menu.\nTo display the rhythm grid, choose Grid from the View menu."
        try source.write(to:manual,atomically:true,encoding:.utf8)
        let engine = GuideResearch()
        for (question, expected) in [("How do I enable magnetic snapping?", "timeline"), ("How do I display the rhythm grid?", "view")] {
            guard let evidence = await engine.evidence(question:question,appURL:app,publisher:nil,authorised:{ false },current:{ true }) else { fatalError("No reference") }
            let result = await ReferenceTutor.answer(question,passages:evidence.passages)
            if case .referenced(let answer,let index,let quote) = result {
                precondition(evidence.passages.indices.contains(index) && source.contains(quote))
                precondition(quote.lowercased().contains(expected) && answer.lowercased().contains(expected))
                print("Verified fictional lesson from",evidence.source,evidence.passages[index].location)
            } else { fatalError("No verified answer") }
        }
    }
}
