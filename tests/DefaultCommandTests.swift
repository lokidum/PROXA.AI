import Foundation

/// The fixed spoken commands of the default build: grammar, near misses, the steps they mean and the help list.
/// Pure values only. No screen, event or Accessibility call.
func checkDefaultCommands() {
    checkDefaultGrammar()
    checkDefaultNearMisses()
    checkDefaultSteps()
    checkDefaultZoomRoutes()
    checkDefaultHelp()
    checkDefaultWindowOnly()
    checkViewOnlyReach()
    checkDriveSentences()
}

private func checkDefaultGrammar() {
    var seen = Set<String>()
    for entry in DefaultCommand.fixed {
        check(!seen.contains(entry.text), "no repeated phrase " + entry.text)
        seen.insert(entry.text)
        check(entry.text == Command.normal(entry.text), "table phrase is already normal " + entry.text)
        check(DefaultCommand.parse(entry.text, pageReading: true) == entry.command, "parses " + entry.text)
        check(DefaultCommand.parse(entry.text.uppercased() + ".", pageReading: true) == entry.command, "case and full stop " + entry.text)
        check(DefaultCommand.parse("  " + entry.text + "  ", pageReading: true) == entry.command, "outer spaces " + entry.text)
        // The wake name comes first. The grammar sees only what follows it.
        check(Drive.addressed("Proxa, " + entry.text) == entry.text, "wake name then " + entry.text)
        check(Drive.addressed(entry.text) == nil, "no wake name, no command " + entry.text)
        check(DefaultCommand.parse("proxa " + entry.text) == nil, "the wake name is not part of the grammar " + entry.text)
    }
    check(DefaultCommand.parse("switch to Mail") == .switchTo("Mail"), "switch to a named app")
    check(DefaultCommand.parse("Switch to google chrome.") == .switchTo("Google Chrome"), "two word app name")
    check(DefaultCommand.parse("switch to text edit") == .switchTo("Text Edit"), "text edit")
    for phrase in ["help", "What can I say?", "show commands", "commands"] {
        check(DefaultCommand.parse(phrase) == .help, "help phrase " + phrase)
    }
    for phrase in ["help me", "what can i say about it", "helpful"] {
        check(DefaultCommand.parse(phrase) == nil, "help is exact " + phrase)
    }
}

private func checkDefaultNearMisses() {
    let refused = ["scroll to top please", "please scroll to top", "scroll to top and send", "scroll to the very top",
                   "scroll up a lot please", "scroll up lots", "scroll a lot", "page up now", "pageup", "page  up and down",
                   "scroll left and right", "scroll", "scroll to", "zoom", "zoom in a bit", "zoom in then out", "zoom to fit",
                   "actual size please", "minimise", "minimise the window", "minimise windows", "full screen please",
                   "make it full screen", "exit full-screen", "leave full screen", "close", "close window now", "close all windows",
                   "close the window", "close window then quit", "", "   ", "switch to", "switch to ", "switch to the next desktop",
                   "switch to next app", "switch to my other desktop", "switch desktops", "switch to Mail then Finder",
                   "switch to Mail and send it", "switch to /Applications/Mail", "switch to Mail.app", "switch to ../Mail",
                   "switch to Mail; quit", "switch to a b c d e", "switch to proxa", "switch to desktop", "switch to the Mail app",
                   "scroll to top\nand bottom", "scroll to top\u{200b}", "scroll to tóp", "helpme", "what can i say?? now"]
    for phrase in refused {
        check(DefaultCommand.parse(phrase) == nil, "near miss refused: " + phrase.debugDescription)
    }
    let long = "switch to " + String(repeating: "a", count: 41)
    check(DefaultCommand.parse(long) == nil, "an app name is bounded")
    check(DefaultCommand.parse(String(repeating: "scroll to top ", count: 20)) == nil, "a long phrase is refused")
    // Phrases other grammars own keep their meaning and are not claimed here.
    for phrase in ["scroll up", "scroll down", "zoom window", "next window", "move window left", "click", "show grid",
                   "open Mail", "stop", "undo window change", "resize window to half"] {
        check(DefaultCommand.parse(phrase) == nil, "left to its own grammar: " + phrase)
    }
}

