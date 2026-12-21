import Foundation

extension AgentStep.Op {
    /// Steps that only read. They change nothing, so they never show a card, and
    /// what they read is data: it is cleaned and capped before anyone hears it
    /// and it is never parsed as an instruction (`AgentReach.shown`).
    var readsOnly: Bool {
        switch self {
        case .describeScreen, .read, .readSelection, .findOnPage: return true
        default: return false
        }
    }

    /// Steps that stay behind `proxa.agent.act.wide`. Off, the executor refuses them as it always did.
    var needsWide: Bool {
        switch self {
        case .zoom, .choose, .openURL: return true
        default: return false
        }
    }
}

/// Decisions for the wider reach of the plan loop: scrolling by a line or a
/// page, zoom through the app's own menu, choosing inside a pop-up, reading,
/// and opening a link. Values only. Nothing here acts, reads the screen or
/// decodes model output into authority. Every action it describes is
/// performed by an existing guarded native path.
enum AgentReach {
    // MARK: Fixed wording (local, never model or screen text)

    static let noZoomItem = "This app has no menu item for that zoom"
    static let choiceNotFound = "I opened the pop-up menu but could not find that one item, so I closed it"
    static let linkSent = "I sent the link to the browser. I can’t check the page itself"
    static let readWithheld = "I read it but won’t repeat it"
    static let nothingToRead = "I can’t read a value there"

    // MARK: Scrolling

    /// One line in points, and a page as this share of the scroll area's visible height or width.
    static let linePoints = 40.0
    static let pageShare = 0.9

    /// The distance an amount means, or nil when it cannot be worked out.
    static func scrollPoints(_ amount: AgentStep.Argument, viewport: Double?) -> Double? {
        switch amount {
        case .number(let points): return (1...4096).contains(points) ? Double(points) : nil
        case .word("line"): return linePoints
        case .word("page"):
            guard let viewport, viewport.isFinite, viewport >= linePoints else { return nil }
            return (viewport * pageShare).rounded()
        default: return nil
        }
    }

    /// The new scroll bar position (0 to 1), or nil when the step would not move it or cannot be measured.
    /// `value` is the bar's own position, `extent` the scrollable distance in points and `viewport` the
    /// visible size along the scroll axis. A position that cannot be read is never guessed.
    static func scrollDestination(_ direction: String, _ amount: AgentStep.Argument, value: Double,
                                  extent: Double?, viewport: Double? = nil) -> Double? {
        guard (0...1).contains(value), ["up", "down", "left", "right"].contains(direction) else { return nil }
        let target: Double
        switch amount {
        case .word("top") where direction == "up": target = 0
        case .word("bottom") where direction == "down": target = 1
        default:
            guard let points = scrollPoints(amount, viewport: viewport),
                  let extent, extent.isFinite, extent > 0 else { return nil }
            let sign = direction == "up" || direction == "left" ? -1.0 : 1.0
            target = min(1, max(0, value + sign * points / extent))
        }
        return target == value ? nil : target
    }

    /// The scroll area a step without a control id means: the one focused scroll area, otherwise the one
    /// native scroll area on screen. Two or none means no answer, so nothing is guessed. That is the rule for every
    /// scroll phrase and planned step that existed before the edge aliases.
    ///
    /// `edge` is true only for the edge aliases ("go to the top", "bottom of the page" and the rest, see
    /// `DefaultCommand.edgeAliases`). They add one rule first: the scroll area under the real pointer wins when
    /// exactly one smallest area holds it. Otherwise the same rule as above applies, and two areas with no focus
    /// stay unanswered, so the caller says `ScrollEnd.askWhich`.
    static func scrollArea(in snapshot: ScreenSnapshot, edge: Bool = false, pointer: CGPoint? = nil) -> Int? {
        let areas = snapshot.elements.indices.filter {
            let item = snapshot.elements[$0]
            return item.role == .scrollArea && item.enabled && item.source == .ax
        }
        if edge, areas.count > 1, let pointer {
            let frames = areas.map { snapshot.elements[$0].frame }
            if case .one(let pick) = ScrollEnd.choose(frames, pointer: pointer), frames[pick].contains(pointer) {
                return areas[pick]
            }
        }
        let focused = areas.filter { snapshot.elements[$0].focused }
        if focused.count == 1 { return focused[0] }
        return areas.count == 1 ? areas[0] : nil
    }

