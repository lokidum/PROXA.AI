import Foundation

/// A new question rechecks the local bundle. The last publisher article is volatile and lesson-scoped.
@MainActor final class GuideResearch {
    static let key = "proxa.learning.publisherLookup"
    struct Evidence: Sendable {
        enum Issue: Sendable {
            case conflict, incomplete
            var message:String {
                switch self {
                case .conflict: "The guides disagree. Check which version matches your app before trying this."
                case .incomplete: "I couldn’t check all the app help. I can’t verify this answer yet."
                }
            }
        }
        let title: String
        let sources: [String]
        let passages: [LessonReference.Passage]
        let issue: Issue?
        let publisher: Bool

        var excerpts: String {
            zip(sources,passages).map { name, passage in
                name + " · " + passage.location + "\n" + passage.text
            }.joined(separator:"\n\n")
        }
    }
    private var cache: (key:String, reference:LessonReference)?
    private var revision = UUID()
    func clear() { revision = UUID(); cache = nil }

    private struct Match: Sendable {
        let score:Int
        let source:String
        let passage:LessonReference.Passage
    }

    /// Compare matching sentence structures only. A disagreement is grounds to withhold an
    /// answer. Absence of a detected disagreement is not a guarantee of accuracy.
    private nonisolated static func claim(_ text:String) -> (key:String,value:String)? {
        let aliases = ["cmd":"command","alt":"option","ctrl":"control"]
        let modifiers:Set<String> = ["command","option","shift","control"]
        let negatives:Set<String> = ["not","never","no"]
        let raw = text.lowercased()
            .replacingOccurrences(of:"⌘",with:" command ")
            .replacingOccurrences(of:"⌥",with:" option ")
            .replacingOccurrences(of:"⇧",with:" shift ")
            .replacingOccurrences(of:"⌃",with:" control ")
            .replacingOccurrences(of:"−",with:"-")
            .replacingOccurrences(of:"’",with:"'")
            .replacingOccurrences(of:"can't",with:"can not")
            .replacingOccurrences(of:"cannot",with:"can not")
            .replacingOccurrences(of:"n't",with:" not")
        var words = [String]()
        for part in raw.split(whereSeparator:{ !$0.isLetter && !$0.isNumber && !".:-+".contains($0) }) {
            let token = part.trimmingCharacters(in:CharacterSet(charactersIn:".:"))
            if token.first?.isNumber == true || (token.hasPrefix("-") && token.dropFirst().first?.isNumber == true) {
                words.append(token)
            } else {
                for piece in token.split(whereSeparator:{ $0 == "-" || $0 == "+" }) {
                    words.append(aliases[String(piece)] ?? String(piece))
                }
            }
        }
        guard !words.isEmpty else { return nil }
        let negative = words.contains(where:negatives.contains)
        words.removeAll(where:negatives.contains)
        if words.first == "do" { words.removeFirst() }
        var key = [String]()
        var values = [String]()
        var chord = [String]()
        for word in words {
            if modifiers.contains(word) { chord.append(word); continue }
            let functionKey = word.hasPrefix("f") && word.count > 1 && word.dropFirst().allSatisfy(\.isNumber)
            if functionKey || (!chord.isEmpty && (word.count == 1 || ["return","space","delete","escape","tab","enter"].contains(word))) {
                values.append((chord.sorted() + [word]).joined(separator:"+"))
                key.append("#key")
            } else {
                key.append(contentsOf:chord)
                if word.first?.isNumber == true || word.hasPrefix("-") {
                    values.append(word)
                    key.append("#number")
                } else { key.append(word) }
            }
            chord.removeAll()
        }
        key.append(contentsOf:chord)
        return (key.joined(separator:" "), (negative ? "negative " : "positive ") + values.joined(separator:" "))
    }

