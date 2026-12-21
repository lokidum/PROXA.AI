import Foundation

/// HTTPS to the fixed Anthropic URL and nowhere else. No cookie, cache, stored credential, redirect or proxy
/// (a system proxy is therefore bypassed, as LoopbackHTTP also refuses proxies). The User-Agent is the fixed
/// text "Proxa" and the language header a fixed "en", so neither carries the app version or system language.
/// The body of an error response is never read. Nothing is logged.
struct URLSessionCloudTransport: CloudTransport {
    enum Failure: Error { case refused }

    private final class DirectOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            // Certificate checks stay the system's. Any password or client certificate challenge is refused.
            if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
                completionHandler(.performDefaultHandling, nil)
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }
    }

    func send(_ request: CloudHTTPRequest, timeout: Duration) async throws -> CloudHTTPResponse {
        let seconds = Double(timeout.components.seconds) + 1
        guard CloudEndpoint.allowed(request.url), request.body.count <= CloudRequest.textCap + 2048, seconds > 0 else { throw Failure.refused }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.connectionProxyDictionary = [:]
        config.httpAdditionalHeaders = ["User-Agent": "Proxa", "Accept-Language": "en"]
        config.waitsForConnectivity = false
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.timeoutIntervalForRequest = seconds
        config.timeoutIntervalForResource = seconds
        let session = URLSession(configuration: config, delegate: DirectOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var http = URLRequest(url: request.url)
        http.httpMethod = "POST"
        http.httpBody = request.body
        for (name, value) in request.headers { http.setValue(value, forHTTPHeaderField: name) }
        http.setValue("Proxa", forHTTPHeaderField: "User-Agent")
        http.setValue("en", forHTTPHeaderField: "Accept-Language")
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: http)
        guard let answer = response as? HTTPURLResponse else { throw Failure.refused }
        guard CloudTransportPolicy.accepts(status: answer.statusCode, finalURL: answer.url, expectedLength: answer.expectedContentLength,
                                           requested: request.url, limit: CloudResponse.limit) else {
            return CloudHTTPResponse(status: answer.statusCode == 200 ? 0 : answer.statusCode, body: Data())
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < CloudResponse.limit else { throw Failure.refused }
            try Task.checkCancellation()
            data.append(byte)
        }
        return CloudHTTPResponse(status: 200, body: data)
    }
}
