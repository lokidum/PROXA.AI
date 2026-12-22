import Foundation

// Talk once: the wake name is removed, and a fixed default command runs as a Drive step only when the older Talk
// once path did nothing with it. Anything the older path handled (with its own card or not) keeps that path, a
// wake word capture keeps exactly its old route, and typed text keeps the older grammar.

func checkTalkOnceRoute() {
    // The five suggestions, said plainly and after the name, the way the last setup page offers them.
    let five = FirstRunDone.phrases()
    check(five.count == 5, "five suggestions to route")
    for phrase in five {
        for said in [phrase, "Proxa, " + phrase, "Proxa " + phrase, "proxa, " + phrase + "."] {
            switch TalkOnceRoute.decide(said) {
            case .stop:
                check(phrase == "stop", "only stop stops: " + said)
            case .fixed(let command):
                check(DefaultCommand.parse(command)?.step != nil, "a fixed route is a window step: " + said)
                check(!TalkOnceRoute.olderHandles(command), "a fixed route was unknown to the older path: " + said)
                check(!command.lowercased().hasPrefix("proxa"), "the name is removed: " + said)
            case .older(let command):
                check(TalkOnceRoute.olderHandles(command), "the older path knows it: " + said)
                check(!command.lowercased().hasPrefix("proxa"), "the name is removed: " + said)
            }
        }
    }

    // Every default command, by every phrase it has, with and without the name and with reading on and off.
    var phrases = DefaultCommand.fixed.map(\.text)
    phrases += ["help", "what can i say", "switch to Preview", "switch to Mail", "switch to Calculator", "next app",
                "previous app", "mission control", "show desktop", "app windows", "desktop 3", "show numbers",
                "click 3", "hide numbers"]
    var fixedCount = 0
    var olderCount = 0
    for phrase in phrases {
        for reading in [false, true] {
            let parsed = DefaultCommand.parse(phrase, pageReading: reading)
            let older = TalkOnceRoute.olderHandles(phrase)
            let expected: TalkOnceRoute
            if Command.parse(phrase) == .stop { expected = .stop }
            else if !older, parsed?.step != nil { expected = .fixed(phrase) }
            else { expected = .older(phrase) }
            for said in [phrase, "Proxa, " + phrase] {
                let route = TalkOnceRoute.decide(said, pageReading: reading)
                check(route == expected, "route for " + said)
                // The rule the review asked for: nothing the older path handled (and so nothing that showed its
                // card there) now runs on the new path.
                if case .fixed = route { check(!older, "no older card is lost: " + said) }
                // A wake word capture is never changed and never acts.
                check(TalkOnceRoute.decide(said, pageReading: reading, byPerson: false) == .older(said), "wake capture unchanged: " + said)
                // Typed text never takes the new path.
                if case .fixed = TalkOnceRoute.decide(said, spoken: false, pageReading: reading) {
                    check(false, "typed text keeps the older grammar: " + said)
                }
            }
            if case .fixed = expected { fixedCount += 1 } else { olderCount += 1 }
        }
    }
    check(fixedCount > 0 && olderCount > 0, "both paths are used")

    checkTalkOnceLiteralTable()
    checkTalkOnceSourcePin()

    // The cases the review named, and the five suggestions, by path.
    check(TalkOnceRoute.decide("Switch to Preview") == .older("Switch to Preview"), "switch to keeps its reviewed card")
    check(TalkOnceRoute.decide("Proxa, switch to Preview") == .older("switch to Preview"), "switch to after the name keeps its card")
    check(TalkOnceRoute.decide("open Mail") == .older("open Mail"), "open Mail keeps its reviewed launch")
    check(TalkOnceRoute.decide("scroll to top") == .older("scroll to top"), "scroll to top keeps the older scroll")
    check(TalkOnceRoute.decide("scroll up") == .older("scroll up"), "scroll up keeps the older grammar")
    check(TalkOnceRoute.decide("zoom in") == .fixed("zoom in"), "zoom in was unknown, now a step")
    check(TalkOnceRoute.decide("Proxa, zoom in") == .fixed("zoom in"), "zoom in after the name")
    check(TalkOnceRoute.decide("minimise window") == .fixed("minimise window"), "minimise window was unknown, now a step")
    check(TalkOnceRoute.decide("Proxa stop") == .stop && TalkOnceRoute.decide("Proxa, stop.") == .stop, "stop with the name")
    check(TalkOnceRoute.decide("stop", byPerson: false) == .stop, "stop works from a wake capture")
    check(TalkOnceRoute.decide("Proxa, zoom in", byPerson: false) == .older("Proxa, zoom in"), "wake capture text is not changed")
    check(TalkOnceRoute.decide("show numbers") == .older("show numbers"), "show numbers keeps the panel numbers")
    check(TalkOnceRoute.decide("help") == .older("help"), "help keeps the Commands drawer")
    check(TalkOnceRoute.decide("draft hello there") == .older("draft hello there"), "a draft is untouched")
    check(TalkOnceRoute.decide("Proxa draft hello") == .older("draft hello"), "a draft after the name")
    check(TalkOnceRoute.decide("Proxa") == .older("Proxa"), "the name alone is left alone")
    check(TalkOnceRoute.decide("type zoom in") == .older("type zoom in"), "typing text that names a command stays typing")
    check(TalkOnceRoute.decide("zoom in please") == .older("zoom in please"), "near misses are not commands")
    check(TalkOnceRoute.decide("Proxa, zoom in", spoken: false) == .older("zoom in"), "typed name removed, older grammar kept")
    check(TalkOnceRoute.decide("proxy zoom in", spoken: false) == .older("proxy zoom in"), "typed near spelling kept")
    check(TalkOnceRoute.decide("proxy zoom in", spoken: true) == .fixed("zoom in"), "spoken near spelling is the name")
    check(TalkOnceRoute.decide("zoom in", olderAppMatch: true) == .older("zoom in"), "an app side match keeps the older path")
    check(TalkOnceRoute.decide("zoom in").fixedCommand == .zoom(.zoomIn) && TalkOnceRoute.older("x").fixedCommand == nil, "fixed command")
    print("Talk once route: \(fixedCount) phrase cases take the new step, \(olderCount) keep the older path, 0 lose a card")

    checkTalkOnceGate()
}

