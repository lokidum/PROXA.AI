import Foundation

/// Requests are restricted to canonical articles and reviewed chapter paths.
enum PublisherManual {
    enum Failure: Error { case response, size, unreadable }

    final class Policy: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
        }
    }

    static let limit = 1_048_576

    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 15
        return config
    }

    static func accepts(_ response: URLResponse, for guide: PublisherGuide) -> Bool {
        accepts(response,chapter:PublisherChapter(guide))
    }

    static func accepts(_ response:URLResponse,chapter:PublisherChapter) -> Bool {
        guard chapter.valid, let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.absoluteString == chapter.url.absoluteString, http.mimeType == (chapter.guide == .vsCode ? "text/markdown" : "text/html"),
              http.expectedContentLength <= limit else { return false }
        return true
    }

    static func fetch(_ guide: PublisherGuide) async throws -> LessonReference {
        try await fetch(chapter:PublisherChapter(guide))
    }

    static func fetch(chapter:PublisherChapter) async throws -> LessonReference {
        try Task.checkCancellation()
        guard chapter.valid else { throw Failure.response }
        let session = URLSession(configuration:configuration(),delegate:Policy(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from:chapter.url)
        guard accepts(response,chapter:chapter) else { throw Failure.response }
        var data = Data()
        for try await byte in bytes {
            if data.count.isMultiple(of:4096) { try Task.checkCancellation() }
            guard data.count < limit else { throw Failure.size }
            data.append(byte)
        }
        try Task.checkCancellation()
        return try parse(data,chapter:chapter)
    }

    static func parse(_ data:Data, for guide: PublisherGuide) throws -> LessonReference {
        try parse(data,chapter:PublisherChapter(guide))
    }

    static func parse(_ data:Data,chapter:PublisherChapter) throws -> LessonReference {
        try Task.checkCancellation()
        guard chapter.valid else { throw Failure.response }
        let guide = chapter.guide
        guard data.count <= limit, !data.contains(0), let html = String(data:data,encoding:.utf8) else { throw Failure.unreadable }
        // Remove only the article's own product name when ranking a learner's question.
        let names: [String] = switch guide {
        case .iMovie: ["imovie", "i movie"]
        case .finalCut: ["final cut pro", "final cut"]
        case .ableton: ["ableton live 12", "ableton live", "ableton"]
        case .audacity: ["audacity"]
        case .calc: ["libreoffice calc", "libre office calc"]
        case .blender: ["blender 5 0", "blender"]
        case .flStudio: ["fl studio", "f l studio"]
        case .vsCode: ["visual studio code", "vs code", "vscode"]
        }
        // Prefer the article over site navigation. Never instantiate a web view or follow links.
        if guide == .vsCode {
            guard let start = html.range(of:"# User interface"),
                  let reference = LessonReference(publisherText:String(html[start.lowerBound...]),names:names),
                  !reference.matches(guide.marker).isEmpty else { throw Failure.unreadable }
            return reference
        }
        var body = html
        for element in ["article","main"] where !html.localizedCaseInsensitiveContains("<h1") {
            if let start = html.range(of:"<" + element + #"(?=[\s>])"#,options:[.caseInsensitive,.regularExpression]),
               let end = html.range(of:"</" + element + ">",options:.caseInsensitive,range:start.upperBound..<html.endIndex) {
                body = String(html[start.lowerBound..<end.upperBound])
                break
            }
        }
        if let heading = body.range(of:#"<h1(?=[\s>])"#,options:[.caseInsensitive,.regularExpression]) {
            body = String(body[heading.lowerBound...])
            if let end = body.range(of:#"</(main|article)>"#,options:[.caseInsensitive,.regularExpression]) {
                body = String(body[..<end.lowerBound])
            }
        }
        if guide == .ableton, let sidebar = body.range(of:"<aside",options:.caseInsensitive) {
            body = String(body[..<sidebar.lowerBound])
        }
        if let footer = body.range(of:"<footer",options:.caseInsensitive) {
            body = String(body[..<footer.lowerBound])
        }
        if !chapter.isPrimary {
            guard let open = body.range(of:#"<h1(?=[\s>])"#,options:[.caseInsensitive,.regularExpression]),
                  let end = body.range(of:"</h1>",options:.caseInsensitive,range:open.upperBound..<body.endIndex),
                  body.distance(from:open.lowerBound,to:end.upperBound) <= 2048,
                  let heading = try BundledManual.inertText(String(body[open.lowerBound..<end.upperBound])) else {
                throw Failure.unreadable
            }
            if !chapter.matchesHeading(heading) {
                // Blender calls many chapters "Introduction". Verify the exact section route
                // in the canonical metadata without following the link or switching versions.
                guard guide == .blender, let path = chapter.path, path.hasSuffix("/introduction.html"),
                      heading.split(whereSeparator:{ !$0.isLetter }).first == "Introduction",
                      let head = html.range(of:"</head>",options:.caseInsensitive),
                      html[..<head.lowerBound].contains("<link rel=\"canonical\" href=\"https://docs.blender.org/manual/en/latest/" + path + "\"")
                else { throw Failure.unreadable }
            }
        }
        guard let text = try BundledManual.inertText(body,joinParagraphLines:guide == .blender), text.count >= 240,
              let reference = LessonReference(publisherText:text,names:names),
              !chapter.isPrimary || !reference.matches(guide.marker).isEmpty else { throw Failure.unreadable }
        try Task.checkCancellation()
        return reference
    }
}
