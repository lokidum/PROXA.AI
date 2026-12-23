import CoreGraphics
import Foundation

/// A review card waits 30 seconds from when it shows (core/ReviewCardKeys.swift), but a screen reading may only be
/// acted on for 8 seconds. When the person approves after that, Proxa never acts on the old reading and never refuses
/// outright for that reason alone: it reads the screen again through the same reader and gates as a new step, and goes
/// on only when the approved target is the same thing and the card would say exactly the same. The pre-dispatch
/// recheck is unchanged and still runs last, on the fresh reading. Pure: the app supplies every fact and the time.
///
/// Nothing here can approve anything. The approval is still only the person's key press, click, switch or the
/// existing spoken confirm phrase on the card; this only decides whether that approval still points at the same thing.
enum ReRead {
    static let changedLine = "The screen changed while the card was open. Nothing was done. Ask again."
    static let tooLateLine = "This kind of step has to be answered within 8 seconds, because Proxa cannot safely check it again. Nothing was done. Ask again."
    static let outOfTimeLine = "The task ran out of time while the card was open. Nothing was done. Ask again."
    /// Said before a renewed card for a step that matters on its own (send, delete and the like).
    static let renewLead = "The screen was read again. Please check and answer again."
    /// A renewed card that was also answered too late. At most one renewal.
    static let againLine = "The card was answered too late again. Nothing was done. Ask again."
    /// A late answer for a control whose name is hidden (an icon only, or a name with digits, a slash or an at sign):
    /// nothing changed that Proxa knows of, but it cannot tell this control from another.
    static let uncheckableLine = "Proxa cannot check this control again safely. Nothing was done. Ask again and answer within 8 seconds."

    /// No card was shown: what the step is could not be said aloud with time left to answer (core/CardSpeech.swift).
    static let noTimeLine = "Proxa cannot say what this step is and leave you time to answer safely. Nothing was done. Make the control easy to see and ask again, or use the pointer yourself."

    /// No card was shown: the card itself would show no name for a control whose step matters.
    static let noNameLine = "Proxa cannot read the name of that control, so it will not ask you to approve this step. Nothing was done. Choose a control with a name, or use the pointer yourself."

    /// How long a screen reading may be acted on. The same 8 seconds as `AgentPermit` and `RiskTier.assess`.
    static let freshLimit: Duration = .seconds(8)
    /// An approval this close to the limit is treated as late, so the recheck after it cannot outrun the 8 seconds.
    static let staleMargin: Duration = .milliseconds(1500)
    /// The least time a whole task must have left for a re-read and the step itself to be worth starting.
    static let actMargin: Duration = .seconds(2)
    /// How far a frame may move or grow between the two readings and still be the same control.
    static let frameTolerance: CGFloat = 2

    /// One of the lines above, for a caller that otherwise says only the generic refusal. Nil for anything else.
    static func told(_ refusal: String?) -> String? {
        guard let refusal, [changedLine, tooLateLine, outOfTimeLine, againLine, uncheckableLine, noTimeLine, noNameLine].contains(refusal) else { return nil }
        return refusal
    }

    // MARK: Which steps may be read again

    enum Why: String, Equatable {
        /// A control found in a picture has no element to find again, and a picture can be stale or forged.
        case vision
        /// A web control: the page can reflow, and a press needs a fresh page stamp and privacy verdict.
        case web
        /// A pointer step (double click, right click, hover, drag, object moves, a held context menu): its proof is
        /// geometry read from the first reading and compared against that reading.
        case pointer
        /// A bundled pack's recipe press on its own web page: its page rules are judged on the first page.
        case webRecipe
        /// A step that never shows a card.
        case notReviewed
    }

    enum Kind: Equatable { case reread, refuse(Why) }

