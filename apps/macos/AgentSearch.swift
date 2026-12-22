import AppKit
import Carbon

/// The caller owns approval and the turn lease. No transcript is re-routed as
/// a command. A failed local search never falls through to a network search.
@MainActor enum AgentSearch {
    // The next recording resets the live speech slot. Bind the original list
    // to this task only, never to a later utterance.
    @TaskLocal static var spokenList:UUID?

    private static func active(_ app:App, _ origin:AppIdentity, _ binding:ScreenBinding) -> Bool {
        !Task.isCancelled && app.model.continuous && app.model.mode == .selfDrive &&
        !app.model.practice && !app.model.guided && !app.model.recovered &&
        !app.model.checking && !app.model.meetingLive && !app.island.paused &&
        !DirectControl.isProtected(origin.bundle) && AXIsProcessTrusted() &&
        !IsSecureEventInputEnabled() && app.appWorkspace.active == origin &&
        binding.isCurrent(for:origin.pid)
    }

    private static func chrome(_ origin:AppIdentity) -> Bool {
        origin.bundle == "com.google.Chrome" && origin.path == "/Applications/Google Chrome.app"
    }

    private static func query(_ step:AgentStep) -> String? {
        guard let text = step.text, case .current(let exact) = ContextSearch.parse("search for " + text),
              exact.utf8.elementsEqual(text.utf8) else { return nil }
        if step.op == .searchWeb {
            guard let command = ContextSearch.chromeSearch("search for " + text,currentChrome:true),
                  command.query?.utf8.elementsEqual(text.utf8) == true else { return nil }
        }
        return text
    }

    private static func choice(_ step:AgentStep,app:App,origin:AppIdentity,binding:ScreenBinding)
        -> (list:DriveResults,source:ResultSource,url:URL)? {
        guard step.op == .openResult, chrome(origin), let list = app.island.results,
              list.id == (spokenList ?? app.resultSession.spokenList), list.chrome == origin,
              list.window == binding.window.id, ProcessInfo.processInfo.systemUptime < list.deadline,
              let source = list.source, source.chrome == origin,
              source.screen.matches(window:binding.window,displays:binding.displays),
              source.binding.page.address == list.page.address else { return nil }
        guard let index = rowIndex(step,titles:list.page.rows.map(\.title)) else { return nil }
        let row = list.page.rows[index]
        guard RiskTier.label(row.title) != .blocked,
              !list.page.isCanva || BrowserManual.templateURL(row.url.absoluteString) == row.url else { return nil }
        return (list,source,row.url)
    }

    private static func rowIndex(_ step:AgentStep,titles:[String]) -> Int? {
        guard step.op == .openResult else { return nil }
        let index:Int
        switch step.arguments.first {
        case .number(let number): index = number - 1
        case .text(let title):
            let matches = titles.indices.filter {
                titles[$0].caseInsensitiveCompare(title) == .orderedSame
            }
            guard matches.count == 1, let only = matches.first else { return nil }
            index = only
        default: return nil
        }
        return titles.indices.contains(index) ? index : nil
    }

    static func check() {
        func step(_ op:AgentStep.Op,_ value:Any) -> AgentStep {
            let data = try! JSONSerialization.data(withJSONObject:[UUID().uuidString,op.rawValue,value])
            return try! AgentStep.decode(data)
        }
        precondition(query(step(.searchWeb,"dogs")) == "dogs")
        precondition(query(step(.searchWeb,"my notes")) == nil)
        precondition(query(step(.findInApp,"dogs")) == "dogs")
        precondition(query(step(.findInApp,"dogs then open mail")) == nil)
        precondition(query(step(.findInApp,"password")) == nil)
        precondition(rowIndex(step(.openResult,2),titles:["One","Two"]) == 1)
        precondition(rowIndex(step(.openResult,3),titles:["One","Two"]) == nil)
        precondition(rowIndex(step(.openResult,"Three"),titles:["One","THREE"]) == 1)
        precondition(rowIndex(step(.openResult,"Three"),titles:["Three","THREE"]) == nil)
        precondition(rowIndex(step(.openResult,"Three"),titles:["Three things"]) == nil)
    }

    /// Bind both the list identity and the exact URL to the trusted review.
    static func reviewResult(_ step:AgentStep,app:App,origin:AppIdentity,binding:ScreenBinding) -> (UUID,URL)? {
        guard active(app,origin,binding), let selected = choice(step,app:app,origin:origin,binding:binding) else { return nil }
        return (selected.list.id,selected.url)
    }

    static func resolved(_ step:AgentStep,app:App,origin:AppIdentity,binding:ScreenBinding) -> Bool {
        guard active(app,origin,binding) else { return false }
        switch step.op {
        case .findInApp:
            guard let name = origin.name, ContextSearch.followUp(name) == name else { return false }
            return query(step) != nil
        case .searchWeb: return chrome(origin) && query(step) != nil
        case .openResult: return choice(step,app:app,origin:origin,binding:binding) != nil
        default: return false
        }
    }