    /// A scroll step with its control id filled in, or nil. A step that already has one is returned as it is.
    static func bindScroll(_ step: AgentStep, in snapshot: ScreenSnapshot, edge: Bool = false,
                           pointer: CGPoint? = nil) -> AgentStep? {
        guard step.op == .scroll else { return nil }
        if step.target != nil { return step }
        guard step.arguments.count == 2, step.generation == snapshot.generation,
              let index = scrollArea(in: snapshot, edge: edge, pointer: pointer) else { return nil }
        var tuple: [Any] = [step.generation.uuidString, step.op.rawValue, index]
        for argument in step.arguments {
            switch argument {
            case .word(let value), .text(let value): tuple.append(value)
            case .number(let value), .element(let value): tuple.append(value)
            case .list(let values): tuple.append(values)
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: tuple) else { return nil }
        return try? AgentStep.decode(data)
    }

    // MARK: Zoom

    static func zoomIntent(_ word: String) -> String? {
        ["in": "zoom in", "out": "zoom out", "actual": "actual size", "fit": "zoom to fit"][word]
    }

    static func zoomTitle(_ word: String) -> String? {
        ["in": "Zoom In", "out": "Zoom Out", "actual": "Actual Size", "fit": "Zoom to Fit"][word]
    }

    /// A live menu item may stand for this zoom only when its title is exactly the standard one.
    static func zoomTitleOK(_ word: String, live title: String) -> Bool {
        zoomTitle(word).map { $0 == title } ?? false
    }

    /// The menu paths a zoom word may mean, in order: the app pack's own path for that intent, then the
    /// standard item in the View menu. Never any other path.
    static func zoomPaths(_ word: String, pack: AppPack?) -> [[String]] {
        guard let intent = zoomIntent(word), let title = zoomTitle(word) else { return [] }
        var paths = [[String]]()
        // The pack's own path counts only when its last title is the zoom item's own name.
        if let pack, pack.isValid, let own = pack.menus[intent], AgentWide.menuTitlesValid(own),
           own.last == title { paths.append(own) }
        let standard = ["View", title]
        if !paths.contains(standard) { paths.append(standard) }
        return paths
    }

    /// The pack's shortcut for this zoom, only when the shortcut path would accept it
    /// (`AgentWide.shortcut`): canonical, not risky and listed under exactly one intent.
    static func zoomShortcut(_ word: String, pack: AppPack?) -> String? {
        guard let intent = zoomIntent(word), let pack, pack.isValid, let listed = pack.shortcuts[intent],
              let spelled = Shortcut.canonical(listed),
              let choice = AgentWide.shortcut(spelled, pack: pack), choice.intent == intent else { return nil }
        return choice.canonical
    }

    enum ZoomRoute: Equatable, Sendable {
        case menu([String])
        case shortcut(String)
    }

    /// The app's own View menu item first, then a pack shortcut, then nothing. `menuExists` is the native
    /// answer for one exact, enabled, unique leaf path. With neither, the step is refused.
    static func zoomRoute(_ word: String, pack: AppPack?, menuExists: ([String]) -> Bool) -> ZoomRoute? {
        for path in zoomPaths(word, pack: pack) where menuExists(path) { return .menu(path) }
        if let shortcut = zoomShortcut(word, pack: pack) { return .shortcut(shortcut) }
        return nil
    }

    // MARK: Choosing in a pop-up

    /// One entry of an opened pop-up list, as native read it.
    struct PopupItem: Equatable, Sendable {
        var title: String
        var enabled = true
        var hidden = false
        var submenu = false
        var separator = false
    }

    /// Item titles may hold digits (a size, a zoom level) but never an address, a long number or a secret.
    static func itemTitleValid(_ title: String) -> Bool {
        guard !title.isEmpty, title.utf8.count <= 96, AgentPlan.clean(title, limit: 96) == title else { return false }
        return AgentWide.writable(title) && !AgentWide.sensitive(title)
    }

    /// The pop-up and the wanted item, before the card. Refuses when the control is not a native pop-up
    /// button the press rules accept, when its current choice cannot be read, or when it already shows
    /// the wanted item (nothing could change, so nothing could be verified).
    static func choose(_ control: AgentWide.Control, wanted: String, current: String?) -> AgentWide.Decision {
        guard control.role == "AXPopUpButton", itemTitleValid(wanted), let current, !current.isEmpty,
              current != wanted else { return .refuse }
        guard case .review(let consequential) = AgentWide.press(control) else { return .refuse }
        return .review(consequential: consequential || AgentWide.consequentialWording(wanted))
    }

    /// The one item to press once the list is open: an exact title, enabled, visible, not a separator and
    /// not a submenu, matching exactly one entry. The same wording and sensitive checks run on the live title.
    static func pickItem(_ wanted: String, in items: [PopupItem]) -> Int? {
        guard itemTitleValid(wanted) else { return nil }
        let matches = items.indices.filter { items[$0].title == wanted }
        guard matches.count == 1, let index = matches.first else { return nil }
        let item = items[index]
        guard item.enabled, !item.hidden, !item.submenu, !item.separator else { return nil }
        return index
    }

    /// The pop-up's own value changed from what it showed to the item that was asked for.
    static func chosen(before: String?, after: String?, wanted: String) -> Bool {
        guard let before, let after else { return false }
        return after == wanted && before != after
    }

    static func chooseDetail(app: String, popup: String, item: String, current: String,
                             consequential: Bool) -> String? {
        guard let owner = AgentPlan.clean(app, limit: 40), let name = AgentPlan.clean(popup, limit: 60),
              name == popup, itemTitleValid(item), let now = AgentPlan.clean(current, limit: 60),
              AgentWide.writable(now) else { return nil }
        var text = "Choose “\(item)” in the pop-up menu “\(name)” in \(owner). It shows “\(now)” now."
        text += consequential ? " This may send, delete or change something that cannot be undone."
                              : " I will check that the pop-up shows your choice."
        return text.count <= 600 && !AgentPlan.impersonates(text) ? text : nil
    }

    // MARK: Opening a link

    /// A link that the existing step decoder accepted, split for the card. Nil for anything else.
    static func link(_ raw: String) -> (scheme: String, host: String)? {
        // The host is read from the text as written. URLComponents would turn a coded name into other letters.
        let lower = raw.lowercased()
        for scheme in ["https", "http"] where lower.hasPrefix(scheme + "://") {
            let rest = lower.dropFirst(scheme.count + 3)
            let host = String(rest.prefix { !"/?#:".contains($0) })
            guard !host.isEmpty, host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 })
            else { return nil }
            return (scheme, host)
        }
        return nil
    }

    /// Every word of the address (without the scheme or www) must be in the spoken goal, the same rule
    /// typed text follows. Anything else is not the person's own address.
    static func linkSpoken(_ raw: String, spoken: Set<String>) -> Bool {
        let skipped: Set<String> = ["https", "http", "www"]
        let parts = raw.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let needed = parts.filter { !skipped.contains($0) }
        return !needed.isEmpty && needed.allSatisfy(spoken.contains)
    }

    /// The card for a link. The host comes first, every time, and the card says where the address came from.
    static func linkDetail(browser: String, url: String, grounded: Bool) -> String? {
        guard let found = link(url), let name = AgentPlan.clean(browser, limit: 40) else { return nil }
        var text = "Open the site \(found.host) in \(name)."
        text += grounded ? " You said this address in your request."
                         : " You did not say this address. The planner took it from the screen or chose it, so check the site name."
        if found.scheme == "http" { text += " This address is not encrypted." }
        if found.host.contains("xn--") { text += " Its name uses a coded form of other letters, so check it carefully." }
        let shown = url.count > 160 ? String(url.prefix(160)) + "…" : url
        text += " Full address: " + shown
        return text.count <= 600 && !AgentPlan.impersonates(text) ? text : nil
    }

    // MARK: Reading

    static let readLimit = 240
    static let shownLimit = 400

    /// Read text, made safe to say: one line, capped, and withheld whole when it holds an address, a long
    /// number, a secret word, an approval, a forged prompt section or a blocked (payment, password) wording.
    /// The same rules guard what Proxa types (`AgentWide.writable`) and what it announces (`AgentPlan.clean`).
    static func safeText(_ raw: String) -> String? {
        let flat = AgentPlan.flatten(String(raw.prefix(readLimit * 2)))
        let squeezed = flat.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !squeezed.isEmpty else { return nil }
        let cut = squeezed.count > readLimit ? String(squeezed.prefix(readLimit)) + "…" : squeezed
        guard AgentWide.writable(cut), !AgentPrompt.forges(cut), !AgentPlan.impersonates(cut) else { return nil }
        return AgentPlan.clean(cut, limit: readLimit + 1)
    }

    /// What a read step says for one control. A secure field is never read.
    static func valueLine(label: String, role: ScreenSnapshot.Role, raw: String?, secure: Bool) -> String {
        let name = label.isEmpty ? "That control" : label
        guard !secure, let raw else { return nothingToRead }
        var value = raw
        if [.checkbox, .radio, .tab].contains(role), ["0", "1"].contains(raw) {
            value = raw == "1" ? "on" : "off"
        }
        guard let text = safeText(value) else { return nothingToRead }
        return name + ": " + text
    }

    /// The selected text of the one focused native field.
    static func selectionLine(raw: String?, secure: Bool) -> String {
        guard !secure, let raw else { return nothingToRead }
        if raw.allSatisfy(\.isWhitespace) { return "Nothing is selected" }
        guard let text = safeText(raw) else { return nothingToRead }
        return "Selected: " + text
    }

    private static func names(_ labels: [String], limit: Int) -> String {
        var seen = Set<String>()
        var kept = [String]()
        for label in labels where !label.isEmpty && seen.insert(label).inserted {
            kept.append(String(label.prefix(30)))
        }
        let shown = kept.prefix(limit).joined(separator: ", ")
        return kept.count > limit ? shown + " and \(kept.count - limit) more" : shown
    }

    /// The window title (masked like a label, from native) and a capped count and list of the visible
    /// control names. Labels in a snapshot are already masked. Nothing here reads a field's contents.
    static func describe(_ snapshot: ScreenSnapshot, title: String?) -> String {
        var parts = [String]()
        if snapshot.partial { parts.append("I can see part of this window.") }
        if let title, !title.isEmpty, ScreenSnapshot.mask(title) == title { parts.append("Window: " + title + ".") }
        let controls = snapshot.elements.filter { $0.enabled && $0.source != .menu }
        let named = controls.map(\.label).filter { !$0.isEmpty }
        if controls.isEmpty {
            parts.append("I couldn’t identify any enabled controls.")
        } else {
            let count = controls.count == 1 ? "1 control" : "\(controls.count) controls"
            let list = names(named, limit: 8)
            parts.append(list.isEmpty ? "I can see \(count)." : "I can see \(count): " + list + ".")
        }
        let menus = names(snapshot.elements.filter { $0.source == .menu }.map(\.label), limit: 6)
        if !menus.isEmpty { parts.append("Menus: " + menus + ".") }
        return parts.joined(separator: " ")
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_AU")).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Looks for text in the control and menu names of this snapshot. It does not drive the app's own
    /// Find: it reports which visible names match, and says plainly when the view is only part of the window.
    static func find(_ text: String, in snapshot: ScreenSnapshot) -> String {
        let needle = fold(text)
        let asked = AgentPlan.clean(text, limit: 40) ?? "that"
        guard !needle.isEmpty else { return "There is nothing to look for." }
        let hits = snapshot.elements.map(\.label).filter { !$0.isEmpty && fold($0).contains(needle) }
        let tail = snapshot.partial ? " I can see part of this window only." : ""
        guard !hits.isEmpty else { return "No control or menu name on screen matches " + asked + "." + tail }
        let count = hits.count == 1 ? "1 name matches" : "\(hits.count) names match"
        return count + " " + asked + ": " + names(hits, limit: 6) + "." + tail
    }

    /// What the person sees and what the next prompt records for a read-only result. It is data from the
    /// screen or a document: flattened, capped, and replaced by fixed wording when it could pass for an
    /// approval or a prompt section. It is never parsed as a step.
    static func shown(_ text: String) -> String {
        let flat = AgentPlan.flatten(text)
        guard !AgentPrompt.forges(flat), let clean = AgentPlan.clean(flat, limit: shownLimit) else { return readWithheld }
        return clean
    }
}
