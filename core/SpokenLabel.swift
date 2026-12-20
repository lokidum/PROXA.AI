import Foundation

/// Local exact comparison only. Never grants permission to operate a control.
enum SpokenLabel {
    private static let excluded:Set<String> = [
        "it","this","that","there","here","and","then","also","or","after","before","next","click","tap","press","run","open",
        "delete","send","type","write","stop","quit","proxa","proxy","my","me","your","please",
        "password","passcode","pin","secret","token","key","login","account","email","credit","card"
    ]

    static func key(_ raw:String) -> String? {
        guard raw.utf8.count <= 80 else { return nil }
        var name = raw.trimmingCharacters(in:CharacterSet(charactersIn:" "))
        if name.hasSuffix("…") { name.removeLast() }
        else if name.hasSuffix("...") { name.removeLast(3) }
        guard name.unicodeScalars.allSatisfy({ $0 == " " || $0.properties.generalCategory == .lowercaseLetter ||
            $0.properties.generalCategory == .uppercaseLetter || $0.properties.generalCategory == .otherLetter }) else { return nil }
        let words = name.lowercased().split(separator:" ").map(String.init)
        guard (1...5).contains(words.count), words.allSatisfy({ !excluded.contains($0) }) else { return nil }
        let result = words.joined(separator:" ")
        return (2...40).contains(result.count) ? result : nil
    }

    // A named button is a request to inspect and review, never authority to
    // click a guessed location. Keep this separate from direct navigation.
    static func buttonRequest(_ raw:String) -> String? {
        guard raw.utf8.count <= 96, raw.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        if Drive.addressed(raw) != nil && !Drive.validWake(raw) { return nil }
        let phrase = Command.normal(Drive.addressed(raw) ?? raw)
        guard phrase.hasPrefix("click ") else { return nil }
        var name = String(phrase.dropFirst(6))
        // “Proxa, click Share” is how people name a control. Without the
        // trailing noun the phrase is looser, so it needs the wake word.
        if name.hasSuffix(" button") { name.removeLast(7) }
        else if Drive.addressed(raw) == nil { return nil }
        if name.hasPrefix("on ") { name.removeFirst(3) }
        if name.hasPrefix("the ") { name.removeFirst(4) }
        return key(name)
    }

    static func request(_ raw:String) -> String? {
        guard raw.utf8.count <= 96, raw.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        let phrase = raw.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" "))
        for prefix in ["where is ","point to ","circle ","move the cursor to ","move the pointer to ","move to ","show me where "] where phrase.hasPrefix(prefix) {
            var label = String(phrase.dropFirst(prefix.count))
            if label.hasSuffix("?") || label.hasSuffix(".") { label.removeLast() }
            if label.hasPrefix("the ") { label.removeFirst(4) }
            if label.hasSuffix(" button") { label.removeLast(7) }
            return key(label)
        }
        return nil
    }
}
