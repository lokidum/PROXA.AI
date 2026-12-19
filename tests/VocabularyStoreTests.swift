import Foundation

func runVocabularyStoreTests() {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory:true)
    let folder = root.appendingPathComponent("support", isDirectory:true)
    let url = folder.appendingPathComponent("vocabulary.json")
    let store = VocabularyStore(directory:folder)
    func rejects(_ body: () throws -> Void) -> Bool {
        do { try body(); return false } catch { return true }
    }
    do {
        try files.createDirectory(at:root, withIntermediateDirectories:false)
        defer { try? files.removeItem(at:root) }
        var rules = try store.load()
        check(rules.entries.isEmpty, "empty vocabulary on first use")
        check(rules.put(Vocabulary.Entry(heard:"sea bird", spelling:"Seabird", saved:false)!), "temporary entry")
        try store.save(rules)
        check(!files.fileExists(atPath:folder.path), "session entries create no storage")
        check(rules.put(Vocabulary.Entry(heard:"new nick", spelling:"Nunik", saved:true)!), "saved entry")
        try store.save(rules)
        let first = try store.load()
        check(first.entries.count == 1 && first.lookup("new nick")?.spelling == "Nunik", "saved round trip")
        let bytes = try Data(contentsOf:url)
        check(!String(decoding:bytes, as:UTF8.self).contains("Seabird"), "temporary pair absent from disk")
        let permissions = try files.attributesOfItem(atPath:url.path)[.posixPermissions] as? NSNumber
        check(permissions?.intValue == 0o600, "owner-only permissions")
        check(rules.put(Vocabulary.Entry(heard:"blue jay", spelling:"Bluejay", saved:true)!), "second saved entry")
        try store.save(rules)
        let second = try store.load()
        check(second.entries.count == 2, "atomic replacement")
        let names = try files.contentsOfDirectory(atPath:folder.path)
        check(names == ["vocabulary.json"], "no temporary copies")
        try store.save(Vocabulary())
        check(!files.fileExists(atPath:url.path), "erase last saved entry")
        let outside = root.appendingPathComponent("outside")
        try bytes.write(to:outside)
        try files.setAttributes([.posixPermissions:0o600], ofItemAtPath:outside.path)
        try files.createSymbolicLink(at:url, withDestinationURL:outside)
        check(rejects { _ = try store.load() }, "refuse symlink reads")
        check(rejects { try store.save(rules) }, "refuse symlink writes")
        check(rejects { try store.save(Vocabulary()) }, "refuse symlink erase")
        try files.removeItem(at:url)
        try files.linkItem(at:outside, to:url)
        check(rejects { _ = try store.load() }, "refuse hard links")
        try files.removeItem(at:url)
        let after = try Data(contentsOf:outside)
        check(after == bytes, "link target unchanged")
        let linked = root.appendingPathComponent("linked")
        try files.createSymbolicLink(at:linked, withDestinationURL:folder)
        check(rejects { try VocabularyStore(directory:linked).save(rules) }, "refuse linked directory")
        try store.save(rules)
        try files.setAttributes([.posixPermissions:0o644], ofItemAtPath:url.path)
        check(rejects { _ = try store.load() }, "reject broad permissions")
        try files.setAttributes([.posixPermissions:0o600], ofItemAtPath:url.path)
        for bad in [Data(), Data("not JSON".utf8), Data(repeating:65,count:262145),
                    Data(#"{"entries":[{"heard":"","spelling":"A"}],"version":1}"#.utf8),
                    Data(#"{"entries":[{"heard":"a","spelling":"A"},{"heard":"a","spelling":"B"}],"version":1}"#.utf8)] {
            try bad.write(to:url)
            check(rejects { _ = try store.load() }, "reject malformed vocabulary")
            check(rejects { try store.save(rules) }, "do not replace corrupt vocabulary")
        }
    } catch {
        preconditionFailure("Unexpected vocabulary storage failure: \\(error)")
    }
}