/// Every combination of the fourteen flags: any one busy flag refuses before anything is torn down, practice only
/// reports, and while running any newer capture, Stop, Drive, meeting or reading ends the step.
private func checkTalkOnceGate() {
    var runs = 0
    var busy = 0
    for gate in TalkOnceGate.all {
        switch gate.decision {
        case .run:
            runs += 1
            check(gate.busyFlags == 0 && !gate.practice, "runs only with every flag clear")
            check(gate.stillValid(sameTicket: true, sameCapture: true, cancelled: false), "a clear gate stays valid")
            check(!gate.stillValid(sameTicket: false, sameCapture: true, cancelled: false), "Stop or newer work ends it")
            check(!gate.stillValid(sameTicket: true, sameCapture: false, cancelled: false), "a new capture ends it")
            check(!gate.stillValid(sameTicket: true, sameCapture: true, cancelled: true), "cancel ends it")
        case .busy:
            busy += 1
            check(gate.busyFlags > 0, "busy only with a busy flag")
        case .practice:
            check(gate.busyFlags == 0 && gate.practice, "practice only reports")
        }
        if gate.continuous || gate.practice || gate.guided || gate.meetingLive || gate.paused || gate.reading || gate.undoShowing {
            check(!gate.stillValid(sameTicket: true, sameCapture: true, cancelled: false), "a running step ends on each flag")
        }
        if gate.requestShowing && gate.busyFlags == 1 && !gate.practice {
            check(gate.stillValid(sameTicket: true, sameCapture: true, cancelled: false), "the step's own card does not end it")
        }
    }
    check(runs == 1 && busy == TalkOnceGate.all.count - 2, "one clear state runs, one reports practice, the rest are busy")
    print("Talk once gate: \(TalkOnceGate.all.count) flag states, \(runs) runs, \(busy) busy")
}

/// The expected route for every fixed default phrase and for switch to, written out by hand, so a change to
/// `olderHandles` or to the older grammar cannot move a phrase without this table failing. "N" is the new Drive
/// step, "O" the older Talk once path. With reading on, the reading phrases that are steps become "N".
private let pinnedRoutes: [(String, String)] = [
    ("scroll to top", "O"), ("scroll to the top", "N"), ("scroll to bottom", "O"), ("scroll to the bottom", "N"),
    ("go to the top", "N"), ("go to top", "N"), ("top of page", "N"), ("top of the page", "N"),
    ("scroll all the way up", "N"), ("scroll all the way to the top", "N"), ("go to the bottom", "N"), ("go to bottom", "N"),
    ("bottom of page", "N"), ("bottom of the page", "N"), ("scroll all the way down", "N"),
    ("scroll all the way to the bottom", "N"), ("scroll left", "N"), ("scroll right", "N"), ("page up", "N"),
    ("page down", "N"), ("scroll up a lot", "N"), ("scroll down a lot", "N"), ("zoom in", "N"), ("zoom out", "N"),
    ("actual size", "N"), ("minimise window", "N"), ("minimize window", "N"), ("full screen", "N"),
    ("exit full screen", "N"), ("close window", "N"),
    ("read this page", "O"), ("read the page", "O"), ("read page", "O"), ("read this article", "O"),
    ("read the article", "O"), ("read article", "O"), ("read this page aloud", "O"), ("read the page aloud", "O"),
    ("read this page to me", "O"), ("read the page to me", "O"), ("read the article to me", "O"),
    ("read this article aloud", "O"), ("skip ahead", "O"), ("skip paragraph", "O"), ("skip this paragraph", "O"),
    ("next paragraph", "O"), ("go back a paragraph", "O"), ("back a paragraph", "O"), ("previous paragraph", "O"),
    ("go back one paragraph", "O"), ("pause reading", "O"), ("resume reading", "O"), ("continue reading", "O"),
    // The older chooser keeps its twelve names (Command.apps). Every other name is the Drive step, which refuses
    // protected apps by bundle before anything switches.
    ("switch to Preview", "O"), ("switch to Safari", "O"), ("switch to TextEdit", "O"), ("switch to Finder", "O"),
    ("switch to Notes", "O"), ("switch to Calculator", "O"), ("switch to Calendar", "O"), ("switch to Reminders", "O"),
    ("switch to Music", "O"), ("switch to Photos", "O"), ("switch to Maps", "O"), ("switch to Contacts", "O"),
    ("switch to Mail", "N"), ("switch to Terminal", "N"), ("switch to Keychain Access", "N"), ("switch to 1Password", "N"),
    ("switch to Foo Bar", "N")
]

