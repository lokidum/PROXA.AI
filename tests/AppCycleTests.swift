import Foundation

/// Next and previous app, Mission Control and "desktop 3": grammar, near misses, order, the Spaces maths, the
/// shortcut table and the rule that nothing runs while Mission Control shows. Pure values only. No window,
/// preference, event or launch is touched.
func checkAppCycle() {
    checkCycleOrder()
    checkCycleWalk()
    checkCycleRefusals()
    checkSpaceGrammar()
    checkSpaceNearMisses()
    checkNumbersPrecedence()
    checkSpacesMap()
    checkSpaceRoute()
    checkShortcutTables()
    checkSpaceSequence()
    checkMissionControl()
    checkMissionGate()
    checkSpaceHelp()
}

private typealias C = AppCycle.Candidate

private func app(_ name: String, _ pid: Int32, bundle: String = "", visible: Bool = true, switchable: Bool = true) -> C {
    C(bundle: bundle.isEmpty ? "test." + name.lowercased() : bundle, name: name, pid: pid, visible: visible, switchable: switchable)
}

private func names(_ list: [C]) -> [String] { list.map(\.name) }

private let mail = app("Mail", 11)
private let notes = app("Notes", 12)
private let maps = app("Maps", 13)
private let music = app("Music", 14)

private func target(_ outcome: AppCycle.Outcome) -> String? {
    if case .go(let found, _, _) = outcome { return found.name }
    return nil
}

private func skippedNames(_ outcome: AppCycle.Outcome) -> [String] {
    if case .go(_, let skipped, _) = outcome { return skipped }
    return []
}

private func decide(_ direction: AppCycle.Direction, front: Int32, _ list: [C]) -> AppCycle.Outcome {
    AppCycle.decide(direction, front: front, list: list, order: .recent, me: 1, isProtected: DirectControl.isProtected)
}

private func checkCycleOrder() {
    let launch = [mail, notes, maps, music]
    let both = AppCycle.ordered(launch, recent: [14, 12])
    check(names(both.list) == ["Music", "Notes", "Mail", "Maps"], "recent apps first, the rest in launch order")
    check(both.order == .recent, "two apps seen is a recent order")
    let one = AppCycle.ordered(launch, recent: [13])
    check(names(one.list) == ["Maps", "Mail", "Notes", "Music"] && one.order == .launch, "one sighting is only the launch order")
    let none = AppCycle.ordered(launch, recent: [])
    check(names(none.list) == names(launch) && none.order == .launch, "nothing seen is the launch order")
    let stale = AppCycle.ordered(launch, recent: [99, 12, 12, 11])
    check(names(stale.list) == ["Notes", "Mail", "Maps", "Music"], "a quit app and a repeat are dropped")
    var recency = AppRecency()
    for pid: Int32 in [5, 6, 7, 6] { recency.activated(pid) }
    check(recency.pids == [6, 7, 5], "the newest is first and a repeat moves up")
    recency.quit(7)
    recency.activated(0)
    check(recency.pids == [6, 5], "a quit app and pid zero leave no trace")
    for pid in 1...100 { recency.activated(Int32(pid)) }
    check(recency.pids.count == AppRecency.limit && recency.pids.first == 100, "the list is bounded")
}

private func checkCycleWalk() {
    let list = [mail, notes, maps, music]
    check(target(decide(.next, front: 11, list)) == "Notes", "next is the one after the front app")
    check(target(decide(.previous, front: 12, list)) == "Mail", "previous is the one before")
    check(target(decide(.next, front: 14, list)) == "Mail", "next wraps from the end to the start")
    check(target(decide(.previous, front: 11, list)) == "Music", "previous wraps from the start to the end")
    check(target(decide(.next, front: 99, list)) == "Mail", "a front app not in the list starts at the first")
    check(target(decide(.previous, front: 99, list)) == "Music", "and previous starts at the last")
    let me = [mail, app("Proxa", 1), notes]
    check(target(decide(.next, front: 11, me)) == "Notes", "Proxa itself is skipped going forward")
    check(target(decide(.previous, front: 12, me)) == "Mail", "and going back")
    let hidden = [mail, app("Hidden", 20, visible: false), notes]
    check(target(decide(.next, front: 11, hidden)) == "Notes", "an app with no visible window is skipped")
    let odd = [mail, app("Odd", 21, switchable: false), notes]
    check(target(decide(.next, front: 11, odd)) == "Notes", "an app the verified route cannot pin is skipped")
    check(target(decide(.next, front: 11, [mail, notes])) == "Notes", "two apps go to the other one")
    check(target(decide(.previous, front: 11, [mail, notes])) == "Notes", "in either direction")
    let again = AppCycle.decide(.next, front: 11, list: list, order: .launch, me: 1, isProtected: DirectControl.isProtected)
    if case .go(_, _, let order) = again { check(order == .launch, "the order that was used is carried") }
    else { check(false, "a target is chosen") }
}

