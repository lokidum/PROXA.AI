import Foundation

/// How a phrase from Talk once (the main key outside Drive) or the typed command bar is routed. Pure.
///
/// The last setup page suggests five things to say, with or without "Proxa" first. Outside Drive these used to
/// reach only the older grammar, which kept "Proxa," as part of the text and knew nothing of the fixed default
/// commands, so "zoom in" was unknown and "scroll to top" ran an older TextEdit command. Now the wake name is
/// removed first, and a fixed default command that is a window step and that the older path does not handle at all
/// goes to the same steps, gates and cards Drive uses. Everything else reaches the older grammar exactly as before,
/// minus the wake name. A wake word capture is not changed at all.
enum TalkOnceRoute: Equatable {
    case stop
    /// A fixed default command, with the wake name removed. Run by the Drive steps and cards.
    case fixed(String)
    /// The older grammar, with the wake name removed.
    case older(String)

    /// Said when something else is on screen or running, so the step cannot start now.
    static let busy = "Finish what is on screen first, or press Stop, then try again."
    /// Said when the window, app or focus changed between speaking and acting.
    static let focusAgain = "Focus the window you want, then press the main key and say it again."
    /// Web pages and apps that scroll only by the wheel need Drive, which checks the pointer.
    static let wheelInDrive = "Here, scrolling works in Drive. Choose Start Drive, then say it again."

    /// `spoken` is true for recognised speech, where the recogniser's near spellings of the name count too. Typed
    /// text drops only the exact word "Proxa", and always keeps the older grammar.
    ///
    /// `byPerson` is false for a capture the always listening wake word started. Such a capture keeps exactly its
    /// earlier route: the text is not changed and no fixed step runs, because the wake switch does not let Proxa act.
    ///
    /// A fixed command runs as a Drive step only when nothing in the older Talk once path handles it at all, so a
    /// command that showed a card before ("switch to Preview", "open Mail", "scroll to top") still shows it.
    /// `bundle` is the front app, which the older writing grammar reads. `olderAppMatch` carries the app side
    /// matchers that are not in core (live captions and lesson files).
    static func decide(_ raw: String, spoken: Bool = true, pageReading: Bool = false, byPerson: Bool = true,
                       bundle: String? = nil, olderAppMatch: Bool = false) -> TalkOnceRoute {
        if Command.parse(raw) == .stop { return .stop }
        if spoken && !byPerson { return .older(raw) }
        let command = withoutWake(raw, spoken: spoken)
        if Command.parse(command) == .stop { return .stop }
        guard spoken, !olderAppMatch, !olderHandles(command, bundle: bundle) else { return .older(command) }
        if let found = DefaultCommand.parse(command, pageReading: pageReading), found.step != nil {
            return .fixed(command)
        }
        return .older(command)
    }

    /// True when the older Talk once path (`App.run`) does something with this text: its own matchers, in the order
    /// it tries them, then the older grammar and the installed app names.
    static func olderHandles(_ command: String, bundle: String? = nil) -> Bool {
        if PointQuestion.matches(command) { return true }
        if ManualRequest.parse(command) != nil { return true }
        if EditorApp.request(command) != nil { return true }
        if LearningSession.request(command) != nil { return true }
        if DriveWriting.parse(command, bundle: bundle) != nil { return true }
        if PointerCommand.parse(command) != nil { return true }
        if ChromeSuggestion.recognise(command) != nil { return true }
        if ["open link", "open the link", "open first link", "open the first link"].contains(Command.normal(command)) { return true }
        if Command.parse(command) != nil { return true }
        return InstalledAppRequest.name(command) != nil
    }

    /// "Proxa, zoom in" becomes "zoom in". The name alone, or text that does not start with it, is unchanged.
    static func withoutWake(_ raw: String, spoken: Bool) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Drive.validWake(text), let addressed = Drive.addressed(text) else { return raw }
        if !spoken {
            let first = text.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
            guard first.lowercased().trimmingCharacters(in: .punctuationCharacters) == "proxa" else { return raw }
        }
        return addressed
    }

    /// The fixed command this route runs, for the window steps. Nil for the other routes.
    var fixedCommand: DefaultCommand? {
        guard case .fixed(let command) = self else { return nil }
        return DefaultCommand.parse(command, pageReading: true)
    }
}

/// Whether a fixed Talk once step may start, and whether it is still wanted while it runs. Pure. The native side
/// fills the state from the panel and the model before it tears anything down, so a refusal leaves what was on
/// screen exactly as it was.
struct TalkOnceGate: Equatable {
    var continuous = false
    var guided = false
    var recovered = false
    var checking = false
    var meetingLive = false
    var requestShowing = false
    var numbersShowing = false
    var imageImport = false
    var pointerActive = false
    var exclusive = false
    var paused = false
    var reading = false
    var undoShowing = false
    var practice = false

    enum Decision: Equatable { case run, busy, practice }

    static let flagCount = 14

    /// Before anything is torn down. Busy wins over practice, so practice never hides what is on screen.
    var decision: Decision {
        if continuous || guided || recovered || checking || meetingLive || requestShowing || numbersShowing ||
            imageImport || pointerActive || exclusive || paused || reading || undoShowing { return .busy }
        return practice ? .practice : .run
    }

    /// While the step runs. Its own card is allowed (the executor shows it), so the request and exclusive flags
    /// are not read here. Anything newer (a new capture, Stop, Drive, a meeting, reading aloud) ends it.
    func stillValid(sameTicket: Bool, sameCapture: Bool, cancelled: Bool) -> Bool {
        sameTicket && sameCapture && !cancelled && !continuous && !practice && !guided && !meetingLive &&
            !paused && !reading && !undoShowing
    }

    /// Every combination of the flags, for the table test.
    static var all: [TalkOnceGate] {
        var list: [TalkOnceGate] = []
        for bits in 0..<(1 << flagCount) {
            func on(_ i: Int) -> Bool { bits & (1 << i) != 0 }
            list.append(TalkOnceGate(continuous: on(0), guided: on(1), recovered: on(2), checking: on(3), meetingLive: on(4),
                                     requestShowing: on(5), numbersShowing: on(6), imageImport: on(7), pointerActive: on(8),
                                     exclusive: on(9), paused: on(10), reading: on(11), undoShowing: on(12), practice: on(13)))
        }
        return list
    }

    var busyFlags: Int {
        [continuous, guided, recovered, checking, meetingLive, requestShowing, numbersShowing, imageImport, pointerActive,
         exclusive, paused, reading, undoShowing].filter { $0 }.count
    }
}
