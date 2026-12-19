import Foundation

/// All times are seconds on the original clip. Only the renderer shifts them.
struct VideoEdit: Equatable, Sendable {
    static let limit = 12
    let start: Double
    let end: Double
    let captions: [VideoCaption]
    let music: URL?
    let gain: Double

    func isValid(duration: Double) -> Bool {
        guard duration.isFinite, start.isFinite, end.isFinite, start >= 0, end <= duration,
              end - start >= 0.099999, captions.count <= Self.limit,
              gain.isFinite, (0...1).contains(gain), music?.isFileURL != false else { return false }
        var previous = start
        for item in captions {
            guard item.start.isFinite, item.end.isFinite, item.start >= previous, item.end <= end,
                  item.end - item.start >= 0.099999, !item.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  item.text.count <= 80, item.text.utf8.count <= 640,
                  item.text.rangeOfCharacter(from:.controlCharacters) == nil else { return false }
            previous = item.end
        }
        return true
    }
}

enum VideoInstruction: Equatable {
    case caption(VideoCaption, replace: Bool)
    case trim(Double,Double)
    case resetTrim, preview, play, next, previous, newCaption, chooseMusic
    case volume(Int)

    static func parse(_ text: String, duration: Double) -> Self? {
        guard text.utf8.count <= 1024 else { return nil }
        let phrase = Drive.addressed(text) ?? text
        let key = Command.normal(phrase)
        switch key {
        case "play edit", "play video": return .play
        case "preview", "preview video": return .preview
        case "reset trim", "keep whole clip": return .resetTrim
        case "new caption": return .newCaption
        case "next caption": return .next
        case "previous caption": return .previous
        case "add music", "choose music": return .chooseMusic
        default: break
        }
        if key.hasPrefix("music volume ") {
            let value = String(key.dropFirst("music volume ".count))
                .replacingOccurrences(of:#"( percent| per cent|%)$"#,with:"",options:.regularExpression)
            if let level = VideoCaption.seconds(value), (0...100).contains(level), level.rounded() == level {
                return .volume(Int(level))
            }
            return nil
        }
        if key.hasPrefix("trim from ") {
            let range = String(key.dropFirst("trim from ".count))
            guard !range.contains(" from "), let cue = VideoCaption.spoken("caption clip from " + range,duration:duration) else { return nil }
            return .trim(cue.start,cue.end)
        }
        let replacing = phrase.lowercased().hasPrefix("replace caption ")
        let raw = replacing ? String(phrase.dropFirst("replace ".count)) : phrase
        guard let cue = VideoCaption.spoken(raw,duration:duration) else { return nil }
        return .caption(cue,replace:replacing)
    }
}