    private nonisolated static func lookup(_ question:String, catalogue:BundledManual.Catalogue) throws -> Evidence? {
        var hits = [Match]()
        var seen = Set<String>()
        var claims = [String:(value:String,match:Match)]()
        func result(_ items:[Match],_ issue:Evidence.Issue? = nil) -> Evidence {
            Evidence(title:"App help · Unverified",sources:items.map(\.source),
                     passages:items.map(\.passage),issue:issue,publisher:false)
        }
        for document in catalogue.documents {
            try Task.checkCancellation()
            for row in document.reference.rankedSentences(question) {
                try Task.checkCancellation()
                let hit = Match(score:row.score,source:document.name,passage:row.passage)
                if let fact = claim(row.passage.text) {
                    if let old = claims[fact.key], old.value != fact.value {
                        return result([old.match,hit],.conflict)
                    }
                    claims[fact.key] = (fact.value,hit)
                }
                if seen.insert(row.passage.text).inserted { hits.append(hit) }
            }
        }
        try Task.checkCancellation()
        // Swift's stable sort preserves catalogue order and position on equal scores.
        hits.sort { $0.score > $1.score }
        if catalogue.incomplete || catalogue.documents.contains(where:{ $0.reference.truncated }) {
            return result(Array(hits.prefix(2)),.incomplete)
        }
        return hits.isEmpty ? nil : result(Array(hits.prefix(4)))
    }

    // Only remove a literal mention of the active product in a clear app position.
    // Version numbers, feature names and references to other apps stay in the query.
    nonisolated static func localQuestion(_ question:String, app:String) -> String {
        guard !app.isEmpty, app.utf8.count <= 128, question.utf8.count <= 2048 else { return question }
        let name = app.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        guard name.count >= 2, name.contains(where: { $0.isLetter }) else { return question }
        let text = question.lowercased().trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        for preposition in ["in ","using ","with ","on "] {
            let phrase = preposition + name
            if text.hasSuffix(" " + phrase) { return String(text.dropLast(phrase.count + 1)) }
            if text.hasPrefix(phrase + ", ") { return String(text.dropFirst(phrase.count + 2)) }
        }
        return question
    }

    func evidence(question:String, appURL:URL?, appName:String = "", publisher:PublisherChapter?,
                  authorised: @MainActor () -> Bool, current: @MainActor () -> Bool,
                  local: @escaping @Sendable (URL) throws -> BundledManual.Catalogue = { try BundledManual.catalogue(in:$0) },
                  download: @escaping @Sendable (PublisherChapter) async throws -> LessonReference = { try await PublisherManual.fetch(chapter:$0) }) async -> Evidence? {
        let token = UUID()
        revision = token
        func valid() -> Bool { !Task.isCancelled && revision == token && current() }
        guard valid() else { return nil }
        if let url = appURL {
            let worker = Task.detached(priority:.userInitiated) {
                try Self.lookup(Self.localQuestion(question,app:appName),catalogue:local(url))
            }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard valid() else { return nil }
                if let result { return result }
            } catch {
                guard valid() else { return nil }
                return Evidence(title:"App help · Unverified",sources:[],passages:[],issue:.incomplete,publisher:false)
            }
        }
        guard let publisher, publisher.valid, PublisherChapter.permitsLookup(question), valid(), authorised() else { return nil }
        let id = publisher.url.absoluteString
        if cache?.key != id {
            guard let reference = try? await download(publisher), valid(), authorised() else { return nil }
            cache = (id,reference)
        }
        guard let cache, cache.key == id, valid(), authorised() else { return nil }
        let worker = Task.detached(priority:.userInitiated) { cache.reference.supportingPassages(question) }
        let passages = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard valid(), authorised() else { return nil }
        guard cache.reference.truncated || !passages.isEmpty else { return nil }
        return Evidence(title:publisher.title,sources:Array(repeating:id,count:passages.count),passages:passages,
                        issue:cache.reference.truncated ? .incomplete : nil,publisher:true)
    }
}