private func checkCycleRefusals() {
    let terminal = app("Terminal", 30, bundle: "com.apple.Terminal")
    let vault = app("Passwords", 31, bundle: "com.apple.Passwords")
    let list = [mail, terminal, vault, notes]
    let next = decide(.next, front: 11, list)
    check(target(next) == "Notes", "a protected app is never the target")
    check(skippedNames(next) == ["Terminal", "Passwords"], "each skipped private app is named, in the order passed")
    let back = decide(.previous, front: 12, list)
    check(target(back) == "Mail" && skippedNames(back) == ["Passwords", "Terminal"], "skipping works backwards")
    let wrapped = decide(.next, front: 12, [terminal, mail, notes])
    check(target(wrapped) == "Mail" && skippedNames(wrapped) == ["Terminal"], "a skip at the wrap")
    let only = decide(.next, front: 11, [mail, terminal, vault])
    check(only == .none(AppCycle.noneLeft(["Terminal", "Passwords"])), "all others private says so")
    check(AppCycle.skipped("Terminal") == "I skipped Terminal, which is private.", "the skip wording")
    check(AppCycle.line(arrived: "Notes", skipped: ["Terminal"], order: .recent)
          == "Notes is in front. I skipped Terminal, which is private.", "the result line names the skip")
    check(AppCycle.line(arrived: "Notes", skipped: [], order: .launch).hasSuffix(AppCycle.launchOrder),
          "launch order is always said")
    check(!AppCycle.line(arrived: "Notes", skipped: [], order: .recent).contains("order"), "recent order adds nothing")
    check(decide(.next, front: 11, []) == .none(AppCycle.nobody), "no apps is said plainly")
    check(decide(.next, front: 11, [mail]) == .none(AppCycle.onlyOne), "one app is said plainly")
    check(decide(.previous, front: 11, [mail, app("Proxa", 1)]) == .none(AppCycle.onlyOne), "Proxa does not count as an app")
    check(decide(.next, front: 11, [mail, app("Hidden", 20, visible: false)]) == .none(AppCycle.onlyOne), "nor does a hidden one")
    let secure = AppCycle.refusal(secureInput: true, origin: "test.mail")
    check(secure == DriveRefusal.secureTyping.sentence, "secure input uses the existing sentence")
    check(AppCycle.refusal(secureInput: false, origin: "com.apple.Terminal") == DefaultCommand.privateApp,
          "a protected app in front uses the existing sentence")
    check(AppCycle.refusal(secureInput: true, origin: "com.apple.Terminal") == secure, "secure input is said first")
    check(AppCycle.refusal(secureInput: false, origin: "test.mail") == nil, "nothing to refuse")
}

private let nextApp: [String] = ["next app", "Next app.", "go to the next app", "go to next app"]
private let previousApp: [String] = ["previous app", "Previous App!", "go to the previous app", "go to previous app"]

private func checkSpaceGrammar() {
    for phrase in nextApp { check(DefaultCommand.parse(phrase) == .cycleApp(.next), "next app: " + phrase) }
    for phrase in previousApp { check(DefaultCommand.parse(phrase) == .cycleApp(.previous), "previous app: " + phrase) }
    let desktops: [(String, Int)] = [("desktop 3", 3), ("Desktop three.", 3), ("go to desktop three", 3), ("go to desktop 3", 3),
        ("switch to desktop 2", 2), ("go to the third desktop", 3), ("third desktop", 3), ("the third desktop", 3),
        ("switch to the first desktop", 1), ("desktop ten", 10), ("desktop 12", 12), ("desktop 99", 99), ("tenth desktop", 10)]
    for (phrase, number) in desktops { check(DefaultCommand.parse(phrase) == .desktop(number), "desktop phrase: " + phrase) }
    let mission: [(String, MissionControl.Kind)] = [("mission control", .allWindows), ("Show all windows", .allWindows),
        ("open mission control", .allWindows), ("app windows", .appWindows), ("show application windows", .appWindows),
        ("show desktop", .desktop), ("close mission control", .close), ("hide mission control", .close)]
    for (phrase, kind) in mission { check(DefaultCommand.parse(phrase) == .missionControl(kind), "mission phrase: " + phrase) }
    for phrase in nextApp + previousApp + ["mission control", "close mission control", "desktop 3", "go to the third desktop"] {
        check(Drive.addressed("Proxa, " + phrase) == Command.normal(phrase) || Drive.addressed("Proxa, " + phrase) == phrase,
              "the wake name comes first: " + phrase)
        check(DefaultCommand.parse("proxa " + phrase) == nil, "the wake name is not part of the grammar: " + phrase)
    }
    for command in [DefaultCommand.cycleApp(.next), .missionControl(.allWindows), .desktop(3)] {
        check(command.step == nil, "native code runs this, not an agent step")
    }
}

private func checkSpaceNearMisses() {
    let refused = ["the next app I open", "next app please", "please next app", "next apps", "next app and previous app",
                   "go to the next app and quit it", "switch to next app", "switch to the next app", "switch to previous app",
                   "next application", "app next", "previous app then mail", "go to the next app now", "next",
                   "mission control please", "open mission control and close it", "missions control", "show mission",
                   "show all windows now", "show all the windows", "app windows please", "show desktop now", "show the desktops",
                   "close mission", "close mission control now", "exit mission control and stop",
                   "desktop", "desktop 3 please", "desktop 3 and 4", "desktop three four", "desktop 0", "desktop zero",
                   "desktop 100", "desktop -3", "desktop +3", "desktop 03", "desktop 3.5", "desktop for", "desktop to", "desktop ate",
                   "the desktop 3", "go to desktop", "go to the desktop", "go to the desktop three", "go to the third",
                   "third", "the third desktop please", "third desktops", "go to third desktop and open mail", "twentieth desktop",
                   "click desktop 3", "show desktop 3", "move to desktop 3", "desktop number 3", "switch to desktop", "desktop 3\nand 4",
                   "the next app I open", "desktop 3 \u{200b}"]
    for phrase in refused { check(DefaultCommand.parse(phrase) == nil, "near miss refused: " + phrase.debugDescription) }
    check(DirectControl.parse("next desktop") == .desktop(right: true), "next desktop keeps its own grammar")
    check(DefaultCommand.parse("next desktop") == nil && DefaultCommand.parse("previous desktop") == nil,
          "and the default grammar leaves it alone")
    check(AgentCommand.window("next app") == nil && AgentCommand.window("desktop 3") == nil, "the window grammar leaves them alone")
    check(DirectControl.parse("desktop 3") == nil && DirectControl.parse("click 3") == nil, "the direct grammar leaves them alone")
}

