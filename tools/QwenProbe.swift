import Foundation

/// Development benchmark only. Its caller supplies fictional lessons and an independently verified digest.
enum QwenProbe {
    private static let model = "qwen3.5:4b"
    private static let limit = 256 * 1024
    private enum Endpoint: String {
        case tags, chat
        var url: URL { URL(string: "http://127.0.0.1:11434/api/\(rawValue)")! }
    }
    private enum Failure: Error { case refused }

    private final class DirectOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    private static func fetch(_ endpoint: Endpoint, body: Data? = nil) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [
            "HTTPEnable": false, "HTTPSEnable": false, "SOCKSEnable": false,
            "ProxyAutoConfigEnable": false, "ProxyAutoDiscoveryEnable": false
        ]
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = endpoint == .tags ? 2 : 12
        let session = URLSession(configuration: config, delegate: DirectOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: endpoint.url)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: request)
        guard accepts(response, for: endpoint) else { throw Failure.refused }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.refused }
            try Task.checkCancellation()
            data.append(byte)
        }
        return data
    }

    private static func accepts(_ response: URLResponse, for endpoint: Endpoint) -> Bool {
        response.url == endpoint.url && (response as? HTTPURLResponse)?.statusCode == 200 &&
            response.expectedContentLength <= limit
    }

    private static func validPin(_ digest: String) -> Bool {
        digest.utf8.count == 64 && digest.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func installed(_ data: Data, digest: String) -> Bool {
        guard validPin(digest), let tags = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = tags["models"] as? [[String: Any]] else { return false }
        let matches = models.filter { $0["name"] as? String == model || $0["model"] as? String == model }
        guard matches.count == 1, let item = matches.first else { return false }
        return item["name"] as? String == model && item["model"] as? String == model &&
            item["digest"] as? String == digest && item["remote_model"] == nil && item["remote_host"] == nil
    }

    private static func body(_ context: TutorContext) throws -> Data {
        var payload: [String: Any] = [
            "model": model, "stream": false, "think": false,
            "options": ["num_ctx": 4096, "temperature": 0, "num_predict": 256],
            "messages": [
                ["role": "system", "content": LocalTutor.instructions],
                ["role": "user", "content": context.encoded]
            ]
        ]
        if context.asksForDiagram {
            payload["format"] = [
                "type": "object", "required": ["answer", "stages"], "additionalProperties": false,
                "properties": [
                    "answer": ["type": "string", "description": "Explain in 40 words or fewer"],
                    "stages": ["type": "array", "minItems": 3, "maxItems": 3,
                               "items": ["type": "string", "description": "One stage in up to four words"]]
                ]
            ] as [String: Any]
        }
        return try JSONSerialization.data(withJSONObject: payload)
    }

    private static func content(_ data: Data) throws -> String {
        struct Reply: Decodable {
            struct Message: Decodable { let role, content: String }
            let model, done_reason: String
            let done: Bool
            let message: Message
        }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard reply.done, reply.done_reason == "stop", reply.model == model, reply.message.role == "assistant"
        else { throw Failure.refused }
        return reply.message.content
    }

    #if VISION_COMPARISON
    /// A closed fixture type prevents the caller supplying paths, arbitrary pixels or instructions.
    @MainActor static func inspect(_ screen: SyntheticPanel, digest: String, transcribe: Bool = false) async throws -> String {
        guard validPin(digest), installed(try await fetch(.tags), digest: digest) else { throw Failure.refused }
        let payload = try screen.request(model: model, transcribe: transcribe)
        guard payload.count <= limit else { throw Failure.refused }
        let data = try await fetch(.chat, body: payload)
        try Task.checkCancellation()
        return try content(data)
    }
    #endif

    private static func parse(_ data: Data, diagram: Bool) throws -> TutorResult {
        let text = try content(data)
        guard diagram else { return LocalTutor.validated(text, stages: []) }
        struct Diagram: Decodable { let answer: String; let stages: [String] }
        let value = try JSONDecoder().decode(Diagram.self, from: Data(text.utf8))
        return LocalTutor.validated(value.answer, stages: value.stages)
    }

    private static func failure(_ error: Error) -> TutorResult {
        if (error as? URLError)?.code == .timedOut { return .timedOut }
        return .unavailable("Local Qwen unavailable or response refused.")
    }

    static func answer(_ context: TutorContext, digest: String) async -> TutorResult {
        do {
            guard validPin(digest), installed(try await fetch(.tags), digest: digest) else { throw Failure.refused }
            let data = try await fetch(.chat, body: body(context))
            try Task.checkCancellation()
            return try parse(data, diagram: context.asksForDiagram)
        } catch { return failure(error) }
    }

    static func check() async {
        let pin = String(repeating: "a", count: 64)
        let item = #""name":"qwen3.5:4b","model":"qwen3.5:4b","digest":"\#(pin)""#
        func tags(_ entry: String) -> Data { Data(#"{"models":[{\#(entry)}]}"#.utf8) }
        precondition(installed(tags(item), digest: pin))
        precondition(!installed(tags(item), digest: String(repeating: "b", count: 64)))
        precondition(!installed(tags(item + #","remote_host":"elsewhere""#), digest: pin))
        precondition(!installed(tags(item), digest: "a"))
        let redirect = HTTPURLResponse(url: Endpoint.chat.url, statusCode: 307, httpVersion: nil, headerFields: nil)!
        precondition(!accepts(redirect, for: .chat))
        guard case .timedOut = failure(URLError(.timedOut)) else { fatalError() }
        let good = #"{"model":"qwen3.5:4b","done":true,"done_reason":"stop","message":{"role":"assistant","content":"Hello"}}"#
        guard case .lesson("Hello", []) = try? parse(Data(good.utf8), diagram: false) else { fatalError() }
        for bad in ["{}", good.replacingOccurrences(of: "true", with: "false"),
                    good.replacingOccurrences(of: "stop", with: "length")] {
            precondition((try? parse(Data(bad.utf8), diagram: false)) == nil)
        }
        precondition((try? parse(Data(good.utf8), diagram: true)) == nil)
    }
}
