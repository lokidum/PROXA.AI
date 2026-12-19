import Foundation

@main struct ChapterCheck {
    @MainActor static func main() async throws {
        let examples:[(PublisherGuide,String)] = [
            (.audacity,"What is Noise Reduction in Audacity?"),
            (.audacity,"How do I use Reverb in Audacity?"),
            (.audacity,"What is the Compressor in Audacity?"),
            (.ableton,"What is automation in Ableton Live 12?"),
            (.ableton,"What is stem separation in Ableton Live 12?"),
            (.blender,"What are keyframes in Blender 5.0?"),
            (.blender,"How do I bevel selected edges in Blender?"),
            (.blender,"How do I use the Bevel modifier in Blender?"),
            (.blender,"How do I subdivide a bone in Blender?"),
            (.blender,"How do I subdivide selected edges in Blender?"),
            (.blender,"How do I use the Shrinkwrap constraint in Blender?"),
            (.blender,"What does the Shrinkwrap modifier do in Blender?"),
            (.blender,"How do I use a mask strip in the sequencer in Blender?"),
            (.blender,"How do I use the Mask modifier in Blender?")
        ]
        let wrapped = try BundledManual.inertText("<p>Keep wrapped\nwords together.</p><p>Keep this separate.</p>",joinParagraphLines:true)
        precondition(wrapped == "Keep wrapped words together.\nKeep this separate.")
        let action = PublisherChapter(.blender,path:"modeling/meshes/editing/edge/bevel.html")!
        let header = "Bevel Edges\nReference\nMode:\nEdit Mode\nMenu:\nEdge ‣ Bevel Edges"
        let menu = LessonReference(pages:[header],pdf:false)!
        let sample = "How do I bevel selected edges in Blender?"
        precondition(action.menuStep(sample,reference:menu)?.passage.location == "Line 6")
        precondition(action.menuStep("How do I bevel edges and delete the mesh in Blender?",reference:menu) == nil)
        precondition(action.menuStep(sample,reference:LessonReference(pages:[header + "\nMenu:\nEdge ‣ Bevel"],pdf:false)!) == nil)
        for bad in ["Edge ‣ Delete", "Edge ‣ Bevel then open Mail", "Armature ‣ Bevel Edges"] {
            let altered = LessonReference(pages:[header.replacingOccurrences(of:"Edge ‣ Bevel Edges",with:bad)],pdf:false)!
            precondition(action.menuStep(sample,reference:altered) == nil)
        }
        let engine = GuideResearch()
        let instruction = await engine.evidence(question:sample,appURL:nil,publisher:action,
            authorised:{true},current:{true},download:{ _ in menu })
        precondition(instruction?.menuInstruction == "In Edit Mode, open the Edge menu and choose Bevel Edges.")
        precondition(instruction?.sources == [action.url.absoluteString] && instruction?.passages.first?.text == "Edge ‣ Bevel Edges")
        engine.clear()
        let chapter = PublisherChapter.select(.audacity,question:examples[0].1)!
        let body = "<h1>Noise Reduction</h1>" + String(repeating:"<p>Noise Reduction removes unwanted background sounds.</p>",count:8)
        let source = try PublisherManual.parse(Data(body.utf8),chapter:chapter)
        let other = body.replacingOccurrences(of:"<h1>Noise Reduction</h1>",with:"<h1>Unrelated topic</h1>")
        precondition((try? PublisherManual.parse(Data(other.utf8),chapter:chapter)) == nil)
        let wrong = HTTPURLResponse(url:PublisherGuide.audacity.url,statusCode:200,httpVersion:nil,headerFields:["Content-Type":"text/html"])!
        precondition(!PublisherManual.accepts(wrong,chapter:chapter))
        let question = examples[0].1
        for phrase in ["Only use local help","Don’t go online","no web search","do not look this up","offline only","without the internet"] {
            let restricted = await engine.evidence(question:question + " " + phrase,appURL:nil,publisher:chapter,
                authorised:{true},current:{true},download:{ _ in fatalError("Offline restriction ignored") })
            precondition(restricted == nil)
        }
        let result = await engine.evidence(question:question,appURL:nil,publisher:chapter,authorised:{true},current:{true},
            download:{ requested in
                precondition(requested.url.absoluteString == "https://manual.audacityteam.org/man/noise_reduction.html")
                return source
            })
        precondition(result?.sources.first == chapter.url.absoluteString)
        let denied = await engine.evidence(question:question,appURL:nil,publisher:chapter,authorised:{false},current:{true},
            download:{ _ in fatalError("No request permitted") })
        precondition(denied == nil)
        let different = PublisherChapter.select(.audacity,question:examples[1].1)!
        let refreshed = await engine.evidence(question:examples[1].1,appURL:nil,publisher:different,authorised:{true},current:{true},
            download:{ requested in
                precondition(requested.url != chapter.url)
                return try PublisherManual.parse(Data(body.replacingOccurrences(of:"Noise Reduction",with:"Reverb").utf8),chapter:requested)
            })
        precondition(refreshed?.sources.first == different.url.absoluteString)
        engine.clear()
        let stale = await engine.evidence(question:question,appURL:nil,publisher:chapter,authorised:{true},current:{true},
            download:{ _ in await engine.clear(); return source })
        precondition(stale == nil)
        print("Chapter identity, destination, consent, cache boundaries and Stop passed")
        guard CommandLine.arguments.contains("--live") else { return }
        var failures = 0
        for (product,text) in examples {
            guard let selected = PublisherChapter.select(product,question:text), !selected.isPrimary else {
                print("No unique chapter",text)
                failures += 1
                continue
            }
            do {
                let reference = try await PublisherManual.fetch(chapter:selected)
                let hits = selected.menuStep(text,reference:reference).map { [$0.passage] } ?? reference.supportingPassages(selected.searchQuestion(text))
                let exact = !hits.isEmpty && hits.allSatisfy { hit in
                    reference.passages.contains { $0.location == hit.location && $0.text.contains(hit.text) }
                }
                print(selected.title,reference.passages.count,reference.truncated ? "partial" : "indexed",exact ? "exact" : "unmatched")
                if reference.truncated || !exact { failures += 1 }
            } catch { print(selected.title,error); failures += 1 }
        }
        if failures > 0 { exit(1) }
    }
}