private func checkNumbersPrecedence() {
    // The numbers grammar never reads a desktop phrase, even while numbers are showing.
    for phrase in ["desktop 3", "desktop three", "go to desktop 3", "third desktop"] {
        check(NumberOverlay.parse(phrase, showing: true) == nil, "numbers do not read " + phrase)
        check(NumberOverlay.parse(phrase, showing: false) == nil, "or when hidden: " + phrase)
        check(DefaultCommand.parse(phrase, numbersShowing: true) == DefaultCommand.parse(phrase), "showing changes nothing for " + phrase)
    }
    // A bare number is only a number while the numbers show, and is never a desktop.
    check(DefaultCommand.parse("three", numbersShowing: true) == .numbers(.choose(3)), "bare three is a number while showing")
    check(DefaultCommand.parse("three", numbersShowing: false) == nil, "and nothing otherwise")
    check(DefaultCommand.parse("3", numbersShowing: true) == .numbers(.choose(3)), "a bare digit is a number while showing")
    check(DefaultCommand.parse("click 3", numbersShowing: true) == .numbers(.choose(3)), "click 3 is a number while showing")
    check(DefaultCommand.parse("click 3", numbersShowing: false) == nil, "click 3 is left to the click grammar otherwise")
    check(DefaultCommand.parse("number 3", numbersShowing: true) == .numbers(.choose(3)), "number 3 while showing")
    check(DefaultCommand.parse("desktop 3", numbersShowing: true) == .desktop(3), "desktop 3 stays a desktop while numbers show")
    check(DefaultCommand.parse("show numbers") == .numbers(.show), "show numbers is untouched")
    check(DefaultCommand.parse("hide numbers") == .numbers(.hide), "hide numbers is untouched")
    check(DefaultCommand.parse("for", numbersShowing: true) == .numbers(.choose(4)), "a homophone is a number only while showing")
    check(DefaultCommand.parse("desktop for", numbersShowing: true) == nil, "but never a desktop")
    check(DefaultCommand.parse("show desktop", numbersShowing: true) == .missionControl(.desktop), "show desktop is not a number")
}

private func row(_ id: Int, _ type: Int) -> [String: Any] {
    var value = [String: Any]()
    value["ManagedSpaceID"] = id
    value["type"] = type
    return value
}

private func configuration(_ rows: [[String: Any]], current: Int, display: String = "Main", twin: Bool = false) -> [String: Any] {
    var monitor = [String: Any]()
    monitor["Display Identifier"] = display
    monitor["Current Space"] = ["ManagedSpaceID": current] as [String: Any]
    monitor["Spaces"] = rows
    var monitors = [monitor]
    if twin { monitors.append(monitor) }
    var data = [String: Any]()
    data["Monitors"] = monitors
    var top = [String: Any]()
    top["Management Data"] = data
    return top
}

/// Desktop, full-screen app, desktop, desktop: the order seen on a real Mac, with ids that are not positions.
private let sample: [[String: Any]] = [row(6, 0), row(1032, 4), row(7, 0), row(8, 0)]

private func checkSpacesMap() {
    guard let map = DesktopJump.map(from: configuration(sample, current: 7)) else { return check(false, "a readable list") }
    check(map.spaces.count == 4 && map.desktops == 3, "four Spaces, three of them desktops")
    check(map.index(ofDesktop: 1) == 0 && map.index(ofDesktop: 2) == 2 && map.index(ofDesktop: 3) == 3, "a full-screen app is not a desktop number")
    check(map.index(ofDesktop: 4) == nil && map.index(ofDesktop: 0) == nil, "desktops that do not exist have no place")
    check(map.currentIndex == 2 && map.currentDesktop == 2, "the Space in view is desktop 2")
    check(map.spaceID(ofDesktop: 3) == 8, "a desktop number names its Space")
    let inFull = DesktopJump.map(from: configuration(sample, current: 1032))
    check(inFull?.currentIndex == 1 && inFull?.currentDesktop == nil, "a full-screen app in view is no desktop")
    check(DesktopJump.map(from: nil) == nil, "no preferences, no list")
    check(DesktopJump.map(from: configuration(sample, current: 55)) == nil, "a current Space that is not listed is unknown")
    check(DesktopJump.map(from: configuration([], current: 1)) == nil, "an empty list is unknown")
    check(DesktopJump.map(from: configuration([row(1, 0), row(1, 0)], current: 1)) == nil, "a repeated id is unknown")
    check(DesktopJump.map(from: configuration(sample, current: 7, display: "Other")) == nil, "only the main display is read")
    check(DesktopJump.map(from: configuration(sample, current: 7, twin: true)) == nil, "two lists for one display are unknown")
    check(DesktopJump.map(from: ["Management Data": 4]) == nil, "a wrong shape is unknown")
}

