import Foundation

/// The only network path for local models: plain HTTP to this Mac's Ollama
/// port. No proxy, cookie, cache, credential or redirect is honoured.
enum LoopbackHTTP {
    enum Failure: Error { case refused }

    static func allowed(_ url: URL) -> Bool {
        url.scheme == "http" && url.host == "127.0.0.1" && url.port == 11434 &&
            url.user == nil && url.password == nil && url.query == nil && url.path.hasPrefix("/api/")
    }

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

    static func accepts(_ response: URLResponse, for url: URL, limit: Int) -> Bool {
        response.url == url && (response as? HTTPURLResponse)?.statusCode == 200 &&
            response.expectedContentLength <= limit
    }

    static func fetch(_ url: URL, body: Data? = nil, timeout: TimeInterval, limit: Int) async throws -> Data {
        guard allowed(url), timeout > 0, limit > 0 else { throw Failure.refused }
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [
            "HTTPEnable": false, "HTTPSEnable": false, "SOCKSEnable": false,
            "ProxyAutoConfigEnable": false, "ProxyAutoDiscoveryEnable": false
        ]
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config, delegate: DirectOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: request)
        guard accepts(response, for: url, limit: limit) else { throw Failure.refused }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.refused }
            try Task.checkCancellation()
            data.append(byte)
        }
        return data
    }
}
