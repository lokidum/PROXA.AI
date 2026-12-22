import Foundation

/// The only network path for local models: plain HTTP to this Mac's Ollama
/// port. No proxy, cookie, cache, credential or redirect is honoured.
enum LoopbackHTTP {
    enum Failure: Error { case refused }

    static func allowed(_ url: URL) -> Bool {
        url.scheme == "http" && url.host == "127.0.0.1" && url.port == 11434 &&
            url.user == nil && url.password == nil && url.query == nil && url.path.hasPrefix("/api/")
    }

    class DirectOnly: NSObject, URLSessionTaskDelegate {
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

    /// Collects the body in the chunks the system delivers, never one byte at a time, and refuses past `limit`
    /// bytes. A cancelled task ends the request at once. Internal so tools/ can drive it without a server.
    final class Collector: DirectOnly, @unchecked Sendable {
        let url: URL
        let limit: Int
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Data, Error>?
        private var outcome: Result<Data, Error>?
        private var body = Data()

        init(url: URL, limit: Int) {
            self.url = url
            self.limit = limit
        }

        /// Adds one chunk. False when it would take the body past the limit; nothing is added then.
        func take(_ chunk: Data) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard body.count + chunk.count <= limit else { return false }
            body.append(chunk)
            return true
        }

        var collected: Data { lock.lock(); defer { lock.unlock() }; return body }

        func wait(_ continuation: CheckedContinuation<Data, Error>) {
            lock.lock()
            if let outcome {
                lock.unlock()
                continuation.resume(with: outcome)
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }

        func finish(_ result: Result<Data, Error>) {
            lock.lock()
            guard outcome == nil else { lock.unlock(); return }
            outcome = result
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(with: result)
        }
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
        let collector = Collector(url: url, limit: limit)
        let session = URLSession(configuration: config, delegate: collector, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        try Task.checkCancellation()
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                collector.wait(continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
            collector.finish(.failure(CancellationError()))
        }
    }
}

extension LoopbackHTTP.Collector: URLSessionDataDelegate {
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        if LoopbackHTTP.accepts(response, for: url, limit: limit) {
            completionHandler(.allow)
        } else {
            finish(.failure(LoopbackHTTP.Failure.refused))
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if !take(data) {
            dataTask.cancel()
            finish(.failure(LoopbackHTTP.Failure.refused))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) } else { finish(.success(collected)) }
    }
}
