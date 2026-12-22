import Foundation

/// Fixed spoken commands that work in the default build, with every experimental switch off. The grammar is
/// exact: lower case words after the wake name, nothing before, after or between them. A near miss is nil.
/// Nothing here reads a screen or acts. Native code maps a command onto an existing guarded step, and the
/// help list is generated from the same tables, so the list cannot drift from what parses.
enum DefaultCommand: Equatable, Sendable {
    enum Scroll: Equatable, Sendable { case top, bottom, left, right, pageUp, pageDown, upALot, downALot }
    enum Zoom: String, Equatable, Sendable { case zoomIn = "in", zoomOut = "out", actualSize = "actual" }
    enum Window: Equatable, Sendable { case minimise, fullScreen, exitFullScreen, close }

    /// Numbered controls (core/NumberOverlay.swift). Not an agent step: native code reads, draws and presses.
    case scroll(Scroll), zoom(Zoom), switchTo(String), window(Window), help, numbers(NumberOverlay.Spoken)
    /// "Next app", "mission control" and "desktop 3" (core/AppCycle.swift, MissionControl.swift, DesktopJump.swift).
    /// Not agent steps: native code reads the facts, core decides, and the guarded routes do the work.
    case cycleApp(AppCycle.Direction), missionControl(MissionControl.Kind), desktop(Int)
    /// "Read this page" and its controls (core/PageText.swift). Only the first is an agent step.
    case readPage(PageText.Voice)

    /// A plain sideways nudge matches the wheel step of "scroll up". A lot is four of them.
    static let plainPoints = 360
    static let lotPoints = 1440

    // MARK: Wording

    static let noZoom = "This app has no zoom command I can find."
    static let zoomSent = "Zoom command sent"
    static let zoomUnseen = "I used the zoom command but cannot see whether the view changed"
    static let noScrollArea = "I can’t find one scroll area to move. In a web page, say scroll up or scroll down."
    static let privateApp = "Proxa does not act in this app for that, to keep what is in it private."
    static let noSuchApp = "I can’t find that app."
    /// The key of the switch guided walkthroughs need. Its title comes from `ExperimentalFlags`, so the words said and
    /// shown are always the switch's real name in Settings.
    static let guideKey = "proxa.guide.loop"
    static var guideSwitchOff: String {
        "Guided walkthroughs need the “" + switchTitle(guideKey) + "” switch in Settings, Experimental. I can teach the built-in lessons now."
    }

    /// The title Settings shows for a switch, or the key itself if no such switch exists (a test catches that).
    static func switchTitle(_ key: String) -> String { ExperimentalFlags.flag(key)?.title ?? key }

    static let safariRefusal = "I cannot act in Safari yet. Chrome works."
    static let noTopBottom = "I can’t jump to the top or bottom here. Say scroll up or scroll down."

    /// Bundles whose pages are scrolled with a wheel event, because their controls are not read: Chrome pages
    /// (a web area has no scroll bar to write) and the apps in `ScreenPrivacy` (Mail, Notes and the like).
    static func scrollsByWheel(bundle: String) -> Bool {
        bundle.lowercased() == "com.google.chrome" || ScreenPrivacy.listed(bundle)
    }

    /// The wheel movement for a scroll phrase, in pixels. Vertical is positive upwards and horizontal positive to
    /// the left, as the existing "scroll up" wheel step has it. Nil for top and bottom: one wheel event cannot say
    /// "all the way", so those are a bounded run of wheel events with the position read after each
    /// (`ScrollEnd`, `wheelScrollToEdge`), not one move.
    static func wheel(_ kind: Scroll, windowHeight: Double) -> (horizontal: Int, vertical: Int)? {
        let page = Int(max(120, min(2000, windowHeight * 0.9)))
        switch kind {
        case .top, .bottom: return nil
        case .left: return (plainPoints, 0)
        case .right: return (-plainPoints, 0)
        case .pageUp: return (0, page)
        case .pageDown: return (0, -page)
        case .upALot: return (0, lotPoints)
        case .downALot: return (0, -lotPoints)
        }
    }

