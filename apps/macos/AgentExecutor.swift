import AppKit
import Carbon

/// Only local callers construct a request. Screen text is never parsed as a command.
@MainActor final class AgentExecutor {
    enum Result:Equatable {
        case verified(String), refused, uncertain, cancelled
        var message:String {
            switch self {
            case .verified(let value): return value
            case .refused: return "I couldn’t verify that action"
            case .uncertain: return "Check the result before trying again"
            case .cancelled: return "Stopped"
            }
        }
    }

    let windows = AgentWindows()
    let files = AgentFiles()
    private let gate = CancellationGate()
    private var running:UUID?
    private let review = AgentReview()

    private var checking = false
    /// The process an open or switchTo step verified in front, from the last
    /// call to `perform` only. Nil for every other step and every other result.
    private(set) var arrived:AppIdentity?
    func contextChanged() {
        if checking { cancel() }
    }

    func cancel() {
        checking = false
        gate.renew()
        running = nil
        review.dismiss()
        windows.clear()
        files.clear()
    }

    func describe(_ screen:ScreenSnapshot,origin:AppIdentity,onset:GuideOnset,binding:ScreenBinding)
        -> (speech:String,detail:String)? {
        guard running == nil, binding.window == screen.window, binding.isCurrent(for:origin.pid),
              onset.current(origin), let step = try? AgentStep.local(.describeScreen,in:screen) else { return nil }
        let token = gate.renew()
        var permit = AgentPermit(step:step,snapshot:screen,origin:origin,gate:gate,token:token)
        let evidence = AgentEvidence(proposal:step,pid:origin.pid,bundle:origin.bundle,window:binding.window,
                                     gate:gate,token:token,secureInput:IsSecureEventInputEnabled(),context:.read)
        guard permit.consume(screen,active:MacWorkspace().active,evidence:evidence) else { return nil }
        return screen.overview
    }