private func plain(_ count: Int) -> [[String: Any]] { (1...count).map { row($0 * 10, 0) } }

private func checkSpaceRoute() {
    let four = DesktopJump.map(from: configuration(plain(4), current: 10))
    func route(_ map: DesktopJump.Map?, _ number: Int, step: Bool = true, key: DesktopJump.Shortcut = .off) -> DesktopJump.Route {
        DesktopJump.route(map: map, target: number, canStep: step, shortcut: key)
    }
    check(route(four, 3) == .steps(right: true, count: 2, target: 3), "desktop 1 to 3 is two steps right")
    check(route(four, 1) == .already(1), "already there")
    let back = DesktopJump.map(from: configuration(plain(4), current: 40))
    check(route(back, 1) == .steps(right: false, count: 3, target: 1), "desktop 4 to 1 is three steps left")
    check(route(back, 3) == .steps(right: false, count: 1, target: 3), "one step left")
    check(route(four, 5) == .refuse(DesktopJump.noSuch(5, count: 4), button: false), "more than exist is refused plainly")
    check(DesktopJump.noSuch(5, count: 4) == "There is no desktop 5. You have 4 desktops.", "the refusal wording")
    check(DesktopJump.noSuch(2, count: 1) == "There is no desktop 2. You have one desktop.", "the single desktop wording")
    check(route(four, 12, step: false, key: .on) == .refuse(DesktopJump.noSuch(12, count: 4), button: false),
          "a number above the list is refused even with the shortcut on")
    // A full-screen app sits between desktops, so it costs a step.
    let mixed = DesktopJump.map(from: configuration(sample, current: 6))
    check(route(mixed, 2) == .steps(right: true, count: 2, target: 2), "a full-screen Space on the way is a step")
    check(route(mixed, 3) == .steps(right: true, count: 3, target: 3), "and again")
    let inFull = DesktopJump.map(from: configuration(sample, current: 1032))
    check(route(inFull, 1) == .steps(right: false, count: 1, target: 1), "from a full-screen app to desktop 1")
    check(route(inFull, 2) == .steps(right: true, count: 1, target: 2), "and to desktop 2")
    // Steps never exceed the Spaces there are, and never the cap.
    var wide = [[String: Any]]()
    for index in 1...30 { wide.append(row(index, 0)) }
    let long = DesktopJump.map(from: configuration(wide, current: 1))
    check(route(long, 30) == .refuse(DesktopJump.tooFar, button: false), "a long walk is refused")
    check(route(long, 18) == .refuse(DesktopJump.tooFar, button: false), "one past the cap is refused")
    check(route(long, 17) == .steps(right: true, count: 16, target: 17), "the cap itself is allowed")
    for target in 1...4 {
        if case .steps(_, let count, _) = route(back, target) { check(count <= 3, "never more steps than Spaces") }
    }
    // Without a trusted list: the person's shortcut, else the plain line and the button.
    check(route(nil, 3, step: false, key: .on) == .shortcut(3), "the shortcut is used when stepping cannot be")
    check(route(nil, 3, step: false, key: .off) == .refuse(DesktopJump.needsShortcut(3), button: true), "off is a line and a button")
    check(route(nil, 3, step: false, key: .changed) == .refuse(DesktopJump.needsShortcut(3), button: true), "a moved shortcut is not sent")
    check(route(nil, 3, step: true, key: .off) == .refuse(DesktopJump.needsShortcut(3), button: true), "no list and no shortcut")
    check(route(nil, 11, step: false, key: .on) == .refuse(DesktopJump.cantTell, button: false), "the shortcut table ends at ten")
    check(route(mixed, 2, step: false, key: .on) == .refuse(DesktopJump.needsShortcut(2), button: true),
          "the shortcut is not trusted when a full-screen app shifts the number")
    check(route(four, 2, step: false, key: .on) == .shortcut(2), "the shortcut is trusted when the list agrees")
    check(DesktopJump.needsShortcut(3) == "Turn on Switch to Desktop 3 in Keyboard settings, Shortcuts, Mission Control, or say next desktop.",
          "the shortcut wording")
    check(DesktopJump.openSettingsButton == "Open Keyboard settings", "the button wording")
    check(DesktopJump.settingsURL == "x-apple.systempreferences:com.apple.Keyboard-Settings.extension", "the pane opens, nothing is set")
    check(DesktopJump.arrived(3) == "You are on desktop 3." && DesktopJump.already(3) == "You are already on desktop 3.", "the result lines")
}

private func entry(_ enabled: Bool?, key: Int? = nil, flags: Int? = nil) -> [String: Any] {
    var value = [String: Any]()
    if let enabled { value["enabled"] = enabled }
    if let key, let flags {
        var inner = [String: Any]()
        inner["parameters"] = [65535, key, flags]
        inner["type"] = "standard"
        value["value"] = inner
    }
    return value
}