    static func notOpen(_ name: String) -> String { name + " is not open. Say “Proxa, open " + name + "”." }
    static func alreadyFront(_ name: String) -> String { name + " is already in front." }

    // MARK: Grammar

    enum Topic: String, CaseIterable, Sendable {
        case openAndSwitch = "Open and switch", windows = "Windows", click = "Click", scroll = "Scroll"
        case zoom = "Zoom", search = "Search", reading = "Read a page", dictation = "Dictation", guide = "Guide"
        case meeting = "Meeting", stop = "Stop"
    }

    struct Entry: Sendable {
        let text: String
        let command: DefaultCommand
        let topic: Topic
        /// The one spelling the help list shows. Other spellings still parse.
        let listed: Bool
        var isReading: Bool { topic == .reading }
        init(_ text: String, _ command: DefaultCommand, _ topic: Topic, listed: Bool = false) {
            self.text = text
            self.command = command
            self.topic = topic
            self.listed = listed
        }
    }

    private static let basic: [Entry] = [
        Entry("scroll to top", .scroll(.top), .scroll, listed: true),
        Entry("scroll to the top", .scroll(.top), .scroll),
        Entry("scroll to bottom", .scroll(.bottom), .scroll, listed: true),
        Entry("scroll to the bottom", .scroll(.bottom), .scroll),
        Entry("go to the top", .scroll(.top), .scroll),
        Entry("go to top", .scroll(.top), .scroll),
        Entry("top of page", .scroll(.top), .scroll),
        Entry("top of the page", .scroll(.top), .scroll),
        Entry("scroll all the way up", .scroll(.top), .scroll),
        Entry("scroll all the way to the top", .scroll(.top), .scroll),
        Entry("go to the bottom", .scroll(.bottom), .scroll),
        Entry("go to bottom", .scroll(.bottom), .scroll),
        Entry("bottom of page", .scroll(.bottom), .scroll),
        Entry("bottom of the page", .scroll(.bottom), .scroll),
        Entry("scroll all the way down", .scroll(.bottom), .scroll),
        Entry("scroll all the way to the bottom", .scroll(.bottom), .scroll),
        Entry("scroll left", .scroll(.left), .scroll, listed: true),
        Entry("scroll right", .scroll(.right), .scroll, listed: true),
        Entry("page up", .scroll(.pageUp), .scroll, listed: true),
        Entry("page down", .scroll(.pageDown), .scroll, listed: true),
        Entry("scroll up a lot", .scroll(.upALot), .scroll, listed: true),
        Entry("scroll down a lot", .scroll(.downALot), .scroll, listed: true),
        Entry("zoom in", .zoom(.zoomIn), .zoom, listed: true),
        Entry("zoom out", .zoom(.zoomOut), .zoom, listed: true),
        Entry("actual size", .zoom(.actualSize), .zoom, listed: true),
        Entry("minimise window", .window(.minimise), .windows, listed: true),
        Entry("minimize window", .window(.minimise), .windows),
        Entry("full screen", .window(.fullScreen), .windows, listed: true),
        Entry("exit full screen", .window(.exitFullScreen), .windows, listed: true),
        Entry("close window", .window(.close), .windows, listed: true)
    ]

    private static func readingEntries() -> [Entry] {
        var found = [Entry]()
        for phrase in PageText.phrases {
            found.append(Entry(phrase.text, .readPage(phrase.voice), .reading, listed: phrase.listed))
        }
        return found
    }

    static let fixed: [Entry] = basic + readingEntries()

    private static let helpPhrases = ["help", "what can i say", "show commands", "commands"]

    private static func normal(_ raw: String) -> String? {
        guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
        let words = Command.normal(raw)
        return words.isEmpty ? nil : words
    }

    /// Words that start an app name this grammar must leave alone: the desktop commands and the two-step route.
    private static let notAnApp: Set<String> = ["the", "next", "previous", "my", "other", "desktop", "desktops", "space", "spaces", "proxa"]

