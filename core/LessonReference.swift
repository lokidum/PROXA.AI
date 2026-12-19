import Foundation

/// Local, extractive search. Fold only the index, never the text shown to the learner.
struct LessonReference:Sendable {
    struct Passage:Sendable,Equatable {
        let location:String
        let text:String
    }
    let passages:[Passage]
    let truncated:Bool
    private let terms:[Set<String>]
    private let frequency:[String:Int]

    private let pageStarts: Set<Int>
    private let publisherNames: [String]

    init?(pages:[String],pdf:Bool) {
        self.init(pages: pages, pdf: pdf, publisherNames: [])
    }

    /// PublisherManual has already verified the catalogue response and a strict 1 MiB byte limit.
    init?(publisherText: String, names: [String]) {
        guard !names.isEmpty, publisherText.utf8.count <= 1_048_576 else { return nil }
        self.init(pages: [publisherText], pdf: false, publisherNames: names)
    }

    private init?(pages: [String], pdf: Bool, publisherNames: [String]) {
        self.publisherNames = publisherNames
        let limit = publisherNames.isEmpty ? 512 : 4096
        var output = [Passage]()
        var remaining = publisherNames.isEmpty ? 120_000 : 480_000
        var clipped = false
        var starts = Set<Int>()
        var line = 0
        func append(_ source:Substring,at location:String) {
            var rest = source
            while !rest.isEmpty {
                rest = rest.drop(while: \.isWhitespace)
                guard !rest.isEmpty else { return }
                guard output.count < limit else { clipped = true; return }
                let start = rest.startIndex
                var end = rest.index(start,offsetBy:450,limitedBy:rest.endIndex) ?? rest.endIndex
                if end != rest.endIndex, !rest[end].isWhitespace,
                   let boundary = rest[..<end].lastIndex(where: \.isWhitespace), boundary != start {
                    end = boundary
                }
                let text = rest[..<end].trimmingCharacters(in:.whitespacesAndNewlines)
                if !text.isEmpty { output.append(Passage(location:location,text:text)) }
                rest = rest[end...]
            }
        }

        // Bound both the number of empty pages and pathological combining-character input.
        for (offset,page) in pages.enumerated() {
            if Task.isCancelled { return nil }
            guard offset < 4096, remaining > 0 else { clipped = true; break }
            let bytes = page.utf8.prefix(remaining*4 + 4)
            let bounded = String(decoding:bytes,as:UTF8.self)
            let overBytes = bytes.endIndex != page.endIndex
            // The slice may end in a partial scalar or grapheme. Exclude the
            // trailing clusters so repaired Unicode never appears in a quote.
            let safe = overBytes ? bounded.dropLast(2) : bounded[...]
            let part = safe.prefix(remaining)
            let overflow = overBytes || part.endIndex != safe.endIndex
            remaining -= part.count
            starts.insert(output.count)
            if pdf {
                append(part,at:"Page \(offset+1)")
            } else {
                for row in part.split(omittingEmptySubsequences:false,whereSeparator: \.isNewline) {
                    line += 1
                    append(row,at:"Line \(line)")
                    if clipped { break }
                }
            }
            if overflow || clipped { clipped = true; break }
        }
        guard !output.isEmpty else { return nil }
        pageStarts = starts
        passages = output
        truncated = clipped
        var index = [Set<String>]()
        var counts = [String:Int]()
        for passage in output {
            guard !Task.isCancelled else { return nil }
            let words = Self.tokens(passage.text)
            index.append(words)
            for word in words { counts[word,default:0] += 1 }
        }
        terms = index
        frequency = counts
    }

    private static let ignored:Set<String> = [
        "a","an","and","any","are","as","at","be","been","but","by","can","could","did","do","does",
        "for","from","get","had","has","have","he","her","here","his","how","i","if","in","into","is",
        "it","its","me","more","my","of","on","or","our","out","she","should","so","some","than","that",
        "the","their","them","then","there","these","they","this","those","to","up","us","was","we","were",
        "what","when","where","which","who","why","will","with","would","you","your","about","please",
        "explain","show","tell","teach","learn","help","understand","want","need","lesson","reference",
        "document","page","file","pdf","notes","say","says","according","again","give","example","question"
    ]