private func checkShortcutTables() {
    let control = DesktopJump.controlFlag
    check(control == 262_144, "the control flag is the system's")
    check(DesktopJump.keyCodes == [18, 19, 20, 21, 23, 22, 26, 28, 25, 29], "the system's number key codes")
    check(DesktopJump.hotkeyID(1) == 118 && DesktopJump.hotkeyID(10) == 127, "Switch to Desktop 1 to 10 are 118 to 127")
    check(DesktopJump.hotkeyID(0) == nil && DesktopJump.hotkeyID(11) == nil, "nothing outside one to ten")
    check(DesktopJump.keyCode(3) == 20 && DesktopJump.keyCode(5) == 23 && DesktopJump.keyCode(10) == 29, "key codes by number")
    func state(_ value: [String: Any]?, _ number: Int = 3) -> DesktopJump.Shortcut { DesktopJump.shortcut(entry: value, number: number) }
    check(state(nil) == .off, "no entry is the system default, which is off")
    check(state(entry(false)) == .off, "a shortcut that is off is off")
    check(state(entry(nil)) == .off, "an entry with no flag is off")
    check(state(entry(true)) == .off, "on with no stored key is not trusted")
    check(state(entry(true, key: 20, flags: control)) == .on, "on with Control and the number key")
    check(state(entry(true, key: 19, flags: control)) == .changed, "on with another number key is changed")
    check(state(entry(true, key: 20, flags: 1_048_576)) == .changed, "on with Command is changed")
    check(state(entry(true, key: 20, flags: control + 131_072)) == .changed, "on with an extra modifier is changed")
    check(state(entry(false, key: 20, flags: control)) == .off, "a stored key that is off is off")
    check(state(entry(true, key: 29, flags: control), 10) == .on, "desktop ten uses the zero key")
    check(state(entry(true, key: 20, flags: control), 0) == .off && state(entry(true, key: 20, flags: control), 11) == .off,
          "no shortcut outside one to ten")
    var short = entry(true, key: 20, flags: control)
    short["value"] = ["parameters": [65535, 20]] as [String: Any]
    check(state(short) == .off, "a short parameter list is off")
    // The guarded next and previous steps. No entry or a bare enabled flag is the default Control and arrow.
    func step(_ value: [String: Any]?, right: Bool = true) -> DesktopJump.Shortcut { DesktopJump.stepShortcut(entry: value, right: right) }
    check(step(nil) == .on && step(entry(true)) == .on, "the default next step is on")
    check(step(entry(false)) == .off && step(entry(nil)) == .off, "a step that is off is off")
    check(step(entry(true, key: 124, flags: control)) == .on, "right arrow with Control")
    check(step(entry(true, key: 124, flags: control + 8_388_608)) == .on, "right arrow with Control and the function flag")
    check(step(entry(true, key: 123, flags: control), right: false) == .on, "left arrow with Control")
    check(step(entry(true, key: 123, flags: control)) == .changed, "left arrow stored for the right step is changed")
    check(step(entry(true, key: 124, flags: 1_048_576)) == .changed, "a different modifier is changed")
}

private func checkSpaceSequence() {
    var run = DesktopJump.Run(total: 3)
    check(run.beforeSend(cancelled: false, safe: true) == .send, "the first send")
    run.afterSend(changed: true)
    check(run.beforeSend(cancelled: false, safe: true) == .send, "the second send")
    run.afterSend(changed: true)
    check(run.beforeSend(cancelled: false, safe: true) == .send, "the third send")
    run.afterSend(changed: true)
    check(run.beforeSend(cancelled: false, safe: true) == .finished && run.complete, "no fourth send, and it is complete")
    check(run.beforeSend(cancelled: false, safe: true) == .stopped(done: 3), "nothing more after the end")
    var stopped = DesktopJump.Run(total: 4)
    _ = stopped.beforeSend(cancelled: false, safe: true)
    stopped.afterSend(changed: true)
    check(stopped.beforeSend(cancelled: true, safe: true) == .stopped(done: 1), "Stop between steps ends it after one")
    check(stopped.beforeSend(cancelled: false, safe: true) == .stopped(done: 1) && !stopped.complete, "and it stays ended")
    var unseen = DesktopJump.Run(total: 4)
    _ = unseen.beforeSend(cancelled: false, safe: true)
    unseen.afterSend(changed: false)
    check(unseen.beforeSend(cancelled: false, safe: true) == .stopped(done: 0), "a step with no Space change ends the run")
    var unsafe = DesktopJump.Run(total: 4)
    _ = unsafe.beforeSend(cancelled: false, safe: true)
    unsafe.afterSend(changed: true)
    check(unsafe.beforeSend(cancelled: false, safe: false) == .stopped(done: 1), "a private app in front ends the run")
    var sent = 0
    var long = DesktopJump.Run(total: 500)
    while case .send = long.beforeSend(cancelled: false, safe: true) {
        sent += 1
        long.afterSend(changed: true)
    }
    check(sent == DesktopJump.maxSteps, "the run is capped at the most steps allowed")
    var none = DesktopJump.Run(total: 0)
    check(none.beforeSend(cancelled: false, safe: true) == .finished, "nothing to send")
    check(DesktopJump.stopped(done: 1, of: 3) == "Stopped after 1 of 3 steps.", "the stop wording")
    check(DesktopJump.unconfirmed(3) == "I moved, but I can’t confirm you are on desktop 3. Check the screen.", "unconfirmed is never success")
}