    /// A spoken app name. Plain letters, digits and a few marks, up to four words, no compound request.
    static func appName(_ raw: String) -> String? {
        let name = raw.lowercased()
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " +&'-"))
        guard (1...40).contains(name.utf8.count), name == name.trimmingCharacters(in: .whitespaces),
              name.unicodeScalars.allSatisfy(allowed.contains), !name.contains("  ") else { return nil }
        let words = name.split(separator: " ").map(String.init)
        guard let first = words.first, words.count <= 4, !notAnApp.contains(first),
              !words.contains("then"), !words.contains("and") else { return nil }
        return words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// `numbersShowing` is true only while the numbered overlay is on screen. A bare number, a number word and
    /// "number 14" mean something only then.
    /// `pageReading` is true only while `proxa.page.read` is on. Off, the reading phrases are not in the grammar at
    /// all, so every one of them falls through exactly as it did before they existed.
    static func parse(_ raw: String, numbersShowing: Bool = false, pageReading: Bool = false) -> DefaultCommand? {
        guard let words = normal(raw) else { return nil }
        if helpPhrases.contains(words) { return .help }
        if let entry = fixed.first(where: { $0.text == words && (pageReading || !$0.isReading) }) { return entry.command }
        // Precedence, in this order: the fixed phrases, then the app, Mission Control and desktop phrases, then
        // the numbers grammar, then "switch to". "Desktop 3" starts with a word the numbers grammar never
        // reads, a bare "three" is only a number while the numbers show, and "click 3" is never a desktop.
        if let direction = AppCycle.parse(words) { return .cycleApp(direction) }
        if let kind = MissionControl.parse(words) { return .missionControl(kind) }
        if let number = DesktopJump.parse(words) { return .desktop(number) }
        if let spoken = NumberOverlay.parse(raw, showing: numbersShowing) { return .numbers(spoken) }
        let prefix = "switch to "
        guard words.hasPrefix(prefix), let name = appName(String(words.dropFirst(prefix.count))) else { return nil }
        return .switchTo(name)
    }

    /// The edge phrases that did not exist before "scroll to top" was made to work. Only these choose among several
    /// scroll areas by the pointer; the older phrases keep the older rule.
    static let edgeAliases: Set<String> = [
        "go to the top", "go to top", "top of page", "top of the page", "scroll all the way up",
        "scroll all the way to the top", "go to the bottom", "go to bottom", "bottom of page", "bottom of the page",
        "scroll all the way down", "scroll all the way to the bottom"
    ]

    static func isEdgeAlias(_ raw: String) -> Bool {
        guard let words = normal(raw) else { return false }
        return edgeAliases.contains(words)
    }

    // MARK: Native steps

    /// The agent step this command means, as an operation and its arguments (no generation yet). Help has none.
    var step: (op: AgentStep.Op, arguments: [Any])? {
        switch self {
        case .scroll(let kind):
            switch kind {
            case .top: return (.scroll, ["up", "top"])
            case .bottom: return (.scroll, ["down", "bottom"])
            case .left: return (.scroll, ["left", Self.plainPoints])
            case .right: return (.scroll, ["right", Self.plainPoints])
            case .pageUp: return (.scroll, ["up", "page"])
            case .pageDown: return (.scroll, ["down", "page"])
            case .upALot: return (.scroll, ["up", Self.lotPoints])
            case .downALot: return (.scroll, ["down", Self.lotPoints])
            }
        case .zoom(let kind): return (.zoom, [kind.rawValue])
        case .switchTo(let name): return (.switchTo, [name])
        case .window(let kind):
            switch kind {
            case .minimise: return (.minimise, [])
            case .fullScreen: return (.fullScreen, [])
            case .exitFullScreen: return (.fullScreen, ["exit"])
            case .close: return (.closeWindow, [])
            }
        case .readPage(let voice): return voice == .read ? (.readPage, []) : nil
        case .help, .numbers, .cycleApp, .missionControl, .desktop: return nil
        }
    }

    /// A menu or shortcut step that is exactly one of the zoom routes for this app's pack. Only a zoom command
    /// said by the person may take these two operations without a card, and only on these routes.
    static func isZoomRoute(_ step: AgentStep, pack: AppPack?) -> Bool {
        for word in ["in", "out", "actual"] {
            if step.op == .menu, AgentReach.zoomPaths(word, pack: pack).contains(step.path) { return true }
            if step.op == .key, let text = step.text, AgentReach.zoomShortcut(word, pack: pack) == text { return true }
        }
        return false
    }

    // MARK: The help list

    /// Which grammar owns a listed phrase, so a test can check it with that grammar.
    enum Owner: Sendable { case fixed, window, direct, pointer, navigation, writing, draft, guide, stop, files, numbers, pointerSteps, cycle, mission, spaces, gaze }

    struct Phrase: Sendable {
        let text: String
        let owner: Owner
        let topic: Topic
        /// The switch the phrase needs, or nil when it works with every switch off. A phrase that needs a switch is
        /// never in the default list; it is shown under "Needs a switch in Settings" with the switch's real title.
        var needs: String? = nil
    }

    /// Listed phrases that other grammars own. Each one works in Self drive with every switch off.
    private static let others: [Phrase] = [
        Phrase(text: "open Mail", owner: .navigation, topic: .openAndSwitch),
        Phrase(text: "switch to Mail", owner: .fixed, topic: .openAndSwitch),
        Phrase(text: "next app", owner: .cycle, topic: .openAndSwitch),
        Phrase(text: "previous app", owner: .cycle, topic: .openAndSwitch),
        Phrase(text: "move window left", owner: .window, topic: .windows),
        Phrase(text: "next window", owner: .window, topic: .windows),
        Phrase(text: "next desktop", owner: .direct, topic: .windows),
        Phrase(text: "previous desktop", owner: .direct, topic: .windows),
        Phrase(text: "desktop 3", owner: .spaces, topic: .windows),
        Phrase(text: "mission control", owner: .mission, topic: .windows),
        Phrase(text: "close mission control", owner: .mission, topic: .windows),
        Phrase(text: "app windows", owner: .mission, topic: .windows),
        Phrase(text: "show desktop", owner: .mission, topic: .windows),
        Phrase(text: "find file budget", owner: .files, topic: .search),
        Phrase(text: "open found file budget", owner: .files, topic: .search),
        Phrase(text: "reveal found file", owner: .files, topic: .search),
        Phrase(text: "click", owner: .direct, topic: .click),
        Phrase(text: "click the back button", owner: .direct, topic: .click),
        Phrase(text: "click that", owner: .gaze, topic: .click),
        Phrase(text: "press that", owner: .gaze, topic: .click),
        Phrase(text: "show grid", owner: .pointer, topic: .click),
        Phrase(text: "rest dwell", owner: .gaze, topic: .click),
        Phrase(text: "resume dwell", owner: .gaze, topic: .click),
        Phrase(text: "show numbers", owner: .numbers, topic: .click),
        Phrase(text: "click 14", owner: .numbers, topic: .click),
        Phrase(text: "next numbers", owner: .numbers, topic: .click),
        Phrase(text: "hide numbers", owner: .numbers, topic: .click),
        Phrase(text: "scan numbers", owner: .numbers, topic: .click),
        Phrase(text: "double click budget", owner: .pointerSteps, topic: .click),
        Phrase(text: "right click budget", owner: .pointerSteps, topic: .click),
        Phrase(text: "scroll up", owner: .direct, topic: .scroll),
        Phrase(text: "scroll down", owner: .direct, topic: .scroll),
        Phrase(text: "search for coastal walks", owner: .navigation, topic: .search),
        Phrase(text: "write an email the meeting starts at nine", owner: .writing, topic: .dictation),
        Phrase(text: "make a note meeting on Tuesday", owner: .draft, topic: .dictation),
        Phrase(text: "guide me through Chrome", owner: .guide, topic: .guide, needs: guideKey),
        Phrase(text: "stop", owner: .stop, topic: .stop)
    ]

    /// Every listed phrase, in the order of `Topic.allCases`, fixed ones first inside each topic.
    static var catalogue: [Phrase] { catalogue(pageReading: false) }

    static func catalogue(pageReading: Bool) -> [Phrase] {
        catalogue(dwellOn: ExperimentalFlags.effective(GazeSettings.dwellKey), pageReading: pageReading)
    }

    /// The pointer's own phrases (owner `.gaze`) are listed only while dwell is effectively on, because each
    /// listed phrase must work with every switch off. With it off the list is exactly what it was before.
    static func catalogue(dwellOn: Bool, pageReading: Bool = false) -> [Phrase] {
        var found = [Phrase]()
        for topic in Topic.allCases {
            found += fixed.filter { $0.topic == topic && $0.listed && (pageReading || !$0.isReading) }.map { Phrase(text: $0.text, owner: .fixed, topic: topic) }
            found += others.filter { $0.topic == topic && $0.needs == nil && ($0.owner != .gaze || dwellOn) }
        }
        return found
    }

    /// Listed phrases that work only with a switch on, in topic order. Shown apart from the default list.
    static var needingSwitch: [Phrase] {
        Topic.allCases.flatMap { topic in others.filter { $0.topic == topic && $0.needs != nil } }
    }

    static let needsSwitchTitle = "Needs a switch in Settings"

    /// One line per phrase that needs a switch: the phrase, then the switch's real title.
    static func switchLines() -> [String] {
        needingSwitch.filter(parses).compactMap { phrase in
            phrase.needs.map { phrase.text + ": turn on “" + switchTitle($0) + "” in Settings, Experimental" }
        }
    }

    /// The topic's note for a topic with no spoken phrase in this build.
    static func note(_ topic: Topic) -> String? {
        switch topic {
        case .meeting: return "Choose Meeting in the panel to start captions. Speech from a call never runs a command."
        case .guide: return "Choose Guide in the panel for the built-in lessons. Guided walkthroughs need a switch, listed under " + needsSwitchTitle + "."
        default: return nil
        }
    }

    /// Whether the phrase's own grammar accepts it. The help list is only ever made of phrases that do.
    static func parses(_ phrase: Phrase) -> Bool { parses(phrase, pageReading: false) }

    static func parses(_ phrase: Phrase, pageReading: Bool) -> Bool {
        switch phrase.owner {
        case .fixed: return parse(phrase.text, pageReading: pageReading) != nil
        case .window: return AgentCommand.window(phrase.text) != nil
        case .direct: return DirectControl.parse(phrase.text) != nil
        case .pointer: return PointerCommand.parse(phrase.text) != nil
        case .navigation: return ActionPolicy.navigation(phrase.text) != nil
        case .writing: return DriveWriting.parse(phrase.text, bundle: nil) != nil
        case .draft:
            guard let edit = DriveDraftEdit.parse(phrase.text) else { return false }
            return edit != .invalid
        case .guide: return GuideGoal.goal(from: phrase.text) != nil
        case .stop: return Command.parse(phrase.text) == .stop
        case .files: return FileVoice.parse(phrase.text) != nil
        case .numbers: return NumberOverlay.parse(phrase.text, showing: true) != nil
        case .pointerSteps: return PointerVoice.parse(phrase.text) != nil
        case .cycle: return AppCycle.parse(Command.normal(phrase.text)) != nil
        case .mission: return MissionControl.parse(Command.normal(phrase.text)) != nil
        case .spaces: return DesktopJump.parse(Command.normal(phrase.text)) != nil
        case .gaze: return GazeRules.Spoken.parse(phrase.text) != nil
        }
    }

    /// Phrases per topic for the on-screen list.
    static func lines(dwellOn: Bool = ExperimentalFlags.effective(GazeSettings.dwellKey),
                      pageReading: Bool = false) -> [(title: String, text: String)] {
        let all = catalogue(dwellOn: dwellOn, pageReading: pageReading).filter { parses($0, pageReading: pageReading) }
        return Topic.allCases.compactMap { topic in
            let phrases = all.filter { $0.topic == topic }.map(\.text)
            if !phrases.isEmpty { return (topic.rawValue, phrases.joined(separator: " · ")) }
            return note(topic).map { (topic.rawValue, $0) }
        }
    }

    /// One short sentence for the result line and the announcement: the first phrase of each topic.
    static func shortHelp(pageReading: Bool = false) -> String {
        let all = catalogue(pageReading: pageReading).filter { parses($0, pageReading: pageReading) }
        let firsts = Topic.allCases.compactMap { topic in all.first(where: { $0.topic == topic })?.text }
        return "You can say: " + firsts.joined(separator: ", ") + "."
    }
}

