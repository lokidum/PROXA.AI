import AppKit
import Carbon
import SwiftUI

/// A nonactivating, single-use review. No model field or recognised phrase
/// can select Continue. Cancellation, timeout and Stop all decline.
///
/// Every card is made key without activating Proxa, so the app the step is for stays the front app and the executor's
/// recheck still sees it in front. It is announced for VoiceOver (title, what will happen and the keys), Cancel is
/// selected first, and it waits 30 seconds from when it shows (core/ReviewCardKeys.swift). Continue is never the
/// default button and is only accepted after the card has been showing for a second. When it closes, the window
/// that was key before it gets the keyboard back, and the card is gone before the step is dispatched, so no press or
/// typed text can land in it. Card types sharing this code: every `ask` title below and "Run this routine?".
@MainActor final class AgentReview {
    private var panel:ReviewPanel?
    private var pending:CheckedContinuation<ReviewAnswer,Never>?
    private var cardKeys:ReviewCardKeys?
    /// The window that was key before the card took the keyboard. It gets it back when the card closes.
    private weak var previousKey:NSWindow?
    private var expiry:Task<Void,Never>?
    private var id:UUID?
    /// Set only while a number chosen in a switch scan is pressed (apps/macos/NumberOverlayView.swift). Its card is then
    /// scanned by the switch, Cancel first (core/CardSwitch.swift), and takes the keyboard so the switch never reaches
    /// another app. Nil for every other card, which is exactly as before.
    var switchSpeed:TimeInterval?
    /// The Proxa window that takes the keyboard back when a switch-scanned card closes.
    weak var switchReturn:NSWindow?
    private var cardSwitch:CardSwitch?
    private var switchTicks:Task<Void,Never>?
    private var respond:((Bool) -> Void)?
    private let highlight = CardHighlight()

    /// True while a card is up. Read by the pointer flow so dwell rests; it can never answer the card.
    var showing:Bool { panel != nil }

    func dismiss() { finish(.closed) }
    private func finish(_ outcome:ReviewAnswer) {
        let answer = pending
        pending = nil
        id = nil
        expiry?.cancel()
        expiry = nil
        let scanned = cardSwitch != nil
        switchTicks?.cancel()
        switchTicks = nil
        cardSwitch = nil
        cardKeys = nil
        respond = nil
        highlight.stop = nil
        let closing = panel
        panel = nil
        closing?.keys = nil
        closing?.orderOut(nil)
        if scanned {
            // The switch's release must land in Proxa too, never in the app behind.
            if let back = switchReturn, back.isVisible { back.makeKey() }
        } else if let back = previousKey, back !== closing, back.isVisible {
            // Only a Proxa window that had the keyboard before the card gets it back. With none, macOS gives it back
            // to the front app, which is the app the step is for.
            back.makeKey()
        }
        previousKey = nil
        // A timeout or a Cancel is told once, by the caller, with the rest of its turn (core/CueTurn.swift).
        answer?.resume(returning:outcome)
    }

    private static func say(_ text:String,_ priority:NSAccessibilityPriorityLevel) {
        NSAccessibility.post(element:NSApp as Any,notification:.announcementRequested,
                             userInfo:[.announcement:text,.priority:priority.rawValue])
    }

    /// A key event on a card that is not switch scanned. Every key down is kept, so nothing typed reaches the app
    /// behind. Escape never reaches here: it is Stop (apps/macos/Stop.swift).
    private func cardKey(_ event:NSEvent) {
        guard var rules = cardKeys, let window = panel else { return }
        // The flags exactly as AppKit sends them: an arrow carries .function and .numericPad, which the rules allow.
        let mods = ReviewCardKeys.Mods(rawValue:event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue)
        let shiftOnly = mods.subtracting(.capsLock) == .shift
        let key:ReviewCardKeys.Key
        switch Int(event.keyCode) {
        case kVK_Return,kVK_ANSI_KeypadEnter: key = .returnKey
        case kVK_Space: key = .space
        case kVK_Tab: key = shiftOnly ? .backTab : .tab
        case kVK_LeftArrow: key = .left
        case kVK_RightArrow: key = .right
        case kVK_Escape: key = .escape
        default: key = .other
        }
        let outcome = rules.key(key,down:event.type == .keyDown,repeating:event.isARepeat,mods:mods,
                                timestamp:event.timestamp,now:ProcessInfo.processInfo.systemUptime)
        cardKeys = rules
        apply(outcome,window:window)
    }

