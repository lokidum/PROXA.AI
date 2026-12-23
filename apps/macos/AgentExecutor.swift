import AppKit
import Carbon
import CryptoKit

/// Only local callers construct a request. Screen text is never parsed as a command.
@MainActor final class AgentExecutor {
    enum Result:Equatable {
        case verified(String), refused, uncertain, cancelled
        /// A wide step (`proxa.agent.act.wide`) was dispatched but no effect was
        /// observed, or a wide undo has no inverse. Fixed local wording only.
        case unverified(String)
        /// Its review card timed out with nobody answering. Nothing was done, and it is never told as "Stopped",
        /// which would suggest the person stopped it.
        case timedOut
        /// The person pressed Cancel on its review card. Told as "Cancelled. Nothing was done.", never "Stopped".
        case declined
        var message:String {
            switch self {
            case .verified(let value): return value
            case .unverified(let value): return value
            case .refused: return "I couldn’t verify that action"
            case .uncertain: return "Check the result before trying again"
            case .cancelled: return "Stopped"
            case .timedOut: return ReviewCardKeys.timedOut
            case .declined: return ReviewCardKeys.cancelledLine
            }
        }
        /// For the plan, routine and recipe loops: a timed-out card ends the run as a cancel does, after its own line.
        var outcome:AgentOutcome? {
            switch self {
            case .verified(let detail): return .verified(detail)
            case .refused: return .refused
            case .uncertain: return .uncertain
            case .cancelled, .timedOut, .declined: return .cancelled
            case .unverified(let note): return .unverified(note)
            }
        }
    }

    let windows = AgentWindows()
    let files = AgentFiles()
    /// The pointer and object steps, and the one context menu a right click may leave open (core/AgentPointer.swift).
    let pointerMac = AgentPointerMac()
    /// A plain reason for the last refusal, when one of the pointer steps said why. Nil otherwise.
    private(set) var refusal:String?
    private let gate = CancellationGate()
    private var running:UUID?
    /// A step the person approved after its screen reading got too old to act on, waiting for one fresh reading
    /// (core/ReRead.swift). Holds the run's own token, so Stop (which renews the gate) ends it.
    private struct Approval {
        let token:UUID
        let step:AgentStep
        let screen:ScreenSnapshot
        let detail:String
        let field:String?
        let pinned:AXUIElement?
        /// True for a step that matters on its own (core/ReRead.swift `ownConsequential`): it is never acted on after
        /// a late approval, only shown again on one fresh card. False for an approval given in time after the card
        /// was read aloud: the screen is read once more and everything must be the same.
        let renew:Bool
        /// A digest of the window's text fields when the first card was shown, for a step that
        /// matters (apps/macos/FieldValues.swift). Nil for any other step, or when they could not be read.
        let values:FieldValues.Reading?
    }
    private var approval:Approval?
    /// The look taken when a card had been read aloud, while it is still up. It can only close the card.
    private final class CardReading {
        /// When a look behind the card found the same screen.
        var takenAt:ContinuousClock.Instant?
        var problem:String?
        var task:Task<Void,Never>?
    }
    private let review = AgentReview()
    /// True while a review card is in front, so dwell can rest. This only reads the card's presence.
    var reviewing:Bool { review.showing }
    /// True while a step runs or is being checked, or a late approval waits for its fresh reading.
    var busy:Bool { running != nil || checking || approval != nil || rereading }
    /// True for the whole of a late answer's fresh reading and what follows it, so Escape and Stop see it as work.
    private var rereading = false

    /// For a number chosen in a switch scan: its card is scanned by the switch, Cancel first, and hands the keyboard
    /// back to `returnTo` when it closes (core/CardSwitch.swift). Nil speed puts every card back as it was.
    func switchCards(speed:TimeInterval?,returnTo:NSWindow?) {
        review.switchSpeed = speed
        review.switchReturn = speed == nil ? nil : returnTo
    }

    /// One edge of the switch key while such a card is up. It answers only through `CardSwitch`.
    func cardSwitchKey(down:Bool,repeating:Bool,bare:Bool,timestamp:TimeInterval) {
        review.switchKey(down:down,repeating:repeating,bare:bare,timestamp:timestamp)
    }

    private var checking = false
    /// Which undo “undo” reaches after wide steps (AgentWide.UndoLedger). It
    /// only ever holds an entry once a wide step reached dispatch, so with the
    /// key off it stays empty and undo is exactly as before.
    private var ledger = AgentWide.UndoLedger()
    private var wideToggle:AgentWideMac.ToggleUndo?
    /// Set when this step's wide action reached dispatch, whatever its outcome.
    private var wideDispatched = false
    /// The process an open or switchTo step verified in front, from the last
    /// call to `perform` only. Nil for every other step and every other result.
    private(set) var arrived:AppIdentity?
    func contextChanged() {
        pointerMac.closeHold(.targetChanged)
        if checking { cancel() }
    }

    /// The plan loop ended. Any context menu it left open is closed.
    func loopEnded() { pointerMac.closeHold(.loopEnded) }

    /// Stop, part one: nothing here talks to another app. The step in flight is invalidated (the gate is renewed,
    /// so no permit or evidence can pass again), the pointer stops, and the review card, window choices and file
    /// choices are cleared. Safe to call at any time and more than once.
    func halt() {
        approval = nil
        pointerMac.cancel()
        checking = false
        gate.renew()
        running = nil
        review.dismiss()
        windows.clear()
        files.clear()
    }

    /// Stop. The agent is halted first, and only then is any context menu Proxa opened closed, because closing a
    /// menu asks the other app and can wait on it.
    func cancel() {
        halt()
        pointerMac.closeHold(.stop)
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
    /// `wide` widens only the roles a control may have (AgentWide.pressRoles).
    private func target(_ item:ScreenSnapshot.Element,origin:AppIdentity,onset:GuideOnset,
                        binding:ScreenBinding,wide:Bool = false,numbered:Bool = false,planning:Bool = false,
                        behindCard:Bool = false) -> AXUIElement? {
        if numbered, item.source == .web { return webTarget(item,origin:origin,onset:onset,binding:binding) }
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
            let windows = behindCard ? PointerOcclusion.behindOwnCard() : planning ? PointerOcclusion.planning() : PointerOcclusion.current()
            guard try tree.frame(node) == item.frame, try tree.flag(node,"AXEnabled"),
                  binding.window.bounds.contains(p),
                  windows.target(p,pid:origin.pid)?.id == binding.window.id,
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
                  let match = wide ? AgentWideMac.describe(node,numbered:numbered) : ControlLookup.describe(node), match.frame == item.frame,
                  match.labels.contains(item.label), match.labels.allSatisfy({ RiskTier.label($0,role:item.role.rawValue) <= item.labelRisk })
            else { return nil }
            return node
        } catch { return nil }
    }

    /// Whether the bound window asks a question and waits (core/NumberOverlay.swift `isDialog`). Any attribute that
    /// cannot be read for a reason other than "this window has none" counts as a dialog, so a failed read is
    /// never the way past the review card.
    private static func inDialog(_ window:AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(window,0.05)
        func read(_ name:String) -> (value:CFTypeRef?,failed:Bool) {
            var value:CFTypeRef?
            let status = AXUIElementCopyAttributeValue(window,name as CFString,&value)
            switch status {
            case .success: return (value,false)
            case .noValue,.attributeUnsupported: return (nil,false)
            default: return (nil,true)
            }
        }
        let subrole = read(kAXSubroleAttribute)
        let modal = read(kAXModalAttribute)
        let standard = read(kAXDefaultButtonAttribute)
        let cancel = read(kAXCancelButtonAttribute)
        if subrole.failed || modal.failed || standard.failed || cancel.failed { return true }
        return NumberOverlay.isDialog(subrole:subrole.value as? String ?? "",modal:(modal.value as? Bool) ?? false,
                                      defaultButton:standard.value != nil,cancelButton:cancel.value != nil)
    }