/// The start of a guide request. Shared by the app and the help list so the two cannot disagree.
enum GuideGoal {
    static let starters = ["guide me to ", "guide me through ", "guide me ", "walk me through "]

    /// The goal in a spoken request, or nil when the phrase is not a guide request.
    static func goal(from addressed: String) -> String? {
        let key = Command.normal(addressed)
        guard let prefix = starters.first(where: key.hasPrefix) else { return nil }
        let rest = String(addressed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.isEmpty ? nil : rest
    }
}

/// "Find file budget", "open found file budget" and "reveal found file". The name after the words is kept as said.
enum FileVoice: Equatable, Sendable {
    case find(String), open(String), reveal

    static func parse(_ command: String) -> FileVoice? {
        let lower = command.lowercased()
        if lower.hasPrefix("find file ") {
            let name = String(command.dropFirst(10)).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : .find(name)
        }
        if lower.hasPrefix("open found file ") {
            let name = String(command.dropFirst(16)).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : .open(name)
        }
        if Command.normal(command) == "reveal found file" { return .reveal }
        return nil
    }
}

/// Every sentence a dead end now says, chosen here so one table test can hold them all to the same rules.
enum DriveSentences {
    /// Why a spoken "switch to" was not tried, before anything was read.
    enum SwitchBlock: CaseIterable, Sendable { case targetProtected, originProtected, secureInput }

