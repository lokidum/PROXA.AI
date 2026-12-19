import Foundation

/// A new question rechecks the local bundle. The last publisher article is volatile and lesson-scoped.
@MainActor final class GuideResearch {
    static let key = "proxa.learning.publisherLookup"
    struct Evidence: Sendable {
        enum Issue: Sendable {
            case conflict, incomplete, alternatives, rejected, uncertain, unavailable
            var message:String {
                switch self {
                case .unavailable: "The on-device model isn’t available to compare related tasks. Exact guide questions still work."
                case .uncertain: "I found related tasks, but I couldn’t tell which one you meant. What would you like to change?"
                case .rejected: "I couldn’t verify the full sequence, so I won’t suggest individual steps."
                case .alternatives: "I found several sets of steps. Ask about a more specific task."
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
        var menuInstruction:String? = nil
        var ordered = false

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
        var lesson:Evidence?
        var hits = [Match]()
        var seen = Set<String>()
        var claims = [String:(value:String,match:Match)]()
        func result(_ items:[Match],_ issue:Evidence.Issue? = nil) -> Evidence {
            Evidence(title:"App help · Unverified",sources:items.map(\.source),
                     passages:items.map(\.passage),issue:issue,publisher:false)
        }
        for document in catalogue.documents {
            try Task.checkCancellation()
            guard let runs = document.reference.checkedProcedures(question) else {
                return result([],.rejected)
            }
            for steps in runs {
                guard lesson == nil else { return result([],.alternatives) }
                lesson = Evidence(title:"App help · Unverified",sources:Array(repeating:document.name,count:steps.count),
                                  passages:steps,issue:nil,publisher:false,ordered:true)
            }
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
        if let lesson {
            guard hits.allSatisfy({ $0.source == lesson.sources.first }) else { return result([],.alternatives) }
            return lesson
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

    // Both exact and semantic passes see the same immutable, complete snapshot.
    private nonisolated static func related(_ question:String, catalogue:BundledManual.Catalogue,
                                            select:TaskMatcher.Select?, allowOtherSource:Bool = false) async throws -> Evidence? {
        guard let task = catalogue.documents.first?.reference.scopedTask(question) else { return nil }
        func hold(_ issue:Evidence.Issue) -> Evidence {
            Evidence(title:"App help · Unverified",sources:[],passages:[],issue:issue,publisher:false)
        }
        var headings = [String]()
        for document in catalogue.documents {
            try Task.checkCancellation()
            guard let names = document.reference.candidateHeadings(for:question) else { return hold(.rejected) }
            for name in names {
                guard headings.count < 8, !headings.contains(name) else { return hold(.alternatives) }
                headings.append(name)
            }
        }
        guard !headings.isEmpty else { return nil }
        try Task.checkCancellation()
        guard headings.contains(where:{ TaskMatcher.compatible(task,with:$0) }) else {
            return allowOtherSource ? nil : hold(.uncertain)
        }
        if select == nil && !TaskMatcher.available { return hold(.unavailable) }
        let id:Int
        if let select { id = await select(task,headings) }
        else { id = await TaskMatcher.choose(task,headings) }
        try Task.checkCancellation()
        guard (1...headings.count).contains(id), TaskMatcher.compatible(task,with:headings[id-1]) else {
            return hold(.uncertain)
        }
        let selected = headings[id-1]
        guard var lesson = try lookup("How do I " + selected,catalogue:catalogue) else { return hold(.uncertain) }
        if lesson.issue != nil { return lesson }
        guard lesson.ordered else { return hold(.uncertain) }
        lesson = Evidence(title:"App help · Unverified · " + selected,sources:lesson.sources,
                          passages:lesson.passages,issue:nil,publisher:false,ordered:true)
        return lesson
    }

    func evidence(question:String, appURL:URL?, appName:String = "", publisher:PublisherChapter?,
                  authorised: @MainActor () -> Bool, current: @MainActor () -> Bool,
                  select: TaskMatcher.Select? = nil,
                  local: @escaping @Sendable (URL) throws -> BundledManual.Catalogue = { try BundledManual.catalogue(in:$0) },
                  download: @escaping @Sendable (PublisherChapter) async throws -> LessonReference = { try await PublisherManual.fetch(chapter:$0) }) async -> Evidence? {
        let token = UUID()
        revision = token
        func valid() -> Bool { !Task.isCancelled && revision == token && current() }
        guard valid() else { return nil }
        if let url = appURL {
            let worker = Task.detached(priority:.userInitiated) { () throws -> Evidence? in
                let catalogue = try local(url)
                let scoped = Self.localQuestion(question,app:appName)
                if let exact = try Self.lookup(scoped,catalogue:catalogue) { return exact }
                return try await Self.related(scoped,catalogue:catalogue,select:select,allowOtherSource:publisher != nil)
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
        let stepsTask = Task.detached(priority:.userInitiated) {
            cache.reference.checkedProcedures(Self.localQuestion(question,app:publisher.title.components(separatedBy:" · ")[0]))
        }
        let checked = await withTaskCancellationHandler { await stepsTask.value } onCancel: { stepsTask.cancel() }
        guard valid(), authorised() else { return nil }
        guard let runs = checked else {
            return Evidence(title:publisher.title,sources:[],passages:[],issue:.rejected,publisher:true)
        }
        if !cache.reference.truncated, let steps = runs.first {
            guard runs.count == 1 else {
                return Evidence(title:publisher.title,sources:[],passages:[],issue:.alternatives,publisher:true)
            }
            return Evidence(title:publisher.title,sources:Array(repeating:id,count:steps.count),
                            passages:steps,issue:nil,publisher:true,ordered:true)
        }
        if !cache.reference.truncated, let menu = publisher.menuStep(question,reference:cache.reference) {
            return Evidence(title:publisher.title,sources:[id],passages:[menu.passage],issue:nil,
                            publisher:true,menuInstruction:menu.instruction)
        }
        let worker = Task.detached(priority:.userInitiated) {
            cache.reference.supportingPassages(publisher.searchQuestion(question))
        }
        let passages = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard valid(), authorised() else { return nil }
        if !cache.reference.truncated && passages.isEmpty {
            // Reuse only the already authorised article. No follow-up requests.
            let semantic = Task.detached(priority:.userInitiated) {
                let scoped = Self.localQuestion(question,app:publisher.title.components(separatedBy:" · ")[0])
                let catalogue = BundledManual.Catalogue(documents:[(cache.reference,id)],incomplete:false)
                return try? await Self.related(scoped,catalogue:catalogue,select:select)
            }
            let result = await withTaskCancellationHandler { await semantic.value } onCancel: { semantic.cancel() }
            guard valid(), authorised(), let result else { return nil }
            return Evidence(title:publisher.title,sources:result.sources,passages:result.passages,
                            issue:result.issue,publisher:true,ordered:result.ordered)
        }
        return Evidence(title:publisher.title,sources:Array(repeating:id,count:passages.count),passages:passages,
                        issue:cache.reference.truncated ? .incomplete : nil,publisher:true)
    }
}

extension PublisherChapter {
    /// The URL already identifies the video sequencer. Preserve additional task qualifiers.
    func searchQuestion(_ question:String) -> String {
        guard guide == .blender, path?.hasPrefix("video_editing/") == true else { return question }
        return question.replacingOccurrences(of:" in the sequencer",with:"",options:.caseInsensitive)
    }

    /// Read a single, unambiguous menu path from Blender’s reference block.
    /// The menu and action must match the reviewed catalogue route. Never execute either.
    func menuStep(_ question:String,reference:LessonReference) -> (instruction:String,passage:LessonReference.Passage)? {
        guard guide == .blender, let path, path.contains("/editing/"), valid, !reference.truncated,
              PublisherChapter.permitsLookup(question) else { return nil }
        func words(_ text:String) -> [String] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let request = words(question)
        guard ["how","where","show","teach"].contains(request.first ?? "") else { return nil }
        let subject = choiceLabel.components(separatedBy:" · ")[0]
        let terms = Set(words(subject))
        let support:Set<String> = ["how","where","is","do","i","can","the","a","an","use","in","blender","5","0","to","me","show","teach","selected","my","edit","mode","tool","menu"]
        let context:Set<String>
        let menu:String
        if path.contains("/bones/") { context = ["armature","bone","bones"]; menu = "Armature" }
        else if path.contains("/edge/") { context = ["edge","edges","mesh"]; menu = "Edge" }
        else if path.contains("/mesh/") { context = ["mesh","meshes"]; menu = "Mesh" }
        else { return nil }
        let requested = Set(request)
        guard !terms.isEmpty, terms.isSubset(of:requested), requested.isSubset(of:support.union(terms).union(context)),
              terms.isDisjoint(with:["delete","remove","clear","purge","erase","reset"]) else { return nil }
        let rows = Array(reference.passages.prefix(24))
        guard rows.count >= 6, rows[1].text == "Reference", rows[2].text == "Mode:", rows[3].text == "Edit Mode" else { return nil }
        var matches = [LessonReference.Passage]()
        for i in 5..<rows.count where rows[i-1].text == "Menu:" {
            let parts = rows[i].text.components(separatedBy:" ‣ ")
            guard parts.count == 2, parts[0] == menu, parts[1].allSatisfy({ $0.isLetter || $0 == " " }),
                  words(parts[1]).starts(with:words(subject)), Set(words(parts[1])).isSubset(of:terms.union(context)) else { continue }
            matches.append(rows[i])
        }
        guard matches.count == 1, let passage = matches.first else { return nil }
        let item = passage.text.components(separatedBy:" ‣ ")[1]
        return ("In Edit Mode, open the " + menu + " menu and choose " + item + ".",passage)
    }
}
