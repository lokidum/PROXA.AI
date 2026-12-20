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

    static func request(_ raw:String) -> String? {
        guard raw.utf8.count <= 96, raw.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        let phrase = raw.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:" "))
        for prefix in ["where is ","point to ","circle "] where phrase.hasPrefix(prefix) {
            var label = String(phrase.dropFirst(prefix.count))
            if label.hasSuffix("?") || label.hasSuffix(".") { label.removeLast() }
            return key(label)
        }
        return nil
    }
}