    /// A click or an Accessibility press (VoiceOver, Voice Control, Switch Control) on Cancel or Continue.
    private func pressed(_ proceed:Bool) {
        // A switch-scanned card keeps its own rules (core/CardSwitch.swift); a click there answers as it always did.
        if cardSwitch != nil { respond?(proceed); return }
        guard var rules = cardKeys, let window = panel else { return }
        let outcome = rules.press(proceed:proceed,now:ProcessInfo.processInfo.systemUptime)
        cardKeys = rules
        apply(outcome,window:window)
    }

    private func apply(_ outcome:ReviewCardKeys.Outcome,window:NSWindow) {
        switch outcome {
        case .consume: break
        case .moved(let stop):
            highlight.stop = stop
            announce(window,stop)
        case .tooSoon:
            Self.say(ReviewCardKeys.tooSoonLine,.high)
        case .typing(let first):
            // Typing went to the card: back on Cancel, and said once per card.
            highlight.stop = .cancel
            if first { Self.say(ReviewCardKeys.typingLine,.high) }
        case .notYet(let say):
            if say { Self.say(ReviewCardKeys.waitLine,.high) }
        case .answer(let accepted):
            respond?(accepted)
        }
    }

    /// One edge of the switch key while a switch-scanned card is up. Proxa keeps every edge; only a fresh press after
    /// the highlight appeared answers (core/CardSwitch.swift).
    func switchKey(down:Bool,repeating:Bool,bare:Bool,timestamp:TimeInterval) {
        guard var scan = cardSwitch else { return }
        let outcome = scan.key(down:down,repeating:repeating,bare:bare,timestamp:timestamp,now:ProcessInfo.processInfo.systemUptime)
        cardSwitch = scan
        if case .answer(let accepted) = outcome { respond?(accepted) }
    }