private func checkDefaultSteps() {
    let id = UUID()
    func decode(_ command: DefaultCommand) -> AgentStep? {
        guard let step = command.step else { return nil }
        let wire = [id.uuidString, step.op.rawValue] + step.arguments
        guard let data = try? JSONSerialization.data(withJSONObject: wire) else { return nil }
        return try? AgentStep.decode(data)
    }
    for entry in DefaultCommand.fixed where entry.command.step != nil {
        check(decode(entry.command) != nil, "step decodes for " + entry.text)
    }
    check(decode(.switchTo("Mail"))?.op == .switchTo, "switch step")
    check(DefaultCommand.help.step == nil, "help is not a step")
    check(decode(.scroll(.top))?.arguments == [.word("up"), .word("top")], "top is up to the top")
    check(decode(.scroll(.bottom))?.arguments == [.word("down"), .word("bottom")], "bottom is down to the bottom")
    check(decode(.scroll(.pageDown))?.arguments == [.word("down"), .word("page")], "page down")
    check(decode(.scroll(.left))?.arguments == [.word("left"), .number(360)], "left is one plain step")
    check(decode(.scroll(.downALot))?.arguments == [.word("down"), .number(1440)], "a lot is four plain steps")
    check(decode(.window(.exitFullScreen))?.arguments == [.word("exit")], "exit full screen")
    check(decode(.window(.fullScreen))?.arguments == [], "full screen has no argument")
    check(decode(.window(.close))?.op == .closeWindow, "close window is the reviewed close")
    // A scroll step binds to the one scroll area on screen, and to nothing when there are two.
    let window = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 640, height: 480))
    func area(_ name: String, _ index: Int) -> ScreenSnapshot.Element {
        .init(role: .scrollArea, label: name, enabled: true, focused: false,
              frame: CGRect(x: 10, y: 10 + index * 40, width: 120, height: 30), source: .ax, path: [index])
    }
    if let one = ScreenSnapshot(app: "Files", bundle: "test.files", pid: 5, window: window, candidates: [area("List", 0)], partial: false),
       let wire = try? JSONSerialization.data(withJSONObject: [one.generation.uuidString, "scroll", "up", "top"]),
       let step = try? AgentStep.decode(wire) {
        check(AgentReach.bindScroll(step, in: one)?.target == 0, "the one scroll area is bound")
    } else { check(false, "one scroll area fixture") }
    if let two = ScreenSnapshot(app: "Files", bundle: "test.files", pid: 5, window: window,
                                candidates: [area("Sidebar", 0), area("List", 1)], partial: false),
       let wire = try? JSONSerialization.data(withJSONObject: [two.generation.uuidString, "scroll", "up", "top"]),
       let step = try? AgentStep.decode(wire) {
        check(AgentReach.bindScroll(step, in: two) == nil, "two scroll areas bind to nothing")
    } else { check(false, "two scroll areas fixture") }
}

private func checkDefaultZoomRoutes() {
    let id = UUID()
    func step(_ op: String, _ args: [Any]) -> AgentStep? {
        guard let data = try? JSONSerialization.data(withJSONObject: [id.uuidString, op] + args) else { return nil }
        return try? AgentStep.decode(data)
    }
    let preview = AppPacks.builtIn.pack(bundle: "com.apple.Preview", host: nil)
    let notes = AppPacks.builtIn.pack(bundle: "com.apple.Notes", host: nil)
    let viewIn = step("menu", [["View", "Zoom In"]])
    let viewSidebar = step("menu", [["View", "Show Sidebar"]])
    let fileClose = step("menu", [["File", "Close"]])
    let viewOut = step("menu", [["View", "Zoom Out"]])
    check(viewIn.map { DefaultCommand.isZoomRoute($0, pack: preview) } == true, "View Zoom In is a zoom route")
    check(viewOut.map { DefaultCommand.isZoomRoute($0, pack: nil) } == true, "the standard View path needs no pack")
    check(viewSidebar.map { DefaultCommand.isZoomRoute($0, pack: preview) } == false, "no other View item is a zoom route")
    check(fileClose.map { DefaultCommand.isZoomRoute($0, pack: preview) } == false, "no File item is a zoom route")
    check(step("key", ["cmd+equals"]).map { DefaultCommand.isZoomRoute($0, pack: preview) } == true, "the pack zoom shortcut is a zoom route")
    check(step("key", ["cmd+w"]).map { DefaultCommand.isZoomRoute($0, pack: preview) } == false, "close is not a zoom route")
    check(step("key", ["cmd+equals"]).map { DefaultCommand.isZoomRoute($0, pack: notes) } == false, "no pack entry, no shortcut route")
    check(step("press", [0]).map { DefaultCommand.isZoomRoute($0, pack: preview) } == false, "a press is never a zoom route")
}