    static let rereadable: Set<AgentStep.Op> = [.open, .switchTo, .hide, .quit, .menu, .closeWindow,
                                                .type, .select, .clear, .press, .choose, .key,
                                                .openURL, .openFile, .revealInFinder, .openResult, .searchWeb, .findInApp,
                                                .undo, .lookupManual]
    static let pointerOps: Set<AgentStep.Op> = [.doublePress, .secondaryPress, .hover, .drag, .selectObject,
                                               .nudge, .moveObject, .resizeObject]

    /// `target` is the source of the step's target element, nil for a step with none. `pointer` is true when the
    /// step was prepared by the pointer rules (a held context menu's choose included).
    static func kind(_ op: AgentStep.Op, target: ScreenSnapshot.Source?, pointer: Bool, webRecipe: Bool) -> Kind {
        if webRecipe { return .refuse(.webRecipe) }
        if pointer || pointerOps.contains(op) { return .refuse(.pointer) }
        if target == .vision { return .refuse(.vision) }
        if target == .web { return .refuse(.web) }
        return rereadable.contains(op) ? .reread : .refuse(.notReviewed)
    }

    // MARK: Does the step matter on its own

    /// Words that make a step matter whatever card it came from. Matched as whole words, ignoring case.
    static let riskyWords = ["send", "post", "publish", "share", "submit", "pay", "buy", "delete", "remove", "erase",
                             "install", "sign", "grant", "allow", "log out", "logout", "purchase", "order", "transfer"]

    static func risky(_ text: String) -> Bool {
        let lower = text.lowercased()
        return riskyWords.contains { word in
            lower.range(of: "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b", options: .regularExpression) != nil
        }
    }

    /// True when the step is consequential by its own proof, not only because a plan, routine or recipe always shows
    /// a card. Such a step is never acted on after a late approval: it gets one fresh card instead. `ownTier` is the
    /// tier from the step's own assessment, before any source rule raised it. `flagged` is a proof's own verdict
    /// (a wide press or field marked consequential). `labels` are the target's name, the menu path, the chosen item
    /// and, for typing, the names of the window's buttons (a form with a Send button).
    static func ownConsequential(_ op: AgentStep.Op, ownTier: RiskTier, flagged: Bool, labels: [String]) -> Bool {
        if [.quit, .closeWindow, .key].contains(op) { return true }
        if ownTier >= .consequential || flagged { return true }
        return labels.contains { risky($0) || RiskTier.label($0) >= .consequential }
    }

    // MARK: Is the approval late, and why

    enum Late: Equatable { case none, stale, outOfTime }

    /// `until` is the whole task's own end (a plan, routine or recipe), nil for a single step.
    static func late(now: ContinuousClock.Instant, takenAt: ContinuousClock.Instant,
                     until: ContinuousClock.Instant?) -> Late {
        if let until, now >= until || until - now < actMargin { return .outOfTime }
        return now - takenAt >= freshLimit - staleMargin ? .stale : .none
    }

