import Foundation

/// No arbitrary URLs. The app only accepts a catalogue entry selected by the learner.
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
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == guide.url, http.mimeType == (guide == .vsCode ? "text/markdown" : "text/html"),
              http.expectedContentLength <= limit else { return false }
        return true
    }

    static func fetch(_ guide: PublisherGuide) async throws -> LessonReference {
        try Task.checkCancellation()
        let session = URLSession(configuration:configuration(),delegate:Policy(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from:guide.url)
        guard accepts(response,for:guide) else { throw Failure.response }
        var data = Data()
        for try await byte in bytes {
            if data.count.isMultiple(of:4096) { try Task.checkCancellation() }
            guard data.count < limit else { throw Failure.size }
            data.append(byte)
        }
        try Task.checkCancellation()
        return try parse(data,for:guide)
    }

    static func parse(_ data:Data, for guide: PublisherGuide) throws -> LessonReference {
        try Task.checkCancellation()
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
        if let footer = body.range(of:"<footer",options:.caseInsensitive) {
            body = String(body[..<footer.lowerBound])
        }
        guard let text = try BundledManual.inertText(body), text.count >= 240,
              text.localizedCaseInsensitiveContains(guide.marker),
              let reference = LessonReference(publisherText:text,names:names), !reference.matches(guide.marker).isEmpty else { throw Failure.unreadable }
        try Task.checkCancellation()
        return reference
    }
}
