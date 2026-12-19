import Foundation

enum Drive {
    static func addressed(_ raw:String) -> String? {
        let words = raw.split(whereSeparator: \.isWhitespace)
        guard let first = words.first, ["proxa","proxy","proxes","peroxa"].contains(first.lowercased().trimmingCharacters(in:.punctuationCharacters)), words.count > 1 else { return nil }
        return words.dropFirst().joined(separator:" ")
    }

    static func confirms(_ text:String,action:String) -> Bool {
        guard ["Open","Search"].contains(action) else { return false }
        let tokens = text.lowercased().split { $0.isWhitespace || ",.!?".contains($0) }
        return tokens.map(String.init) == ["proxa","confirm",action.lowercased()]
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
