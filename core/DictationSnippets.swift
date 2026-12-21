import Foundation

/// Where saved snippets come from and go to. The app adapts the encrypted memory store to this; tests inject a
/// plain array. `nil` from `snippets()` means the store cannot be used, which is not the same as "none saved".
protocol SnippetSource {
    func snippets() -> [MemorySnapshot.Snippet]?
    /// True only when the snippet was stored.
    func save(name:String, text:String) -> Bool
}

/// "Insert my signature", "insert <name>" and "save this as snippet <name>". Parsing and resolution only: no
/// speech, no keychain, no drafts on disk. A snippet is saved only on the explicit save phrase.
enum SnippetCommand: Equatable {
    case insert(String), save(String), invalid

    static let missing = "I don't have a snippet called that"

    /// Names that already belong to another command, so a snippet can never take them over.
    private static let reserved: Set<String> = ["draft", "it", "that", "this", "them", "the draft", "my draft", "text", "the text"]

    private static func words(_ text:String) -> String { PackText.normalised(text) }

    /// nil when the phrase is not a snippet command, so the caller keeps routing it elsewhere. A snippet command
    /// that is malformed is `.invalid`.
    static func parse(_ command:String) -> Self? {
        let text = command.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.utf16.count <= 200, Command.parse(text) == nil else { return nil }
        let lower = text.lowercased()
        for leader in ["save this as a snippet", "save this as snippet", "save as snippet", "save this snippet as", "save snippet as"] {
            guard lower.hasPrefix(leader) else { continue }
            let rest = text.dropFirst(leader.count)
            guard rest.isEmpty || rest.first.map({ $0.isWhitespace || ",:".contains($0) }) == true else { continue }
            var name = String(rest).trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:",:")))
            while let last = name.last, ".!?".contains(last) { name.removeLast() }
            name = name.trimmingCharacters(in:.whitespaces)
            return MemorySnapshot.validSnippetName(name) ? .save(name) : .invalid
        }
        guard lower.hasPrefix("insert") else { return nil }
        let rest = text.dropFirst("insert".count)
        guard let first = rest.first, first.isWhitespace else { return nil }
        var name = String(rest).trimmingCharacters(in:.whitespacesAndNewlines)
        while let last = name.last, ".!?".contains(last) { name.removeLast() }
        let key = words(name)
        guard !key.isEmpty, !reserved.contains(key), !["draft ", "the draft ", "my draft "].contains(where:{ key.hasPrefix($0) }) else { return nil }
        return .insert(name)
    }

    /// The exact normalised match first. "insert my signature" also finds a snippet saved as "signature".
    static func resolve(_ name:String, in source:SnippetSource) -> String? {
        guard let saved = source.snippets() else { return nil }
        var keys = [words(name)]
        if keys[0].hasPrefix("my ") { keys.append(String(keys[0].dropFirst(3))) }
        for key in keys where !key.isEmpty {
            if let match = saved.first(where:{ words($0.name) == key }) { return match.text }
        }
        return nil
    }
}

/// What the draft path does with a snippet command. Pure: a new draft or a short message for the person.
enum DraftSnippets {
    static func insert(_ name:String, into draft:Draft, from source:SnippetSource?) -> (draft:Draft?, message:String) {
        guard let source, let text = SnippetCommand.resolve(name, in:source) else { return (nil, SnippetCommand.missing) }
        // The draft and its reviewed insertion take plain text and line breaks only.
        guard DraftTransfer.accepts(text) else { return (nil, "That snippet has characters a draft cannot hold") }
        var updated = draft
        guard updated.append(text) else { return (nil, "Draft full") }
        return (updated, "Snippet added to draft")
    }

    /// Saves the current draft under the name. Called only for the explicit save phrase.
    static func save(_ name:String, draft:Draft, to source:SnippetSource?) -> (saved:Bool, message:String) {
        guard let source, source.snippets() != nil else { return (false, "Memory is not available, so nothing was saved") }
        guard MemorySnapshot.validSnippetName(name) else { return (false, "Check the snippet name") }
        let text = draft.text
        guard !text.isEmpty else { return (false, "Draft empty. Nothing saved") }
        guard MemorySnapshot.validSnippetText(text) else { return (false, "The draft is too long or has characters a snippet cannot hold") }
        return source.save(name:name, text:text) ? (true, "Saved as snippet") : (false, "Could not save the snippet")
    }
}
