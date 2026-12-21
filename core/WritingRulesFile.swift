import Foundation

/// The writing rules as a bundled data file (`packs/writing.json`). The Swift table in `WritingRules.builtIn`
/// is the fallback and the reference: a missing, oversized or invalid file is ignored and the table is used.
/// Pure Foundation. Reading the file is the caller's job, so tests can feed any bytes.
extension WritingRules {
    static let fileVersion = 1
    static let maxFileBytes = 64 * 1024

    private static func effective(_ list:[String]?) -> [String] { (list ?? []).filter { !$0.isEmpty } }

    /// A rule needs at least one real criterion, and identifiers must not hold spaces or controls.
    private static func sound(_ rule:WritingRule) -> Bool {
        let identifiers = [rule.bundles, rule.bundlePrefixes, rule.hosts, rule.roles]
        for list in identifiers {
            for item in effective(list) {
                guard !item.unicodeScalars.contains(where:{ CharacterSet.whitespacesAndNewlines.contains($0) ||
                                                              CharacterSet.controlCharacters.contains($0) }) else { return false }
            }
        }
        let lists = identifiers + [rule.labelWords, rule.buttonWords]
        return lists.contains(where:{ !effective($0).isEmpty }) || rule.singleLine != nil
    }

    /// The decoded table, or nil when the bytes are too large, are not the expected shape, name an unknown format
    /// or version, hold too many rules or oversized strings, or hold a rule that could never match.
    static func validated(_ data:Data) -> WritingRules? {
        guard data.count <= maxFileBytes, let table = decode(data), table.version == fileVersion,
              !table.rules.isEmpty, table.rules.allSatisfy(sound) else { return nil }
        return table
    }

    /// The file's table when it is valid, otherwise the built-in one. `usedFile` says which.
    static func load(_ data:Data?) -> (rules:WritingRules, usedFile:Bool) {
        if let data, let table = validated(data) { return (table, true) }
        return (builtIn, false)
    }
}