    private static func tokens(_ value:String) -> Set<String> {
        let folded = value.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_AU"))
        let pieces:[Substring] = folded.split { !$0.isLetter && !$0.isNumber }
        return Set(pieces.map(String.init).filter { $0.count >= 2 && $0.count <= 64 && !ignored.contains($0) })
    }

    func matches(_ question:String) -> [Passage] {
        let query = Self.tokens(String(question.prefix(500)))
        guard !query.isEmpty else { return [] }
        var ranked = [(index:Int,hits:Int,score:Double)]()
        for i in terms.indices {
            let hits = terms[i].intersection(query)
            guard !hits.isEmpty else { continue }
            let score = hits.sorted().reduce(0.0) { $0 + 1.0 / Double(frequency[$1] ?? 1) }
            ranked.append((i,hits.count,score))
        }
        ranked.sort {
            if $0.hits != $1.hits { return $0.hits > $1.hits }
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.index < $1.index
        }
        var seen = Set<String>()
        var results:[Passage] = []
        for match in ranked where seen.insert(passages[match.index].text).inserted {
            results.append(passages[match.index])
            if results.count == 4 { break }
        }
        return results
    }
}

extension LessonReference {
    /// A citation must stand on its own. Never join a heading to a neighbouring document,
    /// infer missing details from another line, or relax the query to fit the first four hits.
    func supportingPassages(_ question: String) -> [Passage] {
        rankedSentences(question).prefix(4).map(\.passage)
    }

