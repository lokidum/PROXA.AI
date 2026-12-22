import Foundation

func runVocabularyTests() {
    typealias Entry = Vocabulary.Entry
    var vocabulary = Vocabulary()
    func add(_ heard: String, _ spelling: String, saved: Bool = false) -> Bool {
        guard let entry = Entry(heard: heard, spelling: spelling, saved: saved) else { return false }
        return vocabulary.put(entry)
    }
    for invalid in ["", " ", "a_b", "hello1", "a.b", "a-b", "a\nb", "a\tb", "a\u{200B}b", "a\u{202E}b",
                    "a\u{FE0F}", "🦘", String(repeating: "a", count: 81)] {
        check(!add(invalid, "Name"), "reject malformed source")
    }
    for invalid in ["", " ", "___", "x\ny", "a\u{200B}b", "a\u{202E}b", "a\u{7F}b", "https://x", String(repeating: "a", count: 81)] {
        check(!add("name", invalid), "reject unsafe replacement")
    }
    check(vocabulary.entries.isEmpty, "no partial insertions")
    check(add("  New   Nick ", " Nunik ", saved: true), "add phrase")
    check(add("new", "Neu"), "add overlapping shorter word")
    check(add("Nunik", "Nunik Co"), "allow chained source")
    check(vocabulary.lookup(" NEW nick ")?.spelling == "Nunik", "normalised lookup")
    // One step over the words as said, longest heard form first. A spelling written exactly is kept, so a
    // written "Nunik" stays and a pair's output is never fed to another pair; a spoken "nunik" still gets its pair.
    check(vocabulary.applying(to: "New  nick, new Nick. New Nunik!") == "Nunik, Nunik. Neu Nunik!", "longest first and stable")
    check(vocabulary.applying(to: "nunik") == "Nunik Co", "spoken nunik gives Nunik Co")
    check(vocabulary.applying(to: "nunik's site") == "Nunik Co's site", "possessive kept after a replacement")
    check(vocabulary.applying(to: "Nunik Co is here") == "Nunik Co is here", "a written spelling is not replaced again")
    check(vocabulary.applying(to: "New, Nick. New\nNick. “new nick”") == "Neu, Nick. Neu\nNick. “Nunik”", "preserve punctuation and line boundaries")
    check(add("new NICK", "NUNIK"), "update existing phrase")
    check(vocabulary.entries.count == 3 && vocabulary.lookup("new nick")?.saved == false, "replace entry without duplicates")
    vocabulary.remove("New   Nick")
    check(vocabulary.lookup("new nick") == nil && vocabulary.entries.count == 2, "remove by canonical source")
    let protected = "new2 2new new.com https://new.com/new?q=new @new #new x@new.io new_name my-new newness renew /new/ NEW９ a.new new+"
    check(vocabulary.applying(to: protected) == protected, "leave addresses, identifiers and numbers alone")
    check(vocabulary.applying(to: "new's and new’s") == "Neu's and Neu’s", "a possessive keeps its mark after a replacement")
    check(add("Café", "Coffee") && add("東京", "Tokyo"), "Unicode sources")
    check(vocabulary.applying(to: "CAFÉ Cafe\u{301} Cafe 東京。 東京都") == "Coffee Coffee Cafe Tokyo。 東京都", "Unicode case folding and boundaries")
    check(add("example", "O’Neill & Co. 2"), "ordinary spelling punctuation")
    let encoded = try! JSONEncoder().encode(vocabulary.entries)
    check((try? JSONDecoder().decode([Entry].self, from: encoded)) == vocabulary.entries, "validated vocabulary round trip")
    let unsafe = Data(#"{"heard":"name","spelling":"invalid\ntext","saved":true}"#.utf8)
    check((try? JSONDecoder().decode(Entry.self, from: unsafe)) == nil, "decoding enforces validation")
    check(add("a", "AAA"), "add expansion")
    let prefix = String(repeating: "🦘", count: 498)
    check(vocabulary.applying(to: prefix + " a") == prefix + " AAA", "allow exactly 1000 UTF-16 units")
    check(vocabulary.applying(to: prefix + " a.") == nil, "reject output above 1000 UTF-16 units")
    check(Vocabulary().applying(to: prefix + " hello") == nil, "same limit with no entries")
    vocabulary = Vocabulary()
    for n in 1...100 {
        let name = String(UnicodeScalar(97 + n / 26)!) + String(UnicodeScalar(97 + n % 26)!)
        check(add(name, "Example"), "entry within capacity")
    }
    check(!add("overflow", "Example"), "limit enforced")
    check(add("ab", "Updated") && vocabulary.entries.count == 100, "updates still work at capacity")
    vocabulary.remove("AB")
    check(add("overflow", "Example"), "removing an entry frees a slot")
}
