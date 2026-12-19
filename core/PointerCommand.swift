import Foundation

/// Screen offsets use AppKit points. Positive y moves towards the top.
enum PointerCommand: Equatable {
    case show, hide, centre, here, grid, dismissGrid, cell(Int)
    case move(Int, Int), click, drag(Int, Int), screen

    static func parse(_ raw: String) -> Self? {
        guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
        var phrase = raw.lowercased().split(separator: " ").joined(separator: " ")
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        switch phrase {
        case "show pointer", "show mouse", "show cursor": return .show
        case "hide pointer", "hide mouse", "hide cursor": return .hide
        case "centre pointer", "center pointer", "pointer centre", "pointer center": return .centre
        case "pointer here", "move pointer here": return .here
        case "show grid", "show pointer grid": return .grid
        case "hide grid", "dismiss grid": return .dismissGrid
        case "click", "click here": return .click
        case "next screen", "next display": return .screen
        default: break
        }

        var words = phrase.split(separator: " ")
        guard let verb = words.first else { return nil }
        words.removeFirst()
        if verb == "grid" {
            guard words.count == 1, let cell = numbers[String(words[0])], cell <= 9 else { return nil }
            return .cell(cell)
        }
        guard verb == "move" || verb == "drag" else { return nil }
        if words.first == "pointer" || words.first == "mouse" { words.removeFirst() }
        guard let direction = words.first else { return nil }
        words.removeFirst()
        // A drag must specify the distance. Never guess after a shortened utterance.
        let distance: Int
        if words.isEmpty && verb == "move" {
            distance = 80
        } else {
            if let unit = words.last, ["point", "points", "pixel", "pixels"].contains(unit) { words.removeLast() }
            guard let count = numbers[words.joined(separator: " ")] else { return nil }
            distance = count
        }
        let dx, dy: Int
        switch direction {
        case "left": (dx, dy) = (-distance, 0)
        case "right": (dx, dy) = (distance, 0)
        case "up": (dx, dy) = (0, distance)
        case "down": (dx, dy) = (0, -distance)
        default: return nil
        }
        return verb == "move" ? .move(dx, dy) : .drag(dx, dy)
    }

    /// Exact forms only. A forgiving numeric formatter can accept trailing commands.
    private static let numbers: [String: Int] = {
        let small = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
                     "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
        let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
        var result = [String: Int]()
        for value in 1...500 {
            result[String(value)] = value
            let rest = value % 100
            let tail = rest < 20 ? small[rest] : tens[rest / 10] + (rest % 10 == 0 ? "" : "-" + small[rest % 10])
            let prefix = value < 100 ? "" : small[value / 100] + " hundred"
            let joins = prefix.isEmpty || tail.isEmpty ? [""] : [" ", " and "]
            for join in joins {
                let words = prefix + join + tail
                result[words] = value
                result[words.replacingOccurrences(of: "-", with: " ")] = value
            }
        }
        return result
    }()
}
