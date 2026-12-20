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
    private static func probe(_ pid:pid_t,status:Bool) async -> Probe? {
        let worker = Task.detached(priority:.userInitiated) { () -> Probe? in
            let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(650)),timeout:0.012)
            do {
                let start = try tree.focused()
                var missing = false
                let field = try BrowserManual.searchTarget(tree,missing:{ missing = true })
                guard missing || field?.window == start.window else { return nil }
                let evidence = status && field != nil
                    ? try? BrowserManual.searchStatus(tree,window:start.window,expectedFocus:start.focus) : nil
                let end = try tree.focused()
                guard start.window == end.window, start.focus == end.focus, !Task.isCancelled else { return nil }
                let state = field.map { Inspection(field:$0,focus:start.focus,status:evidence) }
                return Probe(window:start.window,focus:start.focus,state:state)
            } catch { return nil }
        }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    private static func inspect(_ pid:pid_t,status:Bool) async -> Inspection? {
        await probe(pid,status:status)?.state
    }

    @MainActor private static func readyField(_ pid:pid_t, after button:Inspection? = nil, current:() -> Bool) async throws -> Inspection? {
        let deadline = ContinuousClock.now.advanced(by:.seconds(2))
        typealias Readiness = BrowserManual.SearchReadiness<AXUIElement>
        var readiness = button.map { Readiness(after:$0.field,focus:$0.focus) } ?? Readiness()
        var window = button?.field.window
        for _ in 0..<16 {
            guard current(), ContinuousClock.now < deadline,
                  let sample = await probe(pid,status:false), current(), ContinuousClock.now < deadline,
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
        guard AXUIElementCopyElementAtPosition(app,Float(field.frame.midX),Float(field.frame.midY),&hit) == .success,
              let hit else { return false }
        if hit == field.node { return true }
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
              let state = await inspect(origin.pid,status:false), !Task.isCancelled else { return nil }
        let field = state.field, rect = field.frame
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(32)),timeout:0.004)
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              (try? live(field,tree:tree,focus:state.focus)) == true, MacWorkspace().active == origin,
              let frame = LearningScreen.guideFrame(origin:origin,id:window,bounds:field.windowFrame,rect:rect)
        else { return nil }
        return Location(focus:state.focus,target:field,frame:frame)
    }

    /// The user separately requested the named Search control. Never read or replace its query.
    @MainActor static func activate(_ location:Location,in origin:AppIdentity,window:CGWindowID) -> Bool {
        let field = location.target
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(35)),timeout:0.005)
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
                                 expectedWindow:ScreenBinding.Window? = nil, authorised:@escaping @MainActor () -> Bool) async -> Outcome {
        let pid = origin.pid
        guard let name = origin.name, ContextSearch.followUp(name) == name, window != 0,
              !query.isEmpty, let pinned = LearningScreen.frontWindowSnapshot(pid), pinned.id == window,
              expectedWindow == nil || expectedWindow == pinned, AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return .unavailable }
        let signed = await Task.detached(priority:.userInitiated) {
            EditorControls.signedSystemApp(origin)
        }.value
        func current(_ field:Field? = nil) -> Bool {
            guard signed, !Task.isCancelled, authorised(), AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  NSEvent.pressedMouseButtons == 0,
                  NSEvent.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
                  MacWorkspace().active == origin, LearningScreen.frontWindowSnapshot(pid) == pinned else { return false }
            guard let field else { return true }
            let point = CGPoint(x:field.frame.midX,y:field.frame.midY)
            return EditorControls.windowFrame(pid:pid,id:window,point:point) == field.windowFrame.integral
        }
        func reader() -> BrowserManual.LiveTree {
            BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(32)),timeout:0.004)
        }
        var sent = false
        do {
            guard var state = try await readyField(pid,current:{ current() }), current(state.field) else { return .unavailable }
            if state.field.kind == .reveal {
                let tree = reader()
                guard try live(state.field,tree:tree,focus:state.focus), current(state.field),
                      ContinuousClock.now < tree.deadline, authorised(),
                      AXUIElementPerformAction(state.field.node,kAXPressAction as CFString) == .success else { return .unavailable }
                // The press is never retried, even if the animation is slow.
                guard let revealed = try await readyField(pid,after:state,current:{ current() }),
                      current(revealed.field) else { return .unavailable }
                state = revealed
            }
            let field = state.field
            let initial = reader()
            guard try live(field,tree:initial,focus:state.focus), current(field) else { return .unavailable }
            guard try initial.text(field.node,"AXValue") == "" else { return .occupied }
            if state.focus != field.node {
                guard current(field), ContinuousClock.now < initial.deadline, authorised(), setAttribute(field.node,"AXFocused",kCFBooleanTrue) else { return .unavailable }
                try await Task.sleep(for:.milliseconds(100))
            }
            guard current(field), let before = await inspect(pid,status:true), before.field == field,
                  before.focus == field.node, current(field) else { return .unavailable }
            let final = reader()
            guard try live(field,tree:final,focus:field.node), try final.text(field.node,"AXValue") == "",
                  current(field), ContinuousClock.now < final.deadline, authorised() else { return .unavailable }
            sent = true
            guard setAttribute(field.node,"AXValue",query as CFString) else { return .uncertain }
            try await Task.sleep(for:.milliseconds(120))
            let check = reader()
            guard current(field), try live(field,tree:check,focus:field.node),
                  try check.text(field.node,"AXValue")?.utf16.elementsEqual(query.utf16) == true else { return .uncertain }
            guard let baseline = before.status else { return .entered }
            var evidence = BrowserManual.SearchEvidence(baseline:baseline)
            for _ in 0..<5 {
                try await Task.sleep(for:.milliseconds(340))
                guard current(field), let after = await inspect(pid,status:true), after.field == field,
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
        } catch { return sent ? .uncertain : .unavailable }
    }
}
