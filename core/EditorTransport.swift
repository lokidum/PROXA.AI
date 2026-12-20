import Foundation

/// Playback has its own wake requirement even when ordinary navigation does not.
/// A successful parse never authorises a keystroke or an arbitrary pointer press.
enum EditorTransport: String, CaseIterable, Sendable {
    case play, pause, toggle, nextFrame, previousFrame
    case nextEdit, previousEdit, goToIn, goToOut

    var isTimelineNavigation: Bool {
        switch self {
        case .nextEdit, .previousEdit, .goToIn, .goToOut: true
        case .play, .pause, .toggle, .nextFrame, .previousFrame: false
        }
    }

    static func parse(_ raw: String) -> Self? {
        // Reject control whitespace before Drive.addressed normalises it.
        guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }),
              let wake = raw.split(separator: " ").first, wake.first?.isLetter == true,
              wake.dropLast().allSatisfy(\.isLetter),
              let last = wake.last, last.isLetter || ",.:".contains(last),
              let command = Drive.addressed(raw) else { return nil }
        var phrase = command.lowercased()
        if let last = phrase.last, ".!?".contains(last) { phrase.removeLast() }
        switch phrase {
        case "play preview", "play the preview": return .play
        case "pause preview", "pause the preview": return .pause
        case "toggle playback", "toggle preview playback": return .toggle
        case "next frame", "go to the next frame", "step forward one frame", "step forward 1 frame": return .nextFrame
        case "previous frame", "go to the previous frame", "step back one frame", "step back 1 frame": return .previousFrame
        case "next cut", "next edit", "next edit point", "go to next cut", "go to the next cut",
             "go to next edit", "go to the next edit", "go to next edit point", "go to the next edit point": return .nextEdit
        case "previous cut", "previous edit", "previous edit point", "go to previous cut", "go to the previous cut",
             "go to previous edit", "go to the previous edit", "go to previous edit point", "go to the previous edit point": return .previousEdit
        case "go to in point", "go to the in point", "go to mark in": return .goToIn
        case "go to out point", "go to the out point", "go to mark out": return .goToOut
        default: return nil
        }
    }

    /// Identity classification only. The caller must also validate the live
    /// signed installation. Resolve has no pinned publisher in LaunchTarget.
    static func editor(bundle: String) -> EditorApp? {
        guard bundle.utf8.count <= 100, bundle.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return [EditorApp.capcut, .premiere, .finalCut, .iMovie].first { $0.matches(bundle: bundle) }
    }

    /// Every supplied AX label must independently describe this exact action.
    /// A combined button cannot prove that pressing it will play or pause.
    func matches(labels: [String], editor: EditorApp) -> Bool {
        guard editor != .resolve, (1...3).contains(labels.count) else { return false }
        return labels.allSatisfy { label in
            guard label.utf8.count <= 64, label.utf8.allSatisfy({ (32...126).contains($0) }) else { return false }
            let key = label.lowercased().trimmingCharacters(in: .whitespaces)
            switch self {
            // Premiere also has Shot Comparison commands called Go To Next
            // Edit and Go To Previous Edit. The full button name matters.
            case .nextEdit: return editor == .premiere && key == "go to next edit point"
            case .previousEdit: return editor == .premiere && key == "go to previous edit point"
            case .goToIn: return editor == .premiere && key == "go to in point"
            case .goToOut: return editor == .premiere && key == "go to out point"
            case .play: return key == "play"
            case .pause: return key == "pause"
            case .toggle: return key == "play/pause" || (editor == .premiere && key == "play-stop toggle")
            case .nextFrame: return key == "next frame" || (editor == .premiere && key == "step forward 1 frame")
            case .previousFrame: return key == "previous frame" || (editor == .premiere && key == "step back 1 frame")
            }
        }
    }
}