private func checkMissionControl() {
    check(MissionControl.route(.allWindows) == .open, "all windows opens the launcher")
    check(MissionControl.route(.close) == .refused(MissionControl.pressEscape, button: false), "close without evidence sends nothing")
    check(MissionControl.route(.close, evidence: false) == .refused(MissionControl.pressEscape, button: false), "no evidence, no launch")
    check(MissionControl.route(.close, evidence: true) == .dismiss, "close dismisses only with evidence")
    check(MissionControl.pressEscape == "Press Escape to close Mission Control.", "the escape wording")
    var stopWatch = MissionControl.Watch()
    stopWatch.opened(at: 10)
    stopWatch.stopped()
    check(!stopWatch.showing(at: 11), "Stop clears the belief")
    for kind in [MissionControl.Kind.allWindows, .appWindows, .desktop, .close] {
        let route = MissionControl.route(kind)
        check(route != .dismiss, "no route launches without evidence")
    }
    check(MissionControl.route(.appWindows) == .refused(MissionControl.noAppWindowsRoute, button: false), "app windows unread is refused")
    check(MissionControl.route(.desktop) == .refused(MissionControl.noDesktopRoute, button: false), "show desktop unread is refused")
    checkMissionShortcuts()
    check(MissionControl.bundlePath == "/System/Applications/Mission Control.app", "the bundle path")
    check(MissionControl.bundleID == "com.apple.exposelauncher", "the bundle identifier read from its Info.plist")
    var watch = MissionControl.Watch()
    check(!watch.showing(at: 10), "not showing at first")
    watch.opened(at: 10)
    check(watch.showing(at: 10) && watch.showing(at: 69.9), "showing until the hold ends")
    check(!watch.showing(at: 70), "a belief that outlives the hold is dropped")
    check(!watch.showing(at: 5), "a clock that goes back is not showing")
    watch.cleared()
    check(!watch.showing(at: 11), "cleared")
}

