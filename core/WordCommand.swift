import Foundation

enum WordCommand: Equatable {
    case show, history, teach(Vocabulary.Entry), forget(String), correct(Vocabulary.Entry)

    static func parse(_ raw: String) -> WordCommand? {
        guard raw.utf16.count <= 200, raw.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        var text = raw.trimmingCharacters(in:.whitespaces)
        if let last = text.last, ".!?".contains(last) { text.removeLast() }
        let lower = text.lowercased()
        if lower == "show vocabulary" || lower == "show words" { return .show }
        if lower == "show activity" || lower == "show history" { return .history }
        if lower.hasPrefix("forget ") {
            let key = String(text.dropFirst(7))
            guard let entry = Vocabulary.Entry(heard:key,spelling:"Check",saved:false) else { return nil }
            return .forget(entry.heard)
        }
        for prefix in ["teach ", "save spelling ", "change "] where lower.hasPrefix(prefix) {
            let parts = text.dropFirst(prefix.count).split(separator:" ")
            let divider = prefix == "change " ? "to" : "as"
            let indices = parts.indices.filter { parts[$0].lowercased() == divider }
            guard indices.count == 1, let i = indices.first,
                  let entry = Vocabulary.Entry(heard:parts[..<i].joined(separator:" "),
                    spelling:parts[(i+1)...].joined(separator:" "),saved:prefix == "save spelling ") else { return nil }
            return prefix == "change " ? .correct(entry) : .teach(entry)
        }
        return nil
    }

    var plan:String {
        switch self {
        case .show: "Show vocabulary"
        case .history: "Show recent activity"
        case .teach: "Review spelling"
        case .forget: "Review removal"
        case .correct: "Review the last draft phrase"
        }
    }
}