    /// nil means no dispatch. Once the native helper takes over it may already
    /// have focused or revealed Search, even if no query was ultimately entered.
    static func perform(_ step:AgentStep,app:App,origin:AppIdentity,binding:ScreenBinding,
                        onset:GuideOnset,current:@escaping @MainActor () -> Bool) async -> Bool? {
        func authorised() -> Bool {
            current() && active(app,origin,binding) && app.pairAllowed && !app.island.reading
        }
        guard authorised(), resolved(step,app:app,origin:origin,binding:binding),
              onset.pid == origin.pid, onset.current(origin) else { return nil }
        if step.op == .findInApp {
            guard let text = query(step), onset.focus.area == nil,
                  let location = await NativeSearch.location(in:origin,window:binding.window.id),
                  location.target.kind == .field, location.target.window == onset.focus.window,
                  location.focus == onset.focus.focus, authorised(), onset.current(origin) else { return nil }
            // Only the original focus and its transition to this exact field
            // are expected. A newly revealed field needs a fresh observation.
            func fieldCurrent() -> Bool {
                guard authorised() else { return false }
                let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(25)),timeout:0.005)
                guard let pair = try? tree.focused(), pair.window == location.target.window,
                      (try? tree.frame(location.target.node)) == location.target.frame else { return false }
                return pair.focus == location.target.node || onset.current(origin)
            }
            guard fieldCurrent() else { return nil }
            let result = await NativeSearch.enter(text,in:origin,window:binding.window.id,
                                                  expectedWindow:binding.window,authorised:fieldCurrent)
            guard authorised() else { return false }
            switch result {
            case .count,.empty,.entered: return true
            case .unavailable,.occupied,.uncertain: return false
            }
        }
        // Gate, not confirmed: opening a search result is Chrome only, and its result readers are on the shared gate.
        guard let start = onset.chrome, let stamp = onset.pageStamp else { return nil }
        let selected = choice(step,app:app,origin:origin,binding:binding)
        let target = await Task.detached(priority:.userInitiated) { LaunchTarget.resolve("Chrome") }.value
        guard let target, target.isChrome, authorised(), onset.current(origin) else { return nil }
        let destination:URL
        let command:BrowserCommand?
        if let selected {
            let proof = selected.source.binding
            guard proof.focus.window == start.window, proof.focus.focus == start.focus,
                  proof.focus.area == start.area, proof.page.address.hashValue == stamp,
                  let fresh = await BrowserManual.results(pid:origin.pid,binding:proof,gallery:selected.list.page.isCanva),
                  authorised(), selected.list.matches(fresh,active:app.appWorkspace.active,
                    front:LearningScreen.frontWindowID(origin.pid),now:ProcessInfo.processInfo.systemUptime),
                  choice(step,app:app,origin:origin,binding:binding)?.list.id == selected.list.id,
                  BrowserManual.resultStillCurrent(pid:origin.pid,binding:proof) else { return nil }
            destination = selected.url
            command = nil
        } else {
            guard step.op == .searchWeb, let text = query(step) else { return nil }
            let search = BrowserCommand.search(text)
            destination = search.destination
            command = search
        }
        guard let running = NSRunningApplication(processIdentifier:origin.pid), target.matches(running),
              authorised(), onset.current(origin), !Task.isCancelled else { return nil }
        app.clearResults()
        NSWorkspace.shared.open([destination],withApplicationAt:target.url,
                                configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
        // A successful Launch Services handoff proves neither arrival nor the
        // destination. Require two stable observations in a different web area.
        let until = ContinuousClock.now.advanced(by:.seconds(5))
        var previous:BrowserManual.ResultBinding?
        while ContinuousClock.now < until {
            do { try await Task.sleep(for:.milliseconds(160)) } catch { return false }
            guard authorised() else { return false }
            guard let next = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(24))),
                  let tab = next.chrome, tab.window == start.window, tab.area != start.area,
                  // The arrival tab's stamp, on the same shared gate as the first.
                  let pageStamp = next.pageStamp else { previous = nil; continue }
            let fresh:BrowserManual.ResultBinding?
            if let command {
                fresh = await BrowserManual.guideArrival(pid:origin.pid,onset:tab,command:command)?.binding
            } else {
                fresh = await BrowserManual.readPage(pid:origin.pid,chromeOnly:true) { tree in
                    guard let focus = try BrowserManual.resultFocus(tree), focus.window == tab.window,
                          focus.focus == tab.focus, focus.area == tab.area else { return nil }
                    let page = try BrowserManual.snapshot(tree)
                    guard page.area == tab.area, page.window == tab.window,
                          page.address == destination.absoluteString, try BrowserManual.resultFocus(tree) == focus
                    else { return nil }
                    return BrowserManual.ResultBinding(focus:focus,page:page)
                }
            }
            guard authorised(), ContinuousClock.now < until else { return false }
            guard let fresh, fresh.page.address.hashValue == pageStamp,
                  BrowserManual.resultStillCurrent(pid:origin.pid,binding:fresh) else { previous = nil; continue }
            if previous == fresh { return true }
            previous = fresh
        }
        return false
    }
}