private func checkDefaultHelp() {
    let catalogue = DefaultCommand.catalogue
    check(!catalogue.isEmpty, "help list is not empty")
    for phrase in catalogue {
        check(DefaultCommand.parses(phrase), "every listed phrase parses: " + phrase.text)
        check(phrase.text == phrase.text.trimmingCharacters(in: .whitespaces), "no stray space " + phrase.text)
    }
    // Every fixed phrase marked as listed is in the list, so a new command cannot be forgotten.
    let allListed = DefaultCommand.catalogue(pageReading: true)
    for entry in DefaultCommand.fixed where entry.listed {
        check(allListed.contains { $0.text == entry.text && $0.topic == entry.topic }, "listed " + entry.text)
    }
    // With the reading switch off the list is exactly the ten tasks it was before reading a page existed.
    let titles = DefaultCommand.lines().map(\.title)
    let before = DefaultCommand.Topic.allCases.filter { $0 != .reading }.map(\.rawValue)
    check(titles == before, "every task has a line, in order, with no reading line while the switch is off")
    check(titles.count == 10, "ten tasks while the reading switch is off")
    check(DefaultCommand.lines(pageReading: true).map(\.title) == DefaultCommand.Topic.allCases.map(\.rawValue), "eleven tasks with it on")
    for task in ["Open and switch", "Windows", "Click", "Scroll", "Zoom", "Search", "Dictation", "Guide", "Meeting", "Stop"] {
        check(titles.contains(task), "task " + task)
    }
    let short = DefaultCommand.shortHelp()
    check(short.hasPrefix("You can say: ") && short.hasSuffix("."), "short help shape")
    for task in DefaultCommand.Topic.allCases {
        if let first = catalogue.first(where: { $0.topic == task }) { check(short.contains(first.text), "short help names " + first.text) }
    }
    check(short.utf16.count < 400, "short help is short")
    let everything = DefaultCommand.lines().map { $0.title + $0.text }.joined() + short
    check(!everything.contains("\u{2013}") && !everything.contains("\u{2014}"), "no long dashes in the list")
    check(GuideGoal.goal(from: "guide me through Chrome") == "Chrome" && GuideGoal.goal(from: "guide me") == nil, "guide goal")
    check(DefaultCommand.notOpen("Mail") == "Mail is not open. Say “Proxa, open Mail”.", "not open wording")
    check(DefaultCommand.guideSwitchOff.hasPrefix("Guided walkthroughs need the “Guide me through” switch in Settings, Experimental."), "guide switch wording uses the real switch title")
}

private func checkDefaultWindowOnly() {
    typealias S = ScreenSnapshot
    let gate = CancellationGate()
    let token = gate.renew()
    let window = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 640, height: 480))
    let now = ContinuousClock.Instant.now
    guard let frame = S(app: "Editor", bundle: "test.editor", pid: 37, window: window, candidates: [], partial: false,
                        takenAt: now, windowOnly: true) else { return check(false, "window only fixture") }
    func tier(_ op: String, _ args: [Any]) -> RiskTier {
        let wire = [frame.generation.uuidString, op] + args
        guard let data = try? JSONSerialization.data(withJSONObject: wire), let step = try? AgentStep.decode(data) else { return .blocked }
        var evidence = AgentEvidence(proposal: step, pid: 37, bundle: "test.editor", window: window, gate: gate, token: token,
                                     secureInput: false, context: .read)
        evidence.resolvedResource = true
        return RiskTier.assess(step, in: frame, evidence: evidence, now: now)
    }
    check(tier("switchTo", ["Mail"]) == .blocked, "a window only snapshot never authorises a switch")
    check(tier("menu", [["View", "Zoom In"]]) == .blocked, "a menu step is blocked on a window only snapshot")
    check(tier("press", [0]) == .blocked, "a press has no target in a window only snapshot")
    check(tier("minimise", []) == .reversible, "minimise needs only the window")
    check(tier("fullScreen", ["exit"]) == .reversible, "exit full screen needs only the window")
    check(tier("closeWindow", []) == .consequential, "close window is still reviewed")
}

