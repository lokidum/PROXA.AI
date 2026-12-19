import Foundation

@main struct PublisherManualCheck {
    static func main() async throws {
        let config = PublisherManual.configuration()
        precondition(config.httpCookieStorage == nil && config.urlCache == nil && config.urlCredentialStorage == nil)
        precondition(!config.httpShouldSetCookies && config.timeoutIntervalForResource <= 15)
        let queries: [PublisherGuide:String] = [
            .iMovie: "How do I shorten a clip in iMovie?",
            .finalCut: "What is a ripple edit in Final Cut Pro?",
            .ableton: "How do I arm a track in Ableton Live 12?",
            .audacity: "How do I export audio in Audacity?",
            .calc: "What is the SUM function in LibreOffice Calc?",
            .blender: "How do I move a strip in Blender 5.0?",
            .flStudio: "What is the Channel Rack in FL Studio?",
            .vsCode: "What is the minimap in VS Code?"
        ]
        let longArticle = "# User interface\n" + String(repeating:"Navigation and unrelated editor controls.\n", count: 3100) +
            "The Command Palette provides access to editor commands."
        let indexed = try PublisherManual.parse(Data(longArticle.utf8), for: .vsCode)
        precondition(!indexed.truncated && indexed.supportingPassages("What is the command palette in VS Code?").first?.location == "Line 3102")
        precondition(indexed.supportingPassages("What is the purple command palette in VS Code?").isEmpty)
        var failures = 0
        for guide in PublisherGuide.allCases {
            let url = guide.url
            precondition(url.scheme == "https" && url.host != nil && url.user == nil && url.password == nil)
            func accepts(_ code:Int, _ type:String, _ size:Int, _ testURL:URL) -> Bool {
                let response = HTTPURLResponse(url:testURL,statusCode:code,httpVersion:nil,
                    headerFields:["Content-Type":type,"Content-Length":String(size)])!
                return PublisherManual.accepts(response,for:guide)
            }
            let mime = guide == .vsCode ? "text/markdown" : "text/html"
            precondition(accepts(200,mime,1000,url))
            precondition(!accepts(301,"text/html",1000,url))
            precondition(!accepts(200,"text/html",1000,url.appendingPathComponent("other")))
            precondition(!accepts(200,"text/html",1_048_577,url))
            precondition(!accepts(200,"application/javascript",1000,url))
            let sample = guide == .vsCode ? "# User interface\n" + String(repeating:"Open the command palette. ",count:14) : "<header>private</header><main><script>execute()</script><p>" +
                String(repeating:"Try " + guide.marker + " while playing a clip. ",count:14) + "</p></main>"
            let document = try PublisherManual.parse(Data(sample.utf8),for:guide)
            precondition(!document.matches(guide.marker).isEmpty)
            precondition(document.matches("private execute").isEmpty)
            precondition((try? PublisherManual.parse(Data(repeating:65,count:1_048_577),for:guide)) == nil)
            precondition((try? PublisherManual.parse(Data("No text".utf8),for:guide)) == nil)
            if CommandLine.arguments.contains("--live") {
                do {
                    let live = try await PublisherManual.fetch(guide)
                    precondition(!live.matches(guide.marker).isEmpty)
                    let support = live.supportingPassages(queries[guide]!)
                    let grounded = !support.isEmpty && support.allSatisfy { evidence in
                        live.passages.contains { $0.location == evidence.location && $0.text.range(of: evidence.text, options: .literal) != nil }
                    }
                    print(guide.rawValue,live.passages.count,"passages",live.truncated ? "partial" : "indexed",
                          grounded ? "matched" : "no match", support.first?.location ?? "none")
                    if live.truncated || !grounded { failures += 1 }
                } catch {
                    print(guide.rawValue,"unavailable",error)
                    failures += 1
                }
            }
        }
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try await PublisherManual.fetch(.iMovie); fatalError("Ignored cancellation") }
            catch is CancellationError {}
        }
        try await cancelled.value
        guard failures == 0 else { exit(1) }
        print("Publisher guide scope, MIME, limits, isolation and cancellation passed")
    }
}
