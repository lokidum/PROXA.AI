import Foundation

enum Drive {
    /// The display the pointer moves to for "next screen": the one after `current`, wrapping round, or the
    /// first when the current one is unknown. Nil when there are no displays, so nothing divides by zero.
    static func nextScreenIndex(after current:Int?,count:Int) -> Int? {
        guard count > 0 else { return nil }
        return ((current ?? 0) + 1) % count
    }

    // Drive.addressed checks the recognised name. Only allow a speech
    // recogniser's single separator after it, never leading punctuation.
    static func validWake(_ raw:String) -> Bool {
        guard let wake = raw.split(separator:" ").first, let last = wake.last,
              wake.dropLast().allSatisfy(\.isLetter) else { return false }
        return last.isLetter || ",.:".contains(last)
    }

    static func addressed(_ raw:String) -> String? {
        let words = raw.split(whereSeparator: \.isWhitespace)
        guard let first = words.first, ["proxa","proxy","proxes","peroxa"].contains(first.lowercased().trimmingCharacters(in:.punctuationCharacters)), words.count > 1 else { return nil }
        return words.dropFirst().joined(separator:" ")
    }

    // Only these exact shortcuts can request a review without a wake word.
    // They never dispatch an action or count as a confirmation.
    static func navigationRequest(_ raw:String) -> String? {
        switch Command.normal(raw) {
        case "open chrome", "open google chrome", "new tab", "open new tab", "open a new tab":
            return raw
        default: return nil
        }
    }

    static let wakeNames = ["proxa","proxy","proxes","peroxa"]

    static func confirms(_ text:String,action:String) -> Bool {
        let tokens = text.lowercased().split { $0.isWhitespace || ",.!?".contains($0) }
        // A second exact phrase avoids relying on brand-name recognition.
        // Only the scoped navigation listener can consume a confirmation.
        let words = tokens.map(String.init)
        // The clear card and the forget a routine card take only the wake-name form, "Proxa, confirm clear" and
        // "Proxa, confirm forget", never the bare "confirm clear now". Only a card with `spokenApproval` listens.
        if action == DraftClear.confirm || action == RoutineWords.confirm {
            return words.count == 3 && wakeNames.contains(words[0]) && words[1] == "confirm" && words[2] == action.lowercased()
        }
        guard ["Open","Search"].contains(action) else { return false }
        return words == ["proxa","confirm",action.lowercased()] ||
               words == ["confirm",action.lowercased(),"now"]
    }

    static func point(_ cell:Int, in area:CGRect) -> CGPoint {
        let n = cell - 1
        return CGPoint(x:area.minX + (CGFloat(n % 3)+0.5)*area.width/3,
                       y:area.maxY - (CGFloat(n / 3)+0.5)*area.height/3)
    }

    static func clamp(_ point:CGPoint, in area:CGRect) -> CGPoint {
        CGPoint(x:min(max(point.x,area.minX),area.maxX-1),y:min(max(point.y,area.minY),area.maxY-1))
    }
}