    /// A web page control, found again by its slots from the page's web area, and only for a press the person
    /// named by number with web numbers allowed. Same frame, still enabled, still under the same window, and
    /// the control or one of its own children is what the screen shows at its centre.
    private func webTarget(_ item:ScreenSnapshot.Element,origin:AppIdentity,onset:GuideOnset,
                           binding:ScreenBinding) -> AXUIElement? {
        guard item.source == .web, item.enabled, let area = onset.focus.area else { return nil }
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(60)),timeout:0.004)
        var node = area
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
                  var hit = ControlLookup.hit(p,app:AXUIElementCreateApplication(origin.pid),window:onset.focus.window)
            else { return nil }
            for _ in 0..<6 {
                if hit == node { return node }
                guard let parent = try tree.parent(hit) else { return nil }
                hit = parent
            }
            return nil
        } catch { return nil }
    }

    func perform(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity,binding:ScreenBinding,
                 onset:GuideOnset,app:App,authorised:@escaping @MainActor () -> Bool,
                 beforeRecheck:(@MainActor () async -> Void)? = nil,
                 source:AgentStepSource = .person, noCard:Bool = false) async -> Result {
        // A new step never starts from a window list read before the last one finished.
        WindowList.invalidate()
        // While Mission Control is showing nothing can be verified, so no step runs (core/MissionControl.swift).
        if case .refuse(let line) = MissionControl.gate(step:step.op,showing:AppCycleWatch.shared.missionShowing) { return .unverified(line) }
        // A fixed spoken command (core/DefaultCommand.swift) may only be one of these steps.
        if case .spoken = source, !spokenAllowed(step,origin:origin) { return .refused }
        // Read once per step. Off, every branch below is the original one. A spoken zoom turns the wide
        // menu and shortcut routes on for that one step, and for nothing else.
        let fixedZoom = spokenZoom(step,origin:origin,source:source)
        // A press by number takes the wide press path for that one press, whatever the wide key says. A numbered
        // source can be nothing else: any other step is refused.
        var named:(number:Int,web:Bool,review:Bool)?
        if case .numbered(let number,let clean) = source {
            guard step.op == .press, running == nil else { return .refused }
            // The web switch is read here, from the flag table, and never carried in from the caller. A number
            // that was not a clean "click N", or a press in a dialog, is always reviewed.
            let web = ExperimentalFlags.effective("proxa.numbers.web")
            named = (number,web,!clean || Self.inDialog(onset.focus.window))
        }
        let wide = AgentWideMac.enabled || fixedZoom || named != nil
        let viewOnlyStep = Self.windowOnlySpoken(step,source:source,fixedZoom:fixedZoom)
        // Wide presses, menu paths, shortcuts and typing need an English app.
        let english = wide && [.press,.menu,.key,.type,.zoom,.choose].contains(step.op) && running == nil ? AgentWideMac.english(origin) : true
        // Risky words are only known in English. In another language a numbered press is always reviewed.
        if named != nil, !english { named?.review = true }
        if running == nil { wideDispatched = false; refusal = nil; approval = nil }
        if step.op == .zoom, running == nil {
            // Zoom is only ever the app's own View menu item or a pack shortcut, through the menu and
            // shortcut paths with all of their checks. With the key off it is refused, as it always was.
            guard wide else { return .refused }
            guard english else { return .unverified(fixedZoom ? DefaultCommand.noZoom : AgentWide.englishOnly) }
            // A context menu Proxa left open is closed by any step but its own choose, zoom included.
            _ = await pointerMac.admit(step,screen:screen)
            return await zoom(step,screen:screen,origin:origin,binding:binding,onset:onset,app:app,authorised:authorised,
                              beforeRecheck:beforeRecheck,source:source)
        }
        var result = await run(step,screen:screen,origin:origin,binding:binding,onset:onset,app:app,authorised:authorised,
                               beforeRecheck:beforeRecheck,source:source,wide:wide,act:wide && (english || named != nil),
                               fixedZoom:fixedZoom,viewOnlyStep:viewOnlyStep,named:named,noCard:noCard)
        if let approved = approval {
            // Approved after the reading got too old: read once more and go on only with the same target.
            approval = nil
            rereading = true
            result = await reread(approved,origin:origin,binding:binding,onset:onset,app:app,authorised:authorised,
                                  beforeRecheck:beforeRecheck,source:source,wide:wide,act:wide && (english || named != nil),
                                  fixedZoom:fixedZoom,viewOnlyStep:viewOnlyStep,named:named,noCard:noCard)
            rereading = false
        }
        // With VoiceOver off nobody hears the announcement of why nothing was done, so it is said aloud.
        if result == .timedOut { CardVoice.shared.line(ReviewCardKeys.timedOut) }
        if result == .declined { CardVoice.shared.line(ReviewCardKeys.closedAloud) }
        if result == .refused, let why = ReRead.told(refusal) { CardVoice.shared.line(why) }
        if case .refused = result, wide, !english, named == nil { return .unverified(AgentWide.englishOnly) }
        var verified = false
        if case .verified = result { verified = true }
        ledger.finished(op:step.op,wide:wideDispatched,verified:verified)
        wideDispatched = false
        return result
    }

    /// `wide` is the key; `act` is the key in an English app, which the wide
    /// press, menu, shortcut and typing paths need.
    private func run(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity,binding:ScreenBinding,
                     onset:GuideOnset,app:App,authorised:@escaping @MainActor () -> Bool,
                     beforeRecheck:(@MainActor () async -> Void)?,source:AgentStepSource,
                     wide:Bool,act:Bool,fixedZoom:Bool = false,viewOnlyStep:Bool = false,
                     named:(number:Int,web:Bool,review:Bool)? = nil,noCard:Bool = false,
                     approved:Approval? = nil,renewed:Bool = false,stopToken:UUID? = nil,before:Approval? = nil) async -> Result {
        if running == nil { arrived = nil }
        guard running == nil, screen.window == binding.window, screen.generation == step.generation,
              origin.bundle == screen.bundle, origin.pid == screen.pid, !DirectControl.isProtected(origin.bundle)
        else { return .refused }
        // A context menu Proxa left open is used by a `choose` on the same control, and closed by anything else.
        let held = await pointerMac.admit(step,screen:screen)
        // Whatever ends this run, a context menu it still holds after a choose is closed.
        defer { if step.op == .choose, pointerMac.holding != nil { pointerMac.closeHold(.otherStep) } }
        var spokenPointer = false
        if case .spoken = source { spokenPointer = AgentPointerMac.handles(step.op) || step.op == .choose }
        // A re-read keeps the approved run's token: renewing here could undo a Stop pressed since the card.
        let token:UUID
        if let approved {
            guard gate.accepts(approved.token) else { return .cancelled }
            token = approved.token
        } else {
            // A renewed card follows a run that a Stop may have ended during the await above: check that run's
            // token before renewing, so the renewal can never undo a Stop.
            if let stopToken { guard gate.accepts(stopToken) else { return .cancelled } }
            token = gate.renew()
        }
        running = token
        checking = true
        let watch = SnapshotWatch()
        defer { watch.stop(); if running == token { running = nil; checking = false } }
        var deadline = screen.takenAt.advanced(by:.seconds(8))
        var sourceUntil:ContinuousClock.Instant?
        if case .planner(_,let until) = source { sourceUntil = until }
        if case .routine(let ticket) = source { sourceUntil = ticket.until }
        if case .recipe(let until,_,_,_) = source { sourceUntil = until }
        if let sourceUntil { deadline = min(deadline,sourceUntil) }
        let live:@MainActor () -> Bool = { [gate] in
            gate.accepts(token) && !Task.isCancelled && authorised() && ContinuousClock.now < deadline &&
            AXIsProcessTrusted() && !IsSecureEventInputEnabled() && NSEvent.pressedMouseButtons == 0 &&
            NSEvent.modifierFlags.intersection([.control,.command,.option,.shift]).isEmpty &&
            ScreenBinding.currentDisplays() == binding.displays
        }
        let current:@MainActor () -> Bool = { live() && MacWorkspace().active == origin }
        // The same checks while a drag holds the button: Proxa's own press is the one button allowed down.
        let steady:@MainActor () -> Bool = { [gate] in
            let calm:Bool = NSEvent.modifierFlags.intersection([.control,.command,.option,.shift]).isEmpty
            let trusted:Bool = AXIsProcessTrusted() && !IsSecureEventInputEnabled()
            let open:Bool = gate.accepts(token) && !Task.isCancelled && authorised() && ContinuousClock.now < deadline
            return open && trusted && calm && ScreenBinding.currentDisplays() == binding.displays && MacWorkspace().active == origin
        }
        guard current(), binding.isCurrent(for:origin.pid), onset.current(origin),
              watch.start(onset,invalidate:{ [weak self] in self?.review.dismiss() },onSettled:{}) else { return .refused }
        var permit = AgentPermit(step:step,snapshot:screen,origin:origin,gate:gate,token:token)
        var evidence = AgentEvidence(proposal:step,pid:origin.pid,bundle:origin.bundle,window:binding.window,
                                     gate:gate,token:token,secureInput:false,context:.read)
        evidence.contextHold = held
        if case .spoken = source { evidence.windowOnlyOK = ScreenPrivacy.isViewOnly(step.op,zoomRoute:fixedZoom) }
        AgentMenu.viewOnly = fixedZoom && step.op == .menu
        defer { AgentMenu.viewOnly = false }
        let item = step.target.flatMap { screen.element(screen.id($0)) }
        let numberedPress = named != nil
        // A press from a bundled pack's recipe on that pack's own Chrome page (core/PackWeb.swift). It reaches a web
        // control the way a press by number does, and every rule below still applies on top.
        var webPack:AppPack?
        var dialogStep = false
        if case .recipe(_,let owner,let dialog,_) = source { webPack = owner; dialogStep = dialog }
        let webRecipe = webPack != nil && step.op == .press && item?.source == .web
        // A dialog step reads the page's one dialog again after the card, the way its own snapshot was read.
        let webDialog = webRecipe && dialogStep
        let numberedTarget = numberedPress || webRecipe
        // The first read of the step, before any card: it may reuse a window list under 40 ms old. Every recheck
        // below calls target without `planning`, so it reads the list fresh (apps/macos/WindowList.swift).
        let pinned = item.flatMap { target($0,origin:origin,onset:onset,binding:binding,wide:wide,numbered:numberedTarget,planning:true) }
        let fileProof = files.reviewResult(step)
        let resultProof = AgentSearch.reviewResult(step,app:app,origin:origin,binding:binding)
        var appProof:AgentApps.Proof?
        var choice:AgentWindowChoice.Proof?
        var menu:AgentMenu.Proof?
        var close:AgentClose.Proof?
        var field:AgentField.Proof?
        var widePress:AgentWideMac.PressProof?
        var keyProof:AgentWideMac.ShortcutProof?
        var wideUndo:AgentWideMac.ToggleUndo?
        var choiceProof:AgentWideMac.ChoiceProof?
        var browser:LaunchTarget?
        var pointerProof:AgentPointerMac.Proof?
        var detail:String?
        switch step.op {
        case .open,.switchTo,.hide,.quit,.listApps:
            var spokenSwitch = false
            if case .spoken = source, step.op == .switchTo { spokenSwitch = true }
            guard let proof = await AgentApps.prepare(step,origin:origin,anyApp:spokenSwitch), current() else { return .refused }
            appProof = proof
            evidence.resolvedBundle = proof.bundle
            detail = proof.detail
        case .nextWindow,.chooseWindow:
            choice = AgentWindowChoice.prepare(step,origin:origin,binding:binding,onset:onset)
            guard choice != nil else { return .refused }
        case .menu:
            guard let proof = await AgentMenu.prepare(step,origin:origin,binding:binding,onset:onset,wide:act),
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
            guard pinned != nil, let proof = await AgentField.prepare(step,screen:screen,origin:origin,binding:binding,
                                                                     onset:onset,wide:act),
                  current() else { return .refused }
            field = proof
            evidence.fieldRisk = proof.risk
            detail = proof.detail
        case .point,.press,.scroll:
            guard let pinned, let item else { return .refused }
            detail = item.label
            if step.op == .press {
                if item.source == .web, !(named?.web ?? true) { return .refused }
                if item.source == .web, named == nil {
                    // Only a recipe of a bundled pack, on that pack's own page, reaches a web control without a number.
                    guard webRecipe, let webPack else { return .refused }
                    let facts = await PackWebMac.facts(item,screen:screen,origin:origin,pack:webPack)
                    let decision = PackWeb.press(facts,in:AppPacks.trusted)
                    guard decision.allowed, current() else { refusal = decision.reason; return .refused }
                }
                if item.source == .ax, named?.review != true, let match = ControlLookup.describe(pinned),
                   DirectControl.canPress(role:match.role,labels:match.labels) {
                    evidence.verifiedNavigation = true
                } else if act, let proof = AgentWideMac.pressProof(pinned,item:item,screen:screen,origin:origin,
                                                                   window:onset.focus.window,number:named?.number,
                                                                   web:named?.web ?? false,review:named?.review ?? false,
                                                                   packWeb:webRecipe) {
                    widePress = proof
                    detail = proof.detail
                    // The one way a press by number skips the card: a named, native, plain control, with nothing in
                    // the snapshot, the live names, the app or the language that asks for care.
                    if let named, !proof.consequential, item.source == .ax, !named.review,
                       NumberOverlay.tier(item,bundle:origin.bundle,dialog:false,clean:true) == .reversible {
                        evidence.numberedPlain = true
                    }
                } else { return .refused }
            }
        case .key where act:
            guard let proof = AgentWideMac.shortcutProof(step,screen:screen,origin:origin,window:onset.focus.window),
                  current() else { return .refused }
            keyProof = proof
            evidence.shortcuts = AgentWide.shortcuts(AppPacks.trusted.pack(bundle:origin.bundle,host:nil),bundle:origin.bundle)
            detail = proof.detail
        case .doublePress,.secondaryPress,.hover,.drag,.selectObject,.nudge,.moveObject,.resizeObject:
            // A planner step needs both the loop and the wide key. Only the fixed spoken phrases skip them.
            guard (wide && AgentLoop.enabled) || spokenPointer, let item else { return .refused }
            if let why = AgentPointer.appRefusal(step.op,bundle:origin.bundle) { refusal = why; return .refused }
            guard AgentWideMac.english(origin) else { refusal = AgentWide.englishOnly; return .refused }
            let pack = AppPacks.trusted.pack(bundle:origin.bundle,host:screen.host)
            switch pointerMac.prepare(step,screen:screen,item:item,origin:origin,onset:onset,binding:binding,pack:pack,hold:nil) {
            case .refuse(let why): refusal = why; return .refused
            case .ready(let proof):
                pointerProof = proof
                detail = proof.detail
                if case .review = proof.rule { evidence.resolvedResource = true }
                // A general drag: always a card (core/AgentDrag.swift), naming both ends from the live reading.
                if proof.drag != nil { evidence.dragGeneral = true }
            }
        case .choose where held != nil:
            guard (wide && AgentLoop.enabled) || spokenPointer, let item, AgentWideMac.english(origin) else { return .refused }
            switch pointerMac.prepare(step,screen:screen,item:item,origin:origin,onset:onset,binding:binding,pack:nil,hold:held) {
            case .refuse(let why): refusal = why; pointerMac.closeHold(.otherStep); return .refused
            case .ready(let proof):
                pointerProof = proof
                detail = proof.detail
            }
        case .choose:
            guard act, let pinned, let item, let wanted = step.text,
                  let proof = AgentWideMac.choiceProof(pinned,item:item,screen:screen,wanted:wanted,origin:origin,
                                                       window:onset.focus.window) else { return .refused }
            choiceProof = proof
            detail = proof.detail
        case .openURL:
            // Needs the key, not English. The address must be one the step decoder accepted (http or https).
            guard wide, !AgentWide.refusedApp(origin.bundle), let address = step.text, let url = URL(string:address),
                  AgentReach.link(address) != nil, let target = AgentWideMac.defaultBrowser(for:url) else { return .refused }
            var spoken = false
            if case .planner(let grounded,_) = source { spoken = grounded }
            guard let card = AgentReach.linkDetail(browser:target.name,url:address,grounded:spoken) else { return .refused }
            browser = target
            evidence.resolvedResource = true
            detail = card
        case .readSelection:
            guard onset.focus.area == nil else { return .refused }
        case .undo:
            if case .wide(let entry) = ledger.route {
                // The newest step was a wide one. Undo only a true inverse, and say so otherwise.
                switch entry {
                case .none: return .unverified(AgentWide.noUndo)
                case .typed: return .unverified(AgentWide.typedUndoUnavailable)
                case .toggle:
                    guard let toggle = wideToggle, toggle.record.undo == entry,
                          AgentWideMac.valid(toggle,origin:origin,binding:binding,onset:onset),
                          let text = AgentWide.undoDetail(entry,app:origin.name ?? screen.app) else { return .refused }
                    wideUndo = toggle
                    detail = text
                }
            } else {
                guard windows.canUndo(origin:origin,binding:binding) else { return .refused }
            }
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
             .desktop,.describeScreen,.read,.findOnPage: break
        case .readPage:
            // Read only, and only the front Chrome page (core/PageText.swift). Everything it reads is data.
            // Behind its own key, off by default, because Chrome does not say when a window is private. A planned
            // read also has to be grounded in the spoken goal, or it has no card to show and is refused here.
            guard ExperimentalFlags.effective(PageText.key) else { return .refused }
            switch source {
            case .planner(let grounded, _): if !grounded { return .refused }
            case .routine: return .refused
            default: break
            }
            // A browser that is not Chrome hears why, instead of the generic refusal.
            guard origin.bundle == "com.google.Chrome" else { return .unverified(PageText.notChrome) }
        case .lookupManual:
            // Read only. The card line is shown if the words were not the person's own.
            guard case .text(let manualApp)? = step.arguments.first, case .text(let manualTopic)? = step.arguments.last,
                  let line = ManualLookup.reviewDetail(app:manualApp,topic:manualTopic),
                  ManualLookup.question(app:manualApp,topic:manualTopic) != nil else { return .refused }
            detail = line
        default: return .refused
        }
        var risk = numberedTarget ? RiskTier.assess(step,in:screen,evidence:evidence) :
            AgentWide.assess(step,in:screen,evidence:evidence,wide:wide || spokenPointer)
        guard risk != .blocked else { return .refused }
        if let proof = pointerProof {
            // The pointer rule is the floor: a rule that asks for a card gets one, whatever the tier said.
            if case .review = proof.rule { risk = max(risk,.consequential) }
        }
        // A wide undo presses a control again, so it is reviewed like the press was.
        if wideUndo != nil { risk = max(risk,.consequential) }
        // The step's own tier, before a plan, routine or recipe raised it only because of where it came from.
        let ownTier = risk
        let wideReview = widePress != nil || keyProof != nil || wideUndo != nil || menu?.wide == true || field?.wide == true ||
            choiceProof != nil || browser != nil || pointerProof != nil
        // A press that a dwell began may only be one that needs no card. Anything else is refused here, before
        // any card is shown, so resting a look on a control can never put a question in front of the person.
        if GazeRules.refusesWithoutCard(noCard:noCard,wideReview:wideReview,risk:risk) { return .refused }
        // Planned text that the person never said can only run after review.
        if case .planner(let grounded,_) = source {
            risk = AgentPlan.reviewTier(risk,grounded:grounded,step:step)
        }
        // A saved routine's step is never grounded, so it is always reviewed.
        if case .routine = source { risk = AgentPlan.reviewTier(risk,grounded:false,step:step) }
        // A recipe step from an app's notes is the same: never grounded, so always reviewed.
        if case .recipe = source { risk = AgentPlan.reviewTier(risk,grounded:false,step:step) }
        // A web press from a pack is always reviewed, whatever the tiers above said.
        if webRecipe { risk = max(risk,.consequential) }
        var reviewed = false
        // What the window's text fields held when the first card was shown.
        var values:FieldValues.Reading?
        if fixedZoom, wideReview, risk == .consequential {
            // A zoom the person just asked for by its fixed phrase changes only how the view looks and is
            // undone by the opposite zoom, so it takes no card. Every menu, shortcut, sheet, protected app,
            // secure input and window check above and below still applies.
            risk = .reversible
            reviewed = true
        }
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
            if case .recipe(_,_,_,let bundled) = source {
                guard let marked = PackRecipeRun.reviewDetail(prompt,bundled:bundled) else { return .refused }
                prompt = marked
                replay = true
            }
            if let approved {
                // The fresh reading of an approval that came late. No second card: the person already answered this
                // one, and what it says now must be word for word what they approved. For typing, so must the field typed into. For any
                // other step that matters, the window's fields are compared by digest just before it runs.
                guard approved.step.op == step.op,
                      ReRead.samePayload(before:approved.detail,after:prompt,fieldBefore:approved.field,fieldAfter:field?.stamp)
                else { refusal = ReRead.changedLine; return gate.accepts(token) ? .refused : .cancelled }
                reviewed = true
                values = approved.values
            } else {
                // Never show a card while a context menu is open: close it first, and reopen it after approval.
                if pointerProof?.op == .choose {
                    guard await pointerMac.suspend(origin:origin) else { refusal = AgentPointer.menuStuck; return .refused }
                }
                // A task that ends too soon for a card says so instead of showing one it cannot keep.
                if let left = AgentReview.timeLeft(sourceUntil), left < ReviewCardKeys.shortest {
                    refusal = ReRead.outOfTimeLine
                    return .refused
                }
                // The card waits 30 seconds from when it shows (core/ReviewCardKeys.swift), not from the snapshot, and
                // never past the task's own end. A renewed card says first that the screen was read again.
                let readKind = ReRead.kind(step.op,target:item?.source,pointer:pointerProof != nil || held != nil,webRecipe:webRecipe)
                // Read aloud, the card outlasts its own screen reading. When it has been read, Proxa looks again and
                // closes it if the screen changed. It may be answered until it closes, and a late answer is then read
                // again as strictly. A step that cannot be read again says only what it is and its keys, in the
                // seconds its first reading has left, or shows no card when that is too short.
                let aloud = CardVoice.speaks
                let since = ContinuousClock.now
                var row:Bool?
                if step.target == nil { row = false } else if aloud, let pinned { row = Self.inCollection(pinned,since:since) }
                let refreshes = aloud && ReRead.refreshable(readKind,before:screen,target:step.target,inCollection:row)
                let fresh = CardReading()
                var labels:[String] = step.path
                if let label = item?.label { labels.append(label) }
                if let text = step.text { labels.append(text) }
                // Typing into a form: its buttons say whether it sends, pays or deletes.
                if field != nil {
                    for element in screen.elements where element.role == .button || element.role == .menuButton { labels.append(element.label) }
                }
                let own = ReRead.ownConsequential(step.op,ownTier:ownTier,flagged:widePress?.consequential == true || field != nil,
                                                  labels:labels)
                // The first card's reading of the fields stands for a renewed card too.
                values = before?.values
                if own, values == nil {
                    values = await FieldValues.read(pid:origin.pid,window:onset.focus.window,budget:.milliseconds(250))
                    guard current() else { return gate.accepts(token) ? .refused : .cancelled }
                }
                let seen = Approval(token:token,step:step,screen:screen,detail:prompt,field:field?.stamp,pinned:pinned,renew:false,values:values)
                let readOut:() -> Void = { [weak self] in
                    guard refreshes else { return }
                    fresh.task = Task { @MainActor [weak self] in
                        guard let self else { return }
                        let seenAgain = await self.look(seen,origin:origin,binding:binding,onset:onset,wide:wide,viewOnlyStep:viewOnlyStep,numbered:named != nil,behindCard:true)
                        // No reading at all is not a change. The answer is still checked against a new reading.
                        guard gate.accepts(token), let reading = seenAgain.reading else { return }
                        if case .same = seenAgain.verdict { fresh.takenAt = reading.takenAt; return }
                        fresh.problem = seenAgain.verdict == .uncheckable ? ReRead.uncheckableLine : ReRead.changedLine
                        self.review.dismiss()
                    }
                }
                var same = false
                if let before { same = ReRead.samePayload(before:before.detail,after:prompt,fieldBefore:before.field,fieldAfter:field?.stamp) }
                // The seconds the card really has, when nothing can be read again after them. A renewed card for a step
                // that matters is the last one: read aloud, it can be answered while the look after it is fresh.
                let last = renewed && own
                let readableAgain = aloud ? refreshes : !last
                var lease:TimeInterval?
                if readKind != .reread || !readableAgain { lease = ReRead.answerTime(now:.now,takenAt:screen.takenAt) }
                var brief:String?
                var after:String?
                if let lease {
                    if aloud {
                        // Said from the card's own text, never from the screen reading, which has no name for a row.
                        let card = detail ?? prompt
                        let said = CardSpeech.brief(card:card,payload:Self.payload(step,card:card),bare:step.op == .press && widePress == nil,
                                                    app:AgentPlan.clean(origin.name ?? screen.app,limit:40),risky:own)
                        if let said, !said.named, own { refusal = ReRead.noNameLine; return .refused }
                        // The card's first line says when the person did not say this step themselves, so that is said too.
                        guard let said, let placed = CardSpeech.placed(said,origin:CardSpeech.origin(shown:prompt,card:card),
                                                                       seconds:lease,scan:review.switchSpeed) else {
                            refusal = ReRead.noTimeLine
                            return .refused
                        }
                        brief = placed.words
                        after = placed.after
                    }
                    guard lease >= CardSpeech.quickRoom else { refusal = ReRead.noTimeLine; return .refused }
                }
                let answer = await review.ask(step.op,detail:prompt,notBefore:deadline,replay:replay,wide:wideReview,
                                              until:sourceUntil,lead:renewed ? ReRead.renewLead : nil,same:same,lease:lease,brief:brief,after:after,
                                              answerTime:last ? ReRead.answerSeconds : nil,readOut:readOut)
                if answer == .approved || answer == .closed { await fresh.task?.value }
                if let problem = fresh.problem, answer == .approved || answer == .closed {
                    guard gate.accepts(token) else { return .cancelled }
                    refusal = problem
                    return .refused
                }
                if answer == .timedOut { return gate.accepts(token) ? .timedOut : .cancelled }
                if answer == .declined { return gate.accepts(token) ? .declined : .cancelled }
                // The card closed because the app's window changed under it: say so, never "Stopped".
                if answer == .closed, watch.dirty, gate.accepts(token) { refusal = ReRead.changedLine; return .refused }
                reviewed = answer == .approved
                guard reviewed else { return .cancelled }
                // Approved after the screen reading got too old to act on. Never act on it: read again, once, through
                // the same reader and gates as a new step, if this kind of step can be found again safely.
                switch ReRead.next(now:.now,takenAt:screen.takenAt,rereads:refreshes,looked:fresh.takenAt,own:own,until:sourceUntil) {
                case .act: break
                case .readAgain:
                    // Answered in time after the card was read aloud. The first reading is too old to act on, so the
                    // screen is read once more: the same target, window and card words, or nothing is done.
                    guard gate.accepts(token) else { return .cancelled }
                    guard !watch.dirty else { refusal = ReRead.changedLine; return .refused }
                    approval = seen
                    return .refused
                case .outOfTime:
                    guard gate.accepts(token) else { return .cancelled }
                    refusal = ReRead.outOfTimeLine
                    return .refused
                case .stale:
                    guard gate.accepts(token) else { return .cancelled }
                    // The app reported a change while the card was open: never act on it.
                    guard !watch.dirty else { refusal = ReRead.changedLine; return .refused }
                    // At most one renewed card.
                    guard !renewed else { refusal = ReRead.againLine; return .refused }
                    guard readKind == .reread else {
                        refusal = ReRead.tooLateLine
                        return .refused
                    }
                    approval = Approval(token:token,step:step,screen:screen,detail:prompt,field:field?.stamp,pinned:pinned,renew:own,values:values)
                    return .refused
                }
            }
        }
        await beforeRecheck?()
        // A press such as Send acts on what the fields hold, which the card does not show.
        if let values {
            guard current() else { return gate.accepts(token) ? .refused : .cancelled }
            let now = await FieldValues.read(pid:origin.pid,window:onset.focus.window,budget:.milliseconds(500),as:values.kind)
            guard current() else { return gate.accepts(token) ? .refused : .cancelled }
            guard FieldValues.same(values,now) else { refusal = ReRead.changedLine; return .refused }
        }
        guard current(), !watch.dirty, let fresh = await SnapshotReader.forAction(step.op,origin:origin,binding:binding,onset:onset,viewOnly:viewOnlyStep,
                                                                                    webDialog:webDialog),
              current(), !watch.dirty, binding.isCurrent(for:origin.pid), onset.current(origin),
              pointerProof.map({ AgentPointerMac.same($0,screen:screen,origin:origin,onset:onset,binding:binding) }) ??
                  (item.map({ target($0,origin:origin,onset:onset,binding:binding,wide:wide,numbered:numberedTarget) == pinned && pinned != nil }) ?? true),
              current(), permit.consume(fresh,active:MacWorkspace().active,evidence:evidence,reviewed:reviewed)
        else { return gate.accepts(token) ? .refused : .cancelled }
        // The same rules again, on the fresh page, after the card and just before the press: the page, the control,
        // the window's privacy and both switches must all still hold.
        if webRecipe, let webPack, let item {
            guard let again = PackWebMac.same(item,in:fresh,host:screen.host), current() else { return gate.accepts(token) ? .refused : .cancelled }
            let facts = await PackWebMac.facts(again,screen:fresh,origin:origin,pack:webPack)
            guard PackWeb.press(facts,in:AppPacks.trusted).allowed, current() else { return gate.accepts(token) ? .refused : .cancelled }
        }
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
            if menu.wide {
                dispatching()
                let verdict = await AgentMenu.performWide(menu,reviewed:reviewed,current:current)
                return wideResult(verdict,undo:.none,toggle:nil,noChange:fixedZoom ? DefaultCommand.zoomUnseen : AgentWide.chosenNoChange,
                                  done:fixedZoom ? DefaultCommand.zoomSent : "Menu item chosen",token:token,authorised:authorised)
            }
            result = await AgentMenu.perform(menu,reviewed:reviewed,current:current)
        case .wait:
            let observed = await AgentWait.perform(step,screen:screen,origin:origin,binding:binding,onset:onset,current:current) {
                guard let item, let pinned else { return false }
                return self.target(item,origin:origin,onset:onset,binding:binding,wide:wide) == pinned
            }
            guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
            return observed == true ? .verified(step.target == nil ? "Control detected" : "Control visible") : .refused
        case .closeWindow:
            guard let close else { return .refused }
            result = await AgentClose.perform(close,reviewed:reviewed,current:current,live:live)
        case .type,.select,.clear:
            guard let field else { return .refused }
            if field.wide {
                dispatching()
                let landed = await AgentField.perform(field,reviewed:reviewed,current:current)
                guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
                guard let landed else { return .refused }
                guard landed else { return .unverified(AgentWide.typedNoChange) }
                ledger.verified(field.undo)
                return .verified("Text inserted")
            }
            result = await AgentField.perform(field,reviewed:reviewed,current:current)
        case .describeScreen:
            // The window title (masked like a label) and a capped list of control names. Never field contents.
            let title = AgentWideMac.windowTitle(onset.focus.window).map { ScreenSnapshot.mask($0) }
            return .verified(AgentReach.describe(screen,title:title))
        case .read:
            guard let item, !item.label.isEmpty, let pinned, let value = AgentWideMac.valueText(pinned) else { return .refused }
            return .verified(AgentReach.valueLine(label:item.label,role:item.role,raw:value.raw,secure:value.secure))
        case .readSelection:
            guard let value = AgentWideMac.selectedText(origin,window:onset.focus.window), current() else { return .refused }
            return .verified(AgentReach.selectionLine(raw:value.raw,secure:value.secure))
        case .findOnPage:
            return .verified(AgentReach.find(step.text ?? "",in:screen))
        case .readPage:
            return await AgentPageMac.read(origin:origin,app:app,current:current)
        case .lookupManual:
            return await AgentPageMac.lookup(step,current:current)
        case .choose:
            guard let choiceProof else { return .refused }
            dispatching()
            let outcome = await AgentWideMac.choose(choiceProof,origin:origin,screen:screen,window:onset.focus.window,
                                                    current:current)
            guard let outcome else { return .refused }
            return wideResult(outcome.verdict,undo:.none,toggle:nil,noChange:outcome.note,done:"Pop-up choice changed",
                              token:token,authorised:authorised)
        case .doublePress where pointerProof != nil:
            guard let proof = pointerProof else { return .refused }
            dispatching()
            guard let verdict = await pointerMac.doubleClick(proof,origin:origin,screen:screen,onset:onset,binding:binding,current:current)
            else { return gate.accepts(token) ? .refused : .cancelled }
            return wideResult(verdict,undo:.none,toggle:nil,noChange:AgentPointer.doubleUnseen,done:"Double clicked",
                              token:token,authorised:authorised)
        case .secondaryPress where pointerProof != nil:
            guard let proof = pointerProof else { return .refused }
            dispatching()
            guard let opened = await pointerMac.openMenu(proof,screen:screen,origin:origin,onset:onset,binding:binding,current:current)
            else { return gate.accepts(token) ? .refused : .cancelled }
            guard gate.accepts(token), !Task.isCancelled, authorised() else { pointerMac.closeHold(.stop); return .cancelled }
            if let note = opened.note { return .unverified(note) }
            return .verified(AgentPointer.menuLine(opened.titles) ?? AgentPointer.menuUnread)
        case .hover where pointerProof != nil:
            guard let proof = pointerProof else { return .refused }
            guard let line = await pointerMac.hover(proof,origin:origin,screen:screen,onset:onset,binding:binding,current:current)
            else { return gate.accepts(token) ? .refused : .cancelled }
            return .verified(line)
        case .drag where pointerProof?.drag != nil:
            guard let proof = pointerProof, let plan = proof.drag else { return .refused }
            return await generalDrag(proof,plan:plan,step:step,screen:screen,before:fresh,origin:origin,binding:binding,
                                     onset:onset,app:app,token:token,authorised:authorised,current:current,steady:steady)
        case .drag where pointerProof != nil:
            guard let proof = pointerProof else { return .refused }
            dispatching()
            guard let moved = await pointerMac.slide(proof,origin:origin,screen:screen,onset:onset,binding:binding,current:current)
            else { return gate.accepts(token) ? .refused : .cancelled }
            guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
            switch moved {
            case .moved: return .verified("Moved " + proof.name)
            case .unseen: return .unverified(AgentPointer.dragUnmoved)
            case .unconfirmed: return .unverified(AgentPointer.dragUnmoved)
            case .refused(let why): refusal = why; return .refused
            case .cancelled: return .cancelled
            }
        case .selectObject where pointerProof != nil:
            guard let proof = pointerProof else { return .refused }
            guard let verdict = await pointerMac.select(proof,origin:origin,screen:screen,onset:onset,binding:binding,current:current)
            else { return gate.accepts(token) ? .refused : .cancelled }
            return wideResult(verdict,undo:.none,toggle:nil,noChange:AgentPointer.selectUnseen,done:"Selected",
                              token:token,authorised:authorised)
        case .nudge where pointerProof != nil,.moveObject where pointerProof != nil:
            guard let proof = pointerProof else { return .refused }
            dispatching()
            guard let verdict = await pointerMac.arrows(proof,origin:origin,screen:screen,onset:onset,binding:binding,current:current)
            else { return gate.accepts(token) ? .refused : .cancelled }
            return wideResult(verdict,undo:.none,toggle:nil,noChange:AgentPointer.nudgeUnseen,done:"Object moved",
                              token:token,authorised:authorised)
        case .resizeObject where pointerProof != nil:
            guard let proof = pointerProof else { return .refused }
            dispatching()
            guard let resized = await pointerMac.resize(proof,origin:origin,screen:screen,onset:onset,binding:binding,current:current)
            else { return gate.accepts(token) ? .refused : .cancelled }
            guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
            switch resized {
            case .moved: return .verified("Size changed")
            case .unseen: return .unverified(AgentPointer.resizeUnseen)
            case .unconfirmed: return .unverified(AgentPointer.resizeNoObject)
            case .refused(let why): refusal = why; return .refused
            case .cancelled: return .cancelled
            }
        case .choose where pointerProof != nil:
            guard let proof = pointerProof else { return .refused }
            dispatching()
            guard let verdict = await pointerMac.chooseHeld(proof,origin:origin,onset:onset,current:current)
            else { return gate.accepts(token) ? .refused : .cancelled }
            return wideResult(verdict,undo:.none,toggle:nil,noChange:AgentWide.chosenNoChange,done:"Menu item chosen",
                              token:token,authorised:authorised)
        case .openURL:
            guard let browser, let url = URL(string:step.text ?? ""), current(), AgentWideMac.open(url,in:browser) else {
                return .refused
            }
            dispatching()
            return .unverified(AgentReach.linkSent)
        case .point,.press:
            guard let item, let pinned, let top = binding.displays.first?.frame.maxY else { return .refused }
            let tip = CGPoint(x:item.frame.midX,y:top-item.frame.midY)
            app.pointer.show(at:tip,animated:false)
            app.pointerPoint = tip
            app.model.pointerVisible = true
            guard app.pointer.settledTip == tip, current(), onset.current(origin),
                  binding.isCurrent(for:origin.pid),
                  target(item,origin:origin,onset:onset,binding:binding,wide:wide,numbered:numberedTarget) == pinned,
                  current() else { return .refused }
            if step.op == .point { return .verified("Pointed to " + item.label) }
            if let widePress {
                dispatching()
                let outcome = await AgentWideMac.press(widePress,origin:origin,screen:screen,window:onset.focus.window,
                                                       current:current)
                var toggle:AgentWideMac.ToggleUndo?
                if let undo = outcome?.undo, case .toggle = undo {
                    toggle = AgentWideMac.ToggleUndo(node:pinned,record:.init(window:binding.window.id,label:item.label,
                                                                              frame:item.frame,undo:undo))
                }
                return wideResult(outcome?.verdict,undo:outcome?.undo ?? .none,toggle:toggle,
                                  noChange:outcome?.note ?? AgentWide.pressedNoChange,done:"Pressed " + item.label,
                                  token:token,authorised:authorised)
            }
            guard let match = ControlLookup.describe(pinned),
                  DirectControl.canPress(role:match.role,labels:match.labels),
                  match.labels.contains(item.label), current() else { return .refused }
            guard let expected = AgentWide.navigationOpposite[item.label.lowercased()] else { return .refused }
            let status = AXUIElementPerformAction(pinned,kAXPressAction as CFString)
            WindowList.invalidate()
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
        case .key:
            guard let keyProof else { return .refused }
            dispatching()
            let verdict = await AgentWideMac.post(keyProof,origin:origin,window:onset.focus.window,current:current)
            return wideResult(verdict,undo:.none,toggle:nil,noChange:fixedZoom ? DefaultCommand.zoomUnseen : AgentWide.shortcutNoChange,
                              done:fixedZoom ? DefaultCommand.zoomSent : "Shortcut used",token:token,authorised:authorised)
        case .undo where wideUndo != nil:
            guard let wideUndo else { return .refused }
            dispatching()
            let verdict = await AgentWideMac.undoToggle(wideUndo,origin:origin,binding:binding,onset:onset,current:current)
            ledger.undone()
            wideToggle = nil
            guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
            switch verdict {
            case .effect?: return .verified("Undone")
            case .none?: return .unverified(AgentWide.pressedNoChange)
            default: return .uncertain
            }
        default:
            result = await windows.perform(step,origin:origin,binding:binding,onset:onset,current:current)
        }
        guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
        guard let result else { return .refused }
        guard result else { return .uncertain }
        if step.op == .findFile { return .verified(files.names.isEmpty ? "No supported local files found" : files.names.joined(separator:"\n")) }
        return .verified(step.op == .undo ? "Window restored" : "Change verified")
    }

    /// A general drag (core/AgentDrag.swift), after its card. The drag is checked again just before the button goes
    /// down and comes up, and the result is told from a snapshot read after it: moved, no change seen, or could not
    /// confirm. A cancelled drag is told the same honest way: nothing moved only when a reading shows it. Proxa offers
    /// no undo for a drag.
    private func generalDrag(_ proof:AgentPointerMac.Proof,plan:AgentPointerMac.DragPlan,step:AgentStep,screen:ScreenSnapshot,
                             before:ScreenSnapshot,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,app:App,token:UUID,
                             authorised:@escaping @MainActor () -> Bool,current:@escaping @MainActor () -> Bool,
                             steady:@escaping @MainActor () -> Bool) async -> Result {
        guard let outcome = await pointerMac.drag(proof,origin:origin,screen:screen,onset:onset,binding:binding,
                                                  current:current,steady:steady)
        else { return gate.accepts(token) ? .refused : .cancelled }
        // From the moment the button went down "undo" can never reach past this drag to an older window move.
        if outcome != .refused { dispatching() }
        switch outcome {
        case .refused:
            guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
            refusal = AgentDrag.notStarted
            return .refused
        case .stopped:
            // The button is already up. Stop is not delayed: the reading comes after, and only shows a line.
            // Stop already renewed the gate. Its token now is this Stop's: any newer request renews it again.
            reportAfterStop(before:before,origin:origin,binding:binding,onset:onset,app:app,stopToken:gate.peek())
            return .cancelled
        case .returned:
            let verdict = await afterDrag(before:before,origin:origin,binding:binding,onset:onset,token:token,authorised:authorised)
            guard let verdict, gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
            return .unverified(AgentDrag.cancelledLine(verdict))
        case .dropped: break
        }
        guard let verdict = await afterDrag(before:before,origin:origin,binding:binding,onset:onset,token:token,authorised:authorised),
              gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
        switch verdict {
        case .changed:
            ledger.verified(.none)
            return .verified(AgentDrag.done(plan.ends))
        case .unchanged: return .unverified(AgentDrag.noChange)
        case .unknown: return .unverified(AgentDrag.unconfirmed)
        }
    }

    /// After Stop let go of a drag: the window is read a moment later and one line is shown, so the person learns
    /// whether anything moved. It never acts, never asks the model and never blocks Stop. It is dropped if a newer
    /// request or cue (such as "Please repeat") came first, so it never replaces one.
    private func reportAfterStop(before:ScreenSnapshot,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,app:App,
                                 stopToken:UUID) {
        let cuesBefore = app.bubble.cuesShown
        let gate = self.gate
        Task { @MainActor in
            var verdict = AgentDrag.Verdict.unknown
            for delay in [200,450] {
                guard await AgentWideMac.sleep(.milliseconds(delay)) else { break }
                let after = await SnapshotReader.read(origin,binding:binding,onset:onset)
                verdict = AgentDrag.verify(before:before,after:after)
                if verdict == .changed { break }
                guard gate.accepts(stopToken) else { return }
            }
            guard AgentDrag.mayReportAfterStop(gateStill:gate.accepts(stopToken),cuesBefore:cuesBefore,
                                               cuesNow:app.bubble.cuesShown) else { return }
            app.bubble.showRetryCue(AgentDrag.stoppedLine(verdict),duration:.seconds(4))
        }
    }

    /// Two readings after a drag, a moment apart. Nil when Stop came first.
    private func afterDrag(before:ScreenSnapshot,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,token:UUID,
                           authorised:@MainActor () -> Bool) async -> AgentDrag.Verdict? {
        var verdict = AgentDrag.Verdict.unknown
        for delay in [200,450] {
            guard await AgentWideMac.sleep(.milliseconds(delay)), gate.accepts(token), authorised() else { return nil }
            let after = await SnapshotReader.read(origin,binding:binding,onset:onset)
            verdict = AgentDrag.verify(before:before,after:after)
            if verdict == .changed { break }
        }
        return verdict
    }

    /// Zoom through the app's own View menu item (or the pack's own path), else a pack shortcut, else nothing.
    /// Each route is the existing wide menu or shortcut step, so its card, checks and verification all apply.
    private func zoom(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                      app:App,authorised:@escaping @MainActor () -> Bool,beforeRecheck:(@MainActor () async -> Void)?,
                      source:AgentStepSource) async -> Result {
        guard case .word(let word)? = step.arguments.first, screen.generation == step.generation else { return .refused }
        AgentMenu.viewOnly = true
        defer { AgentMenu.viewOnly = false }
        let pack = AppPacks.trusted.pack(bundle:origin.bundle,host:nil)
        for path in AgentReach.zoomPaths(word,pack:pack) {
            guard let route = try? AgentStep.local(.menu,[path],in:screen),
                  await AgentMenu.prepare(route,origin:origin,binding:binding,onset:onset,wide:true) != nil else { continue }
            return await perform(route,screen:screen,origin:origin,binding:binding,onset:onset,app:app,
                                 authorised:authorised,beforeRecheck:beforeRecheck,source:source)
        }
        if let keys = AgentReach.zoomShortcut(word,pack:pack), let route = try? AgentStep.local(.key,[keys],in:screen),
           AgentWideMac.shortcutProof(route,screen:screen,origin:origin,window:onset.focus.window,
                                      ownerAccepts:{ AgentReach.zoomTitleOK(word,live:$0) }) != nil {
            return await perform(route,screen:screen,origin:origin,binding:binding,onset:onset,app:app,
                                 authorised:authorised,beforeRecheck:beforeRecheck,source:source)
        }
        if case .spoken = source { return .unverified(DefaultCommand.noZoom) }
        return .refused
    }

    /// The only steps a fixed spoken command may be: its own operations, and the one menu or shortcut route
    /// that a spoken zoom turns into.
    private func spokenAllowed(_ step:AgentStep,origin:AppIdentity) -> Bool {
        if [.scroll,.zoom,.switchTo,.minimise,.fullScreen,.closeWindow,.readPage].contains(step.op) { return true }
        // Double click and right click by a name the person said, and a pick from the menu that right click opened.
        if [.doublePress,.secondaryPress].contains(step.op), AgentPointerMac.spokenName != nil { return true }
        if step.op == .choose, pointerMac.holding?.spoken == true { return true }
        return spokenZoom(step,origin:origin,source:.spoken)
    }

    /// A fixed spoken step that needs only the window frame, never the controls (so Mail and Notes are not read).
    private static func windowOnlySpoken(_ step:AgentStep,source:AgentStepSource,fixedZoom:Bool) -> Bool {
        guard case .spoken = source else { return false }
        if step.op == .scroll || step.op == .zoom { return false }
        return ScreenPrivacy.isViewOnly(step.op,zoomRoute:fixedZoom)
    }

    private func spokenZoom(_ step:AgentStep,origin:AppIdentity,source:AgentStepSource) -> Bool {
        guard case .spoken = source else { return false }
        if step.op == .zoom { return true }
        guard step.op == .menu || step.op == .key else { return false }
        return DefaultCommand.isZoomRoute(step,pack:AppPacks.trusted.pack(bundle:origin.bundle,host:nil))
    }

    /// One fresh reading after a late approval (core/ReRead.swift). Stop wins at every await: the run's token is
    /// checked before and after the read, and the run itself checks it again. The reading's time comes from
    /// `AXBudget.rereadSeconds`. Same target and same card words: the step goes on with the fresh reading through every
    /// check of a new step and the unchanged pre-dispatch recheck. Anything else: nothing is done, and the person hears
    /// `ReRead.changedLine`.
    private func reread(_ approved:Approval,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,app:App,
                        authorised:@escaping @MainActor () -> Bool,beforeRecheck:(@MainActor () async -> Void)?,
                        source:AgentStepSource,wide:Bool,act:Bool,fixedZoom:Bool,viewOnlyStep:Bool,
                        named:(number:Int,web:Bool,review:Bool)?,noCard:Bool) async -> Result {
        let open:@MainActor () -> Bool = { [gate] in gate.accepts(approved.token) && authorised() && !Task.isCancelled }
        guard open(), running == nil else { return .cancelled }
        let (verdict,reading) = await look(approved,origin:origin,binding:binding,onset:onset,wide:wide,viewOnlyStep:viewOnlyStep,numbered:named != nil)
        guard open() else { return .cancelled }
        guard case .same(let index) = verdict, let reading,
              let step = ReRead.retarget(approved.step,to:reading,target:index), open() else {
            if !open() { return .cancelled }
            refusal = verdict == .uncheckable ? ReRead.uncheckableLine : ReRead.changedLine
            return .refused
        }
        if approved.renew {
            // A step that matters on its own is never acted on from a late answer: one fresh card, from the fresh
            // reading, answered under the same rules. No await between the check above and the new run's token.
            let result = await run(step,screen:reading,origin:origin,binding:binding,onset:onset,app:app,authorised:authorised,
                                   beforeRecheck:beforeRecheck,source:source,wide:wide,act:act,fixedZoom:fixedZoom,
                                   viewOnlyStep:viewOnlyStep,named:named,noCard:noCard,renewed:true,stopToken:approved.token,before:approved)
            // The fresh card was answered in time after it was read aloud: one last reading, and never another card.
            if let next = approval {
                approval = nil
                guard !next.renew else { refusal = ReRead.againLine; return .refused }
                return await reread(next,origin:origin,binding:binding,onset:onset,app:app,authorised:authorised,
                                    beforeRecheck:beforeRecheck,source:source,wide:wide,act:act,fixedZoom:fixedZoom,
                                    viewOnlyStep:viewOnlyStep,named:named,noCard:noCard)
            }
            if case .refused = result, refusal == nil { refusal = ReRead.changedLine }
            return result
        }
        let result = await run(step,screen:reading,origin:origin,binding:binding,onset:onset,app:app,authorised:authorised,
                               beforeRecheck:beforeRecheck,source:source,wide:wide,act:act,fixedZoom:fixedZoom,
                               viewOnlyStep:viewOnlyStep,named:named,noCard:noCard,approved:approved)
        // Any check of the fresh run that failed without its own words means the screen is not what was approved.
        if case .refused = result, refusal == nil { refusal = ReRead.changedLine }
        return result
    }

    /// One reading of the window as it is now, compared with the one a card was about.
    /// `behindCard` is set only while Proxa's own card is still up, which may cover the control: Proxa's floating
    /// windows are then left out of what covers it. The look after an answer never sets it.
    private func look(_ approved:Approval,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,wide:Bool,
                      viewOnlyStep:Bool,numbered:Bool,behindCard:Bool = false) async -> (verdict:ReRead.Verdict,reading:ScreenSnapshot?) {
        let start = ContinuousClock.now
        let reading = await SnapshotReader.forAction(approved.step.op,origin:origin,binding:binding,onset:onset,viewOnly:viewOnlyStep)
        let active = MacWorkspace().active
        let front = active.map { ReRead.Front(bundle:$0.bundle,pid:$0.pid) }
        let mode:ReRead.Mode = approved.renew ? .renew : .act
        var identity:Bool?
        var inCollection:Bool? = false
        if let index = approved.step.target {
            // A row cell can be recycled for another row with the same identity: never acted on without a card.
            inCollection = ReRead.inRow(approved.screen,target:index) ? true : approved.pinned.flatMap { Self.inCollection($0,since:start) }
        }
        // Where the reader gives an element, it must be the very same one the card was about.
        if let reading, let old = approved.pinned {
            let again = ReRead.Fresh(snapshot:reading,front:front,privateWindow:false,secureInput:false,identity:nil,inBudget:true)
            let found = ReRead.decide(before:approved.screen,target:approved.step.target,fresh:again,mode:.renew)
            if case .same(let place) = found, let index = place {
                let now = target(reading.elements[index],origin:origin,onset:onset,binding:binding,wide:wide,numbered:numbered,behindCard:behindCard)
                identity = false
                if let now { identity = CFEqual(now,old) }
            }
        }
        let inBudget = ContinuousClock.now - start <= .seconds(AXBudget.rereadSeconds)
        // A private window gives no reading at all: the reader refuses it, as for a new step.
        let fresh = ReRead.Fresh(snapshot:reading,front:front,privateWindow:false,secureInput:IsSecureEventInputEnabled(),
                                 identity:identity,inBudget:inBudget,inCollection:inCollection,watchDirty:false)
        return (ReRead.decide(before:approved.screen,target:approved.step.target,fresh:fresh,mode:mode),reading)
    }

    /// The part of a card's text that is someone's own words, for the short card (core/CardSpeech.swift). Nil for a
    /// card that is Proxa's sentence about a control. Any other card (a file, a search, an app) is said whole.
    private static func payload(_ step:AgentStep,card:String) -> String? {
        switch step.op {
        case .type: return step.text
        case .press, .doublePress, .secondaryPress, .hover, .choose, .drag, .selectObject, .nudge, .moveObject, .resizeObject,
             .menu, .key, .undo, .openURL, .lookupManual: return nil
        default: return card
        }
    }

    /// True when `node` sits in a table, outline, list, grid or collection, read up its parents with the
    /// Accessibility budget for one call each and the re-read's budget overall. Nil when that could not be read.
    private static func inCollection(_ node:AXUIElement,since start:ContinuousClock.Instant) -> Bool? {
        let collections:Set<String> = ["AXRow","AXCell","AXTable","AXOutline","AXList","AXGrid","AXCollection","AXBrowser"]
        var current = node
        for _ in 0..<32 {
            guard ContinuousClock.now - start <= .seconds(AXBudget.rereadSeconds) else { return nil }
            AXUIElementSetMessagingTimeout(current,Float(AXBudget.focusCheckSeconds))
            var role:CFTypeRef?
            guard AXUIElementCopyAttributeValue(current,kAXRoleAttribute as CFString,&role) == .success,
                  let name = role as? String else { return nil }
            if collections.contains(name) { return true }
            if name == "AXWindow" || name == "AXApplication" { return false }
            var parent:CFTypeRef?
            guard AXUIElementCopyAttributeValue(current,kAXParentAttribute as CFString,&parent) == .success,
                  let next = parent, CFGetTypeID(next) == AXUIElementGetTypeID() else { return nil }
            current = next as! AXUIElement
        }
        return nil
    }

    /// A wide action is about to be dispatched: from here “undo” can never
    /// reach past it to an older window move, whatever the outcome.
    private func dispatching() {
        wideDispatched = true
        ledger.dispatched()
        wideToggle = nil
    }

    /// Maps a wide step's observation to a result. Nil means nothing was
    /// dispatched. An unseen effect is told as it is and never retried here.
    private func wideResult(_ verdict:AgentWide.Verdict?,undo:AgentWide.Undo,toggle:AgentWideMac.ToggleUndo?,
                            noChange:String,done:String,token:UUID,authorised:@MainActor () -> Bool) -> Result {
        guard gate.accepts(token), !Task.isCancelled, authorised() else { return .cancelled }
        switch verdict {
        case .effect?:
            ledger.verified(undo)
            wideToggle = toggle
            return .verified(done)
        case .none?: return .unverified(noChange)
        case .cancelled?, nil: return .uncertain
        }
    }
}