private let readingSteps: Set<String> = ["read this page", "read the page", "read page", "read this article", "read the article",
    "read article", "read this page aloud", "read the page aloud", "read this page to me", "read the page to me",
    "read the article to me", "read this article aloud"]

private func checkTalkOnceLiteralTable() {
    let pinned = Set(pinnedRoutes.map(\.0))
    for entry in DefaultCommand.fixed { check(pinned.contains(entry.text), "every fixed phrase is pinned: " + entry.text) }
    for (phrase, path) in pinnedRoutes {
        for reading in [false, true] {
            let expected = reading && readingSteps.contains(phrase) ? "N" : path
            for said in [phrase, "Proxa, " + phrase] {
                let route = TalkOnceRoute.decide(said, pageReading: reading)
                var got = "O"
                if case .fixed = route { got = "N" }
                check(got == expected, "pinned route for " + said + (reading ? " with reading on" : ""))
            }
        }
    }
    check(Command.apps.count == 12, "the older chooser's names are the ones pinned")
    // Protected switch targets are refused by bundle in the Drive step (AgentApps.presence and prepare).
    for bundle in ["com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
                   "com.apple.Terminal", "com.googlecode.iterm2", "com.apple.systempreferences"] {
        check(DirectControl.isProtected(bundle), "a protected switch target is refused: " + bundle)
    }
    check(!DirectControl.isProtected("com.apple.mail"), "Mail is not protected")
}

/// Fails if `App.run` gains a matcher before the older grammar that `TalkOnceRoute.olderHandles` (or the app side
/// match passed to `decide`) does not cover.
private func checkTalkOnceSourcePin() {
    let source = (try? String(contentsOfFile: "apps/macos/main.swift", encoding: .utf8)) ?? ""
    guard let start = source.range(of: "    func run(_ text:String,pid:pid_t,fromVoice:Bool = false) {"),
          let end = source.range(of: "model.plan = \"No action\"", range: start.upperBound..<source.endIndex) else {
        check(false, "App.run found in apps/macos/main.swift")
        return
    }
    let body = String(source[start.upperBound..<end.lowerBound])
    var found = Set<String>()
    let pattern = try! NSRegularExpression(pattern: "\\b([A-Z][A-Za-z]+)\\.(matches|parse|recognise|request|requested|wantsFile|name)\\(|\\b(requestManual|routeEditor)\\(")
    for match in pattern.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
        if let r = Range(match.range(at: 1), in: body), let m = Range(match.range(at: 2), in: body) {
            found.insert(body[r] + "." + body[m])
        } else if let r = Range(match.range(at: 3), in: body) {
            found.insert(String(body[r]))
        }
    }
    found.remove("TalkOnceRoute.decide")
    let covered: Set<String> = ["PointQuestion.matches", "requestManual", "LiveCaptions.requested", "routeEditor",
        "LessonLibrary.wantsFile", "LearningSession.request", "DriveWriting.parse", "PointerCommand.parse",
        "ChromeSuggestion.recognise", "Command.parse", "InstalledAppRequest.name"]
    check(found == covered, "App.run's matchers are the ones olderHandles covers: " + found.sorted().joined(separator: ", "))
    let core = (try? String(contentsOfFile: "core/TalkOnceRoute.swift", encoding: .utf8)) ?? ""
    for call in ["PointQuestion.matches", "ManualRequest.parse", "EditorApp.request", "LearningSession.request", "DriveWriting.parse",
                 "PointerCommand.parse", "ChromeSuggestion.recognise", "Command.parse", "InstalledAppRequest.name", "open the first link"] {
        check(core.contains(call), "olderHandles lists " + call)
    }
    let app = (try? String(contentsOfFile: "apps/macos/main.swift", encoding: .utf8)) ?? ""
    check(app.contains("LiveCaptions.requested(text) || LessonLibrary.wantsFile(text)"), "the app side matchers reach decide")
}