    static func switchBlocked(_ reason: SwitchBlock) -> String {
        switch reason {
        case .secureInput: return DriveRefusal.secureTyping.sentence
        case .originProtected: return DefaultCommand.privateApp
        case .targetProtected: return DefaultCommand.privateApp + " Use Command Tab to go there yourself."
        }
    }

    /// "Switch to Preview then Finder" while Drive is on. Not run in order: each switch needs a fresh look at the screen.
    static let orderedSwitchInDrive = "In Drive, switch to one app at a time. For an ordered switch, use Talk."
    static let orderedSwitchOutsideDrive = "Choose Drive to switch apps."
    static let checkAppName = "Check the app name."
    static let talkOnly = "That command works with Talk. Click Talk or hold Option Space."
    static let agentSwitch = DriveRefusal.switchOff.sentence
    static let screenRecordingReopen = "After allowing it, quit and reopen Proxa."
    static let permissionChanged = "A permission changed. Finish here, then check Settings."
    static let aboutDescription = "Proxa is a voice assistant for your Mac."
    static let aboutPrivacy = "Speech and your data stay on this Mac unless you turn on the optional cloud planner."

    /// Commands that only the Talk button runs: drafts, typing, insert draft, find, running apps, panels, images.
    static func isTalkOnly(_ parsed: Command?) -> Bool {
        guard let parsed else { return false }
        switch parsed {
        case .browser, .time, .front, .stop, .help, .launch: return false
        default: return true
        }
    }

    /// Everything above that is said aloud or shown, for the table test.
    static var all: [String] {
        SwitchBlock.allCases.map(switchBlocked) + [orderedSwitchInDrive, orderedSwitchOutsideDrive, checkAppName, talkOnly, agentSwitch,
                                                   screenRecordingReopen, permissionChanged, aboutDescription, aboutPrivacy]
    }
}