    private func announce(_ window:NSWindow,_ stop:CardSwitch.Stop,lead:String = "") {
        let label = lead + (stop == .proceed ? "Continue" : "Cancel")
        NSAccessibility.post(element:window,notification:.announcementRequested,
                             userInfo:[.announcement:label,.priority:NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Cancel first, then Continue, at the scan speed, until the card is answered or expires. `lead` is said before
    /// the first stop: the card's title and what will happen.
    private func scanCard(_ window:NSWindow,request:UUID,deadline:ContinuousClock.Instant,lead:String) {
        guard let speed = switchSpeed else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let left = deadline - ContinuousClock.now
        let seconds = Double(left.components.seconds) + Double(left.components.attoseconds) / 1e18
        guard let scan = CardSwitch(opened:now,deadline:now + seconds,speed:speed) else { return }
        cardSwitch = scan
        highlight.stop = scan.stop
        window.makeKey()
        announce(window,scan.stop,lead:lead)
        switchTicks = Task { @MainActor [weak self] in
            while true {
                do { try await Task.sleep(for:.seconds(speed)) } catch { return }
                guard let self, self.id == request, var next = self.cardSwitch,
                      next.advance(now:ProcessInfo.processInfo.systemUptime) else { return }
                self.cardSwitch = next
                self.highlight.stop = next.stop
                self.announce(window,next.stop)
            }
        }
    }

    /// `replay` is set only for a step whose source is `.routine`.
    /// It adds a card for a press, which a planned or spoken step never shows.
    /// `wide` is set only for a step that `proxa.agent.act.wide` allowed. It adds
    /// cards for a press, a menu path, a shortcut and an undo, and lets the card
    /// show the full typed text. Off, every card is as it was.
    /// The card waits `ReviewCardKeys.window` seconds from when it shows. `notBefore` is only a start check: a step
    /// whose time ran out before the card could show gets no card.
    func ask(_ op:AgentStep.Op,detail:String,notBefore deadline:ContinuousClock.Instant,replay:Bool = false,
             wide:Bool = false,until:ContinuousClock.Instant? = nil,lead:String? = nil) async -> ReviewAnswer {
        guard pending == nil, !Task.isCancelled, ContinuousClock.now < deadline,
              detail.count <= (wide ? AgentWide.reviewLimit : 240), !detail.isEmpty else { return .closed }
        let title:String
        switch op {
        case .press where replay || wide: title = "Press this control?"
        case .menu where wide: title = "Choose this menu item?"
        case .key where wide: title = "Use this shortcut?"
        case .undo where wide: title = "Undo the last step?"
        case .choose where wide: title = "Choose this item in the pop-up menu?"
        case .openURL where wide: title = "Open this site in your browser?"
        case .doublePress: title = "Double click this control?"
        case .drag: title = "Drag this control?"
        case .nudge, .moveObject: title = "Move this object?"
        case .closeWindow: title = "Close this window?"
        case .type: title = "Insert this text?"
        case .clear: title = "Clear this selection?"
        case .select: title = "Select this text?"
        case .quit: title = "Quit this app?"
        case .open: title = "Open this app?"
        case .switchTo: title = "Switch to this app?"
        case .hide: title = "Hide this app?"
        case .menu: title = "Change this view?"
        case .searchWeb: title = "Search Google in Chrome?"
        case .openResult: title = "Open this link in Chrome?"
        case .openFile: title = "Open this file?"
        case .revealInFinder: title = "Show this file in Finder?"
        case .findInApp: title = "Search this app?"
        default: return .closed
        }
        return await present(title:title,detail:detail,until:until,lead:lead)
    }

    /// The whole saved routine, shown before its first replay.
    /// `until` is the routine's own end: the card waits the lesser of 30 seconds and the time left, and says so.
    func askRoutine(detail:String,until:ContinuousClock.Instant? = nil) async -> ReviewAnswer {
        guard pending == nil, !Task.isCancelled,
              detail.count <= RoutineReplay.reviewLimit, !detail.isEmpty else { return .closed }
        return await present(title:"Run this routine?",detail:detail,until:until)
    }

    /// Seconds from now until `until`, less the time a step needs after the answer (core/ReRead.swift).
    static func timeLeft(_ until:ContinuousClock.Instant?) -> TimeInterval? {
        guard let until else { return nil }
        let left = until - ContinuousClock.now - ReRead.actMargin
        return Double(left.components.seconds) + Double(left.components.attoseconds) / 1e18
    }

    private func present(title:String,detail:String,until:ContinuousClock.Instant? = nil,lead:String? = nil) async -> ReviewAnswer {
        let request = UUID()
        id = request
        let opened = ProcessInfo.processInfo.systemUptime
        let cap = Self.timeLeft(until)
        guard let rules = ReviewCardKeys(opened:opened,cap:cap) else { id = nil; return .closed }
        // Counted from now, when the card shows, not from when the screen was read, and never past the task's end.
        let wait = rules.deadline - rules.opened
        let deadline = ContinuousClock.now.advanced(by:.seconds(wait))
        let timeLine = ReviewCardKeys.timeLine(wait)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pending = continuation
                let window = ReviewPanel(contentRect:.init(x:0,y:0,width:420,height:264),
                                         styleMask:[.nonactivatingPanel,.titled,.fullSizeContentView],
                                         backing:.buffered,defer:false)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.title = title
                window.level = .floating
                window.hidesOnDeactivate = false
                let reply:(Bool) -> Void = { [weak self] accepted in
                    guard let self, self.id == request else { return }
                    self.finish(accepted && ContinuousClock.now < deadline ? .approved : .declined)
                }
                respond = reply
                window.contentView = NSHostingView(rootView:AgentReviewCard(title:title,detail:detail,seconds:Int(wait.rounded(.down)),highlight:highlight,
                                                                            press:{ [weak self] proceed in self?.pressed(proceed) }))
                panel = window
                window.center()
                previousKey = NSApp.keyWindow
                if switchSpeed == nil {
                    cardKeys = rules
                    highlight.stop = .cancel
                    window.keys = { [weak self] event in self?.cardKey(event) }
                    // Key without activating Proxa, as the switch-scanned card does: the step's app stays the front
                    // app, so the executor's recheck still finds it in front.
                    window.orderFrontRegardless()
                    window.makeKey()
                    var said = ReviewCardKeys.announcement(title:title,detail:detail)
                    if let timeLine { said += " " + timeLine }
                    if let lead { said = lead + " " + said }
                    Self.say(said,.high)
                } else {
                    window.orderFrontRegardless()
                }
                scanCard(window,request:request,deadline:deadline,
                         lead:(lead.map { $0 + " " } ?? "") + ReviewCardKeys.scanAnnouncement(title:title,detail:detail) +
                              (timeLine.map { $0 + " " } ?? ""))
                expiry = Task { [weak self] in
                    do { try await Task.sleep(until:deadline,clock:.continuous) } catch { return }
                    if self?.id == request { self?.finish(.timedOut) }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                if self?.id == request { self?.dismiss() }
            }
        }
    }
}

/// The card's window. It can take the keyboard without activating Proxa, and every key down goes to the card's own
/// rules (core/ReviewCardKeys.swift) before anything else, so a key never reaches the app behind.
final class ReviewPanel:NSPanel {
    var keys:((NSEvent) -> Void)?
    override var canBecomeKey:Bool { true }
    override var canBecomeMain:Bool { false }
    override func sendEvent(_ event:NSEvent) {
        if event.type == .keyDown, let keys {
            keys(event)
            return
        }
        if event.type == .keyUp, keys != nil { return }
        super.sendEvent(event)
    }
}

/// Which stop a switch-scanned card highlights. Nil on every other card.
@MainActor final class CardHighlight:ObservableObject {
    @Published var stop:CardSwitch.Stop?
}

private struct AgentReviewCard:View {
    let title:String
    let detail:String
    /// How long the card waits, in whole seconds: 30, or less when the task ends sooner.
    let seconds:Int
    @ObservedObject var highlight:CardHighlight
    /// True is Continue. The card's rules decide whether a press answers (core/ReviewCardKeys.swift).
    let press:(Bool)->Void
    private func ring(_ stop:CardSwitch.Stop) -> some View {
        RoundedRectangle(cornerRadius:10).stroke(Color.accentColor,lineWidth:highlight.stop == stop ? 4 : 0).padding(-5)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            ScrollView { Text(verbatim:detail).frame(maxWidth:.infinity,alignment:.leading) }
            Text("Cancel is selected. Tab moves to Continue; wait a moment, then Return or Space presses it. Typing puts the selection back on Cancel. Escape is Stop. Closes after \(seconds) seconds with nothing done.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                // Neither button is the default: approval is always a move to Continue, then a press.
                Button("Cancel") { press(false) }.frame(minHeight:44).overlay(ring(.cancel))
                    .accessibilityHint("Does nothing and closes this card.")
                    .accessibilityAddTraits(highlight.stop == .cancel ? .isSelected : [])
                Button("Continue") { press(true) }.buttonStyle(.borderedProminent).frame(minHeight:44).overlay(ring(.proceed))
                    .accessibilityHint("Does what the card says. Accepted after the card has been open for a second.")
                    .accessibilityAddTraits(highlight.stop == .proceed ? .isSelected : [])
            }
        }.padding(24)
    }
}
