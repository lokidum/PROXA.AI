import Foundation

/// The only dynamic input selects a row. It can never contribute bytes to an address.
struct PublisherChapter: Equatable, Sendable {
    let guide:PublisherGuide
    let url:URL
    let title:String
    let path:String?
    var isPrimary:Bool { path == nil }

    init(_ guide:PublisherGuide) {
        self.guide = guide
        url = guide.url
        title = guide.title
        path = nil
    }

    init?(_ guide:PublisherGuide, path:String) {
        guard ChapterIndex.paths[guide]?.contains(path) == true,
              let url = Self.address(guide,path:path) else { return nil }
        self.guide = guide
        self.url = url
        self.path = path
        let product = guide.title.components(separatedBy:" · ")[0]
        title = product + " · " + Self.label(path).capitalized
    }

    var choiceLabel: String {
        guard let path else { return title.components(separatedBy: " · ").last ?? title }
        let name = Self.label(path).capitalized
        guard guide == .blender else { return name }
        let parts = path.split(separator: "/").dropLast()
        let relevant = parts.reversed().first { !["editing","properties","generate","deform","relationship","montage","edit"].contains($0) }
        guard let relevant else { return name }
        let context = Self.context(String(relevant)).replacingOccurrences(of: "_", with: " ").capitalized
        return name == context ? name : name + " · " + context
    }

    private static func context(_ word: String) -> String {
        switch word {
        case "bones": "bone"
        case "edges": "edge"
        case "meshes": "mesh"
        case "modifiers": "modifier"
        case "constraints": "constraint"
        case "strips": "strip"
        case "curves": "curve"
        case "vertices": "vertex"
        case "faces": "face"
        case "nodes": "node"
        case "colours", "colour": "color"
        default: word
        }
    }

