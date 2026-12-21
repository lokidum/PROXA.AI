import Foundation

/// The person's saved spellings, applied to a dictated phrase before anything else shapes it.
/// Uses the existing `Vocabulary` matcher, then checks the result. Pure Foundation, no model, no logging.
enum DictationVocabulary {
    /// The text with every matching spelling corrected, or the text exactly as given when a correction would
    /// change a link, address, handle, tag, number, number word, quote or the count of negations. Quoted text,
    /// links and addresses are hidden from the matcher, so they are never rewritten. An entry whose spelling
    /// carries a digit is tried last and alone, so one such entry cannot hold back the rest.
    static func apply(_ vocabulary:Vocabulary, to text:String) -> String {
        guard !vocabulary.entries.isEmpty, !text.isEmpty else { return text }
        let (masked, spans) = ProtectedTokens.mask(text)
        func corrected(_ entries:[Vocabulary.Entry]) -> String? {
            var narrowed = Vocabulary()
            for entry in entries { guard narrowed.put(entry) else { return nil } }
            guard let changed = narrowed.applying(to:masked) else { return nil }
            let restored = ProtectedTokens.unmask(changed, spans)
            return restored.utf16.count <= 1_000 && ProtectedTokens.sameFacts(text, restored) ? restored : nil
        }
        if let all = corrected(vocabulary.entries) { return all }
        let plain = vocabulary.entries.filter { !$0.spelling.contains(where:{ $0.isNumber }) }
        if plain.count != vocabulary.entries.count, let safe = corrected(plain) { return safe }
        return text
    }

    /// The closure `DictationPipeline.run` takes for its vocabulary step.
    static func step(_ vocabulary:Vocabulary) -> (String) -> String? {
        { apply(vocabulary, to:$0) }
    }
}
