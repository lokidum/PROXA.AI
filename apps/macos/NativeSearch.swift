import AppKit
import Carbon
import Security

enum NativeSearch {
    typealias Field = BrowserManual.SearchTarget<AXUIElement>
    enum Outcome {
        case unavailable, occupied, uncertain, entered, empty(Field), count(Int)

        var message:String {
            switch self {
            case .unavailable: return "Show the app’s Search field and try again"
            case .occupied: return "Clear the existing search first"
            case .uncertain: return "Check the search field before repeating"
            case .entered: return "Search entered. Check the results"
            case .empty: return "No results"
            case .count(let total): return total == 1 ? "1 result" : "\(total) results"
            }
        }
    }

    // A native app can apply an AX request after the reply times out. Only
    // observation may follow an uncertain dispatch. Never issue it twice.
    static func shouldVerify(_ result:AXError) -> Bool {
        result == .success || result == .cannotComplete
    }

    private struct Inspection: @unchecked Sendable {
        let field:Field
        let focus:AXUIElement
        let status:BrowserManual.SearchStatus?
    }

    private struct Probe: @unchecked Sendable {
        let window:AXUIElement
        let focus:AXUIElement
        let state:Inspection?
    }

    // A missing toolbar is distinct from ambiguous controls, unsafe focus,
    // a failed AX read or a changed window. Only genuine absence may be retried.
    private static func probe(_ pid:pid_t,status:Bool,notesSearch:Bool = false,diagnostic:Bool = false) async -> Probe? {
        let worker = Task.detached(priority:.userInitiated) { () -> Probe? in
            let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(650)),timeout:notesSearch || status ? 0.060 : 0.012,notesSearch:notesSearch,classifyTimeouts:status)
            do {
                let start = try tree.focused()
                var missing = false
                let field = try BrowserManual.searchTarget(tree,missing:{ missing = true })
                guard missing || field?.window == start.window else { return nil }
                var evidence:BrowserManual.SearchStatus?
                if status && field != nil {
                    do {
                        evidence = try BrowserManual.searchStatus(tree,window:start.window,expectedFocus:start.focus)
                        if diagnostic { print(evidence == .unknown ? "Status absent" : "Status identified") }
                    } catch is BrowserManual.ReadTimeout {
                        if diagnostic { print("Status timed out") }
                    } catch {
                        if diagnostic { print("Status rejected") }
                    }
                }
                let end = try tree.focused()
                guard start.window == end.window, start.focus == end.focus, !Task.isCancelled else { return nil }
                let state = field.map { Inspection(field:$0,focus:start.focus,status:evidence) }
                return Probe(window:start.window,focus:start.focus,state:state)
            } catch { return nil }
        }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    private static func inspect(_ pid:pid_t,status:Bool,diagnostic:Bool = false) async -> Inspection? {
        await probe(pid,status:status,diagnostic:diagnostic)?.state
    }

    @MainActor private static func readyField(_ pid:pid_t, notesSearch:Bool, after button:Inspection? = nil, current:() -> Bool) async throws -> Inspection? {
        let deadline = ContinuousClock.now.advanced(by:.seconds(2))
        typealias Readiness = BrowserManual.SearchReadiness<AXUIElement>
        var readiness = button.map { Readiness(after:$0.field,focus:$0.focus) } ?? Readiness()
        var window = button?.field.window
        for _ in 0..<16 {
            guard current(), ContinuousClock.now < deadline,
                  let sample = await probe(pid,status:false,notesSearch:notesSearch), current(), ContinuousClock.now < deadline,
                  window == nil || window == sample.window else { return nil }
            window = sample.window
            switch readiness.observe(sample.state?.field,focus:sample.focus) {
            case .ready: return sample.state
            case .reject: return nil
            case .wait: try await Task.sleep(for:.milliseconds(sample.state == nil ? 120 : 60))
            }
        }
        return nil
    }

    // The worker owns this inspection for the duration of a single read.
    // Only comparison evidence returns to the main actor, never field content.
    private static func readback(_ state:Inspection, pid:pid_t, query:String) async -> BrowserManual.SearchReadback.Sample {
        let worker = Task.detached(priority:.userInitiated) { () -> BrowserManual.SearchReadback.Sample in
            let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(180)),
                                              timeout:0.060,classifyTimeouts:true)
            let field = state.field
            do {
                guard AXIsProcessTrusted(), state.focus == field.node,
                      try live(field,tree:tree,focus:field.node),
                      let value = try tree.text(field.node,"AXValue"),
                      value.utf16.elementsEqual(query.utf16) else { return .mismatch }
                let end = try tree.focused()
                guard end.window == field.window, end.focus == field.node,
                      try tree.frame(field.node) == field.frame, try tree.frame(field.window) == field.windowFrame,
                      !Task.isCancelled, ContinuousClock.now < tree.deadline else { return .mismatch }
                return .matched
            } catch is BrowserManual.ReadTimeout {
                return .timeout
            } catch { return .mismatch }
        }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    private static func live(_ field:Field, tree:BrowserManual.LiveTree, focus:AXUIElement) throws -> Bool {
        let pair = try tree.focused()
        guard pair.window == field.window, pair.focus == focus,
              try tree.owned(focus), try tree.owned(field.window),
              try !tree.flag(field.window,"AXHidden"), try !tree.flag(field.window,"AXBusy"),
              try !["AXSecureTextField","AXSecureTextArea"].contains(tree.text(focus,"AXSubrole")),
              try tree.frame(field.node) == field.frame, try tree.frame(field.window) == field.windowFrame,
              try tree.flag(field.node,"AXEnabled"), try !tree.flag(field.node,"AXHidden"),
              try !tree.flag(field.window,"AXModal"), try !tree.flag(field.window,"AXMinimized"),
              try tree.text(field.window,"AXSubrole") == "AXStandardWindow",
              (try tree.attribute(field.window,"AXSheets") as? [AXUIElement] ?? []).isEmpty else { return false }
        var owner:pid_t = 0
        var node = field.node
        var toolbar = false
        for _ in 0..<10 {
            guard AXUIElementGetPid(node,&owner) == .success, owner == tree.pid else { return false }
            if node == field.window { break }
            guard try !tree.flag(node,"AXHidden"), try !tree.flag(node,"AXBusy"),
                  try !tree.flag(node,"AXModal"), try tree.containerEnabled(node) else { return false }
            let role = try tree.text(node,"AXRole")
            if node == field.node {
                if field.kind == .field {
                    guard role == "AXTextField", try tree.text(node,"AXSubrole") == "AXSearchField",
                          try tree.writable(node) else { return false }
                } else {
                    guard role == "AXButton", try !tree.flag(node,"AXHasPopup"),
                          try BrowserManual.searchLabel(tree,node,expected:"search") else { return false }
                }
            } else if role == "AXToolbar" { toolbar = true }
            else if !["AXGroup","AXSplitGroup","AXRadioGroup"].contains(role) { return false }
            guard let parent = try tree.parent(node) else { return false }
            node = parent
        }
        guard toolbar, node == field.window else { return false }
        let app = AXUIElementCreateApplication(tree.pid)
        try tree.prepare(app)
        var hit:AXUIElement?
        let result = AXUIElementCopyElementAtPosition(app,Float(field.frame.midX),Float(field.frame.midY),&hit)
        if result == .cannotComplete { throw BrowserManual.ReadTimeout() }
        guard result == .success, let hit else { return false }
        if hit == field.node { return true }
        if tree.notesSearch, field.kind == .field, focus != field.node,
           try tree.parent(field.node) == hit, try tree.text(hit,"AXRole") == "AXGroup",
           let frame = try tree.frame(hit) {
            return try BrowserManual.searchWrapper(field,hit:hit,parent:tree.parent(field.node),
                children:tree.children(hit,limit:1),frame:frame,focus:focus,notesSearch:true)
        }
        guard try tree.parent(hit) == field.node else { return false }
        return try tree.text(hit,"AXRole") == "AXImage"
    }

    struct Location: @unchecked Sendable, Equatable {
        let focus:AXUIElement
        let target:BrowserManual.SearchTarget<AXUIElement>
        let frame:CGRect
    }

    /// A read-only location for guidance. Never expose a query or document value.
    @MainActor static func location(in origin:AppIdentity,window:CGWindowID) async -> Location? {
        guard let name = origin.name, ContextSearch.followUp(name) == name, AXIsProcessTrusted(),
              !IsSecureEventInputEnabled(), !Task.isCancelled, MacWorkspace().active == origin,
              await Task.detached(priority:.userInitiated,operation:{ EditorControls.signedSystemApp(origin) }).value,
              let state = await probe(origin.pid,status:false,notesSearch:name == "Notes")?.state, !Task.isCancelled else { return nil }
        let field = state.field, rect = field.frame
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(32)),timeout:0.004,notesSearch:origin.name == "Notes")
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              (try? live(field,tree:tree,focus:state.focus)) == true, MacWorkspace().active == origin,
              let frame = LearningScreen.guideFrame(origin:origin,id:window,bounds:field.windowFrame,rect:rect)
        else { return nil }
        return Location(focus:state.focus,target:field,frame:frame)
    }

    /// The user separately requested the named Search control. Never read or replace its query.
    @MainActor static func activate(_ location:Location,in origin:AppIdentity,window:CGWindowID) -> Bool {
        let field = location.target
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(35)),timeout:0.005,notesSearch:origin.name == "Notes")
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              (try? live(field,tree:tree,focus:location.focus)) == true,
              MacWorkspace().active == origin, NSEvent.pressedMouseButtons == 0,
              NSEvent.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
              LearningScreen.guideFrame(origin:origin,id:window,bounds:field.windowFrame,rect:field.frame) == location.frame,
              ContinuousClock.now < tree.deadline, !Task.isCancelled else { return false }
        switch field.kind {
        case .field: return setAttribute(field.node,"AXFocused",kCFBooleanTrue)
        case .reveal: return AXUIElementPerformAction(field.node,"AXPress" as CFString) == .success
        }
    }

    // Focusing Notes Search can put its suggestions above the document at
    // layer zero. Require a matching AX popover, never just a small window.
    @MainActor private static func panelStack(_ panel:ScreenBinding.Window, above pinned:ScreenBinding.Window,
                                               anchor:Field, pid:pid_t) -> Bool {
        let rect = panel.bounds
        guard panel.id != pinned.id, pinned.bounds.integral == anchor.windowFrame.integral,
              BrowserManual.searchPopoverBounds(rect,anchor:anchor.frame),
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String:Any]] else { return false }
        let point = CGPoint(x:anchor.frame.midX,y:anchor.frame.midY)
        var seen = false, reached = false
        for row in rows where (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 {
            guard let raw = row[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation:raw) else { return false }
            if row[kCGWindowOwnerPID as String] as? pid_t == pid, row[kCGWindowLayer as String] as? Int == 0 {
                let id = row[kCGWindowNumber as String] as? CGWindowID
                if !seen {
                    guard id == panel.id, bounds == rect else { return false }
                    seen = true
                } else {
                    reached = id == pinned.id && bounds == pinned.bounds
                    break
                }
            }
            if bounds.contains(point) { return false }
        }
        return reached
    }

    private static func panelMatches(_ rect:CGRect, anchor:Field, tree:BrowserManual.LiveTree) throws -> Bool {
        let pid = tree.pid
        let app = AXUIElementCreateApplication(pid)
        // Inspect window metadata directly. Do not traverse suggestions.
        let windows = try tree.elements(app,key:"AXWindows",limit:32)
        guard windows.contains(anchor.window) else { return false }
        var matched = false
        for node in windows {
            guard try tree.owned(node) else { return false }
            let role = try tree.text(node,"AXRole")
            guard role == "AXPopover" else { continue }
            guard !matched,
                  try BrowserManual.searchPopover(rect,anchor:anchor.frame,role:role,actual:tree.frame(node)),
                  try !tree.flag(node,"AXModal"), try !tree.flag(node,"AXHidden") else { return false }
            matched = true
        }
        let pair = try tree.focused()
        return matched && pair.window == anchor.window && (anchor.kind == .reveal || pair.focus == anchor.node)
    }

    @MainActor private static func suggestions(_ panel:ScreenBinding.Window, above pinned:ScreenBinding.Window,
                                               anchor:Field, pid:pid_t) -> Bool {
        guard panelStack(panel,above:pinned,anchor:anchor,pid:pid) else { return false }
        let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(45)),timeout:0.018)
        return (try? panelMatches(panel.bounds,anchor:anchor,tree:tree)) == true
    }

    // Notes may be busy creating its suggestions. Keep this first, potentially
    // cold AX read off the main actor. It never authorises a write on its own.
    private typealias PanelRead = BrowserManual.SearchPanelRead<ScreenBinding.Window>
    private static func panelSample(_ panel:ScreenBinding.Window, state:Inspection, pid:pid_t) async -> PanelRead.Sample {
        let worker = Task.detached(priority:.userInitiated) { () -> PanelRead.Sample in
            let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(180)),
                                              timeout:0.060,classifyTimeouts:true)
            do {
                guard !Task.isCancelled, AXIsProcessTrusted(),
                      try panelMatches(panel.bounds,anchor:state.field,tree:tree),
                      !Task.isCancelled, ContinuousClock.now < tree.deadline else { return .mismatch }
                return .matched
            } catch is BrowserManual.ReadTimeout { return .timeout }
            catch { return .mismatch }
        }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    /// A late response or a query edit can invalidate an offer without changing windows.
    @MainActor static func stillEmpty(_ offer:SearchOffer) async -> Bool {
        func current() -> Bool {
            !Task.isCancelled && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
            NSEvent.pressedMouseButtons == 0 &&
            NSEvent.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty &&
            offer.matches(MacWorkspace().active,window:LearningScreen.frontWindowID(offer.origin.pid))
        }
        let origin = offer.origin
        guard current(), await Task.detached(priority:.userInitiated,operation:{
            EditorControls.signedSystemApp(origin)
        }).value, current(), let state = await inspect(origin.pid,status:true), current(),
              state.field == offer.field, state.focus == offer.field.node, state.status == .empty,
              offer.field.kind == .field else { return false }
        let field = offer.field
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(32)),timeout:0.004)
        let point = CGPoint(x:field.frame.midX,y:field.frame.midY)
        guard EditorControls.windowFrame(pid:origin.pid,id:offer.window,point:point) == field.windowFrame.integral,
              (try? live(field,tree:tree,focus:field.node)) == true,
              let value = try? tree.text(field.node,"AXValue"),
              BrowserManual.canTransferSearch(from:field,to:state.field,focus:state.focus,status:state.status,
                                              query:offer.query,value:value), ContinuousClock.now < tree.deadline else { return false }
        return current()
    }

    @MainActor static func enter(_ query:String,in origin:AppIdentity,window:CGWindowID,
                                 expectedWindow:ScreenBinding.Window? = nil, diagnostic:Bool = false,
                                 authorised:@escaping @MainActor () -> Bool) async -> Outcome {
        let pid = origin.pid
        guard let name = origin.name, ContextSearch.followUp(name) == name, window != 0,
              !query.isEmpty, let pinned = LearningScreen.frontWindowSnapshot(pid), pinned.id == window,
              expectedWindow == nil || expectedWindow == pinned, AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return .unavailable }
        let signed = await Task.detached(priority:.userInitiated) {
            EditorControls.signedSystemApp(origin)
        }.value
        var stage = "discovery"
        defer { if diagnostic { print("Search stage",stage) } }
        var activatedSearch = false
        var sent = false
        var panels = BrowserManual.SearchPanelBinding<ScreenBinding.Window>()
        func activeFront() -> ScreenBinding.Window? {
            guard signed, !Task.isCancelled, authorised(), AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  NSEvent.pressedMouseButtons == 0,
                  NSEvent.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
                  MacWorkspace().active == origin else { return nil }
            return LearningScreen.frontWindowSnapshot(pid)
        }
        func current(_ field:Field? = nil) -> Bool {
            guard let front = activeFront() else { return false }
            if front != pinned {
                guard activatedSearch, name == "Notes", let field else { return false }
                if suggestions(front,above:pinned,anchor:field,pid:pid) {
                    return panels.observe(front)
                }
                // The verified suggestions panel may close between CG and AX
                // reads. A different document or panel is never a substitute.
                guard sent, panels.previous == front, panels.observe(front), LearningScreen.frontWindowSnapshot(pid) == pinned,
                      MacWorkspace().active == origin, authorised(), !Task.isCancelled else { return false }
                let point = CGPoint(x:field.frame.midX,y:field.frame.midY)
                let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(32)),timeout:0.012)
                guard EditorControls.windowFrame(pid:pid,id:window,point:point) == field.windowFrame.integral,
                      let pair = try? tree.focused(), pair.window == field.window, pair.focus == field.node,
                      LearningScreen.frontWindowSnapshot(pid) == pinned else { return false }
                return panels.observe(nil)
            }
            guard panels.observe(nil) else { return false }
            guard let field else { return true }
            let point = CGPoint(x:field.frame.midX,y:field.frame.midY)
            return EditorControls.windowFrame(pid:pid,id:window,point:point) == field.windowFrame.integral
        }
        func reader() -> BrowserManual.LiveTree {
            let notes = name == "Notes"
            return BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(notes ? 48 : 32)),
                                          timeout:notes ? 0.012 : 0.004,notesSearch:notes)
        }
        var verified = false
        do {
            guard var state = try await readyField(pid,notesSearch:name == "Notes",current:{ current() }), current(state.field) else { return .unavailable }
            #if DEBUG
            if let trial = notesTrial {
                guard name == "Notes", trial.target.kind == .field, state.field == trial.target,
                      state.focus == trial.focus else { return .unavailable }
            }
            #endif
            if state.field.kind == .reveal {
                stage = "reveal"
                let tree = reader()
                guard try live(state.field,tree:tree,focus:state.focus), current(state.field),
                      ContinuousClock.now < tree.deadline, authorised(),
                      shouldVerify(AXUIElementPerformAction(state.field.node,kAXPressAction as CFString)) else { return .unavailable }
                activatedSearch = true
                // The press is never retried, even if the animation is slow.
                guard let revealed = try await readyField(pid,notesSearch:name == "Notes",after:state,current:{ current(state.field) }),
                      current(revealed.field) else { return .unavailable }
                state = revealed
            }
            let field = state.field
            stage = "initial field"
            let initial = reader()
            guard try live(field,tree:initial,focus:state.focus), current(field) else { return .unavailable }
            guard try initial.text(field.node,"AXValue") == "" else { return .occupied }
            if state.focus != field.node {
                guard current(field), ContinuousClock.now < initial.deadline, authorised(),
                      shouldVerify(AXUIElementSetAttributeValue(field.node,kAXFocusedAttribute as CFString,kCFBooleanTrue))
                else { return .unavailable }
                activatedSearch = true
                try await Task.sleep(for:.milliseconds(name == "Notes" ? 350 : 100))
            }
            stage = "focus binding"
            guard let front = activeFront() else { return .unavailable }
            if front != pinned {
                stage = "focus panel stack"
                guard activatedSearch, name == "Notes", panels.observe(front),
                      panelStack(front,above:pinned,anchor:field,pid:pid) else { return .unavailable }
                var gate = PanelRead(panel:front)
                while true {
                    stage = "focus panel metadata"
                    let sample = await panelSample(front,state:state,pid:pid)
                    let observed = activeFront()
                    guard observed == front, panelStack(front,above:pinned,anchor:field,pid:pid)
                    else { return .unavailable }
                    switch gate.observe(sample,front:observed) {
                    case .retry: continue
                    case .reject: return .unavailable
                    case .accept: break
                    }
                    break
                }
                guard activeFront() == front else { return .unavailable }
            }
            stage = "focus window"
            guard current(field) else { return .unavailable }
            stage = "focus inspection"
            guard let before = await inspect(pid,status:true,diagnostic:diagnostic) else { return .unavailable }
            stage = "focus identity"
            guard before.field == field, before.focus == field.node, current(field) else { return .unavailable }
            stage = "final field"
            let final = reader()
            guard try live(field,tree:final,focus:field.node), try final.text(field.node,"AXValue") == "",
                  current(field), ContinuousClock.now < final.deadline, authorised() else { return .unavailable }
            stage = "dispatch"
            sent = true
            guard shouldVerify(AXUIElementSetAttributeValue(field.node,kAXValueAttribute as CFString,query as CFString)) else { return .uncertain }
            // Notes can be busy laying out its results after a successful write.
            // Retry observation only, never a write or a changed binding.
            stage = "readback"
            var gate = BrowserManual.SearchReadback(notes:name == "Notes")
            for delay in [120,180,300] {
                try await Task.sleep(for:.milliseconds(delay))
                stage = "readback window"
                guard current(field) else { return .uncertain }
                let sample = await readback(before,pid:pid,query:query)
                guard current(field) else { return .uncertain }
                stage = sample == .timeout ? "readback timeout" : "readback binding or value"
                switch gate.observe(sample) {
                case .retry: continue
                case .reject: return .uncertain
                case .verified: verified = true
                }
                break
            }
            guard verified else { return .uncertain }
            stage = "result status"
            guard let baseline = before.status else { return .entered }
            var evidence = BrowserManual.SearchEvidence(baseline:baseline)
            for _ in 0..<5 {
                try await Task.sleep(for:.milliseconds(340))
                guard current(field), let after = await inspect(pid,status:true,diagnostic:diagnostic), after.field == field,
                      after.focus == field.node, current(field) else { return .entered }
                let finalCheck = reader()
                guard try live(field,tree:finalCheck,focus:field.node),
                      try finalCheck.text(field.node,"AXValue")?.utf16.elementsEqual(query.utf16) == true,
                      current(field) else { return .entered }
                switch evidence.observe(after.status) {
                case .unknown: continue
                case .empty: return .empty(field)
                case .count(let total): return .count(total)
                }
            }
            return .entered
        } catch {
            if verified && !Task.isCancelled { return .entered }
            return sent ? .uncertain : .unavailable
        }
    }
}

