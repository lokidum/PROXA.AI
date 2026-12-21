import Foundation

/// The encrypted memory store seen as a snippet source. Reads and saves only when the person asks by voice,
/// and says "unavailable" (nil) when memory is off in this launch or the Keychain or folder cannot be used.
struct MemorySnippetSource: SnippetSource {
    let store: MemoryStore?

    static var shared: MemorySnippetSource { MemorySnippetSource(store: Memory.shared) }

    func snippets() -> [MemorySnapshot.Snippet]? {
        guard let store, case .available = store.status else { return nil }
        return store.load().snippets
    }

    func save(name: String, text: String) -> Bool {
        guard let store, case .available = store.status else { return false }
        var saved = false
        guard (try? store.update { saved = $0.saveSnippet(name: name, text: text) }) != nil else { return false }
        return saved
    }
}
