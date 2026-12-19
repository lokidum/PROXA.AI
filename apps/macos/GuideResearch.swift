import Foundation

/// One volatile source, scoped to a lesson. No query, file, app context or user identifier is sent.
@MainActor final class GuideResearch {
    static let key = "proxa.learning.publisherLookup"
    struct Evidence: Sendable {
        let title: String
        let source: String
        let passages: [LessonReference.Passage]
    }
    private var cache: (key:String, name:String, reference:LessonReference)?
    private var revision = UUID()
    func clear() { revision = UUID(); cache = nil }

    func evidence(question:String, appURL:URL?, publisher:PublisherGuide?,
                  authorised: @MainActor () -> Bool, current: @MainActor () -> Bool,
                  local: @escaping @Sendable (URL) throws -> (reference:LessonReference,name:String)? = { try BundledManual.find(in:$0) },
                  download: @escaping @Sendable (PublisherGuide) async throws -> LessonReference = { try await PublisherManual.fetch($0) }) async -> Evidence? {
        let token = UUID()
        revision = token
        func valid() -> Bool { !Task.isCancelled && revision == token && current() }
        func rank(_ reference:LessonReference) async -> [LessonReference.Passage] {
            let worker = Task.detached(priority:.userInitiated) { reference.supportingPassages(question) }
            return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        }
        guard valid() else { return nil }
        if let url = appURL {
            let id = url.path
            if cache?.key != id {
                let worker = Task.detached(priority:.utility) { try? local(url) }
                let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
                guard valid() else { return nil }
                if let result { cache = (id,result.name,result.reference) }
            }
            if let cache, cache.key == id {
                let passages = await rank(cache.reference)
                guard valid() else { return nil }
                if !passages.isEmpty {
                    return Evidence(title:"App help · Unverified",source:cache.name,passages:passages)
                }
            }
        }
        guard let publisher, valid(), authorised() else { return nil }
        let id = publisher.url.absoluteString
        if cache?.key != id {
            guard let reference = try? await download(publisher), valid(), authorised() else { return nil }
            cache = (id,publisher.title,reference)
        }
        guard let cache, cache.key == id, valid(), authorised() else { return nil }
        let passages = await rank(cache.reference)
        guard valid(), authorised() else { return nil }
        guard !passages.isEmpty else { return nil }
        return Evidence(title:publisher.title,source:id,passages:passages)
    }
}