private func checkViewOnlyReach() {
    let privateApps = ["com.apple.Notes", "com.apple.mail", "com.apple.iChat", "com.apple.iCal"]
    let plainApps = ["com.apple.finder", "com.apple.Preview", "com.google.Chrome", "com.apple.reminders", "com.apple.TextEdit",
                      "com.apple.MobileSMS"]
    let blocked = ["com.apple.Terminal", "com.googlecode.iterm2", "com.1password.1password", "com.apple.systempreferences"]
    let viewOnly: [AgentStep.Op] = [.scroll, .zoom, .switchTo, .minimise, .fullScreen]
    let others: [AgentStep.Op] = [.press, .type, .closeWindow, .menu, .key, .open, .quit, .hide, .clear, .select, .choose,
                                  .openURL, .drag, .searchWeb, .openFile, .undo, .moveWindow]
    for op in viewOnly {
        check(ScreenPrivacy.isViewOnly(op), "view only: " + op.rawValue)
    }
    for op in others {
        check(!ScreenPrivacy.isViewOnly(op), "not view only: " + op.rawValue)
    }
    check(ScreenPrivacy.isViewOnly(.menu, zoomRoute: true), "a zoom menu route is view only")
    check(ScreenPrivacy.isViewOnly(.key, zoomRoute: true), "a zoom shortcut route is view only")
    check(!ScreenPrivacy.isViewOnly(.press, zoomRoute: true), "a press is never view only")
    check(!ScreenPrivacy.isViewOnly(.closeWindow, zoomRoute: true), "close window is never view only")
    for bundle in privateApps {
        check(ScreenPrivacy.listed(bundle), "listed: " + bundle)
        check(!ScreenPrivacy.permits(bundle: bundle, viewOnly: false), "still not read: " + bundle)
        check(ScreenPrivacy.permits(bundle: bundle, viewOnly: true), "view only allowed in " + bundle)
    }
    for bundle in plainApps {
        check(ScreenPrivacy.permits(bundle: bundle, viewOnly: false), "allowed: " + bundle)
        check(ScreenPrivacy.permits(bundle: bundle, viewOnly: true), "view only allowed: " + bundle)
    }
    for bundle in blocked {
        check(!ScreenPrivacy.permits(bundle: bundle, viewOnly: false), "protected: " + bundle)
        check(!ScreenPrivacy.permits(bundle: bundle, viewOnly: true), "protected even view only: " + bundle)
    }
    check(DefaultCommand.scrollsByWheel(bundle: "com.google.Chrome"), "Chrome pages scroll by wheel")
    check(DefaultCommand.scrollsByWheel(bundle: "com.apple.Notes"), "Notes scrolls by wheel")
    check(!DefaultCommand.scrollsByWheel(bundle: "com.apple.finder"), "Finder keeps the scroll bar path")
    check(!DefaultCommand.scrollsByWheel(bundle: "com.apple.Safari"), "Safari is refused before this")
    check(DefaultCommand.wheel(.top, windowHeight: 800) == nil, "top has no wheel move")
    check(DefaultCommand.wheel(.bottom, windowHeight: 800) == nil, "bottom has no wheel move")
    check(DefaultCommand.wheel(.pageDown, windowHeight: 800)?.vertical == -720, "page down is 90 percent")
    check(DefaultCommand.wheel(.pageUp, windowHeight: 800)?.vertical == 720, "page up")
    check(DefaultCommand.wheel(.pageUp, windowHeight: 99999)?.vertical == 2000, "a page is capped")
    check(DefaultCommand.wheel(.pageUp, windowHeight: 0)?.vertical == 120, "a page has a floor")
    check(DefaultCommand.wheel(.left, windowHeight: 800)?.horizontal == 360, "left")
    check(DefaultCommand.wheel(.right, windowHeight: 800)?.horizontal == -360, "right")
    check(DefaultCommand.wheel(.downALot, windowHeight: 800)?.vertical == -1440, "down a lot")
    check(DefaultCommand.safariRefusal == "I cannot act in Safari yet. Chrome works.", "Safari wording")
    // A window only snapshot reaches a view only step only when the spoken flag is set.
    typealias S = ScreenSnapshot
    let gate = CancellationGate()
    let token = gate.renew()
    let window = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 640, height: 480))
    let now = ContinuousClock.Instant.now
    guard let frame = S(app: "Notes", bundle: "com.apple.Notes", pid: 37, window: window, candidates: [], partial: false,
                        takenAt: now, windowOnly: true) else { return check(false, "notes frame fixture") }
    func tier(_ op: String, _ args: [Any], flag: Bool) -> RiskTier {
        let wire = [frame.generation.uuidString, op] + args
        guard let data = try? JSONSerialization.data(withJSONObject: wire), let step = try? AgentStep.decode(data) else { return .blocked }
        var evidence = AgentEvidence(proposal: step, pid: 37, bundle: "com.apple.Notes", window: window, gate: gate, token: token,
                                     secureInput: false, context: .read)
        evidence.resolvedBundle = "com.apple.finder"
        evidence.windowOnlyOK = flag
        return RiskTier.assess(step, in: frame, evidence: evidence, now: now)
    }
    check(tier("switchTo", ["Finder"], flag: false) == .blocked, "no flag, no window only switch")
    check(tier("switchTo", ["Finder"], flag: true) == .reversible, "flag, a window only switch")
    check(tier("press", [0], flag: true) == .blocked, "the flag does not help a press")
    check(tier("type", [0, "hello"], flag: true) == .blocked, "the flag does not help typing")
    check(tier("closeWindow", [], flag: true) == .blocked, "the flag does not help close window")
    checkMailFloor(frame: frame, window: window, gate: gate, token: token, now: now)
}

