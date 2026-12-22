import Foundation

/// "Proxa, show numbers" for the front window of any app Proxa may read, and "Proxa, click 14" for the control
/// that number named. Every decision lives here as values: which controls are numbered, in which order, where
/// each badge goes, what a spoken number means, when the numbers end, and whether a press may go ahead. The
/// native code draws the badges and sends the press through the existing guarded executor. Nothing here reads
/// a screen, presses anything or decodes model output.
enum NumberOverlay {
    static let pageSize = 99
    /// Seconds without a page turn, a spoken number or a new overlay before the numbers end.
    static let idleLimit: TimeInterval = 30
    /// A control that moved or resized by more than this since the numbers were shown is out of date.
    static let moveTolerance: CGFloat = 1.5
    /// The roles a number may name. A field is excluded: pressing does not type, and a secure field never qualifies.
    static let roles: Set<ScreenSnapshot.Role> = [.button, .menuButton, .checkbox, .radio, .tab, .popup, .link]

    // MARK: Wording

    static let outOfDate = "That number is out of date. Say show numbers again."
    static let notShowing = "Numbers are not showing. Say show numbers first."
    static let nothingToNumber = "I can’t find any controls to number in this window."
    static let hidden = "Numbers hidden"
    static let firstPage = "Those are the first numbers."
    static let lastPage = "Those are the final numbers."
    static let webKey = "proxa.numbers.web"
    /// Names the switch by its real title in Settings.
    static var webSwitchOff: String {
        "Pressing web page controls by number needs “" + DefaultCommand.switchTitle(webKey) + "” in Settings, Experimental."
    }
    /// Said when the badges go away by themselves (quiet for 30 seconds, a scroll, a layout or window change). Never
    /// when the person chose a number, said hide numbers or pressed Stop, which each say their own thing.
    static let endedLine = "Numbers hidden"

    /// Whether to announce `endedLine` when the numbers end. `showing` is true when badges were on screen. `told` is
    /// true when the caller says its own line about it.
    static func announcesEnd(_ reason: Change, showing: Bool, told: Bool) -> Bool {
        guard showing, !told else { return false }
        switch reason {
        case .pressed, .stop: return false
        case .window, .app, .focus, .scroll: return true
        }
    }

    /// "Larger number badges" in Settings: how much bigger than the smallest size the badges are drawn. macOS has no
    /// system text size the app can read for this (the body font stays 13 points), so the person chooses here.
    /// Stored on this Mac only.
    enum BadgeSize: String, CaseIterable, Sendable {
        case standard = "1x", larger = "1.5x", largest = "2x"
        static let key = "proxa.numbers.badgeSize"
        var scale: CGFloat {
            switch self {
            case .standard: return 1
            case .larger: return 1.5
            case .largest: return 2
            }
        }
        /// The stored value, or the standard size for anything unknown.
        static func stored(_ raw: String?) -> BadgeSize { raw.flatMap(BadgeSize.init(rawValue:)) ?? .standard }
    }
    static let couldNotRead = "I couldn’t verify this window"

    static func noSuchNumber(_ number: Int, count: Int) -> String {
        count == 1 ? "There is no number " + String(number) + ". There is only number 1."
                   : "There is no number " + String(number) + ". Numbers go from 1 to " + String(count) + "."
    }

    /// The announcement when numbers appear. Counts only, never a label. `unnumbered` controls found no room for
    /// a badge on any page, and the person is told so rather than left to wonder.
    static func announcement(count: Int, page: Int, pages: Int, partial: Bool, unnumbered: Int = 0) -> String {
        var text = count == 1 ? "1 number showing." : String(count) + " numbers showing."
        if pages > 1 { text += " Page " + String(page + 1) + " of " + String(pages) + ". Say next numbers for more." }
        if unnumbered > 0 {
            text += " " + String(unnumbered) + (unnumbered == 1 ? " control has" : " controls have") + " no badge."
        }
        if partial { text += " I could see only part of this window." }
        return text + " Say click and a number."
    }

    // MARK: Where numbers are refused

    enum Refusal: Equatable, Sendable { case protectedApp, neverRead, safari }

