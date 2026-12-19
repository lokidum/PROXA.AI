import Foundation

struct VideoCaption: Sendable, Equatable {
    let text: String
    let start: Double
    let end: Double
}

extension VideoCaption {
    static func opensStudio(_ text: String) -> Bool {
        ["open video editor", "edit video", "caption a video", "caption video", "add a video caption", "open video captions", "edit a video"]
            .contains(Command.normal(text))
    }

    static func seconds(_ source: String) -> Double? {
        let cleaned = source.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        guard cleaned.utf8.count <= 64 else { return nil }
        if cleaned.contains("-") && cleaned.range(of:"^(twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)-(one|two|three|four|five|six|seven|eight|nine)( point [a-z0-9]+)?$", options:.regularExpression) == nil { return nil }
        let words = cleaned.split { $0.isWhitespace || $0 == "-" }.map(String.init)
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("-"), !words.isEmpty else { return nil }
        let small = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split(separator:" ").map(String.init)
        let tens = "twenty thirty forty fifty sixty seventy eighty ninety".split(separator:" ").map(String.init)
        if words.count == 1, let value = small.firstIndex(of:words[0]) { return Double(value) }
        if let value = tens.firstIndex(of:words[0]) {
            if words.count == 1 { return Double(value + 2) * 10 }
            if words.count == 2, let ones = small.firstIndex(of:words[1]), (1...9).contains(ones) {
                return Double((value + 2) * 10 + ones)
            }
        }
        if (3...4).contains(words.count), words[words.count - 2] == "point",
           let whole = seconds(words.dropLast(2).joined(separator:" ")), let digit = seconds(words.last!),
           whole.rounded() == whole, digit.rounded() == digit, digit < 10 {
            return whole + digit / 10
        }
        guard words.count == 1, words[0].utf8.count <= 64,
              words[0].allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." }),
              let value = Double(words[0]), value.isFinite else { return nil }
        return value
    }

    static func checked(_ text: String, start: String, end: String, duration: Double) -> Self? {
        let line = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard duration.isFinite, !line.isEmpty, line.count <= 80, line.utf8.count <= 640,
              line.rangeOfCharacter(from:.controlCharacters) == nil,
              let a = seconds(start), let b = seconds(end), a >= 0, b - a >= 0.1 - 0.000001, b <= duration else { return nil }
        return Self(text:line,start:a,end:b)
    }

    static func spoken(_ raw: String, duration: Double) -> Self? {
        guard raw.utf8.count <= 1024 else { return nil }
        var sentence = raw.split(whereSeparator: \.isWhitespace).joined(separator:" ")
        if sentence.last == "." { sentence.removeLast() }
        for prefix in ["proxa, ", "proxa "] where sentence.lowercased().hasPrefix(prefix) {
            sentence.removeFirst(prefix.count)
            break
        }
        guard let verb = ["add caption ", "add text ", "add texts ", "caption "].first(where:sentence.lowercased().hasPrefix) else { return nil }
        sentence.removeFirst(verb.count)
        let delimiters = [(" from ", " to "), (" from ", " until "), (" starting at ", " ending at "), (" start at ", " end at ")]
        var bounds: (Range<String.Index>, Range<String.Index>)?
        for (first, last) in delimiters {
            if let a = sentence.range(of:first,options:[.caseInsensitive,.backwards]),
               let b = sentence.range(of:last,options:[.caseInsensitive,.backwards]), a.upperBound < b.lowerBound {
                bounds = (a,b)
                break
            }
        }
        guard let (from,to) = bounds else { return nil }
        func time(_ s: Substring) -> String {
            let lower = s.lowercased()
            for suffix in [" seconds"," second"] where lower.hasSuffix(suffix) {
                return String(lower.dropLast(suffix.count))
            }
            return lower
        }
        return checked(String(sentence[..<from.lowerBound]),start:time(sentence[from.upperBound..<to.lowerBound]),
                       end:time(sentence[to.upperBound...]),duration:duration)
    }
}
