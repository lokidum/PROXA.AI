import AppKit
import SwiftUI

/// A nonactivating, single-use review. No model field or recognised phrase
/// can select Continue. Cancellation, timeout and Stop all decline.
@MainActor final class AgentReview {
    private var panel:NSPanel?
    private var pending:CheckedContinuation<Bool,Never>?
    private var expiry:Task<Void,Never>?
    private var id:UUID?

    /// True while a card is up. Read by the pointer flow so dwell rests; it can never answer the card.
    var showing:Bool { panel != nil }

    func dismiss() { finish(false) }
    private func finish(_ accepted:Bool) {
        let answer = pending
        pending = nil
        id = nil
        expiry?.cancel()
        expiry = nil
        panel?.orderOut(nil)
        panel = nil
        answer?.resume(returning:accepted)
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
                window.contentView = NSHostingView(rootView:AgentReviewCard(title:title,detail:detail) { [weak self] accepted in
                    guard self?.id == request else { return }
                    self?.finish(accepted && ContinuousClock.now < deadline)
                })
                panel = window
                window.center()
                window.orderFrontRegardless()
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

private struct AgentReviewCard:View {
    let title:String
    let detail:String
    let answer:(Bool)->Void
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.title2.weight(.semibold))
            ScrollView { Text(verbatim:detail).frame(maxWidth:.infinity,alignment:.leading) }
            HStack {
                Spacer()
                Button("Cancel") { answer(false) }.frame(minHeight:44)
                Button("Continue") { answer(true) }.buttonStyle(.borderedProminent).frame(minHeight:44)
            }
        }.padding(24)
    }
}
