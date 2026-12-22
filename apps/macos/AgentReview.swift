import AppKit
import SwiftUI

/// A nonactivating, single-use review. No model field or recognised phrase
/// can select Continue. Cancellation, timeout and Stop all decline.
@MainActor final class AgentReview {
    private var panel:NSPanel?
    private var pending:CheckedContinuation<Bool,Never>?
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

    func dismiss() { finish(false) }
    private func finish(_ accepted:Bool) {
        let answer = pending
        pending = nil
        id = nil
        expiry?.cancel()
        expiry = nil
        let scanned = cardSwitch != nil
        switchTicks?.cancel()
        switchTicks = nil
        cardSwitch = nil
        respond = nil
        highlight.stop = nil
        panel?.orderOut(nil)
        panel = nil
        // The switch's release must land in Proxa too, never in the app behind.
        if scanned, let back = switchReturn, back.isVisible { back.makeKey() }
        answer?.resume(returning:accepted)
    }

    /// One edge of the switch key while a switch-scanned card is up. Proxa keeps every edge; only a fresh press after
    /// the highlight appeared answers (core/CardSwitch.swift).
    func switchKey(down:Bool,repeating:Bool,bare:Bool,timestamp:TimeInterval) {
        guard var scan = cardSwitch else { return }
        let outcome = scan.key(down:down,repeating:repeating,bare:bare,timestamp:timestamp,now:ProcessInfo.processInfo.systemUptime)
        cardSwitch = scan
        if case .answer(let accepted) = outcome { respond?(accepted) }
    }

    private func announce(_ window:NSWindow,_ stop:CardSwitch.Stop) {
        let label = stop == .proceed ? "Continue" : "Cancel"
        NSAccessibility.post(element:window,notification:.announcementRequested,
                             userInfo:[.announcement:label,.priority:NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Cancel first, then Continue, at the scan speed, until the card is answered or expires.
    private func scanCard(_ window:NSWindow,request:UUID,deadline:ContinuousClock.Instant) {
        guard let speed = switchSpeed else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let left = deadline - ContinuousClock.now
        let seconds = Double(left.components.seconds) + Double(left.components.attoseconds) / 1e18
        guard let scan = CardSwitch(opened:now,deadline:now + seconds,speed:speed) else { return }
        cardSwitch = scan
        highlight.stop = scan.stop
        window.makeKey()
        announce(window,scan.stop)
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
    func ask(_ op:AgentStep.Op,detail:String,deadline:ContinuousClock.Instant,replay:Bool = false,
             wide:Bool = false) async -> Bool {
        guard pending == nil, !Task.isCancelled, ContinuousClock.now < deadline,
              detail.count <= (wide ? AgentWide.reviewLimit : 240), !detail.isEmpty else { return false }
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
        default: return false
        }
        return await present(title:title,detail:detail,deadline:deadline)
    }

    /// The whole saved routine, shown before its first replay.
    func askRoutine(detail:String,deadline:ContinuousClock.Instant) async -> Bool {
        guard pending == nil, !Task.isCancelled, ContinuousClock.now < deadline,
              detail.count <= RoutineReplay.reviewLimit, !detail.isEmpty else { return false }
        return await present(title:"Run this routine?",detail:detail,deadline:deadline)
    }

    private func present(title:String,detail:String,deadline:ContinuousClock.Instant) async -> Bool {
        let request = UUID()
        id = request
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pending = continuation
                let window = NSPanel(contentRect:.init(x:0,y:0,width:420,height:224),
                                     styleMask:[.nonactivatingPanel,.titled,.fullSizeContentView],
                                     backing:.buffered,defer:false)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.level = .floating
                window.hidesOnDeactivate = false
                let reply:(Bool) -> Void = { [weak self] accepted in
                    guard self?.id == request else { return }
                    self?.finish(accepted && ContinuousClock.now < deadline)
                }
                respond = reply
                window.contentView = NSHostingView(rootView:AgentReviewCard(title:title,detail:detail,highlight:highlight,answer:reply))
                panel = window
                window.center()
                window.orderFrontRegardless()
                scanCard(window,request:request,deadline:deadline)
                expiry = Task { [weak self] in
                    do { try await Task.sleep(until:deadline,clock:.continuous) } catch { return }
                    if self?.id == request { self?.dismiss() }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                if self?.id == request { self?.dismiss() }
            }
        }
    }
}

/// Which stop a switch-scanned card highlights. Nil on every other card.
@MainActor final class CardHighlight:ObservableObject {
    @Published var stop:CardSwitch.Stop?
}

private struct AgentReviewCard:View {
    let title:String
    let detail:String
    @ObservedObject var highlight:CardHighlight
    let answer:(Bool)->Void
    private func ring(_ stop:CardSwitch.Stop) -> some View {
        RoundedRectangle(cornerRadius:10).stroke(Color.accentColor,lineWidth:highlight.stop == stop ? 4 : 0).padding(-5)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.title2.weight(.semibold))
            ScrollView { Text(verbatim:detail).frame(maxWidth:.infinity,alignment:.leading) }
            HStack {
                Spacer()
                Button("Cancel") { answer(false) }.frame(minHeight:44).overlay(ring(.cancel))
                Button("Continue") { answer(true) }.buttonStyle(.borderedProminent).frame(minHeight:44).overlay(ring(.proceed))
            }
        }.padding(24)
    }
}
