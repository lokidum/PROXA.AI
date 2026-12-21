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

    /// `slack` is how far the pointer may have moved since the question began. It is six points for a mouse. A head
    /// or eye pointer shakes more, so the pointer model may allow up to its fixation radius, and no more.
    static func stable(_ point:CGPoint,now:CGPoint,obstacles:[CGRect],slack:Double = 6) -> Bool {
        let reach = slack.isFinite ? min(max(slack,6),GazeSettings.fixationRadius) : 6
        guard point.x.isFinite, point.y.isFinite, now.x.isFinite, now.y.isFinite,
              hypot(Double(point.x-now.x),Double(point.y-now.y)) <= reach else { return false }
        return !obstacles.contains { $0.contains(point) || $0.contains(now) }
    }
}