private func checkMailFloor(frame: ScreenSnapshot, window: ScreenBinding.Window, gate: CancellationGate, token: UUID,
                            now: ContinuousClock.Instant) {
    for bundle in ["com.apple.mail", "com.apple.MobileSMS", "com.apple.iChat"] {
        guard let shot = ScreenSnapshot(app: "App", bundle: bundle, pid: 37, window: window, candidates: [], partial: false,
                                        takenAt: now, windowOnly: true) else { return check(false, "floor fixture") }
        func tier(_ op: String, _ args: [Any], flag: Bool) -> RiskTier {
            let wire = [shot.generation.uuidString, op] + args
            guard let data = try? JSONSerialization.data(withJSONObject: wire), let step = try? AgentStep.decode(data) else { return .blocked }
            var evidence = AgentEvidence(proposal: step, pid: 37, bundle: bundle, window: window, gate: gate, token: token,
                                         secureInput: false, context: .read)
            evidence.resolvedBundle = "com.apple.finder"
            evidence.windowOnlyOK = flag
            return RiskTier.assess(step, in: shot, evidence: evidence, now: now)
        }
        check(tier("switchTo", ["Finder"], flag: false) == .blocked || tier("switchTo", ["Finder"], flag: false) == .consequential,
              "no flag keeps the floor in " + bundle)
        check(tier("switchTo", ["Finder"], flag: true) == .reversible, "a view only switch has no card in " + bundle)
        check(tier("minimise", [], flag: false) == .consequential, "minimise from the planner keeps the floor in " + bundle)
        check(tier("minimise", [], flag: true) == .reversible, "a spoken minimise has no card in " + bundle)
        check(tier("closeWindow", [], flag: true) == .blocked, "close window keeps its rules in " + bundle)
    }
}

func checkDriveSentences() {
    for sentence in DriveSentences.all {
        check(sentence.count < 110, "short enough: " + sentence)
        check(sentence.hasSuffix(".") || sentence.hasSuffix("”"), "ends cleanly: " + sentence)
        check(!sentence.contains("\u{2013}") && !sentence.contains("\u{2014}"), "no long dashes: " + sentence)
    }
    check(DriveSentences.switchBlocked(.secureInput) == DriveRefusal.secureTyping.sentence, "secure input wording")
    check(DriveSentences.switchBlocked(.originProtected) == DefaultCommand.privateApp, "protected front app wording")
    check(DriveSentences.switchBlocked(.targetProtected).hasSuffix("Use Command Tab to go there yourself."), "protected target hint")
    check(DriveSentences.agentSwitch == "That needs the Agent switch in Settings, Experimental.", "agent switch wording")
    check(DriveSentences.screenRecordingReopen == "After allowing it, quit and reopen Proxa.", "reopen wording")
    let talk = ["draft hello", "type hello", "insert draft", "find the meeting in the text editor", "show running apps", "scan panels", "read image",
                "show draft", "read draft", "scan window controls"]
    for phrase in talk {
        check(DriveSentences.isTalkOnly(Command.parse(phrase)), "talk only: " + phrase)
    }
    for phrase in ["open mail", "time", "stop", "show grid", "xyzzy"] {
        check(!DriveSentences.isTalkOnly(Command.parse(phrase)), "not talk only: " + phrase)
    }
    check(FileVoice.parse("find file budget") == .find("budget"), "find file")
    check(FileVoice.parse("Open found file Budget 2026") == .open("Budget 2026"), "open found file")
    check(FileVoice.parse("reveal found file.") == .reveal, "reveal found file")
    for phrase in ["find file", "find file ", "open found file", "reveal file", "find files budget"] {
        check(FileVoice.parse(phrase) == nil, "file near miss: " + phrase)
    }
    for phrase in DefaultCommand.catalogue {
        if phrase.owner == .files || phrase.owner == .pointerSteps || phrase.text.hasSuffix("desktop") {
            check(DefaultCommand.parses(phrase), "listed and parses: " + phrase.text)
        }
    }
}