#if DEBUG
extension NativeSearch {
    // This extra constraint never changes production searches. In the trial
    // even a second, initially empty field is not an acceptable substitute.
    @TaskLocal static var notesTrial:Location?

    @MainActor static func trialField(_ location:Location,origin:AppIdentity,
                                     window:ScreenBinding.Window,initial:Bool) -> BrowserManual.LiveTree? {
        func reject(_ stage:String) -> BrowserManual.LiveTree? {
            print("Notes trial check",stage)
            return nil
        }
        let field = location.target
        guard origin.name == "Notes", field.kind == .field, field.windowFrame.integral == window.bounds.integral,
              MacWorkspace().active == origin, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              !Task.isCancelled, let front = LearningScreen.frontWindowSnapshot(origin.pid),
              front == window || (!initial && suggestions(front,above:window,anchor:field,pid:origin.pid))
        else { return reject("foreground window") }
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(420)),
                                          timeout:0.040,notesSearch:true)
        var current = field
        if initial {
            guard (try? live(field,tree:tree,focus:location.focus)) == true else { return reject("initial focus") }
        } else {
            // Results can move focus away from Search and change its width.
            // Cleanup addresses the original AX node directly, never the
            // current responder. Require another complete, unique toolbar walk.
            guard let fresh = try? BrowserManual.searchTarget(tree), fresh.kind == .field,
                  fresh.node == field.node, fresh.window == field.window,
                  fresh.windowFrame == field.windowFrame else { return reject("unique toolbar identity") }
            current = fresh
            guard let pair = try? tree.focused(), pair.window == field.window,
                  (try? tree.owned(pair.focus)) == true, (try? tree.sheetFree(field.window)) == true,
                  (try? tree.flag(field.node,"AXEnabled")) == true,
                  (try? tree.flag(field.node,"AXBusy")) == false,
                  (try? tree.writable(field.node)) == true,
                  (try? tree.frame(field.node)) == fresh.frame else { return reject("toolbar state") }
            if pair.focus != field.node { print("Notes original toolbar verified after focus moved") }
        }
        guard LearningScreen.frontWindowSnapshot(origin.pid) == front,
              front == window
                ? EditorControls.windowFrame(pid:origin.pid,id:window.id,
                    point:CGPoint(x:current.frame.midX,y:current.frame.midY)) == field.windowFrame.integral
                : panelStack(front,above:window,anchor:current,pid:origin.pid),
              MacWorkspace().active == origin, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              !Task.isCancelled, ContinuousClock.now < tree.deadline else { return reject("window stack or deadline") }
        return tree
    }
}
#endif