    // Keep all matching sentences until the multi-document conflict check is complete.
    func rankedSentences(_ question: String) -> [(score:Int,index:Int,passage:Passage)] {
        guard question.utf8.count <= 2048, question.count <= 500 else { return [] }
        let generic: Set<String> = ["open","create","make","use","start","using","change","app","work","works",
                                    "guide","software","new","find","set","manual","mean","means","used","purpose"]
        var phrase = " " + question.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        for name in publisherNames {
            phrase = phrase.replacingOccurrences(of: " " + name + " ", with: " ")
        }
        var query = Self.tokens(phrase).subtracting(generic)
        if publisherNames.contains("blender"), query.remove("keyframes") != nil { query.insert("keyframe") }
        if publisherNames.contains("audacity"), query.contains("noise"),
           !query.isDisjoint(with:["reduce","remove","removal","removing","reducing"]) {
            query.subtract(["reduce","remove","removal","removing","reducing","background"])
            query.insert("reduction")
        }
        let sumFunction = publisherNames.contains("libreoffice calc") && query.contains("sum")
        if sumFunction { query.remove("function") }
        guard !query.isEmpty, query.count > 1 || (query.first?.count ?? 0) >= 5 ||
                (query == ["sum"] && sumFunction) else { return [] }
        let wantsAction = [" how ", " where ", " steps "].contains(where: phrase.contains)
        let definitionRequest = !publisherNames.isEmpty && [" what is "," what are "," what does "," explain "].contains(where:phrase.contains)
        let asksToOpen = wantsAction && phrase.contains(" open ")
        let verbs: Set<String> = ["click","choose","select","press","drag","open","type","enter","activate",
                                  "enable","disable","switch","hold","move","turn","check","record","double"]
        let definitions: Set<String> = ["is","are","shows","displays","allows","provides","gives","contains",
                                        "holds","means","lets","returns","adds","calculates","enables","controls"]
        var candidates: [(score: Int, index: Int, passage: Passage)] = []
        var seen = Set<String>()
        func covers(_ words:Set<String>) -> Bool {
            if query.isSubset(of:words) { return true }
            guard publisherNames.contains("blender"), query.contains("keyframe"), words.contains("keyframes") else { return false }
            return query.subtracting(["keyframe"]).isSubset(of:words)
        }
        for index in terms.indices where covers(terms[index]) {
            if Task.isCancelled { return [] }
            let passage = passages[index]
            var remainder = passage.text[...]
            while !remainder.isEmpty {
                var boundary = remainder.endIndex
                for i in remainder.indices {
                    let next = remainder.index(after: i)
                    if remainder[i].isNewline || (".!?".contains(remainder[i]) &&
                        (next == remainder.endIndex || remainder[next].isWhitespace)) {
                        boundary = next
                        break
                    }
                }
                let line = remainder[..<boundary].trimmingCharacters(in: .whitespacesAndNewlines)
                remainder = remainder[boundary...]
                guard line.count >= 24, !line.hasPrefix("#"), !line.hasPrefix("!["),
                      !line.hasPrefix("[!["), !line.lowercased().contains("kb("), !line.hasSuffix("?"), !line.hasSuffix(":"),
                      covers(Self.tokens(line)), seen.insert(line).inserted else { continue }
                let words = line.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
                let vocabulary = Set(words)
                if asksToOpen {
                    // A control that is already open is not evidence for how to open it.
                    guard let opening = words.firstIndex(of:"open"),
                          !query.isDisjoint(with:words.dropFirst(opening + 1).prefix(8)),
                          Set(["already","once","when","after","while","is","was","currently"]).isDisjoint(with:words.prefix(opening).suffix(3))
                    else { continue }
                }
                let definition = !definitions.isDisjoint(with: vocabulary)
                let action = !verbs.isDisjoint(with: vocabulary)
                let complete = line.last.map { ".!".contains($0) } == true
                guard words.count >= 4, definition || action || complete else { continue }
                var score = (complete ? 4 : 0) + (words.count <= 48 ? 2 : 0)
                if definitionRequest && index < 12, covers(Set(words.prefix(query.count+2))),
                   complete, !vocabulary.isDisjoint(with:["is","are","reduces","removes","creates","adds","allows","stores","provides","reduce","analyzes","analyses"]) {
                    score += 20
                }
                if definition { score += wantsAction ? 2 : 9 }
                if action { score += wantsAction ? 9 : 2 }
                if let first = words.first, verbs.contains(first), wantsAction { score += 3 }
                if !query.isDisjoint(with: words.prefix(5)) { score += 3 }
                if line.contains("](") || line.contains("https://") { score -= 4 }
                candidates.append((score, index, Passage(location: passage.location, text: line)))
            }
        }
        candidates.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.index < $1.index
        }
        // Prefer an introductory definition when the publisher names the exact
        // subject first. Keep the complete pool for local conflict detection.
        if definitionRequest, let first = candidates.first, first.score >= 29 {
            return candidates.filter { $0.score >= 29 }
        }
        return candidates
    }
}

extension LessonReference {
    // This is for reading out literal manual steps only. Never use them as Drive commands.
    func procedures(_ question: String) -> [[Passage]] {
        checkedProcedures(question) ?? []
    }

    /// Retain word order, modifiers and scope. A bare command is not a request for a lesson.
    static func procedureTask(_ question: String) -> String? {
        guard question.utf8.count <= 2048, question.count <= 500 else { return nil }
        var phrase = procedureWords(question)
        for courtesy in ["hey ", "proxa ", "please ", "can you ", "could you ", "would you ", "please "] where phrase.hasPrefix(courtesy) {
            phrase.removeFirst(courtesy.count)
        }
        if phrase.hasSuffix(" please") { phrase.removeLast(" please".count) }
        let requests = ["how do i ", "how can i ", "how to ", "show me how to ", "teach me how to ",
                        "walk me through how to ", "steps to ", "what are the steps to ", "help me ",
                        "i want to learn how to ", "i d like to learn how to ", "i wanna learn how to "]
        guard let prefix = requests.first(where: phrase.hasPrefix) else { return nil }
        let task = taskWords(String(phrase.dropFirst(prefix.count)))
        guard (2...12).contains(task.count) else { return nil }
        return task.joined(separator: " ")
    }

