import Foundation

@main struct ChapterCheck {
    @MainActor static func main() async throws {
        let examples:[(PublisherGuide,String)] = [
            (.audacity,"What is Noise Reduction in Audacity?"),
            (.audacity,"How do I use Reverb in Audacity?"),
            (.audacity,"What is the Compressor in Audacity?"),
            (.ableton,"What is automation in Ableton Live 12?"),
            (.ableton,"What is stem separation in Ableton Live 12?"),
            (.blender,"What are keyframes in Blender 5.0?")
        ]
        let engine = GuideResearch()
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
                let hits = reference.supportingPassages(text)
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
