import Foundation

enum PointQuestion {
    static func matches(_ text:String) -> Bool {
        guard text.utf8.count <= 256 else { return false }
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator:" ")
        return ["what is this","what s this","what is this button","what s this button",
                "what does this button do","what is under my cursor","what s under my cursor",
                "what am i pointing at","explain what i m pointing at","explain this control",
                "what does this control do","what is under my mouse","what am i hovering over"].contains(words)
    }

    static func stable(_ point:CGPoint,now:CGPoint,obstacles:[CGRect]) -> Bool {
        guard point.x.isFinite, point.y.isFinite, now.x.isFinite, now.y.isFinite,
              hypot(point.x-now.x,point.y-now.y) <= 6 else { return false }
        return !obstacles.contains { $0.contains(point) || $0.contains(now) }
    }
}