    /// What an approval may do next. `rereads` is true for a card Proxa read aloud about a step that can be read again
    /// (`refreshable`): it may be answered until the card itself closes, because the person could not answer before
    /// they had heard it. `looked` is true once Proxa has looked behind the open card. Such an approval is never acted
    /// on from the old reading: the screen is read once more, and the whole window, the target and the card's words
    /// must be the same (`Mode.act`), then the usual recheck runs.
    ///
    /// `own` is true for a step that matters on its own (`ownConsequential`): Send, Delete, Quit and the like.
    /// The look cannot compare what the window's fields hold as a card shows it, so such an answer counts only while
    /// the last look is fresh. Later, it is stale and the step gets one fresh card. `looked` is when that look was.
    enum Next: Equatable { case act, readAgain, stale, outOfTime }
    static func next(now: ContinuousClock.Instant, takenAt: ContinuousClock.Instant, rereads: Bool, looked: ContinuousClock.Instant?, own: Bool,
                     until: ContinuousClock.Instant?) -> Next {
        switch late(now: now, takenAt: own ? looked ?? takenAt : takenAt, until: until) {
        case .outOfTime: return .outOfTime
        case .stale: return rereads && !own ? .readAgain : .stale
        case .none: return looked != nil ? .readAgain : .act
        }
    }
    /// Seconds an answer counts after the look behind a card, for the last card of a step that matters.
    static var answerSeconds: Double { answerTime(now: .now, takenAt: .now) }
    /// Seconds left to answer a card about a reading taken at `takenAt`.
    static func answerTime(now: ContinuousClock.Instant, takenAt: ContinuousClock.Instant) -> Double {
        let left = freshLimit - staleMargin - (now - takenAt)
        return max(0, Double(left.components.seconds) + Double(left.components.attoseconds) / 1e18)
    }
    /// Whether a step can be read again while its card waits. A masked name or a row cell can never be shown to be
    /// the same one, so such a card says only what it is and its keys (`CardSpeech.quick`).
    static func refreshable(_ kind: Kind, before: ScreenSnapshot, target: Int?, inCollection: Bool?) -> Bool {
        guard kind == .reread else { return false }
        guard let target else { return true }
        guard before.elements.indices.contains(target), inCollection == false, !inRow(before, target: target) else { return false }
        let item = before.elements[target]
        return !item.label.isEmpty || (item.role == .field && item.focused)
    }

    // MARK: Is it the same thing

    struct Front: Equatable {
        let bundle: String
        let pid: Int32
    }

    /// The facts of the fresh reading. `snapshot` is nil when the reader refused or gave nothing (a private window,
    /// a protected app, a sheet, a timeout). `identity` is the reader's own element identity compared, nil where it
    /// has none.
    struct Fresh {
        let snapshot: ScreenSnapshot?
        let front: Front?
        let privateWindow: Bool
        let secureInput: Bool
        let identity: Bool?
        let inBudget: Bool
        /// True when the target sits in a table, outline, list or collection row, whose cell views can be recycled
        /// for other rows (Accessibility identity cannot tell them apart). Nil when that could not be read.
        var inCollection: Bool? = false
        /// True when the app reported a change while the card was open or since (`SnapshotWatch`).
        var watchDirty = false
    }

    /// `.act` goes on with the step without a new card, so it needs the whole window to be as approved. `.renew`
    /// only finds the step's target again for a fresh card, which the person checks and answers again.
    enum Mode: Equatable { case act, renew }

    enum Verdict: Equatable {
        /// The same window and, when there is one, the same target at this index of the fresh reading.
        case same(target: Int?)
        case changed
        /// The target's name is masked, so it can never be found again safely, whatever the screen shows.
        case uncheckable
    }

    static func decide(before: ScreenSnapshot, target: Int?, fresh: Fresh, mode: Mode = .act) -> Verdict {
        // A masked name (empty here) cannot tell two controls apart. The one focused field is the only exception,
        // and it is still checked below.
        if let target, before.elements.indices.contains(target) {
            let old = before.elements[target]
            if old.label.isEmpty && !(old.role == .field && old.focused) { return .uncheckable }
        }
        if mode == .act {
            // Acting without a new card: nothing in the window may differ, the app must not have reported a change,
            // the reader must give the element's identity, and a row cell (which may be recycled) never qualifies.
            guard !fresh.watchDirty, fresh.inCollection == false, target == nil || fresh.identity == true,
                  let after = fresh.snapshot, sameWindow(before.elements, after.elements) else { return .changed }
        }
        guard fresh.inBudget, !fresh.privateWindow, !fresh.secureInput, let after = fresh.snapshot,
              !after.partial, !before.partial, after.takenAt >= before.takenAt,
              fresh.front == Front(bundle: before.bundle, pid: before.pid),
              after.bundle == before.bundle, after.pid == before.pid,
              after.window.id == before.window.id, near(after.window.bounds, before.window.bounds),
              after.host == before.host, after.windowOnly == before.windowOnly, fresh.identity != false
        else { return .changed }
        guard let target else { return .same(target: nil) }
        guard before.elements.indices.contains(target) else { return .changed }
        let old = before.elements[target]
        guard let index = after.elements.firstIndex(where: { $0.source == old.source && $0.path == old.path }) else { return .changed }
        let new = after.elements[index]
        guard new.role == old.role, new.label == old.label, new.labelRisk == old.labelRisk,
              new.focused == old.focused, new.enabled, old.enabled,
              near(new.frame, old.frame), onScreen(new.frame, in: after.window.bounds) || new.source == .menu
        else { return .changed }
        // An empty masked label cannot tell two controls apart. The one focused field is the only exception.
        let focused = after.elements.filter(\.focused).count == 1 && before.elements.filter(\.focused).count == 1
        guard !old.label.isEmpty || (old.role == .field && old.focused && focused) else { return .changed }
        // A control with the same name that appeared (or went) makes the name ambiguous where it was not.
        func twins(_ items: [ScreenSnapshot.Element]) -> Int {
            items.filter { $0.role == old.role && $0.label == old.label && $0.source == old.source }.count
        }
        guard twins(after.elements) == twins(before.elements) else { return .changed }
        return .same(target: index)
    }