    /// Nothing is read, drawn or pressed in these apps. The sentences are the ones the fixed commands already say.
    /// `safari` is `proxa.browser.safari` (core/SafariWeb.swift). Off, Safari is refused exactly as before.
    static func refusal(bundle: String, safari: Bool = false) -> Refusal? {
        let key = bundle.lowercased()
        if key == "com.apple.safari", !safari { return .safari }
        if DirectControl.isProtected(bundle) || AgentWide.refusedApp(bundle) { return .protectedApp }
        if ScreenPrivacy.listed(bundle) { return .neverRead }
        return nil
    }

    static func sentence(_ refusal: Refusal) -> String {
        refusal == .safari ? DefaultCommand.safariRefusal : DefaultCommand.privateApp
    }

    // MARK: Choosing what gets a number

    /// A control that may carry a number, as it was in the snapshot that was read.
    struct Item: Equatable, Sendable {
        /// Index into `ScreenSnapshot.elements` of the snapshot it came from.
        let index: Int
        let role: ScreenSnapshot.Role
        let label: String
        let frame: CGRect
        let source: ScreenSnapshot.Source
        let path: [Int]
        let labelRisk: RiskTier
    }

    private static func clipped(_ frame: CGRect, to bounds: CGRect) -> CGRect? {
        let visible = frame.intersection(bounds)
        guard !visible.isNull, !visible.isInfinite, visible.width >= 3, visible.height >= 3 else { return nil }
        return visible
    }

    /// Enabled, visible, pressable controls of the window, in reading order. `occluders` are frames drawn over
    /// the window (Proxa's own panels, other windows in front), in the snapshot's coordinates. A control whose
    /// centre or whole visible area is under one is left out, because a press lands on the centre.
    static func select(_ snapshot: ScreenSnapshot, occluders: [CGRect] = []) -> [Item] {
        guard !snapshot.windowOnly else { return [] }
        var found = [Item]()
        for (index, element) in snapshot.elements.enumerated() {
            guard element.enabled, roles.contains(element.role), element.source != .menu, element.source != .vision,
                  element.labelRisk != .blocked, !AgentWide.sensitive(element.label),
                  let visible = clipped(element.frame, to: snapshot.window.bounds) else { continue }
            let centre = CGPoint(x: visible.midX, y: visible.midY)
            if occluders.contains(where: { $0.contains(centre) || $0.contains(visible) }) { continue }
            found.append(Item(index: index, role: element.role, label: element.label, frame: element.frame,
                              source: element.source, path: element.path, labelRisk: element.labelRisk))
        }
        return reading(uncovered(found, in: snapshot.window.bounds))
    }

    /// A control drawn later in the tree (a longer path, or a later sibling) whose frame holds the whole visible
    /// area of an earlier one covers it. A control inside its own ancestor is never a cover.
    static func uncovered(_ items: [Item], in bounds: CGRect) -> [Item] {
        items.filter { item in
            guard let mine = clipped(item.frame, to: bounds) else { return false }
            return !items.contains { other in
                guard other.index != item.index, other.source == item.source,
                      !other.path.starts(with: item.path), !item.path.starts(with: other.path),
                      item.path.lexicographicallyPrecedes(other.path) else { return false }
                return other.frame.contains(mine)
            }
        }
    }

    /// Top to bottom, left to right. Controls whose middles sit within half the shorter height of the first
    /// control in a row belong to that row. Ties fall to the path, so the order never depends on the input order.
    static func reading(_ items: [Item]) -> [Item] {
        let byTop = items.sorted { a, b in
            if a.frame.minY != b.frame.minY { return a.frame.minY < b.frame.minY }
            if a.frame.minX != b.frame.minX { return a.frame.minX < b.frame.minX }
            return a.path.lexicographicallyPrecedes(b.path)
        }
        var rows = [[Item]]()
        for item in byTop {
            if let anchor = rows.last?.first {
                let tolerance = max(4, 0.5 * min(anchor.frame.height, item.frame.height))
                if abs(item.frame.midY - anchor.frame.midY) <= tolerance {
                    rows[rows.count - 1].append(item)
                    continue
                }
            }
            rows.append([item])
        }
        var ordered = [Item]()
        for row in rows {
            ordered += row.sorted { a, b in
                if a.frame.minX != b.frame.minX { return a.frame.minX < b.frame.minX }
                if a.frame.minY != b.frame.minY { return a.frame.minY < b.frame.minY }
                return a.path.lexicographicallyPrecedes(b.path)
            }
        }
        return ordered
    }

