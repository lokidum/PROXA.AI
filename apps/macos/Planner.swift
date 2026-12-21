import Foundation
#if canImport(FoundationModels) && compiler(>=6.2)
import FoundationModels
#endif

/// A text-only planner. It receives a prompt and returns untrusted text.
/// It has no tools, no screen access and no authority to act.
protocol PlannerModel: Sendable {
    var name: String { get }
    func available() async -> Bool
    func next(prompt: String, deadline: Duration) async throws -> String
}

enum PlannerFailure: Error, Equatable { case unavailable, timedOut, refused }

/// Delivers a timeout or cancellation immediately, even if the model ignores
/// cancellation. The abandoned request is cancelled and its result dropped.
enum PlannerDeadline {
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<String, Error>?
        private var waiter: CheckedContinuation<String, Error>?
        func wait(_ continuation: CheckedContinuation<String, Error>) {
            lock.lock()
            if let result { lock.unlock(); continuation.resume(with: result); return }
            waiter = continuation
            lock.unlock()
        }
        func finish(_ value: Result<String, Error>) {
            lock.lock()
            guard result == nil else { lock.unlock(); return }
            result = value
            let pending = waiter
            waiter = nil
            lock.unlock()
            pending?.resume(with: value)
        }
    }

    static func run(_ limit: Duration, _ operation: @escaping @Sendable () async throws -> String) async throws -> String {
        try Task.checkCancellation()
        guard limit > .zero else { throw PlannerFailure.timedOut }
        let once = Once()
        let work = Task { do { once.finish(.success(try await operation())) } catch { once.finish(.failure(error)) } }
        let timer = Task {
            do { try await Task.sleep(for: limit) } catch { return }
            once.finish(.failure(PlannerFailure.timedOut))
        }
        defer { work.cancel(); timer.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { once.wait($0) }
        } onCancel: {
            once.finish(.failure(CancellationError()))
        }
    }
}

struct FoundationPlanner: PlannerModel {
    static let limit: Duration = .seconds(12)
    var name: String { "Apple on-device model" }

    func available() async -> Bool {
        #if canImport(FoundationModels) && compiler(>=6.2)
        if #available(macOS 26,*), case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    func next(prompt: String, deadline: Duration) async throws -> String {
        #if canImport(FoundationModels) && compiler(>=6.2)
        if #available(macOS 26,*) {
            guard case .available = SystemLanguageModel.default.availability else { throw PlannerFailure.unavailable }
            return try await PlannerDeadline.run(min(deadline, Self.limit)) {
                let session = LanguageModelSession(model:SystemLanguageModel.default,instructions:AgentPrompt.system)
                do {
                    try Task.checkCancellation()
                    return try await session.respond(to:prompt).content
                } catch {
                    #if compiler(>=6.4)
                    if #available(macOS 27,*), case LanguageModelError.refusal = error { throw PlannerFailure.refused }
                    #else
                    if case LanguageModelSession.GenerationError.refusal = error { throw PlannerFailure.refused }
                    #endif
                    throw error
                }
            }
        }
        #endif
        throw PlannerFailure.unavailable
    }
}

/// Loopback only. The host is fixed in code and checked again before sending.
struct OllamaPlanner: PlannerModel {
    static let defaultsKey = "proxa.planner.ollama"
    static let fallback = "qwen3:8b"
    static let limit = 256 * 1024
    static let tags = URL(string: "http://127.0.0.1:11434/api/tags")!
    static let chat = URL(string: "http://127.0.0.1:11434/api/chat")!
    let model: String
    var name: String { "Ollama " + model }

    init(model: String? = UserDefaults.standard.string(forKey: OllamaPlanner.defaultsKey)) {
        self.model = model.flatMap { Self.validName($0) ? $0 : nil } ?? Self.fallback
    }

    static func validName(_ name: String) -> Bool {
        // Ollama routes names ending in cloud to a remote service even through loopback.
        (1...128).contains(name.utf8.count) && name.first != "-" && !name.lowercased().contains("cloud") &&
            name.utf8.allSatisfy { (97...122).contains($0) || (65...90).contains($0) || (48...57).contains($0) || ":._-/".utf8.contains($0) }
    }

    /// The wire tuple as a JSON schema. The local decoder still decides.
    static var schema: [String: Any] {
        [
            "type": "array", "minItems": 2, "maxItems": 6,
            "prefixItems": [["type": "string", "enum": [AgentPrompt.marker]], ["type": "string", "enum": AgentStep.Op.allCases.map(\.rawValue)]],
            "items": ["anyOf": [["type": "integer"], ["type": "string"], ["type": "array", "items": ["type": "string"]]]]
        ]
    }

    static func body(model: String, prompt: String) throws -> Data {
        let payload: [String: Any] = [
            "model": model, "stream": false, "think": false, "format": schema,
            "options": ["num_ctx": 8192, "temperature": 0, "num_predict": 256],
            "messages": [["role": "system", "content": AgentPrompt.system], ["role": "user", "content": prompt]]
        ]
        return try JSONSerialization.data(withJSONObject: payload)
    }

    static func content(_ data: Data, model: String) throws -> String {
        struct Reply: Decodable {
            struct Message: Decodable { let role, content: String }
            let model, done_reason: String
            let done: Bool
            let message: Message
        }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard reply.done, reply.done_reason == "stop", reply.model == model, reply.message.role == "assistant"
        else { throw PlannerFailure.refused }
        return reply.message.content
    }

    static func installed(_ data: Data, model: String) -> Bool {
        guard let tags = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = tags["models"] as? [[String: Any]] else { return false }
        let matches = models.filter { $0["name"] as? String == model || $0["model"] as? String == model }
        return matches.count == 1 && matches[0]["remote_host"] == nil && matches[0]["remote_model"] == nil
    }

    func available() async -> Bool {
        guard let data = try? await LoopbackHTTP.fetch(Self.tags, timeout: 1, limit: Self.limit) else { return false }
        return Self.installed(data, model: model)
    }

    func next(prompt: String, deadline: Duration) async throws -> String {
        let body = try Self.body(model: model, prompt: prompt)
        let seconds = Double(min(deadline, .seconds(12)).components.seconds) + 1
        let model = self.model
        return try await PlannerDeadline.run(min(deadline, .seconds(12))) {
            let data = try await LoopbackHTTP.fetch(Self.chat, body: body, timeout: seconds, limit: Self.limit)
            try Task.checkCancellation()
            return try Self.content(data, model: model)
        }
    }
}

/// Tries the on-device model first, then a local Ollama. The optional cloud planner is chosen elsewhere (`CloudGate`).
struct PlannerRouter: Sendable {
    let models: [any PlannerModel]
    init(models: [any PlannerModel] = [FoundationPlanner(), OllamaPlanner()]) { self.models = models }

    func resolve() async -> (any PlannerModel)? {
        for model in models {
            if Task.isCancelled { return nil }
            if await model.available() { return model }
        }
        return nil
    }
}
