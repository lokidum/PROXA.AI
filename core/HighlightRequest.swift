import Foundation

/// A reference is never a request to click at the current pointer position.
/// Recognition alone does not grant authority to operate a control.
enum HighlightRequest: Equatable, Sendable {
    case click, invalid

    private static let phrases:Set<String> = [
        "click it", "click that", "click there", "click on it", "click on that",
        "press it", "press that", "click the highlighted button", "press the highlighted button",
        "click the highlighted control", "press the highlighted control"
    ]

    static func parse(_ raw:String, duringHighlight:Bool = false) -> Self? {
        let addressed = Drive.addressed(raw)
        let body = (addressed ?? raw).lowercased()
        // Recognise malformed references only to reject them. Never use this
        // loose tokenisation for a positive match or for an unrelated command.
        let words = body.split { !$0.isLetter && !$0.isNumber }.joined(separator:" ")
        // A clipped "click it" must not fall through to the previous pointer.
        if duringHighlight && words == "click" { return .invalid }
        guard phrases.contains(words) else { return nil }
        guard addressed != nil, Drive.validWake(raw), raw.utf8.count <= 96,
              raw.utf8.allSatisfy({ (32...126).contains($0) }) else { return .invalid }
        var phrase = body
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        return phrases.contains(phrase) ? .click : .invalid
    }
}

/// The spoken reference must have existed when speech began. Its owner
/// consumes it before any asynchronous screen checks.
struct HighlightLease: Sendable {
    let id:UUID
    let origin:AppIdentity
    let window:UInt32
    let deadline:ContinuousClock.Instant

    func permits(captured:UUID?,speech:AppIdentity?,active:AppIdentity?,spokenWindow:UInt32?,
                 currentWindow:UInt32?,now:ContinuousClock.Instant = .now) -> Bool {
        captured == id && now < deadline && origin.pid > 0 && origin == speech && origin == active &&
            window != 0 && window == spokenWindow && window == currentWindow
    }
}