    static func pageCount(_ total: Int) -> Int { max(1, (total + pageSize - 1) / pageSize) }

    static func page(_ items: [Item], _ page: Int) -> [Item] {
        guard page >= 0, page < pageCount(items.count) else { return [] }
        let start = page * pageSize
        return Array(items[start..<min(items.count, start + pageSize)])
    }

    // MARK: Badges

    /// A badge with its number, in the same coordinates as the snapshot (top left origin, y down).
    struct Badge: Equatable, Sendable {
        let number: Int
        let rect: CGRect
        let item: Item
    }

    static let minimumFont: CGFloat = 14
    static let gap: CGFloat = 2

    /// The badge size for a page of `count` numbers. `scale` follows the largest text setting, at least 1.
    static func badgeSize(count: Int, scale: CGFloat = 1) -> CGSize {
        let factor = scale.isFinite ? min(2.5, max(1, scale)) : 1
        let font = minimumFont * factor
        let height = (font * 1.7).rounded(.up)
        let width = count >= 10 ? (height * 1.45).rounded(.up) : height
        return CGSize(width: width, height: height)
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        let r = rect.standardized
        return r.isNull ? 0 : r.width * r.height
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let r = a.intersection(b)
        return r.isNull ? 0 : area(r)
    }

    /// Where a badge may go, most preferred first: outside the control, then inside a corner, then over its corner.
    private static func candidates(for frame: CGRect, size: CGSize) -> [CGRect] {
        let w = size.width, h = size.height, g = gap
        func box(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
        return [
            box(frame.minX, frame.minY - h - g), box(frame.minX - w - g, frame.minY),
            box(frame.maxX + g, frame.minY), box(frame.minX, frame.maxY + g),
            box(frame.minX - w - g, frame.maxY - h), box(frame.maxX + g, frame.maxY - h),
            box(frame.maxX - w, frame.minY - h - g), box(frame.maxX - w, frame.maxY + g),
            box(frame.minX + 1, frame.minY + 1), box(frame.maxX - w - 1, frame.minY + 1),
            box(frame.minX + 1, frame.maxY - h - 1), box(frame.maxX - w - 1, frame.maxY - h - 1),
            box(frame.minX - w / 2, frame.minY - h / 2), box(frame.midX - w / 2, frame.midY - h / 2)
        ]
    }

    /// The nudge rule: in rings of one badge step, east, west, south, north and the four corners, each ring
    /// tried in that fixed order, starting from the most preferred spot.
    private static func nudges(from start: CGRect) -> [[CGRect]] {
        let dx = start.width + gap, dy = start.height + gap
        let steps: [(CGFloat, CGFloat)] = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, 1), (1, -1), (-1, -1)]
        var rings = [[CGRect]]()
        for ring in 1...8 {
            let scale = CGFloat(ring)
            rings.append(steps.map { start.offsetBy(dx: scale * dx * $0.0, dy: scale * dy * $0.1) })
        }
        return rings
    }

    private static func free(_ rect: CGRect, within bounds: CGRect, placed: [CGRect]) -> Bool {
        guard bounds.contains(rect) else { return false }
        let padded = rect.insetBy(dx: -1, dy: -1)
        return !placed.contains { $0.intersects(padded) }
    }

    /// Badges for one page. No badge overlaps another or leaves `bounds`. A badge sits outside its control when
    /// that costs least, inside a corner of a roomy control, and only over a small control as a last resort.
    /// A control that cannot be given a free spot gets no number, so the numbers stay without gaps.
    static func layout(_ items: [Item], bounds: CGRect, scale: CGFloat = 1) -> [Badge] {
        let size = badgeSize(count: items.count, scale: scale)
        var placed = [CGRect]()
        var chosen = [(CGRect, Item)]()
        for item in items {
            let visible = clipped(item.frame, to: bounds) ?? item.frame
            let roomy = visible.width >= size.width * 5 && visible.height >= size.height * 2.5
            let others = items.filter { $0.index != item.index }.map(\.frame)
            func cost(_ rect: CGRect) -> CGFloat {
                var total: CGFloat = 0
                for other in others { total += overlap(rect, other) }
                total += overlap(rect, visible) * (roomy ? 0.25 : 3)
                return total
            }
            let first = candidates(for: visible, size: size)
            var options = first.filter { free($0, within: bounds, placed: placed) }
            if options.isEmpty {
                for ring in nudges(from: first[0]) {
                    options = ring.filter { free($0, within: bounds, placed: placed) }
                    if !options.isEmpty { break }
                }
            }
            if options.isEmpty { options = scan(bounds: bounds, size: size, placed: placed) }
            var best: CGRect?
            var bestCost = CGFloat.infinity
            for option in options {
                let c = cost(option)
                if c < bestCost { best = option; bestCost = c }
            }
            guard let rect = best else { continue }
            placed.append(rect)
            chosen.append((rect, item))
        }
        return chosen.enumerated().map { Badge(number: $0.offset + 1, rect: $0.element.0, item: $0.element.1) }
    }

    /// The last resort: the first free cell of a fixed grid over the window, row by row.
    private static func scan(bounds: CGRect, size: CGSize, placed: [CGRect]) -> [CGRect] {
        var y = bounds.minY
        while y + size.height <= bounds.maxY {
            var x = bounds.minX
            while x + size.width <= bounds.maxX {
                let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
                if free(rect, within: bounds, placed: placed) { return [rect] }
                x += size.width + gap
            }
            y += size.height + gap
        }
        return []
    }

    // MARK: Spoken numbers

    enum Spoken: Equatable, Sendable {
        /// `scan` starts a switch scan over the numbers showing now (core/SwitchScan.swift). It only moves a highlight.
        case show, hide, next, previous, scan, choose(Int)
    }

    private static let small = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
                                "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// 1 to 99, as digits and as exact words, with and without the hyphen. Nothing else is a number.
    private static let values: [String: Int] = {
        var table = [String: Int]()
        for value in 1...99 {
            table[String(value)] = value
            if value < 20 { table[small[value]] = value; continue }
            let ones = value % 10
            if ones == 0 { table[tens[value / 10]] = value; continue }
            table[tens[value / 10] + " " + small[ones]] = value
            table[tens[value / 10] + "-" + small[ones]] = value
        }
        return table
    }()

    /// The digits said one at a time: "one four" is 14. Each word is one digit, and the first is not zero.
    private static let digitWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "1": 1, "2": 2, "3": 3, "4": 4, "5": 5, "6": 6, "7": 7, "8": 8, "9": 9
    ]

    /// Words a recogniser writes for a bare number. Used only when the numbers are showing and nothing else is said.
    private static let homophones: [String: Int] = ["for": 4, "to": 2, "ate": 8]

    private static func number(_ words: String) -> Int? {
        if let value = values[words] { return value }
        let parts = words.split(separator: " ").map(String.init)
        guard parts.count == 2, let tensDigit = digitWords[parts[0]] else { return nil }
        if let ones = digitWords[parts[1]] { return tensDigit * 10 + ones }
        if parts[1] == "zero" || parts[1] == "0" { return tensDigit * 10 }
        return nil
    }

    private static let showWords: Set<String> = ["show numbers", "show the numbers", "show numbers please"]
    private static let hideWords: Set<String> = ["hide numbers", "hide the numbers", "numbers off", "hide numbers please"]
    private static let nextWords: Set<String> = ["next numbers", "more numbers", "next numbers please"]
    private static let previousWords: Set<String> = ["previous numbers", "previous numbers please"]
    private static let scanWords: Set<String> = ["scan numbers", "scan the numbers", "scan numbers please"]

    /// The exact phrases after the wake name. A bare number, a number word, "number 14" and the three homophones
    /// and "click 14" need `showing`, so room talk is never read as a number and "click <name>" is never shadowed.
    /// Any other word, before or after, is a near miss.
    static func parse(_ raw: String, showing: Bool) -> Spoken? {
        guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
        let words = Command.normal(raw)
        if showWords.contains(words) { return .show }
        if hideWords.contains(words) { return .hide }
        if nextWords.contains(words) { return .next }
        if previousWords.contains(words) { return .previous }
        if scanWords.contains(words) { return .scan }
        for verb in ["click ", "press "] where words.hasPrefix(verb) {
            var rest = String(words.dropFirst(verb.count))
            if rest.hasPrefix("number ") { rest = String(rest.dropFirst(7)) }
            // With nothing showing, "click 14" is left to the "click <name>" grammars, so a control that is
            // really called that is never shadowed.
            guard showing else { return nil }
            return number(rest).map(Spoken.choose)
        }
        guard showing else { return nil }
        if words.hasPrefix("number ") { return number(String(words.dropFirst(7))).map(Spoken.choose) }
        if let value = number(words) { return .choose(value) }
        return homophones[words].map(Spoken.choose)
    }

    /// True only for "click N" or "press N" with N a plain cardinal, as digits or as the exact words. A number that
    /// came from "number 14", a bare number, "for", "to", "ate" or digits said one at a time is not clean, and the
    /// press it asks for always shows the review card, because a recogniser may have misheard it.
    static func isClean(_ raw: String) -> Bool {
        guard raw.utf8.count <= 96, raw.utf8.allSatisfy({ (32...126).contains($0) }) else { return false }
        let words = Command.normal(raw)
        for verb in ["click ", "press "] where words.hasPrefix(verb) {
            return values[String(words.dropFirst(verb.count))] != nil
        }
        return false
    }

    // MARK: How long numbers last

    enum End: Equatable, Sendable {
        case window, app, focus, scroll, idle, stop, pressed
    }

    enum Change: Equatable, Sendable {
        /// The front window now, or nil when there is none.
        case window(ScreenBinding.Window?)
        case app(Int32)
        case focus, scroll, stop, pressed
    }

    /// Every page of badges for one showing, in reading order. A control that found no free spot for its badge
    /// moves on to the next page, so "next numbers" reaches it. A control that finds no spot even on a page of
    /// its own is counted in `dropped` and never numbered. The numbers on each page run from 1 without a gap.
    struct Arrangement: Equatable, Sendable {
        let pages: [[Badge]]
        let dropped: Int
        var count: Int { pages.reduce(0) { $0 + $1.count } }
    }

    /// Splits the ordered controls into pages of at most 99 and places the badges of each page.
    static func arrange(_ items: [Item], bounds: CGRect, scale: CGFloat = 1) -> Arrangement {
        var pages = [[Badge]]()
        var dropped = 0
        var rest = items[...]
        while !rest.isEmpty {
            let slice = Array(rest.prefix(pageSize))
            let badges = layout(slice, bounds: bounds, scale: scale)
            if badges.isEmpty {
                // Nothing in this slice fits at all: they are dropped, and the rest get their turn.
                dropped += slice.count
                rest = rest.dropFirst(slice.count)
                continue
            }
            pages.append(badges)
            let placed = Set(badges.map { $0.item.index })
            let left = slice.filter { !placed.contains($0.index) }
            rest = (left + Array(rest.dropFirst(slice.count)))[...]
        }
        return Arrangement(pages: pages, dropped: dropped)
    }

    /// One showing of the numbers. Any end invalidates every number at once.
    struct Session: Equatable, Sendable {
        let id: UUID
        let bundle: String
        let pid: Int32
        let window: ScreenBinding.Window
        let host: String?
        let partial: Bool
        let arranged: [[Badge]]
        let dropped: Int
        /// The text size the badges were laid out for.
        let scale: CGFloat
        private(set) var page = 0
        private(set) var lastActivity: TimeInterval
        private(set) var ended: End?

        init(id: UUID = UUID(), snapshot: ScreenSnapshot, arrangement: Arrangement, scale: CGFloat = 1,
             now: TimeInterval) {
            self.id = id
            dropped = arrangement.dropped
            self.scale = scale
            bundle = snapshot.bundle
            pid = snapshot.pid
            window = snapshot.window
            host = snapshot.host
            partial = snapshot.partial
            arranged = arrangement.pages
            lastActivity = now
        }

        /// Arranges the controls inside the window itself.
        init(id: UUID = UUID(), snapshot: ScreenSnapshot, items: [Item], scale: CGFloat = 1, now: TimeInterval) {
            let placed = NumberOverlay.arrange(items, bounds: snapshot.window.bounds, scale: scale)
            self.init(id: id, snapshot: snapshot, arrangement: placed, scale: scale, now: now)
        }

        var live: Bool { ended == nil && !arranged.isEmpty }
        var pages: Int { max(1, arranged.count) }
        var badges: [Badge] { live ? arranged[page] : [] }
        var current: [Item] { badges.map(\.item) }
        var shown: Int { badges.count }
        var items: [Item] { arranged.flatMap { $0.map(\.item) } }

        /// The control a spoken number names, while the numbers are live. Numbers count from 1 on each page.
        func item(_ number: Int) -> Item? {
            let slice = badges
            return slice.indices.contains(number - 1) ? slice[number - 1].item : nil
        }

        mutating func touch(now: TimeInterval) { if live { lastActivity = now } }

        /// Whether the page changed. The numbers on the old page end, and the new page has its own.
        mutating func turn(forward: Bool, now: TimeInterval) -> Bool {
            guard live else { return false }
            let target = page + (forward ? 1 : -1)
            guard (0..<pages).contains(target) else { return false }
            page = target
            lastActivity = now
            return true
        }

        mutating func end(_ reason: End) { if ended == nil { ended = reason } }

        /// A change in the app. Everything but a plain tick ends the numbers.
        mutating func note(_ change: Change) {
            switch change {
            case .window(let now):
                if now != window { end(.window) }
            case .app(let pid):
                if pid != self.pid { end(.app) }
            case .focus: end(.focus)
            case .scroll: end(.scroll)
            case .stop: end(.stop)
            case .pressed: end(.pressed)
            }
        }

        mutating func tick(now: TimeInterval) {
            // A clock that went backwards is not trusted: the numbers end.
            if live, now < lastActivity || now - lastActivity >= NumberOverlay.idleLimit { end(.idle) }
        }
    }

    // MARK: The press decision

    enum Decision: Equatable, Sendable {
        /// The control, as it is now, with its index in the fresh snapshot.
        case press(Item)
        case stale
        case notShowing
        case noSuchNumber(Int, count: Int)
    }

    /// The number maps to the control the page named when it was shown. The fresh snapshot is run through the same
    /// selection, ordering and paging again, and the whole numbered page now must be the page that was shown:
    /// every control, in the same order, with the same identity, name, role and frame. If anything differs, even a
    /// control elsewhere on the page (a reused row that now holds another item), every number is out of date.
    /// Nothing here presses: the executor still rechecks everything itself.
    static func decide(number: Int, session: Session?, fresh: ScreenSnapshot?, occluders: [CGRect] = []) -> Decision {
        guard let session, session.live else { return .notShowing }
        guard let wanted = session.item(number) else { return .noSuchNumber(number, count: session.shown) }
        guard let fresh, !fresh.windowOnly, fresh.pid == session.pid, fresh.bundle == session.bundle,
              fresh.window == session.window, fresh.host == session.host else { return .stale }
        let now = arrange(select(fresh, occluders: occluders), bounds: fresh.window.bounds, scale: session.scale)
        guard now.pages.indices.contains(session.page) else { return .stale }
        let shown = session.current
        let page = now.pages[session.page].map(\.item)
        guard shown.count == page.count else { return .stale }
        for (before, after) in zip(shown, page) where !same(before, after) { return .stale }
        guard let index = shown.firstIndex(of: wanted) else { return .stale }
        return .press(page[index])
    }

    /// The same control: source, place in the tree, role, name, risk of the name and frame within tolerance.
    private static func same(_ a: Item, _ b: Item) -> Bool {
        a.source == b.source && a.path == b.path && a.role == b.role && a.label == b.label &&
        a.labelRisk == b.labelRisk && close(a.frame, b.frame)
    }

    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= moveTolerance && abs(a.minY - b.minY) <= moveTolerance &&
        abs(a.width - b.width) <= moveTolerance && abs(a.height - b.height) <= moveTolerance
    }

    // MARK: How risky a numbered press is

    /// The buttons whose press only changes the view, the format or the place in a document, and so needs no
    /// card. This is an allow-list: a button that is not here shows the review card, whatever it says. Every
    /// entry is plain printable ASCII, harmless to press by mistake and undone by pressing the opposite or the
    /// same control again. It is data, kept short on purpose, and `tests/NumberOverlayTests.swift` checks every
    /// entry against the blocklists and by name. The existing verified navigation labels are included.
    static let plainButtons: Set<String> = DirectControl.navigationLabels.union([
        "bold", "italic", "underline", "strikethrough", "align left", "align center", "align right",
        "next", "previous", "play", "pause", "show sidebar", "hide sidebar", "zoom in", "zoom out"
    ])

    /// The label as a person sees it: normalised, trimmed and lowercased, or nil when it is not printable ASCII.
    /// A look-alike letter, a zero width mark and any non-English word fail here, so they are never plain.
    static func asciiLabel(_ label: String) -> String? {
        let folded = label.precomposedStringWithCompatibilityMapping
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !folded.isEmpty, folded.unicodeScalars.allSatisfy({ (32...126).contains($0.value) }) else { return nil }
        return folded
    }

    /// Whether a control of this role and name may be pressed with no card (before every other check). Checkboxes,
    /// radio buttons and tabs, if they have a plain ASCII name, and a button on the allow-list. Pop-ups, menu
    /// buttons and links always show the card.
    static func plainAllowed(role: ScreenSnapshot.Role, label: String) -> Bool {
        guard let name = asciiLabel(label) else { return false }
        switch role {
        case .checkbox, .radio, .tab: return true
        case .button: return plainButtons.contains(name)
        default: return false
        }
    }

    /// The same rule for the role names the live Accessibility tree uses.
    static func plainAllowed(axRole: String, label: String) -> Bool {
        switch axRole {
        case "AXCheckBox": return plainAllowed(role: .checkbox, label: label)
        case "AXRadioButton": return plainAllowed(role: .radio, label: label)
        case "AXTab": return plainAllowed(role: .tab, label: label)
        case "AXButton": return plainAllowed(role: .button, label: label)
        default: return false
        }
    }

    /// A window that asks a question and waits for the answer: a dialog, a system dialog, a floating panel, a
    /// modal window, or one with a default or cancel button. Whatever is pressed there may be the answer, so a
    /// numbered press in it always shows the card. (Sheets are refused earlier, as for every press.)
    static func isDialog(subrole: String, modal: Bool, defaultButton: Bool, cancelButton: Bool) -> Bool {
        ["AXDialog", "AXSystemDialog", "AXFloatingWindow"].contains(subrole) || modal || defaultButton || cancelButton
    }

    /// The tier of pressing a numbered control, from what the snapshot knows. `.reversible` (no card) only when
    /// the person said a clean "click N" or "press N", the window is not a dialog, the app is not Mail or
    /// Messages, the control is a native one Proxa read from the tree, and `plainAllowed` says so. Everything
    /// else shows the card, so a misheard number or an unusual label can never press something unreviewed.
    /// A blocked label (pay, checkout, password and the like) is never pressed.
    static func tier(_ item: Item, bundle: String, dialog: Bool = false, clean: Bool = true) -> RiskTier {
        if item.labelRisk == .blocked || AgentWide.sensitive(item.label) { return .blocked }
        if dialog || !clean || item.source != .ax { return .consequential }
        if AgentWide.consequentialBundles.contains(bundle.lowercased()) { return .consequential }
        if item.labelRisk >= .consequential || AgentWide.consequentialWording(item.label) { return .consequential }
        return plainAllowed(role: item.role, label: item.label) ? .reversible : .consequential
    }

    /// The same decision for a control read straight from a snapshot.
    static func tier(_ element: ScreenSnapshot.Element, bundle: String, dialog: Bool = false, clean: Bool = true) -> RiskTier {
        let found = Item(index: 0, role: element.role, label: element.label, frame: element.frame,
                         source: element.source, path: element.path, labelRisk: element.labelRisk)
        return tier(found, bundle: bundle, dialog: dialog, clean: clean)
    }

    // MARK: Switch scanning

    /// The numbers a switch scanner walks, in the order they are drawn.
    static func scanList(_ session: Session) -> [Int] {
        (0..<session.shown).map { $0 + 1 }
    }

    static let scanNotNow = "I can’t start a number scan now. Finish what is on screen first, then say scan numbers again."
    static let scanNoChoice = "Number scan ended. The numbers changed, so I pressed nothing."
}
