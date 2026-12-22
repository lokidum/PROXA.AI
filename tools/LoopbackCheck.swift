import Foundation

/// The loopback reader's chunked collection against the real `LoopbackHTTP.Collector`, with no network: the
/// delegate methods are called directly with a task that is never resumed. Bodies arrive in chunks, a body past
/// the cap is refused whole, a refused response stops before any body, and a cancel before the wait still resumes.
final class Disposition: @unchecked Sendable { var value: URLSession.ResponseDisposition? }

@main struct LoopbackCheck {
    nonisolated(unsafe) static var failures: [String] = []
    static func expect(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }

    static func response(_ url: URL, status: Int, length: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Length": String(length)])!
    }

    static func main() async {
        let url = URL(string: "http://127.0.0.1:11434/api/tags")!
        let task = URLSession(configuration: .ephemeral).dataTask(with: url)
        let session = URLSession(configuration: .ephemeral)

        let small = LoopbackHTTP.Collector(url: url, limit: 10)
        expect(small.take(Data(repeating: 1, count: 4)), "a chunk under the cap is taken")
        expect(small.take(Data(repeating: 2, count: 6)), "a chunk that reaches the cap exactly is taken")
        expect(small.collected.count == 10, "ten bytes collected from two chunks")
        expect(!small.take(Data([3])), "one byte past the cap is refused")
        expect(small.collected.count == 10, "a refused chunk adds nothing")

        let big = LoopbackHTTP.Collector(url: url, limit: 1 << 20)
        var chunks = 0
        for _ in 0..<64 { if big.take(Data(repeating: 9, count: 16 * 1024)) { chunks += 1 } }
        expect(chunks == 64 && big.collected.count == 1 << 20, "a megabyte arrives as 64 chunks, not a million steps")
        expect(!big.take(Data([1])), "a megabyte body takes no more past a one megabyte cap")

        // A response that is not accepted ends the request before a body byte is read.
        let refused = LoopbackHTTP.Collector(url: url, limit: 100)
        let disposition = Disposition()
        refused.urlSession(session, dataTask: task, didReceive: response(url, status: 404, length: 10)) { disposition.value = $0 }
        expect(disposition.value == .cancel, "a 404 is cancelled")
        let large = LoopbackHTTP.Collector(url: url, limit: 100)
        large.urlSession(session, dataTask: task, didReceive: response(url, status: 200, length: 101)) { disposition.value = $0 }
        expect(disposition.value == .cancel, "a declared length past the cap is cancelled")
        let elsewhere = LoopbackHTTP.Collector(url: url, limit: 100)
        elsewhere.urlSession(session, dataTask: task, didReceive: response(URL(string: "http://127.0.0.1:11434/api/chat")!, status: 200, length: 5)) { disposition.value = $0 }
        expect(disposition.value == .cancel, "an answer from another address is cancelled")
        let fine = LoopbackHTTP.Collector(url: url, limit: 100)
        fine.urlSession(session, dataTask: task, didReceive: response(url, status: 200, length: 5)) { disposition.value = $0 }
        expect(disposition.value == .allow, "a 200 within the cap is allowed")

        // The outcome is kept when the request ends before anything waits for it.
        let early = LoopbackHTTP.Collector(url: url, limit: 100)
        early.finish(.failure(CancellationError()))
        do {
            _ = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in early.wait(continuation) }
            expect(false, "a request cancelled before the wait must throw")
        } catch { expect(error is CancellationError, "a request cancelled before the wait still resumes with a cancel") }
        let done = LoopbackHTTP.Collector(url: url, limit: 100)
        _ = done.take(Data("hello".utf8))
        done.urlSession(session, task: task, didCompleteWithError: nil)
        let body = try? await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in done.wait(continuation) }
        expect(body == Data("hello".utf8), "a finished body is returned whole")
        done.finish(.failure(CancellationError()))
        let again = try? await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in done.wait(continuation) }
        expect(again == Data("hello".utf8), "the first outcome stands")

        let source = (try? String(contentsOfFile: "apps/macos/LoopbackHTTP.swift", encoding: .utf8)) ?? ""
        expect(!source.contains("for try await byte"), "the loopback reader never reads a byte at a time")
        expect(LoopbackHTTP.allowed(url) && !LoopbackHTTP.allowed(URL(string: "http://127.0.0.1:8080/api/tags")!), "only the Ollama port is allowed")

        guard failures.isEmpty else { for line in failures { FileHandle.standardError.write(Data(("FAIL " + line + "\n").utf8)) }; exit(1) }
        print("Loopback check: chunked collection with a size cap, refused responses cancelled before any body, early cancel kept, no network")
    }
}