    /// Resolve child slots in the pinned window, never by searching for a similar name.
    private func target(_ item:ScreenSnapshot.Element,origin:AppIdentity,onset:GuideOnset,
                        binding:ScreenBinding) -> AXUIElement? {
        guard item.source == .ax, item.enabled, onset.focus.area == nil else { return nil }
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(40)),timeout:0.004)
        var node = onset.focus.window
        do {
            for slot in item.path {
                guard let next = try tree.page(node,offset:slot,count:1).first,
                      try tree.owned(next), try tree.parent(next) == node,
                      try !tree.flag(next,"AXHidden"), try !tree.flag(next,"AXBusy") else { return nil }
                node = next
            }
            let p = CGPoint(x:item.frame.midX,y:item.frame.midY)
            guard try tree.frame(node) == item.frame, try tree.flag(node,"AXEnabled"),
                  binding.window.bounds.contains(p),
                  PointerOcclusion.current().target(p,pid:origin.pid)?.id == binding.window.id,
                  let hit = ControlLookup.hit(p,app:AXUIElementCreateApplication(origin.pid),window:onset.focus.window)
            else { return nil }
            if item.role == .field {
                return item.focused && node == onset.focus.focus && hit == node ? node : nil
            }
            if item.role == .scrollArea {
                var ancestor = hit
                for _ in 0..<24 {
                    if ancestor == node { return node }
                    guard let parent = try tree.parent(ancestor) else { return nil }
                    ancestor = parent
                }
                return nil
            }
            guard hit == node, ControlLookup.nativeContainer(node,window:onset.focus.window),
                  let match = ControlLookup.describe(node), match.frame == item.frame,
                  match.labels.contains(item.label), match.labels.allSatisfy({ RiskTier.label($0) <= item.labelRisk })
            else { return nil }
            return node
        } catch { return nil }
    }

    func perform(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity,binding:ScreenBinding,
                 onset:GuideOnset,app:App,authorised:@escaping @MainActor () -> Bool,
                 beforeRecheck:(@MainActor () async -> Void)? = nil,
                 source:AgentStepSource = .person) async -> Result {
        if running == nil { arrived = nil }
        guard running == nil, screen.window == binding.window, screen.generation == step.generation,
              origin.bundle == screen.bundle, origin.pid == screen.pid, !DirectControl.isProtected(origin.bundle)
        else { return .refused }
        let token = gate.renew()
        running = token
        checking = true
        let watch = SnapshotWatch()
        defer { watch.stop(); if running == token { running = nil; checking = false } }
        var deadline = screen.takenAt.advanced(by:.seconds(8))
        if case .planner(_,let until) = source { deadline = min(deadline,until) }
        if case .routine(let ticket) = source { deadline = min(deadline,ticket.until) }
        let live:@MainActor () -> Bool = { [gate] in
            gate.accepts(token) && !Task.isCancelled && authorised() && ContinuousClock.now < deadline &&
            AXIsProcessTrusted() && !IsSecureEventInputEnabled() && NSEvent.pressedMouseButtons == 0 &&
            NSEvent.modifierFlags.intersection([.control,.command,.option,.shift]).isEmpty &&
            ScreenBinding.currentDisplays() == binding.displays
        }
        let current:@MainActor () -> Bool = { live() && MacWorkspace().active == origin }
        guard current(), binding.isCurrent(for:origin.pid), onset.current(origin),
              watch.start(onset,invalidate:{ [weak self] in self?.review.dismiss() },onSettled:{}) else { return .refused }
        var permit = AgentPermit(step:step,snapshot:screen,origin:origin,gate:gate,token:token)
        var evidence = AgentEvidence(proposal:step,pid:origin.pid,bundle:origin.bundle,window:binding.window,
                                     gate:gate,token:token,secureInput:false,context:.read)
        let item = step.target.flatMap { screen.element(screen.id($0)) }
        let pinned = item.flatMap { target($0,origin:origin,onset:onset,binding:binding) }
        let fileProof = files.reviewResult(step)
        let resultProof = AgentSearch.reviewResult(step,app:app,origin:origin,binding:binding)
        var appProof:AgentApps.Proof?
        var choice:AgentWindowChoice.Proof?
        var menu:AgentMenu.Proof?
        var close:AgentClose.Proof?
        var field:AgentField.Proof?
        var detail:String?
        switch step.op {
        case .open,.switchTo,.hide,.quit,.listApps:
            guard let proof = await AgentApps.prepare(step,origin:origin), current() else { return .refused }
            appProof = proof
            evidence.resolvedBundle = proof.bundle
            detail = proof.detail
        case .nextWindow,.chooseWindow:
            choice = AgentWindowChoice.prepare(step,origin:origin,binding:binding,onset:onset)
            guard choice != nil else { return .refused }
        case .menu:
            guard let proof = await AgentMenu.prepare(step,origin:origin,binding:binding,onset:onset),
                  current() else { return .refused }
            menu = proof
            evidence.resolvedResource = true
            detail = proof.detail
        case .wait:
            guard !screen.partial, step.target == nil || pinned != nil else { return .refused }
        case .closeWindow:
            guard let proof = await AgentClose.prepare(step,origin:origin,binding:binding,onset:onset),
                  current() else { return .refused }
            close = proof
            evidence.resolvedResource = true
            detail = proof.detail
        case .type,.select,.clear:
            guard pinned != nil, let proof = await AgentField.prepare(step,screen:screen,origin:origin,binding:binding,onset:onset),
                  current() else { return .refused }
            field = proof
            evidence.fieldRisk = proof.risk
            detail = proof.detail
        case .point,.press,.scroll:
            guard let pinned, let item else { return .refused }
            if step.op == .press {
                guard let match = ControlLookup.describe(pinned),
                      DirectControl.canPress(role:match.role,labels:match.labels) else { return .refused }
                evidence.verifiedNavigation = true
            }
            detail = item.label
        case .undo:
            guard windows.canUndo(origin:origin,binding:binding) else { return .refused }
            evidence.resolvedResource = true
            evidence.verifiedWindowRestore = true
        case .openFile,.revealInFinder:
            evidence.resolvedResource = files.resolved(step)
            detail = fileProof?.1
        case .openResult,.searchWeb,.findInApp:
            evidence.resolvedResource = AgentSearch.resolved(step,app:app,origin:origin,binding:binding)
            guard evidence.resolvedResource else { return .refused }
            detail = resultProof?.1.absoluteString ?? step.text
        case .findFile,.moveWindow,.resizeWindow,.moveToDisplay,.zoomWindow,.minimise,.fullScreen,
             .desktop,.describeScreen,.read: break
        default: return .refused
        }
        var risk = RiskTier.assess(step,in:screen,evidence:evidence)
        guard risk != .blocked else { return .refused }
        // Planned text that the person never said can only run after review.
        if case .planner(let grounded,_) = source {
            risk = AgentPlan.reviewTier(risk,grounded:grounded,step:step)
        }
        // A saved routine's step is never grounded, so it is always reviewed.
        if case .routine = source { risk = AgentPlan.reviewTier(risk,grounded:false,step:step) }
        var reviewed = false
        if risk == .consequential {
            guard var prompt = detail, !prompt.isEmpty, current() else { return .refused }
            if case .planner = source {
                guard let marked = AgentPlan.reviewDetail(prompt) else { return .refused }
                prompt = marked
            }
            var replay = false
            if case .routine = source {
                guard let marked = RoutineReplay.reviewDetail(prompt) else { return .refused }
                prompt = marked
                replay = true
            }
            reviewed = await review.ask(step.op,detail:prompt,deadline:deadline,replay:replay)
            guard reviewed else { return .cancelled }
        }
        await beforeRecheck?()
        guard current(), !watch.dirty, let fresh = await SnapshotReader.forAction(step.op,origin:origin,binding:binding,onset:onset),
              current(), !watch.dirty, binding.isCurrent(for:origin.pid), onset.current(origin),
              item.map({ target($0,origin:origin,onset:onset,binding:binding) == pinned && pinned != nil }) ?? true,
              current(), permit.consume(fresh,active:MacWorkspace().active,evidence:evidence,reviewed:reviewed)
        else { return gate.accepts(token) ? .refused : .cancelled }
        checking = false
        if ![.findFile,.openFile,.revealInFinder].contains(step.op) { watch.stop() }
        let result:Bool?
        switch step.op {
        case .open,.switchTo,.hide,.quit,.listApps:
            guard let appProof else { return .refused }
            let outcome = await AgentApps.perform(appProof,origin:origin,reviewed:reviewed,current:{
                current() && binding.isCurrent(for:origin.pid) && onset.current(origin) && current()
            },live:live)
            guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
            if case .verified = outcome, step.op == .open || step.op == .switchTo { arrived = appProof.arrived }
            return outcome
        case .nextWindow,.chooseWindow:
            guard let choice else { return .refused }
            result = await AgentWindowChoice.perform(choice,current:current)
        case .menu:
            guard let menu else { return .refused }
            result = await AgentMenu.perform(menu,reviewed:reviewed,current:current)
        case .wait:
            let observed = await AgentWait.perform(step,screen:screen,origin:origin,binding:binding,onset:onset,current:current) {
                guard let item, let pinned else { return false }
                return self.target(item,origin:origin,onset:onset,binding:binding) == pinned
            }
            guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
            return observed == true ? .verified(step.target == nil ? "Control detected" : "Control visible") : .refused
        case .closeWindow:
            guard let close else { return .refused }
            result = await AgentClose.perform(close,reviewed:reviewed,current:current,live:live)
        case .type,.select,.clear:
            guard let field else { return .refused }
            result = await AgentField.perform(field,reviewed:reviewed,current:current)
        case .describeScreen: return .verified(screen.overview.speech)
        case .read:
            guard let item, !item.label.isEmpty else { return .refused }
            return .verified(item.label)
        case .point,.press:
            guard let item, let pinned, let top = binding.displays.first?.frame.maxY else { return .refused }
            let tip = CGPoint(x:item.frame.midX,y:top-item.frame.midY)
            app.pointer.show(at:tip,animated:false)
            app.pointerPoint = tip
            app.model.pointerVisible = true
            guard app.pointer.settledTip == tip, current(), onset.current(origin),
                  binding.isCurrent(for:origin.pid),
                  target(item,origin:origin,onset:onset,binding:binding) == pinned, current() else { return .refused }
            if step.op == .point { return .verified("Pointed to " + item.label) }
            guard let match = ControlLookup.describe(pinned),
                  DirectControl.canPress(role:match.role,labels:match.labels),
                  match.labels.contains(item.label), current() else { return .refused }
            let opposite = ["back":"Forward","forward":"Back","show sidebar":"Hide Sidebar","hide sidebar":"Show Sidebar"]
            guard let expected = opposite[item.label.lowercased()] else { return .refused }
            let status = AXUIElementPerformAction(pinned,kAXPressAction as CFString)
            guard status == .success || status == .cannotComplete else { return .uncertain }
            for delay in [90,240] {
                do { try await Task.sleep(for:.milliseconds(delay)) } catch { return .cancelled }
                guard current(), binding.isCurrent(for:origin.pid) else { return .uncertain }
                if let after = await SnapshotReader.read(origin,binding:binding,onset:onset),
                   current(), permit.changedControl(after,expected:expected),
                   let updated = after.elements.first(where:{ $0.source == item.source && $0.path == item.path }),
                   target(updated,origin:origin,onset:onset,binding:binding) == pinned {
                    return .verified("Control changed to " + expected)
                }
            }
            return .uncertain
        case .scroll:
            guard let pinned else { return .refused }
            result = await AgentScroll.perform(step,node:pinned,origin:origin,onset:onset,binding:binding,current:current)
        case .findFile,.openFile,.revealInFinder:
            if step.op != .findFile {
                guard let fileProof,let latest = files.reviewResult(step),latest.0 == fileProof.0,
                      latest.1.utf8.elementsEqual(fileProof.1.utf8) else { return .refused }
            }
            result = await files.perform(step) {
                current() && !watch.dirty && binding.isCurrent(for:origin.pid) && onset.current(origin)
            }
        case .findInApp,.searchWeb,.openResult:
            if step.op == .openResult {
                guard let resultProof, let latest = AgentSearch.reviewResult(step,app:app,origin:origin,binding:binding),
                      latest.0 == resultProof.0, latest.1 == resultProof.1 else { return .refused }
            }
            result = await AgentSearch.perform(step,app:app,origin:origin,binding:binding,onset:onset,current:current)
        case .desktop:
            result = await AgentSpace.perform(step,origin:origin,binding:binding,onset:onset,current:current)
        default:
            result = await windows.perform(step,origin:origin,binding:binding,onset:onset,current:current)
        }
        guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
        guard let result else { return .refused }
        guard result else { return .uncertain }
        if step.op == .findFile { return .verified(files.names.isEmpty ? "No supported local files found" : files.names.joined(separator:"\n")) }
        return .verified(step.op == .undo ? "Window restored" : "Change verified")
    }
}