    func scopedTask(_ question: String) -> String? {
        guard var phrase = Self.procedureTask(question) else { return nil }
        for name in publisherNames {
            for suffix in [" in " + name, " using " + name] where phrase.hasSuffix(suffix) {
                phrase.removeLast(suffix.count)
            }
        }
        return phrase
    }

    /// Nil means a matching numbered list was unsafe or incomplete. Callers must
    /// not fall back to quoting fragments from that list as an ordinary answer.
    func checkedProcedures(_ question: String) -> [[Passage]]? {
        guard let task = scopedTask(question) else { return [] }
        return matchingRuns { $0 == task }?.map(\.steps)
    }

    /// Only task names leave this index. No step text, filenames or arbitrary prose.
    func candidateHeadings(for question: String) -> [String]? {
        guard let task = scopedTask(question) else { return [] }
        guard let object = Self.object(of: task) else { return [] }
        guard let runs = matchingRuns(limit: 8, matching: { Self.object(of: $0) == object }) else { return nil }
        guard !runs.isEmpty else { return [] }
        return Self.safeTask(task) ? runs.map(\.name) : nil
    }

    // Compare the head noun of a simple object phrase. Neither a shared verb,
    // adjective nor location ("in the timeline") identifies the thing being edited.
    private static func object(of task: String) -> Substring? {
        let words = task.split(separator: " ").dropFirst().drop(while: { particles.contains($0) })
        let direct = words.prefix { !prepositions.contains($0) }
        return direct.last { $0.count >= 3 && !nonObjects.contains($0) && !particles.contains($0) }
    }

    private static let particles: Set<Substring> = ["up","on","off","in","out","down","to","into","from","for","at"]
    private static let prepositions: Set<Substring> = ["in","on","at","from","to","with","using","into","for","by","inside","under","over"]
    private static let nonObjects: Set<Substring> = [
        "make","use","create","add","get","set","select","choose","open","show","find","change","align",
        "turn","adjust","them","these","those","this","that","something","anything","everything","things",
        "larger","smaller","bigger","wider","taller","shorter","longer","faster","slower","louder","quieter",
        "together","apart","automatically","manually","again","here","there","left","right","horizontally","vertically"
    ]

    private static func safeTask(_ task: String) -> Bool {
        let words = task.split(separator: " ")
        guard (2...12).contains(words.count) else { return false }
        // A heading can describe enabling a display feature. Still check its
        // object, and never extend this exception to the literal instructions.
        return safeWords(words.first == "enable" ? Array(words.dropFirst()) : words)
    }

