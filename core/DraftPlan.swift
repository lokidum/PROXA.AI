import Foundation

/// Plans stage literal draft text only. No step is parsed as a general command.
struct DraftPlan: Equatable {
    let steps: [String]

    static func parse(_ raw: String) -> DraftPlan? {
        // Bound the input before splitting or case folding, including long runs of spaces.
        guard raw.utf16.prefix(6_201).count <= 6_200,
              raw.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              !raw.unicodeScalars.contains(where: { $0.properties.isDefaultIgnorableCodePoint }) else { return nil }
        let tokens = raw.split(whereSeparator: \.isWhitespace)
        func keyword(_ token:Substring) -> String {
            let word = token.lowercased()
            return word.last == "," || word.last == "." || word.last == ":" ? String(word.dropLast()) : word
        }
        let prefix = tokens.prefix(3).map(keyword) == ["create","a","plan"] ? 3 : 1
        guard tokens.count > prefix, prefix == 3 || tokens.first.map(keyword) == "plan",
              tokens.last.map({ String($0).trimmingCharacters(in:.punctuationCharacters).lowercased() }) != "then" else { return nil }
        var steps = [String]()
        var start = prefix
        for end in prefix...tokens.count where end == tokens.count || keyword(tokens[end]) == "then" {
            guard steps.count < 6, end - start >= 2 else { return nil }
            let action = keyword(tokens[start])
            if action == "new", end - start == 2, keyword(tokens[start + 1]) == "line" {
                steps.append("\n")
            } else {
                guard action == "draft" else { return nil }
                let text = raw[tokens[start + 1].startIndex..<tokens[end - 1].endIndex]
                guard text.utf16.count <= 1_000 else { return nil }
                steps.append(String(text))
            }
            start = end + 1
        }
        guard steps.count >= 2, steps.first != "\n", steps.last != "\n" else { return nil }
        return DraftPlan(steps: steps)
    }

    func editing(_ index:Int, text:String) -> DraftPlan? {
        guard steps.indices.contains(index), steps[index] != "\n", text.utf16.count <= 1000,
              !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              text.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil,
              !text.unicodeScalars.contains(where:{ $0.properties.isDefaultIgnorableCodePoint }) else { return nil }
        var revised = steps
        revised[index] = text
        return DraftPlan(steps:revised)
    }

    func combined(skipping skipped: Set<Int>) -> String? {
        guard skipped.allSatisfy(steps.indices.contains) else { return nil }
        let included = steps.indices.filter { !skipped.contains($0) }.map { steps[$0] }
        guard !included.isEmpty, included.first != "\n", included.last != "\n" else { return nil }
        return Self.join(included)
    }

    /// Incremental staging may end in a line break before the next step runs.
    static func join(_ steps: [String]) -> String {
        var result = ""
        for step in steps {
            if !result.isEmpty, !result.hasSuffix("\n"), step != "\n" { result += " " }
            result += step
        }
        return result
    }
}