/// The person's own App Windows (33) and Show Desktop (36) shortcuts: read, judged and routed. Nothing is sent here.
private func checkMissionShortcuts() {
    typealias K = MissionControl.Keys
    let ctrl = MissionControl.controlFlag, fn = MissionControl.functionFlag, cmd = MissionControl.commandFlag
    let shift = MissionControl.shiftFlag, option = MissionControl.optionFlag
    check(MissionControl.hotkeyID(.appWindows) == 33 && MissionControl.hotkeyID(.desktop) == 36, "the symbolic hotkey numbers")
    check(MissionControl.hotkeyID(.allWindows) == nil && MissionControl.hotkeyID(.close) == nil, "no hotkey for the others")
    // What may be sent: a function key with any known modifier but Command, or an arrow with Control.
    let sendable: [(K, Bool, String)] = [
        (K(code: 103, flags: fn), true, "F11"), (K(code: 103, flags: fn + shift), true, "Shift F11"),
        (K(code: 122, flags: fn + option), false, "Option F1 (VoiceOver could own it)"), (K(code: 125, flags: ctrl + fn), true, "Control Down"),
        (K(code: 122, flags: fn + ctrl), false, "Control F1 (keyboard access)"), (K(code: 120, flags: ctrl), false, "Control F2 (menu bar)"),
        (K(code: 100, flags: ctrl + fn), false, "Control F8"), (K(code: 101, flags: ctrl + fn), true, "Control F9"),
        (K(code: 103, flags: ctrl + fn), true, "Control F11"), (K(code: 123, flags: ctrl + option + fn), false, "Control Option Left"),
        (K(code: 103, flags: option + fn), false, "Option F11"),
        (K(code: 126, flags: ctrl), true, "Control Up"), (K(code: 103, flags: fn + cmd), false, "Command F11"),
        (K(code: 125, flags: ctrl + cmd + fn), false, "Command Control Down"), (K(code: 125, flags: fn), false, "a bare arrow"),
        (K(code: 125, flags: option + fn), false, "Option Down"), (K(code: 0, flags: ctrl), false, "Control A"),
        (K(code: 18, flags: ctrl + shift), false, "Control Shift 1"), (K(code: 49, flags: ctrl), false, "Control Space"),
        (K(code: 36, flags: ctrl), false, "Control Return"), (K(code: 53, flags: 0), false, "Escape"),
        (K(code: 103, flags: 1 << 30), false, "an unknown flag"), (K(code: 200, flags: fn), false, "an unknown key"),
        (K(code: -1, flags: fn), false, "a negative key"), (K(code: 103, flags: -1), false, "negative flags")
    ]
    for (keys, wanted, name) in sendable {
        check(MissionControl.sendable(keys) == wanted, "sendable: " + name)
    }
    // One entry, as the preferences store it.
    func entry(_ enabled: Any?, _ parameters: Any?) -> [String: Any] {
        var row: [String: Any] = [:]
        if let enabled { row["enabled"] = enabled }
        if let parameters { row["value"] = ["parameters": parameters, "type": "standard"] }
        return row
    }
    let table: [([String: Any]?, MissionControl.Kind, MissionControl.Shortcut, String)] = [
        (nil, .desktop, .on(K(code: 103, flags: fn)), "no entry is the default F11"),
        (nil, .appWindows, .on(K(code: 125, flags: ctrl + fn)), "no entry is the default Control Down"),
        (entry(false, [65535, 103, fn]), .desktop, .off, "turned off"),
        (entry(nil, [65535, 103, fn]), .desktop, .off, "no enabled flag is off"),
        (entry(1, [65535, 103, fn]), .desktop, .on(K(code: 103, flags: fn)), "enabled stored as the number 1"),
        (entry(0, [65535, 103, fn]), .desktop, .off, "enabled stored as the number 0"),
        (entry("YES", [65535, 103, fn]), .desktop, .off, "enabled stored as text is not trusted"),
        (entry(true, [65535, 122, ctrl + fn]), .appWindows, .unsafe, "Control F1 is refused"),
        (entry(true, [65535, 123, option + ctrl + fn]), .appWindows, .unsafe, "Control Option Left is refused"),
        (entry(true, nil), .desktop, .on(K(code: 103, flags: fn)), "on with no key is the default"),
        (entry(true, [65535, 111, fn]), .desktop, .on(K(code: 111, flags: fn)), "a stored F12"),
        (entry(true, [65535, 126, ctrl + fn]), .appWindows, .on(K(code: 126, flags: ctrl + fn)), "a stored Control Up"),
        (entry(true, [100, 2, cmd]), .desktop, .unsafe, "Command D is never sent"),
        (entry(true, [100, 2, ctrl]), .desktop, .unsafe, "Control D could type"),
        (entry(true, [65535, 125, fn]), .appWindows, .unsafe, "a bare Down arrow"),
        (entry(true, [65535, 103]), .desktop, .unread, "two numbers cannot be read"),
        (entry(true, ["a", "b", "c"]), .desktop, .unread, "text cannot be read"),
        (entry(true, nil), .allWindows, .unread, "no shortcut for all windows")
    ]
    for (row, kind, wanted, name) in table {
        check(MissionControl.shortcut(entry: row, kind: kind) == wanted, "shortcut: " + name)
    }
    var odd = entry(true, nil)
    odd["value"] = "F11"
    check(MissionControl.shortcut(entry: odd, kind: .desktop) == .unread, "shortcut: a value that is not a table")
    // The whole preferences table.
    let stored: [String: Any] = ["36": entry(false, [65535, 103, fn]), "33": entry(true, [65535, 125, ctrl + fn])]
    check(MissionControl.shortcut(table: stored, kind: .desktop) == .off, "table: Show Desktop off")
    check(MissionControl.shortcut(table: stored, kind: .appWindows) == .on(K(code: 125, flags: ctrl + fn)), "table: App Windows on")
    check(MissionControl.shortcut(table: nil, kind: .desktop) == .on(K(code: 103, flags: fn)), "table: nothing stored is the default")
    check(MissionControl.shortcut(table: ["32": entry(true, nil)], kind: .desktop) == .on(K(code: 103, flags: fn)), "table: no row is the default")
    check(MissionControl.shortcut(table: "broken", kind: .desktop) == .unread, "table: not a table")
    check(MissionControl.shortcut(table: ["36": 1], kind: .desktop) == .unread, "table: a row that is not a table")
    // Routes.
    let f11 = K(code: 103, flags: fn)
    check(MissionControl.route(.desktop, shortcut: .on(f11)) == .send(f11), "route: Show Desktop sends the person's key")
    check(MissionControl.route(.appWindows, shortcut: .on(f11)) == .send(f11), "route: App Windows sends the person's key")
    check(MissionControl.route(.desktop, shortcut: .off) == .refused(MissionControl.desktopOff, button: true), "route: off has the settings button")
    check(MissionControl.route(.appWindows, shortcut: .off) == .refused(MissionControl.appWindowsOff, button: true), "route: App Windows off")
    check(MissionControl.route(.desktop, shortcut: .unsafe) == .refused(MissionControl.desktopUnsafe, button: true), "route: unsafe key refused")
    check(MissionControl.route(.appWindows, shortcut: .unsafe) == .refused(MissionControl.appWindowsUnsafe, button: true), "route: App Windows unsafe")
    check(MissionControl.route(.allWindows, shortcut: .on(f11)) == .open, "route: all windows never sends a key")
    check(MissionControl.route(.close, shortcut: .on(f11)) == .refused(MissionControl.pressEscape, button: false), "route: close never sends a key")
    // Every key a route sends is sendable, whatever the table says.
    for kind in [MissionControl.Kind.appWindows, .desktop] {
        for row in table.map(\.0) {
            if case .send(let keys) = MissionControl.route(kind, shortcut: MissionControl.shortcut(entry: row, kind: kind)) {
                check(MissionControl.sendable(keys), "every sent key is sendable")
            }
        }
    }
    // Show Desktop is confirmed only by windows moving aside, read as rectangles.
    let screen = [CGRect(x: 0, y: 0, width: 1440, height: 900)]
    let shown = [CGRect(x: 100, y: 100, width: 800, height: 600), CGRect(x: 300, y: 200, width: 600, height: 400)]
    let aside = [CGRect(x: -790, y: 100, width: 800, height: 600), CGRect(x: 1430, y: 200, width: 600, height: 400)]
    check(MissionControl.desktopMoved(before: shown, after: aside, displays: screen) == .aside, "moved: windows pushed aside")
    check(MissionControl.desktopMoved(before: aside, after: shown, displays: screen) == .back, "moved: windows back")
    check(MissionControl.desktopMoved(before: shown, after: shown, displays: screen) == .unknown, "moved: nothing moved")
    check(MissionControl.desktopMoved(before: [], after: [], displays: screen) == .unknown, "moved: no windows")
    check(MissionControl.desktopMoved(before: shown, after: aside, displays: []) == .unknown, "moved: no displays")
    check(MissionControl.desktopMoved(before: shown, after: [aside[0], shown[1]], displays: screen) == .unknown, "moved: one still shown")
    check(MissionControl.desktopLine(.aside) == MissionControl.desktopShown, "line: shown")
    check(MissionControl.desktopLine(.back) == MissionControl.desktopBack, "line: back")
    check(MissionControl.desktopLine(.unknown) == MissionControl.desktopUnconfirmed, "line: never success when unsure")
    check(MissionControl.parse("show desktop") == .desktop && MissionControl.parse("app windows") == .appWindows, "the phrases")
}

