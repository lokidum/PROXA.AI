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
    }

    private static let entries:[PublisherGuide:[Entry]] = ChapterIndex.paths.mapValues { paths in
        paths.map { path in
            let name = label(path)
            let parent = path.split(separator:"/").dropLast().joined(separator:" ")
            return Entry(path:path,words:tokens(name),parent:tokens(parent),name:name)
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
        guard permitsLookup(question) else { return nil }
        let phrase = " " + question.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator:" ") + " "
        let terms = tokens(question)
        if guide == .audacity && terms.contains("noise") {
            if !terms.isDisjoint(with:["remove","reduce","clean","removal","suppress","reducing","removing"]) {
                guard terms.isDisjoint(with:["gate","generate","add","reverb","compressor"]) else { return nil }
                return Self(.audacity,path:"noise_reduction.html")
            }
            if !terms.contains("reduction") && !terms.contains("gate") &&
               terms.isDisjoint(with:["generate","generator","add","white","pink","brown"]) { return nil }
        }
        if guide == .blender && !terms.isDisjoint(with:["strip","strips"]) &&
           !terms.isDisjoint(with:["split","move","cut"]) { return Self(guide) }
        if guide == .ableton && !terms.isDisjoint(with:["record","recording","overdub"]) &&
           !terms.isDisjoint(with:["clip","clips"]) { return Self(guide) }
        var best = 0
        var selected:String?
        for entry in entries[guide] ?? [] {
            guard !entry.words.isEmpty, entry.words.isSubset(of:terms),
                  entry.words.count >= 2 || entry.words.contains(where:{ $0.count >= 4 }) else { continue }
            if guide == .blender {
                if entry.path.contains("/osl/") && !terms.contains("osl") { continue }
                if entry.path.contains("/geometry_nodes/") && !phrase.contains(" geometry nodes ") { continue }
                if entry.path.contains("/shader_nodes/") && !phrase.contains(" shader nodes ") { continue }
            }
            let exact = phrase.contains(" " + entry.name + " ")
            let score = entry.words.count * 10 + (exact ? 4 : 0) + min(3,entry.parent.intersection(terms).count)
            if score > best {
                selected = entry.path
                best = score
            } else if score == best { selected = nil }
        }
        if best == 0 { return guide.covers(question) ? Self(guide) : nil }
        guard let selected, let chapter = Self(guide,path:selected) else { return nil }
        return chapter.url == guide.url ? Self(guide) : chapter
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
        return !words.isEmpty && words.isSubset(of:Self.tokens(heading))
    }
}
