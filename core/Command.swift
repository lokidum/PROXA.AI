import Foundation

enum Command: Equatable {
    case browser(BrowserCommand)
    case draftPlan(DraftPlan), insertDraft, find(String)
    case appRoute([String]), runningApps, scanApps, readImage, numbers, scanPanels, scanWindow, windowNumbers, vocabulary(WordCommand)
    case draft(String), showDraft, hideDraft, undoDraft, redoDraft, readDraft
    case stop, help, front, time, undo, clear
    case launch(String), scroll(String), button(String), write(String), select(String)
    static let apps = ["textedit":"TextEdit", "finder":"Finder", "safari":"Safari",
                       "notes":"Notes", "preview":"Preview", "calculator":"Calculator",
                       "calendar":"Calendar", "reminders":"Reminders", "music":"Music",
                       "photos":"Photos", "maps":"Maps", "contacts":"Contacts"]
    static let stops = ["stop","cancel","wait","stop now","please stop","proxa stop","stop please"]

    static func isStop(_ words: [Substring]) -> Bool {
        guard (1...2).contains(words.count) else { return false }
        return stops.contains(words.joined(separator: " "))
    }

    static func isStop(normalised text: String) -> Bool {
        isStop(text.split { $0.isPunctuation || $0.isWhitespace })
    }

    static func normal(_ raw: String) -> String {
        raw.lowercased().split(whereSeparator: \.isWhitespace).joined(separator:" ")
            .trimmingCharacters(in: CharacterSet(charactersIn:".!?"))
    }
    static func parse(_ raw: String) -> Command? {
        let input = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let s = normal(input)
        if isStop(normalised: s) { return .stop }
        // The local recogniser can insert a comma when someone pauses
        // after Draft. Accept it only for the local, unsent draft.
        for prefix in ["type ", "dictate ", "draft ", "draft, "] where input.lowercased().hasPrefix(prefix) {
            let payload = String(input.dropFirst(prefix.count))
            guard !payload.isEmpty, payload.utf16.count <= 1000,
                  payload.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
            return prefix.hasPrefix("draft") ? .draft(payload) : .write(payload)
        }
        if ["chrome","open chrome","open google chrome","launch chrome","launch google chrome","google chrome"].contains(s) {
            return .launch("Chrome")
        }
        if let browser = BrowserCommand.parse(raw) { return .browser(browser) }
        if s.hasPrefix("find ") { return DocumentSearch.query(raw).map(Command.find) }
        if s.hasPrefix("plan") || s.hasPrefix("create a plan") { return DraftPlan.parse(raw).map(Command.draftPlan) }
        if let word = WordCommand.parse(raw) { return .vocabulary(word) }
        if s == "open the text editor" || s == "open text editor" { return .launch("TextEdit") }
        if s.hasPrefix("switch to "), s.contains(" then ") { return AppRoute.parse(raw).map(Command.appRoute) }
        let key = s.replacingOccurrences(of:"text edit",with:"textedit")
        for prefix in ["open ","switch to ","show ","launch ","go to "] where key.hasPrefix(prefix) {
            if let app = apps[String(key.dropFirst(prefix.count))] { return .launch(app) }
        }
        switch s {
        case "insert draft", "insert draft into textedit", "insert draft into text edit",
             "insert draft into the text editor": return .insertDraft
        case "scan window controls", "scan textedit controls", "scan text edit controls": return .scanWindow
        case "show window controls", "show textedit numbers", "show text edit numbers": return .windowNumbers
        case "scan panels", "start scanning": return .scanPanels
        case "read image", "read an image", "read screenshot": return .readImage
        case "show running apps": return .runningApps
        case "scan running apps": return .scanApps
        case "show numbers": return .numbers
        case "show draft", "open draft": return .showDraft
        case "hide draft": return .hideDraft
        case "undo draft", "scratch that": return .undoDraft
        case "redo draft": return .redoDraft
        case "read draft", "read my draft": return .readDraft
        case "new line": return .draft("\n")
        case "help","commands","show commands": return .help
        case "current app","where am i","what app","what is the current app","what is my current app","what is the active app": return .front
        case "time","what time is it","what is the time","what is the time now","what’s the time","what's the time": return .time
        case "undo","undo that": return .undo
        case "clear captions": return .clear
        case "scroll up","scroll down","scroll to top","scroll to bottom": return .scroll(String(s.split(separator:" ").last!))
        case "select all","go to start","go to end": return .select(String(s.split(separator:" ").last!))
        case "press zoom","click zoom": return .button("AXZoomButton")
        case "press minimise","click minimise","press minimize","click minimize": return .button("AXMinimizeButton")
        default: return nil
        }
    }
    var plan: String {
        switch self {
        case .browser(let action): return action.title
        case .find: return "Find text in TextEdit"
        case .insertDraft: return "Review draft for TextEdit"
        case .draftPlan: return "Review a local draft plan"
        case .scanWindow: return "Scan TextEdit window controls"
        case .windowNumbers: return "Find TextEdit window controls"
        case .scanPanels: return "Scan Proxa panels"
        case .readImage: return "Choose an image to read locally"
        case .appRoute(let names): return names.joined(separator:" → ")
        case .runningApps: return "Show running apps"
        case .scanApps: return "Scan running apps"
        case .numbers: return "Show numbered panels"
        case .vocabulary(let word): return word.plan
        case .draft: return "Add to local draft"
        case .showDraft: return "Show local draft"
        case .hideDraft: return "Hide local draft"
        case .undoDraft: return "Undo last draft phrase"
        case .redoDraft: return "Restore last draft phrase"
        case .readDraft: return "Read draft aloud"
        case .launch(let app): return "Bring \(app) forward"
        case .write(let t): return "Insert \(t.count) characters in TextEdit"
        case .button(let role): return role == "AXZoomButton" ? "Zoom TextEdit" : "Minimise TextEdit"
        case .scroll(let d): return "Scroll TextEdit · \(d)"
        case .select(let d): return "TextEdit selection · \(d)"
        case .undo: return "Reverse my last insertion"
        case .front: return "Identify the front app"
        case .time: return "Read the local time"
        case .help: return "Show commands"
        case .clear: return "Clear captions"
        case .stop: return "Cancel"
        }
    }
}

// Only allow rollback while the exact edited text is still present.
struct Insertion {
    let range: NSRange
    let before: String
    let after: String
    let inserted: String
    init?(_ text: String, _ position: NSRange, _ addition: String) {
        guard position.length == 0, position.location >= 0, position.location <= text.utf16.count,
              text.indices.contains(String.Index(utf16Offset:position.location,in:text)) || position.location == text.utf16.count else { return nil }
        before = text
        after = (text as NSString).replacingCharacters(in:position,with:addition)
        range = NSRange(location:position.location,length:addition.utf16.count)
        inserted = addition
    }
    func matches(_ value: String) -> Bool { value.utf16.elementsEqual(after.utf16) }
}