    /// Every element of the window, in order: the same source, path, role, label, label risk, enabled and focus,
    /// and a frame within the tolerance.
    static func sameWindow(_ a: [ScreenSnapshot.Element], _ b: [ScreenSnapshot.Element]) -> Bool {
        guard a.count == b.count else { return false }
        for (x, y) in zip(a, b) {
            guard x.source == y.source, x.path == y.path, x.role == y.role, x.label == y.label, x.labelRisk == y.labelRisk,
                  x.enabled == y.enabled, x.focused == y.focused, near(x.frame, y.frame) else { return false }
        }
        return true
    }

    /// True when the target is a row or item, or sits inside one in the reading.
    static func inRow(_ snapshot: ScreenSnapshot, target: Int) -> Bool {
        guard snapshot.elements.indices.contains(target) else { return true }
        let item = snapshot.elements[target]
        if item.role == .row || item.role == .item { return true }
        return snapshot.elements.contains { other in
            (other.role == .row || other.role == .item) && other.source == item.source &&
                other.path.count < item.path.count && item.path.starts(with: other.path)
        }
    }

    /// The card's words, and for a field step the field's contents and selection, must be exactly what was approved.
    static func samePayload(before: String, after: String?, fieldBefore: String?, fieldAfter: String?) -> Bool {
        guard let after, !before.isEmpty, before == after, fieldBefore == fieldAfter else { return false }
        return true
    }

    /// The approved step, pointed at the fresh reading: the same op and words, the target at its new index.
    static func retarget(_ step: AgentStep, to fresh: ScreenSnapshot, target: Int?) -> AgentStep? {
        guard step.destination == nil, (step.target == nil) == (target == nil),
              let data = try? JSONEncoder().encode(step),
              var tuple = try? JSONSerialization.jsonObject(with: data) as? [Any], tuple.count >= 2 else { return nil }
        tuple[0] = fresh.generation.uuidString
        if let target {
            guard tuple.count >= 3 else { return nil }
            tuple[2] = target
        }
        guard let wire = try? JSONSerialization.data(withJSONObject: tuple),
              let moved = try? AgentStep.decode(wire), moved.op == step.op, moved.target == target,
              moved.arguments.count == step.arguments.count else { return nil }
        return moved
    }

    static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= frameTolerance && abs(a.minY - b.minY) <= frameTolerance &&
            abs(a.width - b.width) <= frameTolerance && abs(a.height - b.height) <= frameTolerance
    }

    static func onScreen(_ frame: CGRect, in window: CGRect) -> Bool {
        frame.width > 0 && frame.height > 0 && window.contains(CGPoint(x: frame.midX, y: frame.midY))
    }
}