private func checkMissionGate() {
    for phrase in ["click 3", "scroll down", "switch to Mail", "type hello", "next app", "desktop 3", "show numbers", "undo",
                   "press save", "write an email", "insert it", "guide me through Chrome", "next desktop", "click here", "draft hello"] {
        check(MissionControl.gate(phrase, showing: true) == .refuse(MissionControl.whileShowing), "refused while showing: " + phrase)
        check(MissionControl.gate(phrase, showing: false) == .pass, "passes when not showing: " + phrase)
    }
    for phrase in ["close mission control", "Close Mission Control.", "hide mission control", "dismiss mission control"] {
        check(MissionControl.gate(phrase, showing: true) == .pass, "the way out passes: " + phrase)
    }
    for phrase in ["stop", "Stop.", "Proxa stop"] {
        check(MissionControl.gate(phrase, showing: true) == .pass, "Stop passes: " + phrase)
    }
    check(MissionControl.gate("mission control", showing: true) == .refuse(MissionControl.alreadyShowing), "it is not toggled shut by accident")
    check(MissionControl.gate("show all windows", showing: true) == .refuse(MissionControl.alreadyShowing), "the same for all windows")
    check(MissionControl.gate("show desktop", showing: true) == .refuse(MissionControl.whileShowing), "nothing else passes")
    for op in AgentStep.Op.allCases {
        check(MissionControl.gate(step: op, showing: true) == .refuse(MissionControl.whileShowing), "no step runs while showing: " + op.rawValue)
        check(MissionControl.gate(step: op, showing: false) == .pass, "steps are untouched otherwise: " + op.rawValue)
    }
    check(MissionControl.whileShowing == "Mission Control is showing. Say Proxa, close mission control, or press Escape.",
          "the plain line")
    // The agent still has no path of its own: a planner step for Mission Control or a numbered desktop is refused.
    let screen = ScreenSnapshot(app: "Editor", bundle: "test.editor", pid: 37,
                                window: ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 640, height: 480)),
                                candidates: [], partial: false)
    if let screen, let data = try? JSONSerialization.data(withJSONObject: [screen.generation.uuidString, "missionControl"]),
       let step = try? AgentStep.decode(data) {
        check(AgentWide.dispatchable(step, in: screen, wide: true) == false, "a planner Mission Control step is still refused")
    } else { check(false, "mission control step fixture") }
}

private func checkSpaceHelp() {
    let phrases = DefaultCommand.catalogue.map(\.text)
    for text in ["next app", "previous app", "desktop 3", "mission control", "close mission control", "app windows", "show desktop"] {
        check(phrases.contains(text), "listed: " + text)
    }
    for phrase in DefaultCommand.catalogue where [.cycle, .mission, .spaces].contains(phrase.owner) {
        check(DefaultCommand.parses(phrase), "its own grammar accepts " + phrase.text)
        check(DefaultCommand.parse(phrase.text) != nil, "the default grammar accepts " + phrase.text)
    }
    let text = DefaultCommand.lines().map { $0.title + $0.text }.joined()
    check(text.contains("next app") && text.contains("desktop 3") && text.contains("mission control"), "the on-screen list names them")
    let all = [AppCycle.nobody, AppCycle.onlyOne, AppCycle.launchOrder, AppCycle.skipped("Terminal"),
               AppCycle.noneLeft(["Terminal"]), DesktopJump.cantTell, DesktopJump.tooFar, DesktopJump.privateInFront,
               DesktopJump.secureInput, DesktopJump.noSuch(9, count: 3), DesktopJump.already(2), DesktopJump.arrived(2),
               DesktopJump.unconfirmed(2), DesktopJump.stopped(done: 1, of: 2), DesktopJump.needsShortcut(4),
               DesktopJump.openSettingsButton, MissionControl.noDesktopRoute, MissionControl.noAppWindowsRoute,
               MissionControl.opened, MissionControl.closed, MissionControl.pressEscape, MissionControl.unavailable,
               MissionControl.whileShowing, MissionControl.alreadyShowing, MissionControl.appWindowsOff,
               MissionControl.desktopOff, MissionControl.appWindowsUnsafe, MissionControl.desktopUnsafe,
               MissionControl.appWindowsSent, MissionControl.desktopShown, MissionControl.desktopBack,
               MissionControl.desktopUnconfirmed, MissionControl.shortcutUnsent]
    for line in all {
        check(!line.contains("\u{2013}") && !line.contains("\u{2014}"), "no long dashes: " + line)
        check(line.utf16.count < 220, "short enough to read: " + line)
    }
}