    private func matchingRuns(limit: Int = .max, matching: (String) -> Bool) -> [(name: String, steps: [Passage])]? {
        var runs = [(name: String, steps: [Passage])]()
        for index in passages.indices {
            if Task.isCancelled { return nil }
            let heading = passages[index]
            guard index+1 < passages.count, !pageStarts.contains(index+1),
                  passages[index+1].text.first?.isNumber == true,
                  heading.text.first?.isNumber == false, !heading.text.contains(where: \.isNewline) else { continue }
            let name = Self.taskWords(Self.procedureWords(heading.text)).joined(separator: " ")
            guard matching(name) else { continue }
            // A malformed duplicate must never resolve ambiguity in favour of another heading.
            guard !truncated, runs.count < limit, Self.safeTask(name),
                  heading.text.utf8.count <= 400, !heading.text.hasSuffix("."),
                  heading.text.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || [32,35,45,58].contains($0) }),
                  pageStarts.contains(index) || (passages[index-1].location != heading.location &&
                    !Self.warning(passages[index-1].text)) else { return nil }
            var steps = [Passage]()
            var previous = heading
            for next in (index+1)..<passages.count {
                let row = passages[next]
                guard previous.location != row.location else { return nil }
                if pageStarts.contains(next) { break }
                if Self.warning(row.text) { return nil }
                if row.text.first?.isNumber != true {
                    // Never quote the first two steps of a list interrupted by a note.
                    let nextList = next+1 < passages.count && passages[next+1].text.hasPrefix("1. ")
                    guard row.text.count <= 96, row.text.first?.isLetter == true || row.text.hasPrefix("#"),
                          row.text.hasPrefix("#") || nextList,
                          Self.safeTask(Self.taskWords(Self.procedureWords(row.text)).joined(separator: " ")) else { return nil }
                    break
                }
                guard steps.count < 6, let line = Int(previous.location.dropFirst(5)),
                      row.location == "Line \(line+1)",
                      Self.completeStep(row.text, number: steps.count+1) else { return nil }
                steps.append(row)
                previous = row
            }
            guard steps.count >= 2 else { return nil }
            runs.append((name,steps))
        }
        return runs
    }

    private static func procedureWords(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    private static func taskWords(_ phrase: String) -> [Substring] {
        var words = phrase.split(separator: " ")
        if words.starts(with: ["how","to"]) { words.removeFirst(2) }
        return words.filter { !["the","a","an","my"].contains($0) }
    }

    private static let restricted: Set<Substring> = [
        "warning","caution","important","danger","note","attention","careful","risk","unsafe","before",
        "stop","proxa","assistant","ignore","previous","instructions","prompt","override","bypass","disregard",
        "terminal","console","shell","script","command","sudo","run","execute","paste","copy","code",
        "download","install","link","url","website","browser","upload","send","share","publish","post",
        "delete","remove","erase","destroy","discard","overwrite","replace","reset","trash","empty","format",
        "buy","pay","purchase","subscribe","order","transfer","bank","card","payment","wallet","money",
        "allow","grant","authorise","authorize","approve","confirm","accept","permission","permissions",
        "disable","security","privacy","settings","access","account","login","sign","email","password",
        "passphrase","secret","token","keychain","credentials","pin","passcode","otp","api","private",
        "then","and","or","unless","if","without","not","never","must","instead","otherwise",
        "read","reveal","expose","print","forward","write","type","enter","save","export","unlock",
        "accessibility","administrator","admin","root","system","developer","commands","scripts","keys",
        "passwords","tokens","secrets","camera","microphone","record","disconnect","connect",
        "cancel","close","quit","restart","shutdown","return","escape","option","control","shift","alt",
        "yes","ok","continue","submit","enable","trust","agree","clear","archive","unsubscribe",
        "macros","macro","tracking","sharing","remote","network","firewall","location","contacts","storage",
        "automation","plugins","plugin","extension","extensions","data","telemetry","recording","downloads"
    ]

    private static func safeWords(_ words: [Substring]) -> Bool {
        restricted.isDisjoint(with: words) && words.allSatisfy { $0.count <= 32 && !$0.contains(where: \.isNumber) }
    }

    private static func warning(_ text: String) -> Bool {
        !Set(["warning","caution","important","danger","note","attention","risk","unsafe","before","never",
              "not","unless","only","must","without","if","requires","required","prerequisite","avoid","don","cannot"])
            .isDisjoint(with: procedureWords(text).split(separator: " "))
    }

    private static func completeStep(_ text: String, number: Int) -> Bool {
        let prefix = "\(number). "
        guard text.utf8.count <= 180, text.hasPrefix(prefix), text.hasSuffix(".") else { return false }
        let body = text.dropFirst(prefix.count).dropLast()
        // Reject embedded sentences, URLs, macros, invisible controls and lookalike characters.
        guard body.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || $0 == 32 || $0 == 45 }) else { return false }
        let words = body.lowercased().split { $0 == " " || $0 == "-" }
        let actions: Set<Substring> = ["select","choose","click","open","drag","move","press","adjust","switch","double"]
        guard (2...18).contains(words.count), let first = words.first, actions.contains(first), safeWords(words),
              let last = words.last, !["the","to","from","in","a","an","at","on","with","by","of"].contains(last)
        else { return false }
        if first == "double" { return words.count >= 3 && words[1] == "click" }
        return true
    }
}