    static func address(_ guide:PublisherGuide,path:String) -> URL? {
        guard !path.isEmpty, path.utf8.count <= 200, path.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        let root:String
        let stem:String
        switch guide {
        case .audacity:
            guard path.hasSuffix(".html"), !path.contains("/") else { return nil }
            root = "https://manual.audacityteam.org/man/"
            stem = String(path.dropLast(5))
        case .blender:
            guard path.hasSuffix(".html"), path.contains("/") else { return nil }
            root = "https://docs.blender.org/manual/en/5.0/"
            stem = String(path.dropLast(5))
        case .ableton:
            guard path.hasSuffix("/"), !path.dropLast().contains("/") else { return nil }
            root = "https://www.ableton.com/en/live-manual/12/"
            stem = String(path.dropLast())
        default: return nil
        }
        let parts = stem.split(separator:"/",omittingEmptySubsequences:false)
        guard parts.allSatisfy({ part in
            !part.isEmpty && part.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "_" || $0 == "-" }
        }), let url = URL(string:root + path), url.absoluteString == root + path else { return nil }
        return url
    }

    var valid:Bool {
        guard let path else { return url == guide.url }
        return Self.address(guide,path:path) == url && ChapterIndex.paths[guide]?.contains(path) == true
    }

    private static func label(_ path:String) -> String {
        let parts = path.split(separator:"/")
        let leaf = String(parts.last ?? "")
        let last = leaf == "introduction.html" ? String(parts.dropLast().last ?? "") : leaf
        return (last.hasSuffix(".html") ? String(last.dropLast(5)) : last)
            .replacingOccurrences(of:"_",with:" ").replacingOccurrences(of:"-",with:" ")
    }

    private static let generic:Set<String> = [
        "a","an","to","of","and","for","with","in","the","on","how","what","do","can","me","my",
        "i","is","it","app","guide","manual","help","show","teach","learn","explain","using","use",
        "tools","tool","introduction","index","overview","basics","basic","other","common","new",
        "editing","edit","setting","settings","effect","effects","menu","view","audio","video","file",
        "files","live","blender","audacity","ableton","12","5","0","project","projects","track","tracks"
    ]

    private static func tokens(_ text:String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }
            .map(String.init).filter { !generic.contains($0) })
    }

    private struct Entry:Sendable {
        let path:String
        let words:Set<String>
        let parent:Set<String>
        let name:String
        let specialist:String?
        let fullName:String
    }

    private static let entries:[PublisherGuide:[Entry]] = ChapterIndex.paths.mapValues { paths in
        paths.map { path in
            let name = label(path)
            // An introduction inherits its folder name. Do not count that name twice.
            let folders = path.split(separator:"/").dropLast(path.hasSuffix("/introduction.html") ? 2 : 1)
            let parent = folders.joined(separator:" ").replacingOccurrences(of:"_",with:" ")
            let labelWords = Set(name.split(separator:" ").map { context(String($0)) })
            let contextWords = Set(parent.split(separator:" ").map { context(String($0)) }).subtracting(labelWords)
            let specialist = path.contains("/geometry_nodes/") ? "geometry node" :
                path.contains("/shader_nodes/") ? "shader node" : path.contains("/osl/") ? "osl" : nil
            return Entry(path:path,words:tokens(name),parent:contextWords,name:name,specialist:specialist,
                         fullName:parent.isEmpty ? name : parent + " " + name)
        }
    }

    static func permitsLookup(_ text:String) -> Bool {
        guard text.utf8.count <= 2048, !text.contains("://"), !text.contains("@") else { return false }
        let key = " " + text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator:" ") + " "
        let excluded = ["offline","off line","local","locally","private","privately","on device","without",
                        "no","not","never","don t","dont","avoid","stop","disable lookup","keep this here"]
        return !excluded.contains { key.contains(" " + $0 + " ") }
    }

    /// Called only after identifying an explicit product. Exclude general words and
    /// require a unique topic. Parent folders distinguish identically named chapters.
    static func select(_ guide:PublisherGuide, question:String) -> Self? {
        let matches = candidates(guide, question: question)
        return matches.count == 1 ? matches[0] : nil
    }

    static func candidates(_ guide:PublisherGuide, question:String) -> [Self] {
        guard permitsLookup(question) else { return [] }
        let phrase = " " + question.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator:" ") + " "
        let terms = tokens(question)
        if guide == .audacity && terms.contains("noise") {
            if !terms.isDisjoint(with:["remove","reduce","clean","removal","suppress","reducing","removing"]) {
                guard terms.isDisjoint(with:["gate","generate","add","reverb","compressor"]) else { return [] }
                return [Self(.audacity,path:"noise_reduction.html")].compactMap { $0 }
            }
            if !terms.contains("reduction") && !terms.contains("gate") &&
               terms.isDisjoint(with:["generate","generator","add","white","pink","brown"]) { return [] }
        }
        if guide == .blender && !terms.isDisjoint(with:["strip","strips"]) &&
           !terms.isDisjoint(with:["split","move","cut"]) { return [Self(guide)] }
        if guide == .ableton && !terms.isDisjoint(with:["record","recording","overdub"]) &&
           !terms.isDisjoint(with:["clip","clips"]) { return [Self(guide)] }
        let contextWords = Set(phrase.split(separator:" ").map { context(String($0)) })
        let specialist = ["geometry node", "shader node", "osl"].filter {
            phrase.contains(" " + $0 + " ") || phrase.contains(" " + $0 + "s ")
        }
        guard specialist.count <= 1 else { return [] }
        let requestedBranch = specialist.first
        var best = 0
        var selected = [Entry]()
        var excludedLength = 0
        for entry in entries[guide] ?? [] {
            guard entry.words.isSubset(of: terms) else { continue }
            let exact = phrase.contains(" " + entry.name + " ")
            let contextual = !entry.parent.isEmpty && phrase.contains(" " + entry.fullName + " ")
            let branchOverview = entry.specialist == nil && requestedBranch.map { entry.name == $0 + "s" } == true
            if guide == .blender, entry.specialist != requestedBranch, !branchOverview {
                // An exact specialist title must not fall through to a less specific unrelated chapter.
                if exact && entry.specialist != nil {
                    excludedLength = max(excludedLength, entry.name.split(separator:" ").count)
                }
                continue
            }
            let parentHits = entry.parent.intersection(contextWords).count
            let specific = !entry.words.isEmpty && (entry.words.count >= 2 || entry.words.contains { $0.count >= 4 })
            let meaningfulParent = parentHits > 0 && !entry.parent.intersection(contextWords).isSubset(of: generic)
            let namedSection = exact && (entry.name.contains(" ") || guide == .ableton || meaningfulParent)
            guard specific || namedSection || contextual else { continue }
            // The most useful clue is a complete topic with its section. Otherwise reward
            // independent contextual words, without preferring a deeper folder by default.
            let score = (contextual ? 1000 : 0) + (entry.words.count + parentHits) * 10 +
                (exact ? 5 : 0) + (exact ? entry.name.split(separator:" ").count : 0)
            if score > best {
                selected = [entry]
                best = score
            } else if score == best { selected.append(entry) }
        }
        if best == 0 {
            guard requestedBranch == nil, excludedLength == 0, guide.covers(question) else { return [] }
            return [Self(guide)]
        }
        guard selected.count <= 3 else { return [] }
        if excludedLength > 0, let entry = selected.first {
            let length = entry.name.split(separator:" ").count
            guard excludedLength <= length, phrase.contains(" " + entry.name + " ") ||
                !entry.parent.isDisjoint(with: contextWords) else { return [] }
            if excludedLength == length, selected.count == 1,
               entry.parent.isDisjoint(with: contextWords) { return [] }
        }
        let choices = selected.compactMap { entry -> Self? in
            guard let chapter = Self(guide,path:entry.path) else { return nil }
            return chapter.url == guide.url ? Self(guide) : chapter
        }
        guard Set(choices.map(\.choiceLabel)).count == choices.count else { return [] }
        return choices
    }

    /// The verified page already establishes the product. Preserve every other
    /// qualifier, including an unsupported version or a more specific subtopic.
    func tutorQuestion(_ question:String) -> String {
        guard !isPrimary, let name = title.components(separatedBy:" · ").first else { return question }
        let text = question.trimmingCharacters(in:.whitespacesAndNewlines)
        let words = text.hasSuffix("?") ? String(text.dropLast()) : text
        guard let suffix = words.range(of:" in " + name,options:[.caseInsensitive,.backwards,.anchored]),
              suffix.lowerBound != words.startIndex else { return question }
        return String(words[..<suffix.lowerBound]) + (text.hasSuffix("?") ? "?" : "")
    }

    func matchesHeading(_ heading:String) -> Bool {
        guard let path else { return false }
        let words = Self.tokens(Self.label(path))
        if words.isEmpty {
            let actual = heading.lowercased().split { !$0.isLetter && !$0.isNumber }.drop(while:{ $0.allSatisfy(\.isNumber) })
            return actual.joined(separator:" ") == Self.label(path)
        }
        return words.isSubset(of:Self.tokens(heading))
    }
}
