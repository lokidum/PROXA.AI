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
}

private func checkDefaultGrammar() {
    var seen = Set<String>()
    for entry in DefaultCommand.fixed {
        check(!seen.contains(entry.text), "no repeated phrase " + entry.text)
        seen.insert(entry.text)
        check(entry.text == Command.normal(entry.text), "table phrase is already normal " + entry.text)
        check(DefaultCommand.parse(entry.text) == entry.command, "parses " + entry.text)
        check(DefaultCommand.parse(entry.text.uppercased() + ".") == entry.command, "case and full stop " + entry.text)
        check(DefaultCommand.parse("  " + entry.text + "  ") == entry.command, "outer spaces " + entry.text)
        // The wake name comes first. The grammar sees only what follows it.
        check(Drive.addressed("Proxa, " + entry.text) == entry.text, "wake name then " + entry.text)
        check(Drive.addressed(entry.text) == nil, "no wake name, no command " + entry.text)
        check(DefaultCommand.parse("proxa " + entry.text) == nil, "the wake name is not part of the grammar " + entry.text)
    }
    check(DefaultCommand.parse("switch to Mail") == .switchTo("Mail"), "switch to a named app")
    check(DefaultCommand.parse("Switch to google chrome.") == .switchTo("Google Chrome"), "two word app name")
    check(DefaultCommand.parse("switch to text edit") == .switchTo("Text Edit"), "text edit")
    check(DefaultCommand.helpRequest("What can I say?") && DefaultCommand.helpRequest("help"), "help phrases")
    check(DefaultCommand.helpRequest("Show commands"), "show commands")
    check(!DefaultCommand.helpRequest("help me") && !DefaultCommand.helpRequest("what can i say about it"), "help is exact")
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
    for entry in DefaultCommand.fixed {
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
    for entry in DefaultCommand.fixed where entry.listed {
        check(catalogue.contains { $0.text == entry.text && $0.topic == entry.topic }, "listed " + entry.text)
    }
    let titles = DefaultCommand.lines().map(\.title)
    check(titles == DefaultCommand.Topic.allCases.map(\.rawValue), "every task has a line, in order")
    check(titles.count == 10, "ten tasks")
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
    check(DefaultCommand.guideSwitchOff.hasPrefix("Guided walkthroughs need the Guide loop switch in Settings, Experimental."), "guide switch wording")
}

private func checkDefaultWindowOnly() {
    typealias S = ScreenSnapshot
    let gate = CancellationGate()
    let token = gate.renew()
    let window = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 640, height: 480))
    let now = ContinuousClock.Instant.now
    guard let frame = S(app: "Editor", bundle: "test.editor", pid: 37, window: window, candidates: [], partial: false,
                        takenAt: now, windowOnly: true) else { return check(false, "window only fixture") }
    func tier(_ op: String, _ args: [Any], allow: Bool) -> RiskTier {
        let wire = [frame.generation.uuidString, op] + args
        guard let data = try? JSONSerialization.data(withJSONObject: wire), let step = try? AgentStep.decode(data) else { return .blocked }
        var evidence = AgentEvidence(proposal: step, pid: 37, bundle: "test.editor", window: window, gate: gate, token: token,
                                     secureInput: false, context: .read)
        evidence.resolvedBundle = "com.apple.Mail"
        evidence.resolvedResource = true
        evidence.windowOnlyOK = allow
        return RiskTier.assess(step, in: frame, evidence: evidence, now: now)
    }
    check(tier("switchTo", ["Mail"], allow: false) == .blocked, "a window only snapshot never authorises a switch by itself")
    check(tier("switchTo", ["Mail"], allow: true) == .reversible, "a spoken switch needs only the window")
    check(tier("menu", [["View", "Zoom In"]], allow: false) == .blocked, "a menu step is blocked on a window only snapshot")
    check(tier("menu", [["View", "Zoom In"]], allow: true) == .consequential, "the zoom route is still consequential")
    check(tier("press", [0], allow: true) == .blocked, "a press has no target in a window only snapshot")
    check(tier("minimise", [], allow: false) == .reversible, "minimise needs only the window")
    check(tier("fullScreen", ["exit"], allow: false) == .reversible, "exit full screen needs only the window")
    check(tier("closeWindow", [], allow: false) == .consequential, "close window is still reviewed")
}
