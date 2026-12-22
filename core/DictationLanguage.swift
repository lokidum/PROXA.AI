import Foundation

/// A conservative test for whether dictated text reads as English. Used only to decide whether a model may be asked
/// to rewrite a phrase: the meaning check (`DictationPipeline.faithful`) reads English negations, modals and limiting
/// words, so anything else keeps the deterministic text. A wrong "not English" only means no rewrite, so it errs that
/// way. Pure Foundation, no model, no logging.
enum DictationLanguage {
    /// Common words of other languages that are not English words. Matched only when written in lower case, so a
    /// name such as "Les" or "Del" does not count.
    private static let foreign: Set<String> = [
        // German
        "ich", "nicht", "und", "der", "das", "ist", "ein", "eine", "kein", "keine", "nein", "wir", "auch", "mit", "nur",
        "aber", "doch", "schon", "morgen", "heute", "komme", "kommt", "sind", "nie", "niemals", "bitte", "danke",
        // French
        "je", "ne", "pas", "nous", "vous", "est", "les", "des", "une", "avec", "pour", "sur", "mais", "demain", "oui",
        "jamais", "rien", "personne", "viens", "suis", "aujourd", "merci", "le", "la", "et", "du", "ce",
        // Spanish and Portuguese
        "voy", "es", "el", "los", "las", "una", "con", "por", "pero", "que", "hoy", "nunca",
        "tengo", "eu", "voce", "nao", "muito", "obrigado", "gracias", "hola", "manana",
        // Italian and Dutch
        "il", "che", "sono", "della", "domani", "niet", "ik", "het", "een", "ook", "maar", "nooit", "ciao"
    ]

    private static let latin: [ClosedRange<UInt32>] = [0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF]

    /// True when every letter is Latin, no lower case word carries an accent, and no word is a common word of
    /// another language. Names keep their accents (Zoë), so only capitalised words may have them.
    static func looksEnglish(_ text:String) -> Bool {
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            guard latin.contains(where:{ $0.contains(scalar.value) }) else { return false }
        }
        var word = ""
        func check(_ token:String) -> Bool {
            guard let first = token.first, !first.isUppercase else { return true }
            if token.unicodeScalars.contains(where:{ $0.value > 0x7F && $0.properties.isAlphabetic }) { return false }
            return !foreign.contains(token)
        }
        for char in text {
            if char.isLetter { word.append(char); continue }
            if !check(word) { return false }
            word = ""
        }
        return check(word)
    }
}
