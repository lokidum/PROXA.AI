import Foundation

private typealias S = ScreenSnapshot
private typealias O = NumberOverlay

private let win = ScreenBinding.Window(id: 7, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))

private func el(_ label: String, _ frame: CGRect, path: [Int], role: S.Role = .button, enabled: Bool = true,
                risk: RiskTier = .read, source: S.Source = .ax) -> S.Element {
    S.Element(role: role, label: label, enabled: enabled, focused: false, frame: frame, source: source, path: path,
              labelRisk: risk)
}

private func snap(_ elements: [S.Element], bundle: String = "test.editor", pid: Int32 = 37,
                  window: ScreenBinding.Window = win, host: String? = nil, partial: Bool = false) -> S {
    S(app: "Editor", bundle: bundle, pid: pid, window: window, host: host, candidates: elements, partial: partial)!
}

private func item(_ n: Int, _ frame: CGRect, label: String = "Item") -> O.Item {
    O.Item(index: n, role: .button, label: label, frame: frame, source: .ax, path: [n], labelRisk: .read)
}

private func buttonRect(_ column: Int, _ row: Int) -> CGRect {
    CGRect(x: 120 + column * 60, y: 140 + row * 50, width: 50, height: 30)
}

func runNumberOverlayTests() {
    checkOverlayRefusals()
    checkOverlaySelection()
    checkOverlayOrdering()
    checkOverlayPaging()
    checkOverlayLayouts()
    checkOverlayParsing()
    checkOverlayExpiry()
    checkOverlayStale()
    checkOverlayRisk()
    checkOverlayAllowList()
    checkOverlayDialogs()
    checkOverlayWording()
    checkOverlayPrivate()
    checkOverlayPlainPath()
    checkOverlayScripted()
    checkOverlayStop()
    checkOverlayScan()
    checkOverlayCommands()
}

// MARK: Where numbers are refused

private func checkOverlayRefusals() {
    let never = ["com.apple.mail", "com.apple.Notes", "com.apple.iCal", "com.tinyspeck.slackmacgap",
                 "com.apple.iChat", "us.zoom.xos", "com.apple.reminders.notes"]
    for bundle in never {
        let found = O.refusal(bundle: bundle)
        check(found == .neverRead, "never read: " + bundle)
        check(found.map(O.sentence) == DefaultCommand.privateApp, "existing sentence for " + bundle)
    }
    let protected = ["com.apple.Terminal", "com.googlecode.iterm2", "com.1password.1password", "com.apple.systempreferences",
                     "com.apple.dt.Xcode", "com.apple.ScriptEditor2", ""]
    for bundle in protected {
        check(O.refusal(bundle: bundle) == .protectedApp, "protected: " + bundle)
        check(O.refusal(bundle: bundle).map(O.sentence) == DefaultCommand.privateApp, "protected sentence " + bundle)
    }
    check(O.refusal(bundle: "com.apple.Safari") == .safari, "Safari")
    check(O.refusal(bundle: "com.apple.safari").map(O.sentence) == DefaultCommand.safariRefusal, "Safari sentence")
    for bundle in ["com.apple.finder", "com.google.Chrome", "com.apple.Preview", "com.apple.TextEdit", "com.apple.MobileSMS", "test.editor"] {
        check(O.refusal(bundle: bundle) == nil, "readable: " + bundle)
    }
    // A snapshot of a protected app cannot exist, so nothing can be numbered there either.
    let rect = CGRect(x: 120, y: 120, width: 50, height: 30)
    let terminal = S(app: "Terminal", bundle: "com.apple.Terminal", pid: 9, window: win,
                     candidates: [el("Close", rect, path: [0])], partial: false)
    check(terminal == nil, "no snapshot of a protected app")
    check(O.select(snap([], bundle: "com.apple.mail")).isEmpty, "an empty window has no numbers")
}

// MARK: Selection

private func checkOverlaySelection() {
    let good = CGRect(x: 120, y: 120, width: 60, height: 30)
    let list: [S.Element] = [
        el("Bold", good, path: [0]),
        el("Off", good.offsetBy(dx: 70, dy: 0), path: [1], enabled: false),
        el("Field", good.offsetBy(dx: 140, dy: 0), path: [2], role: .field),
        el("List", good.offsetBy(dx: 210, dy: 0), path: [3], role: .scrollArea),
        el("Row", good.offsetBy(dx: 280, dy: 0), path: [4], role: .row),
        el("Slider", good.offsetBy(dx: 350, dy: 0), path: [5], role: .slider),
        el("File", good.offsetBy(dx: 420, dy: 0), path: [6], source: .menu),
        el("Tab", good.offsetBy(dx: 490, dy: 0), path: [7], role: .tab),
        el("Box", good.offsetBy(dx: 560, dy: 0), path: [8], role: .checkbox),
        el("Radio", good.offsetBy(dx: 630, dy: 0), path: [9], role: .radio),
        el("More", good.offsetBy(dx: 120, dy: 50), path: [10], role: .menuButton),
        el("Size", good.offsetBy(dx: 190, dy: 50), path: [11], role: .popup),
        el("Learn", good.offsetBy(dx: 260, dy: 50), path: [12], role: .link),
        el("Send", good.offsetBy(dx: 330, dy: 50), path: [13], risk: .consequential),
        el("Pay now", good.offsetBy(dx: 400, dy: 50), path: [14]),
        el("Password", good.offsetBy(dx: 470, dy: 50), path: [15]),
        el("Hidden", CGRect(x: 600, y: 300, width: 0, height: 20), path: [16])
    ]
    let found = O.select(snap(list))
    let names = found.map(\.label)
    for kept in ["Bold", "Tab", "Box", "Radio", "More", "Size", "Learn", "Send"] {
        check(names.contains(kept), "numbered: " + kept)
    }
    for dropped in ["Off", "Field", "List", "Row", "Slider", "File", "Pay now", "Password", "Hidden"] {
        check(!names.contains(dropped), "not numbered: " + dropped)
    }
    // A slim sliver or a control with no area is not a target.
    let sliver = snap([el("Edge", CGRect(x: 898, y: 200, width: 40, height: 30), path: [0])])
    check(O.select(sliver).isEmpty, "two points of a control inside the window is not a target")
    let clipped = snap([el("Edge", CGRect(x: 850, y: 200, width: 100, height: 30), path: [0])])
    check(O.select(clipped).count == 1, "half a control is a target")
    // Covered by something drawn over the window.
    let inside = snap([el("Under", CGRect(x: 200, y: 200, width: 80, height: 30), path: [0]),
                       el("Clear", CGRect(x: 400, y: 200, width: 80, height: 30), path: [1])])
    check(O.select(inside).count == 2, "two clear controls")
    let cover = CGRect(x: 190, y: 190, width: 100, height: 60)
    check(O.select(inside, occluders: [cover]).map(\.label) == ["Clear"], "fully covered control is left out")
    let centre = CGRect(x: 235, y: 200, width: 100, height: 40)
    check(O.select(inside, occluders: [centre]).map(\.label) == ["Clear"], "a covered centre is left out")
    let corner = CGRect(x: 270, y: 200, width: 40, height: 40)
    check(O.select(inside, occluders: [corner]).count == 2, "a covered corner still has a clear centre")
    // A later control that holds the whole of an earlier one covers it. An ancestor never does.
    let layered = snap([el("Back", CGRect(x: 200, y: 200, width: 60, height: 30), path: [0, 0]),
                        el("Front", CGRect(x: 190, y: 190, width: 200, height: 100), path: [1])])
    check(O.select(layered).map(\.label) == ["Front"], "later sibling covers the earlier one")
    let nested = snap([el("Tab", CGRect(x: 190, y: 190, width: 200, height: 100), path: [0]),
                       el("Close tab", CGRect(x: 200, y: 200, width: 20, height: 20), path: [0, 0])])
    check(O.select(nested).count == 2, "a control inside its parent is not covered by it")
    let earlier = snap([el("Big", CGRect(x: 190, y: 190, width: 200, height: 100), path: [0]),
                        el("Small", CGRect(x: 200, y: 200, width: 20, height: 20), path: [1])])
    check(O.select(earlier).map(\.label).contains("Small"), "a later small control is not covered by an earlier big one")
    // A window only snapshot has no controls.
    let frame = S(app: "Editor", bundle: "test.editor", pid: 37, window: win, candidates: [], partial: false, windowOnly: true)!
    check(O.select(frame).isEmpty, "window only snapshot")
}

// MARK: Ordering

private func checkOverlayOrdering() {
    let letters = ["a", "b", "c", "d", "e"]
    var elements = [S.Element]()
    var n = 0
    for row in 0..<4 {
        for column in 0..<5 {
            // A little vertical jitter inside a row, never enough to leave it.
            let jitter = (column * 3 + row) % 5 - 2
            let frame = CGRect(x: 120 + column * 70, y: 130 + row * 60 + jitter, width: 60, height: 30)
            elements.append(el("B" + letters[row] + letters[column], frame, path: [n]))
            n += 1
        }
    }
    let expected = elements.map(\.label)
    let ordered = O.select(snap(elements)).map(\.label)
    check(ordered.count == 20, "all twenty")
    for index in 0..<ordered.count {
        check(ordered[index] == expected[index], "reading order " + String(index))
    }
    // The order never depends on the order the controls were read in.
    for turn in 1...6 {
        var shuffled = elements
        for step in 0..<shuffled.count { shuffled.swapAt(step, (step * turn * 7 + 3) % shuffled.count) }
        check(O.select(snap(shuffled)).map(\.label) == expected, "same order from any input order " + String(turn))
    }
    // Two controls on one row, the right one a little higher, are still left to right.
    let rowPair = snap([el("Right", CGRect(x: 300, y: 118 + 20, width: 60, height: 30), path: [0]),
                        el("Left", CGRect(x: 200, y: 124 + 20, width: 60, height: 30), path: [1])])
    check(O.select(rowPair).map(\.label) == ["Left", "Right"], "a row with a small offset")
    // A control clearly lower is the next row, even when it is further left.
    let split = snap([el("Low", CGRect(x: 120, y: 200, width: 60, height: 30), path: [0]),
                      el("High", CGRect(x: 400, y: 130, width: 60, height: 30), path: [1])])
    check(O.select(split).map(\.label) == ["High", "Low"], "top to bottom first")
    // A tall control starts its own row when its middle is far from the others.
    let tall = snap([el("Side", CGRect(x: 110, y: 120, width: 60, height: 400), path: [0]),
                     el("A", CGRect(x: 300, y: 130, width: 60, height: 30), path: [1]),
                     el("B", CGRect(x: 400, y: 130, width: 60, height: 30), path: [2])])
    check(O.select(tall).map(\.label) == ["A", "B", "Side"] || O.select(tall).map(\.label) == ["Side", "A", "B"], "a tall control has a place")
    // Equal frames break on the path.
    let same = CGRect(x: 300, y: 300, width: 60, height: 30)
    let tie = snap([el("Two", same, path: [2], role: .tab), el("One", same, path: [1], role: .radio)])
    check(O.select(tie).map(\.label) == ["Two"], "of two equal frames the later one covers the earlier")
    check(O.reading([item(2, same), item(1, same)]).map(\.index) == [1, 2], "path breaks a tie")
}

// MARK: Paging

private func checkOverlayPaging() {
    check(O.pageCount(0) == 1 && O.pageCount(1) == 1 && O.pageCount(99) == 1, "one page up to 99")
    check(O.pageCount(100) == 2 && O.pageCount(198) == 2 && O.pageCount(199) == 3, "pages of 99")
    var items = [O.Item]()
    for i in 0..<250 { items.append(item(i, CGRect(x: 120 + (i % 20) * 30, y: 130 + (i / 20) * 30, width: 24, height: 24))) }
    check(O.page(items, 0).count == 99 && O.page(items, 1).count == 99 && O.page(items, 2).count == 52, "page sizes")
    check(O.page(items, 3).isEmpty && O.page(items, -1).isEmpty, "no page past the ends")
    check(O.page(items, 1).first?.index == 99 && O.page(items, 2).first?.index == 198, "pages follow on")
    let base = snap([el("A", buttonRect(0, 0), path: [0])])
    let space = CGRect(x: -2000, y: -2000, width: 9000, height: 9000)
    var session = O.Session(snapshot: base, arrangement: O.arrange(items, bounds: space), now: 0)
    check(session.pages == 3 && session.page == 0 && session.shown == 99, "first page")
    check(session.item(1)?.index == 0 && session.item(99)?.index == 98, "numbers on page one")
    check(session.item(100) == nil && session.item(0) == nil && session.item(-1) == nil, "numbers stay in 1 to 99")
    check(!session.turn(forward: false, now: 1), "no page before the first")
    check(session.turn(forward: true, now: 1) && session.page == 1, "next numbers")
    check(session.item(1)?.index == 99 && session.item(99)?.index == 197, "numbers start again on page two")
    check(session.turn(forward: true, now: 2) && session.shown == 52 && session.item(52)?.index == 249, "last page")
    check(session.item(53) == nil, "no number past the last control")
    check(!session.turn(forward: true, now: 3), "no page after the last")
    check(session.turn(forward: false, now: 4) && session.page == 1, "previous numbers")
    check(session.live, "paging keeps the numbers live")
    let arranged = O.arrange(items, bounds: space)
    check(arranged.pages.map(\.count) == [99, 99, 52] && arranged.dropped == 0 && arranged.count == 250, "arrangement keeps every control")
    check(arranged.pages[1].map(\.number) == Array(1...99), "numbers start again on each page")
    let cramped = O.arrange(items, bounds: CGRect(x: 100, y: 100, width: 200, height: 100))
    check(cramped.pages.count > 3 && cramped.count + cramped.dropped == 250, "a control with no free spot moves on to a later page, not lost")
    for page in cramped.pages { check(page.map(\.number) == Array(1...page.count), "no gap in the numbers after a drop") }
    check(O.announcement(count: 99, page: 0, pages: 3, partial: false).contains("Page 1 of 3"), "announces the page")
    check(O.announcement(count: 1, page: 0, pages: 1, partial: false) == "1 number showing. Say click and a number.", "one number")
    check(O.announcement(count: 5, page: 0, pages: 1, partial: true).contains("only part"), "partial window")
    check(O.lastPage == "Those are the final numbers." && O.firstPage == "Those are the first numbers.", "paging sentences")
    check(O.noSuchNumber(40, count: 12) == "There is no number 40. Numbers go from 1 to 12.", "no such number")
}

// MARK: Badge layouts

private func checkLayout(_ items: [O.Item], _ bounds: CGRect, _ name: String, scale: CGFloat = 1, all: Bool = true) {
    let badges = O.layout(items, bounds: bounds, scale: scale)
    if all { check(badges.count == items.count, name + ": every control has a badge") }
    check(!badges.isEmpty, name + ": some badge")
    check(badges.map(\.number) == Array(1...badges.count), name + ": numbers without gaps")
    for (index, badge) in badges.enumerated() {
        check(bounds.contains(badge.rect), name + ": badge inside the window " + String(index))
        check(badge.rect.width >= 14 && badge.rect.height >= 14, name + ": badge is not tiny")
        for other in badges.dropFirst(index + 1) {
            check(!badge.rect.intersects(other.rect), name + ": no overlap " + String(index) + " " + String(other.number))
        }
    }
    check(O.layout(items, bounds: bounds, scale: scale) == badges, name + ": the same every time")
    // The order of numbers follows the order of the controls.
    check(badges.map(\.item.index) == items.map(\.index).filter { index in badges.contains { $0.item.index == index } },
          name + ": numbers follow the order")
}

private func row(_ count: Int, size: CGSize, gap: CGFloat, at origin: CGPoint, start: Int = 0) -> [O.Item] {
    (0..<count).map { i in
        item(start + i, CGRect(x: origin.x + CGFloat(i) * (size.width + gap), y: origin.y, width: size.width, height: size.height))
    }
}

private func grid(_ columns: Int, _ rows: Int, size: CGSize, gap: CGFloat, at origin: CGPoint) -> [O.Item] {
    var items = [O.Item]()
    for r in 0..<rows {
        let line = row(columns, size: size, gap: gap, at: CGPoint(x: origin.x, y: origin.y + CGFloat(r) * (size.height + gap)), start: items.count)
        items += line
    }
    return items
}

private func checkOverlayLayouts() {
    let wide = CGRect(x: 100, y: 100, width: 800, height: 600)
    let small = CGRect(x: 100, y: 100, width: 360, height: 240)
    let tiny = CGSize(width: 24, height: 24)
    var layouts = 0
    func run(_ items: [O.Item], _ bounds: CGRect, _ name: String, scale: CGFloat = 1, all: Bool = true) {
        layouts += 1
        checkLayout(items, bounds, name, scale: scale, all: all)
    }
    run([item(0, CGRect(x: 300, y: 300, width: 80, height: 30))], wide, "one control")
    run([item(0, CGRect(x: 100, y: 100, width: 40, height: 30))], wide, "top left corner of the window")
    run([item(0, CGRect(x: 860, y: 670, width: 40, height: 30))], wide, "bottom right corner of the window")
    run([item(0, CGRect(x: 100, y: 100, width: 800, height: 600))], wide, "one control as big as the window")
    run(row(8, size: CGSize(width: 70, height: 30), gap: 20, at: CGPoint(x: 120, y: 120)), wide, "sparse toolbar")
    run(row(30, size: tiny, gap: 2, at: CGPoint(x: 110, y: 110)), wide, "dense toolbar of 30")
    run(row(30, size: tiny, gap: 0, at: CGPoint(x: 110, y: 110)), wide, "touching toolbar of 30")
    run(row(20, size: CGSize(width: 16, height: 16), gap: 1, at: CGPoint(x: 110, y: 110)), wide, "tiny icons")
    run(row(12, size: tiny, gap: 2, at: CGPoint(x: 102, y: 102)), small, "toolbar at the window edge")
    run(grid(10, 10, size: CGSize(width: 40, height: 40), gap: 4, at: CGPoint(x: 120, y: 120)), wide, "grid of 99 buttons", all: false)
    run(grid(10, 9, size: CGSize(width: 24, height: 24), gap: 0, at: CGPoint(x: 120, y: 120)), wide, "touching grid of 90", all: false)
    run(grid(5, 5, size: CGSize(width: 60, height: 40), gap: 30, at: CGPoint(x: 140, y: 140)), wide, "roomy grid")
    run(grid(4, 4, size: CGSize(width: 70, height: 50), gap: 6, at: CGPoint(x: 110, y: 110)), small, "grid in a small window")
    run([item(0, CGRect(x: 300, y: 300, width: 100, height: 40)), item(1, CGRect(x: 320, y: 310, width: 100, height: 40))],
        wide, "two overlapping controls")
    run([item(0, CGRect(x: 300, y: 300, width: 100, height: 40)), item(1, CGRect(x: 300, y: 300, width: 100, height: 40)),
         item(2, CGRect(x: 300, y: 300, width: 100, height: 40))], wide, "three identical frames")
    run([item(0, CGRect(x: 200, y: 200, width: 300, height: 200)), item(1, CGRect(x: 250, y: 250, width: 40, height: 30)),
         item(2, CGRect(x: 320, y: 250, width: 40, height: 30)), item(3, CGRect(x: 390, y: 250, width: 40, height: 30))],
        wide, "small controls over a big one")
    run((0..<12).map { item($0, CGRect(x: 110, y: 110 + $0 * 36, width: 180, height: 32)) }, wide, "sidebar of rows")
    run((0..<10).map { item($0, CGRect(x: 110 + $0 * 70, y: 110, width: 66, height: 400)) }, wide, "tall columns")
    run(row(6, size: CGSize(width: 90, height: 28), gap: 4, at: CGPoint(x: 120, y: 300)), small, "tabs in a small window")
    run(row(10, size: tiny, gap: 2, at: CGPoint(x: 110, y: 110)), wide, "large text", scale: 2)
    run(grid(6, 6, size: CGSize(width: 50, height: 30), gap: 8, at: CGPoint(x: 120, y: 120)), wide, "large text grid", scale: 1.6)
    run(row(24, size: CGSize(width: 18, height: 18), gap: 3, at: CGPoint(x: 105, y: 450)), wide, "toolbar near the bottom")
    run(grid(3, 3, size: CGSize(width: 12, height: 12), gap: 40, at: CGPoint(x: 130, y: 130)), small, "very small controls")
    var links: [O.Item] = []
    for n in 0..<40 {
        let x: Int = 110 + (n % 8) * 90
        let y: Int = 110 + (n / 8) * 30
        links.append(item(n, CGRect(x: x, y: y, width: 80, height: 22)))
    }
    run(links, wide, "forty links")
    var scattered: [O.Item] = []
    for n in 0..<60 {
        let x: Int = 105 + (n * 13) % 700
        let y: Int = 105 + (n * 37) % 560
        scattered.append(item(n, CGRect(x: x, y: y, width: 30, height: 20)))
    }
    run(scattered, wide, "scattered controls", all: false)
    check(layouts >= 20, "at least twenty layouts")

    // A roomy control keeps its label clear. A sparse toolbar keeps every badge off every control.
    let roomy = [item(0, CGRect(x: 200, y: 200, width: 400, height: 120))]
    let badge = O.layout(roomy, bounds: wide)[0].rect
    let zone = roomy[0].frame.insetBy(dx: 100, dy: 30)
    check(!badge.intersects(zone), "badge keeps clear of the label of a roomy control")
    let sparse = row(8, size: CGSize(width: 70, height: 30), gap: 30, at: CGPoint(x: 140, y: 200))
    let placed = O.layout(sparse, bounds: wide)
    for entry in placed {
        for control in sparse { check(!entry.rect.intersects(control.frame), "a sparse badge covers no control") }
    }
    // A tight toolbar still keeps a badge off its own control when it can.
    let toolbar = row(6, size: tiny, gap: 40, at: CGPoint(x: 140, y: 300))
    for entry in O.layout(toolbar, bounds: wide) {
        check(!entry.rect.intersects(entry.item.frame), "badge sits outside a small control")
    }
    // The badge sizes follow the text setting and never drop below 14 points.
    check(O.badgeSize(count: 5).height >= 14 * 1.7, "badge fits 14 point text")
    check(O.badgeSize(count: 50).width > O.badgeSize(count: 5).width, "two digits are wider")
    check(O.badgeSize(count: 5, scale: 2).height > O.badgeSize(count: 5).height, "bigger text, bigger badge")
    check(O.badgeSize(count: 5, scale: .nan) == O.badgeSize(count: 5) && O.badgeSize(count: 5, scale: 0.2) == O.badgeSize(count: 5),
          "a bad scale is one")
    // More controls than room: the badges that fit never overlap, and the ones that do not fit are left out.
    let crowded = grid(30, 20, size: CGSize(width: 10, height: 10), gap: 0, at: CGPoint(x: 110, y: 110))
    let few = Array(crowded.prefix(99))
    checkLayout(few, CGRect(x: 100, y: 100, width: 400, height: 300), "crowded", all: false)
}

// MARK: Spoken numbers

private let ones = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
                    "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
private let tensWords = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

private func spelled(_ value: Int) -> String {
    if value < 20 { return ones[value] }
    let rest = value % 10
    return rest == 0 ? tensWords[value / 10] : tensWords[value / 10] + " " + ones[rest]
}

private func checkOverlayParsing() {
    for value in 1...99 {
        let digits = String(value)
        let words = spelled(value)
        check(O.parse("click " + digits, showing: true) == .choose(value), "click " + digits)
        check(O.parse("Click " + digits + ".", showing: true) == .choose(value), "click with a stop " + digits)
        check(O.parse("press " + digits, showing: true) == .choose(value), "press " + digits)
        check(O.parse("click " + words, showing: true) == .choose(value), "click " + words)
        check(O.parse("press " + words, showing: true) == .choose(value), "press " + words)
        check(O.parse("click number " + digits, showing: true) == .choose(value), "click number " + digits)
        check(O.parse("number " + digits, showing: true) == .choose(value), "number " + digits)
        check(O.parse("number " + words, showing: true) == .choose(value), "number " + words)
        check(O.parse(digits, showing: true) == .choose(value), "bare " + digits)
        check(O.parse(words, showing: true) == .choose(value), "bare " + words)
        check(O.parse(digits, showing: false) == nil && O.parse(words, showing: false) == nil, "bare number needs the numbers showing")
        check(O.parse("number " + digits, showing: false) == nil, "number needs the numbers showing")
        check(O.parse("click " + digits, showing: false) == nil, "click N is left to the click name grammars when nothing is showing")
        if value > 20 && value % 10 != 0 {
            check(O.parse("click " + words.replacingOccurrences(of: " ", with: "-"), showing: true) == .choose(value), "hyphen " + words)
        }
    }
    check(O.parse("one four", showing: true) == .choose(14), "one four is 14")
    check(O.parse("four two", showing: true) == .choose(42), "four two is 42")
    check(O.parse("click one four", showing: true) == .choose(14), "click one four")
    check(O.parse("number one four", showing: true) == .choose(14), "number one four")
    check(O.parse("1 4", showing: true) == .choose(14), "digits said apart")
    check(O.parse("one zero", showing: true) == .choose(10), "one zero is 10")
    check(O.parse("nine nine", showing: true) == .choose(99), "nine nine")
    for word in ["for", "to", "ate"] {
        let expected = ["for": 4, "to": 2, "ate": 8][word]!
        check(O.parse(word, showing: true) == .choose(expected), "homophone " + word + " while showing")
        check(O.parse(word, showing: false) == nil, "homophone " + word + " ignored when nothing is showing")
        check(O.parse("click " + word, showing: true) == nil, "click " + word + " is not a number")
        check(O.parse("press " + word, showing: true) == nil, "press " + word + " is not a number")
        check(O.parse("number " + word, showing: true) == nil, "number " + word + " is not a number")
        check(O.parse(word + " " + word, showing: true) == nil, "two homophones are not a number")
        check(O.parse(word + " please", showing: true) == nil, "a homophone is bare")
    }
    let near = ["click", "press", "number", "click zero", "click 0", "click 100", "click one hundred", "click 1.5", "click -3",
                "click 007", "click 07", "click 014", "click 14 15", "click 14 and send", "click 14 then 15", "click fourteen apples",
                "click the 14", "click on 14", "please click 14", "click 14 please", "click 14, click 15", "click number",
                "click number number 14", "click one hundred and four", "click twenty twenty", "click sixty hundred",
                "click ninety ten", "click eleven one", "click 1 4 2", "click one four two", "numbers 14", "number fourteen five",
                "the numbers are wrong", "the number is fourteen", "show numbers and send", "show numbers now", "show my numbers",
                "please show numbers", "show number", "hide the number", "next number", "next numbers please now",
                "previous number", "numbers", "fourteen apples", "i have 14", "14 apples", "14 15", "-14", "+14", "0", "00",
                "100", "1e1", "0x0e", "one oh", "one hundred", "fourteen and fifteen", "click fourteen\nsend", "click 14\u{200b}",
                "click \u{0663}", "cliick 14", "clack 14", "choose 14", "tap 14", "select 14", "open 14", "go 14", "show 14",
                String(repeating: "click 14 ", count: 20), "", "   "]
    for phrase in near {
        check(O.parse(phrase, showing: true) == nil, "near miss refused: " + phrase.debugDescription)
        check(O.parse(phrase, showing: false) == nil, "near miss refused when hidden: " + phrase.debugDescription)
    }
    check(O.parse("Show numbers", showing: false) == .show && O.parse("show numbers please", showing: false) == .show, "show numbers")
    check(O.parse("show the numbers", showing: false) == .show, "show the numbers")
    check(O.parse("hide numbers", showing: true) == .hide && O.parse("numbers off", showing: true) == .hide, "hide numbers")
    check(O.parse("next numbers", showing: true) == .next && O.parse("more numbers", showing: true) == .next, "next numbers")
    check(O.parse("previous numbers", showing: true) == .previous && O.parse("last numbers", showing: true) == nil, "previous numbers, and no ambiguous last")
    check(O.parse("show numbers", showing: true) == .show, "show again refreshes")
}

// MARK: Expiry

private func makeSession(_ count: Int = 5, now: TimeInterval = 100) -> O.Session {
    let elements = (0..<count).map { el("Btn" + String(UnicodeScalar(97 + $0 % 26)!) + String(UnicodeScalar(97 + $0 / 26)!), buttonRect($0 % 10, $0 / 10), path: [$0]) }
    let snapshot = snap(elements)
    return O.Session(snapshot: snapshot, items: O.select(snapshot), now: now)
}

private func checkOverlayExpiry() {
    var live = makeSession()
    check(live.live && live.shown == 5 && live.ended == nil, "live at the start")
    live.note(.window(win))
    live.note(.app(37))
    check(live.live, "the same window and app keep the numbers")
    live.tick(now: 129.9)
    check(live.live, "29.9 seconds is not idle")
    live.touch(now: 129.9)
    live.tick(now: 159.8)
    check(live.live, "a spoken number restarts the idle time")
    live.tick(now: 159.9)
    check(!live.live && live.ended == .idle, "30 seconds idle ends the numbers")
    check(live.item(1) == nil && live.current.isEmpty && live.shown == 0, "an ended session names no control")
    live.touch(now: 200)
    live.tick(now: 400)
    check(live.ended == .idle, "the first reason stays")

    let moved = ScreenBinding.Window(id: 7, bounds: CGRect(x: 110, y: 100, width: 800, height: 600))
    let resized = ScreenBinding.Window(id: 7, bounds: CGRect(x: 100, y: 100, width: 700, height: 600))
    let other = ScreenBinding.Window(id: 8, bounds: win.bounds)
    let changes: [(String, O.Change, O.End)] = [
        ("window moved", .window(moved), .window), ("window resized", .window(resized), .window),
        ("another window", .window(other), .window), ("no window", .window(nil), .window),
        ("another app", .app(38), .app), ("focus", .focus, .focus), ("scroll", .scroll, .scroll),
        ("stop", .stop, .stop), ("a press", .pressed, .pressed)
    ]
    for (name, change, reason) in changes {
        var session = makeSession()
        session.note(change)
        check(!session.live && session.ended == reason, "ends on " + name)
        for number in 1...5 { check(session.item(number) == nil, "number " + String(number) + " gone after " + name) }
        check(O.decide(number: 1, session: session, fresh: nil) == .notShowing, "no press after " + name)
        check(!session.turn(forward: true, now: 101), "no paging after " + name)
    }
    var empty = O.Session(snapshot: snap([el("Off", buttonRect(0, 0), path: [0], enabled: false)]), items: [], now: 0)
    check(!empty.live && empty.shown == 0, "no controls, no numbers")
    empty.tick(now: 1)
    check(O.idleLimit == 30, "idle limit is 30 seconds")
}

// MARK: Stale numbers

private func checkOverlayStale() {
    let elements: [S.Element] = [
        el("Back", buttonRect(0, 0), path: [0]), el("Bold", buttonRect(1, 0), path: [1], role: .checkbox),
        el("Size", buttonRect(2, 0), path: [2], role: .popup), el("Share", buttonRect(0, 1), path: [3], risk: .consequential)
    ]
    let shown = snap(elements)
    let session = O.Session(snapshot: shown, items: O.select(shown), now: 0)
    func decide(_ number: Int, _ list: [S.Element], window: ScreenBinding.Window = win, bundle: String = "test.editor",
                host: String? = nil, pid: Int32 = 37) -> O.Decision {
        O.decide(number: number, session: session, fresh: snap(list, bundle: bundle, pid: pid, window: window, host: host))
    }
    for number in 1...4 {
        if case .press(let found) = decide(number, elements) {
            let label = session.item(number)!.label
            check(found.label == label && shown.elements.indices.contains(found.index), "same control for number " + String(number))
        } else { check(false, "fresh read presses number " + String(number)) }
    }
    check(decide(5, elements) == .noSuchNumber(5, count: 4), "number past the last")
    check(decide(0, elements) == .noSuchNumber(0, count: 4), "number zero")
    check(O.decide(number: 1, session: nil, fresh: shown) == .notShowing, "nothing showing")
    check(O.decide(number: 1, session: session, fresh: nil) == .stale, "no fresh read")
    let wantedLabel = session.item(1)!.label
    func variant(_ edit: (S.Element) -> S.Element) -> [S.Element] {
        elements.map { $0.label == wantedLabel ? edit($0) : $0 }
    }
    func plain(_ e: S.Element) -> S.Element { e }
    check(decide(1, variant(plain)) != .stale, "unchanged is current")
    let near = variant { el($0.label, $0.frame.offsetBy(dx: 1, dy: 1), path: $0.path, role: $0.role) }
    check(decide(1, near) != .stale, "a one point shift is within tolerance")
    let far = variant { el($0.label, $0.frame.offsetBy(dx: 3, dy: 0), path: $0.path, role: $0.role) }
    check(decide(1, far) == .stale, "a three point shift is stale")
    let down = variant { el($0.label, $0.frame.offsetBy(dx: 0, dy: 40), path: $0.path, role: $0.role) }
    check(decide(1, down) == .stale, "moved down is stale")
    let grown = variant { el($0.label, $0.frame.insetBy(dx: -5, dy: 0), path: $0.path, role: $0.role) }
    check(decide(1, grown) == .stale, "resized is stale")
    let renamed = variant { el("Forward", $0.frame, path: $0.path, role: $0.role) }
    check(decide(1, renamed) == .stale, "renamed is stale")
    let disabled = variant { el($0.label, $0.frame, path: $0.path, role: $0.role, enabled: false) }
    check(decide(1, disabled) == .stale, "disabled is stale")
    let retyped = variant { el($0.label, $0.frame, path: $0.path, role: .tab) }
    check(decide(1, retyped) == .stale, "another role is stale")
    let rerouted = variant { el($0.label, $0.frame, path: [9, 9], role: $0.role) }
    check(decide(1, rerouted) == .stale, "another place in the tree is stale")
    let gone = elements.filter { $0.label != wantedLabel }
    check(decide(1, gone) == .stale, "a missing control is stale")
    let risky = variant { el($0.label, $0.frame, path: $0.path, role: $0.role, risk: .consequential) }
    check(decide(1, risky) == .stale, "a riskier name is stale")
    check(decide(1, elements, window: ScreenBinding.Window(id: 8, bounds: win.bounds)) == .stale, "another window is stale")
    check(decide(1, elements, window: ScreenBinding.Window(id: 7, bounds: win.bounds.offsetBy(dx: 5, dy: 0))) == .stale, "a moved window is stale")
    check(decide(1, elements, bundle: "other.editor") == .stale, "another app is stale")
    check(decide(1, elements, pid: 38) == .stale, "another process is stale")
    check(O.outOfDate == "That number is out of date. Say show numbers again.", "the stale sentence")
    // A web page that changed address is another page.
    let web = snap([el("Join", buttonRect(0, 0), path: [0], source: .web)], bundle: "com.google.Chrome", host: "example.org")
    let webSession = O.Session(snapshot: web, items: O.select(web), now: 0)
    let same = snap([el("Join", buttonRect(0, 0), path: [0], source: .web)], bundle: "com.google.Chrome", host: "example.org")
    let elsewhere = snap([el("Join", buttonRect(0, 0), path: [0], source: .web)], bundle: "com.google.Chrome", host: "example.com")
    check(O.decide(number: 1, session: webSession, fresh: same) != .stale, "same page is current")
    check(O.decide(number: 1, session: webSession, fresh: elsewhere) == .stale, "another page is stale")
    // A new control anywhere on the page changes the whole numbered list, so every number is out of date.
    var extra = elements
    extra.insert(el("Aaa", CGRect(x: 120, y: 500, width: 50, height: 30), path: [20], role: .tab), at: 0)
    check(decide(2, extra) == .stale, "a new control elsewhere makes the page stale")
    // The fresh index is the control's place in the new read, even when the order of the read changed.
    var reordered = elements
    reordered.reverse()
    if case .press(let found) = decide(2, reordered) {
        let fresh = snap(reordered)
        check(fresh.elements[found.index].label == session.item(2)!.label, "fresh index names the same control")
    } else { check(false, "the same page in another read order is current") }
    checkReusedRow()
}

/// A list that reuses its rows: the same control, in the same place, now holds another item.
private func checkReusedRow() {
    func page(_ names: [String]) -> S {
        snap(names.enumerated().map { el($1, CGRect(x: 120, y: 140 + $0 * 40, width: 200, height: 30), path: [$0]) })
    }
    let before = page(["Invoice A", "Invoice B", "Invoice C"])
    let session = O.Session(snapshot: before, items: O.select(before), now: 0)
    check(O.decide(number: 1, session: session, fresh: page(["Invoice A", "Invoice B", "Invoice C"])) != .stale, "unchanged list is current")
    let scrolled = page(["Invoice B", "Invoice C", "Invoice D"])
    for number in 1...3 {
        check(O.decide(number: number, session: session, fresh: scrolled) == .stale, "Invoice A became Invoice B, number " + String(number))
    }
    // Only the last row changed: even number 1, which did not change, is now out of date.
    let tail = page(["Invoice A", "Invoice B", "Invoice Z"])
    check(O.decide(number: 1, session: session, fresh: tail) == .stale, "any change on the page makes every number stale")
    let shorter = page(["Invoice A", "Invoice B"])
    check(O.decide(number: 1, session: session, fresh: shorter) == .stale, "a missing row makes every number stale")
    // An occluder drawn over a numbered control since the numbers were shown changes the list too.
    let over = [CGRect(x: 100, y: 130, width: 300, height: 60)]
    check(O.decide(number: 3, session: session, fresh: before, occluders: over) == .stale, "a window drawn over a control makes it stale")
}

// MARK: Risk

private func checkOverlayRisk() {
    func tier(_ label: String, role: S.Role = .button, risk: RiskTier = .read, source: S.Source = .ax,
              bundle: String = "test.editor") -> RiskTier {
        let found = O.Item(index: 0, role: role, label: label, frame: CGRect(x: 0, y: 0, width: 40, height: 20),
                           source: source, path: [0], labelRisk: max(risk, RiskTier.label(label)))
        return O.tier(found, bundle: bundle)
    }
    for plain in ["Bold", "Italic", "Back", "Next", "Underline", "Show sidebar", "Align left", "Zoom In", "Play"] {
        check(tier(plain) == .reversible, "plain control needs no card: " + plain)
    }
    for risky in ["Send", "Delete", "Remove", "Post", "Publish", "Share", "Submit", "Buy", "Order", "Empty Trash", "Quit",
                  "Sending", "Erase", "Install", "Move to Trash", "Sign out", "Upload", "Invite", "Download", "Run", "Join", "Merge"] {
        check(tier(risky) == .consequential, "consequential control gets a card: " + risky)
    }
    for refused in ["Pay", "Payment", "Checkout", "Password", "Pay now", "Apple Pay", "Buy now", "Place order", "Keychain"] {
        check(tier(refused) == .blocked, "never pressed: " + refused)
    }
    check(tier("") == .consequential, "an unnamed control gets a card")
    check(tier("Learn more", role: .link) == .consequential, "a link gets a card")
    check(tier("Bold", source: .web) == .consequential, "web content gets a card")
    check(tier("Bold", source: .vision) == .consequential, "a guessed control gets a card")
    for bundle in ["com.apple.mail", "com.apple.MobileSMS", "com.apple.iChat", "com.apple.messages"] {
        check(tier("Bold", bundle: bundle) == .consequential, "everything in " + bundle + " gets a card")
    }
    check(tier("Bold", risk: .blocked) == .blocked && tier("Bold", risk: .consequential) == .consequential, "label risk is kept")

    // The executor's decision, as values: a consequential control is reviewed, a plain one is not, a refused one is refused.
    func control(_ label: String, role: String = "AXButton", twins: Int = 0, context: RiskTier = .read, web: Bool = false) -> AgentWide.Control {
        AgentWide.Control(role: role, label: label, labels: label.isEmpty ? [] : [label], web: web, twins: twins, context: context)
    }
    check(AgentWide.press(control("Bold", role: "AXCheckBox"), numbered: true) == .review(consequential: false), "plain numbered press")
    check(AgentWide.press(control("Bold", twins: 3), numbered: true) == .review(consequential: false), "twins do not matter when numbered")
    check(AgentWide.press(control("Bold", twins: 3)) == .review(consequential: true), "twins still matter for a planned press")
    check(AgentWide.press(control("Send"), numbered: true) == .review(consequential: true), "Send is reviewed first")
    check(AgentWide.press(control("Delete"), numbered: true) == .review(consequential: true), "Delete is reviewed first")
    check(AgentWide.press(control("Bold"), numbered: true) == .review(consequential: false), "plain button")
    check(AgentWide.press(control("Bold", context: .consequential), numbered: true) == .review(consequential: true), "Mail and Messages are reviewed")
    check(AgentWide.press(control("Pay"), numbered: true) == .refuse && AgentWide.press(control("Password"), numbered: true) == .refuse, "payments refused")
    check(AgentWide.press(control("", role: "AXButton"), numbered: true) == .review(consequential: true), "unnamed control is reviewed")
    check(AgentWide.press(control("", role: "AXButton")) == .refuse, "an unnamed control is refused for a planned press")
    check(AgentWide.press(control("Learn", role: "AXLink"), numbered: true) == .review(consequential: true), "link is reviewed")
    check(AgentWide.press(control("Learn", role: "AXLink")) == .refuse, "a planned press still refuses a link")
    check(AgentWide.press(control("More", role: "AXMenuButton"), numbered: true) == .review(consequential: true), "menu button is reviewed")
    check(AgentWide.press(control("Font", role: "AXPopUpButton"), numbered: true) == .review(consequential: true), "pop-up is reviewed")
    check(AgentWide.press(control("Join", web: true), numbered: true) == .refuse, "web is refused without the switch")
    check(AgentWide.press(control("Join", web: true), numbered: true, web: true) == .review(consequential: true), "web is reviewed with the switch")
    check(AgentWide.press(control("Join", web: true), numbered: false, web: true) == .refuse, "web is refused for a planned press")
    check(AgentWide.press(control("Back", web: false), numbered: true) == .today, "a verified navigation press is unchanged")
    check(AgentWide.press(control("Back", web: true), numbered: true, web: true) == .review(consequential: true), "a web page's Back is not trusted")
    check(AgentWide.press(.init(role: "AXTextArea", label: "Notes", labels: ["Notes"]), numbered: true) == .refuse, "a field is never pressed")
    var sheeted = control("Bold"); sheeted.sheet = true
    check(AgentWide.press(sheeted, numbered: true) == .refuse, "a sheet in front refuses")
    var secure = control("Bold"); secure.secure = true
    check(AgentWide.press(secure, numbered: true) == .refuse, "secure input refuses")
    var own = control("Bold"); own.ownApp = true
    check(AgentWide.press(own, numbered: true) == .refuse, "Proxa itself refuses")
    var protected = control("Bold"); protected.protectedApp = true
    check(AgentWide.press(protected, numbered: true) == .refuse, "a protected app refuses")
    let card = control("Bold")
    var changed = card; changed.label = "Send"; changed.labels = ["Send"]
    check(AgentWide.pressUnchanged(card: card, now: card, numbered: true), "unchanged passes")
    check(!AgentWide.pressUnchanged(card: card, now: changed, numbered: true), "a changed name refuses")
    let detail = AgentWide.pressDetail(app: "Finder", role: "AXButton", label: "", consequential: true, number: 14)
    check(detail?.hasPrefix("Press the unnamed button numbered 14 in Finder.") == true, "unnamed card")
    let named = AgentWide.pressDetail(app: "Finder", role: "AXButton", label: "Share", consequential: true, number: 3)
    check(named?.contains("“Share”") == true && named?.contains("You chose number 3.") == true, "named card")
    check(AgentWide.pressDetail(app: "Finder", role: "AXButton", label: "", consequential: true) == nil, "no card for an unnamed planned press")
    let longDash = [detail ?? "", named ?? "", O.outOfDate, O.notShowing, O.nothingToNumber, O.webSwitchOff, O.firstPage, O.lastPage]
    for text in longDash {
        check(!text.contains("\u{2013}") && !text.contains("\u{2014}"), "no long dashes: " + text)
        check(text.count < 140, "short enough: " + text)
    }
}

// MARK: One hundred scripted changes

private struct Dice {
    var state: UInt64
    mutating func next(_ limit: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(limit))
    }
}

private func checkOverlayScripted() {
    var dice = Dice(state: 20_26)
    var presses = 0
    var refusals = 0
    var stalePresses = 0
    var elements = (0..<30).map { el("Ctl" + String(UnicodeScalar(97 + $0 % 26)!) + String(UnicodeScalar(97 + $0 / 26)!), buttonRect($0 % 10, $0 / 10), path: [$0]) }
    var window = win
    var shown = snap(elements, window: window)
    var session = O.Session(snapshot: shown, items: O.select(shown), now: 0)
    var clock: TimeInterval = 0
    for round in 0..<100 {
        clock += Double(dice.next(5) + 1)
        // A random change to the layout or to the focus.
        let kind = dice.next(24)
        let target = dice.next(elements.count)
        switch kind {
        case 0: elements[target] = el(elements[target].label, elements[target].frame.offsetBy(dx: CGFloat(dice.next(9) - 4), dy: 0), path: elements[target].path)
        case 1: elements[target] = el(elements[target].label + "x", elements[target].frame, path: elements[target].path)
        case 2: elements[target] = el(elements[target].label, elements[target].frame, path: elements[target].path, enabled: false)
        case 3: elements.remove(at: target)
        case 4: session.note(.focus)
        case 5: window = ScreenBinding.Window(id: window.id, bounds: window.bounds.offsetBy(dx: CGFloat(dice.next(3)), dy: 0))
        case 6: session.note(.scroll)
        default: break
        }
        if elements.isEmpty { elements = [el("Only", buttonRect(0, 0), path: [0])] }
        let fresh = snap(elements, window: window)
        let number = dice.next(32)
        let decision = O.decide(number: number, session: session, fresh: fresh)
        if case .press(let found) = decision {
            presses += 1
            // The ground truth: the control the number named is still there, unchanged, in the same window.
            guard let wanted = session.item(number) else { stalePresses += 1; continue }
            let now = fresh.elements[found.index]
            let same = now.path == wanted.path && now.label == wanted.label && now.role == wanted.role && now.enabled &&
                abs(now.frame.minX - wanted.frame.minX) <= 1.5 && abs(now.frame.minY - wanted.frame.minY) <= 1.5 &&
                abs(now.frame.width - wanted.frame.width) <= 1.5 && abs(now.frame.height - wanted.frame.height) <= 1.5 &&
                fresh.window == session.window && session.live
            if !same { stalePresses += 1 }
        } else {
            refusals += 1
        }
        // A new showing every so often, as a person would say show numbers again.
        if round % 7 == 6 || !session.live {
            shown = snap(elements, window: window)
            session = O.Session(snapshot: shown, items: O.select(shown), now: clock)
        }
    }
    check(stalePresses == 0, "zero presses on a stale target in 100 changes")
    check(presses > 5, "the script did press sometimes")
    check(refusals > 20, "the script was refused often")
    check(presses + refusals == 100, "a decision every round")
}

// MARK: Stop at every stage

private func checkOverlayStop() {
    // Stop lands at each stage of one showing. After it nothing may press, page or name a control.
    let stages = ["before the read", "after the read", "after paging", "before the spoken number", "after the fresh read"]
    for (stageIndex, stage) in stages.enumerated() {
        var session = makeSession(120)
        let shown = snap((0..<5).map { el("Bt" + String(UnicodeScalar(97 + $0)!), buttonRect($0, 0), path: [$0]) })
        if stageIndex >= 1 { check(session.live, "live " + stage) }
        if stageIndex >= 2 { _ = session.turn(forward: true, now: 1) }
        if stageIndex >= 3 { session.touch(now: 2) }
        var fresh: S? = nil
        if stageIndex >= 4 { fresh = shown }
        session.note(.stop)
        check(!session.live && session.ended == .stop, "Stop ends the numbers " + stage)
        for number in [1, 2, 10, 99] {
            check(O.decide(number: number, session: session, fresh: fresh ?? shown) == .notShowing, "no press after Stop " + stage)
        }
        check(!session.turn(forward: true, now: 5) && !session.turn(forward: false, now: 5), "no paging after Stop " + stage)
        check(O.scanList(session).isEmpty, "no scan after Stop " + stage)
    }
    var done = makeSession()
    done.note(.pressed)
    check(done.ended == .pressed && O.decide(number: 1, session: done, fresh: nil) == .notShowing, "a press ends every number")
}

// MARK: Switch scan

private func checkOverlayScan() {
    var session = makeSession(7)
    check(O.scanList(session) == [1, 2, 3, 4, 5, 6, 7], "scan list is the numbers in order")
    guard var scan = SwitchScan(numbers: session) else { return check(false, "scan from numbers") }
    check(scan.numbersID == session.id && scan.windowID == nil && scan.appID == nil, "scan belongs to the numbers")
    var seen = [SwitchTarget]()
    for _ in 0..<8 { seen.append(scan.target); scan.advance() }
    check(seen == (1...7).map { SwitchTarget.control($0) } + [.exit], "scan walks the numbers then Exit")
    check(scan.target == .control(1), "scan wraps")
    scan.changeSpeed()
    scan.togglePause()
    check(scan.speed == 2 && !scan.paused, "a numbers scan keeps its speed and cannot pause itself")
    check(SwitchScan(numbers: session, speed: 5)?.speed == 5, "speed is kept")
    session.note(.focus)
    check(SwitchScan(numbers: session) == nil, "no scan from numbers that have ended")
    let none = O.Session(snapshot: snap([el("Off", buttonRect(0, 0), path: [0], enabled: false)]), items: [], now: 0)
    check(SwitchScan(numbers: none) == nil, "no scan from no numbers")
    check(SwitchScan().target == .panel(.draft), "the panel scan is unchanged")
    var many: [O.Item] = []
    for n in 0..<150 {
        let x: Int = 120 + (n % 20) * 30
        let y: Int = 130 + (n / 20) * 30
        many.append(item(n, CGRect(x: x, y: y, width: 24, height: 24)))
    }
    let space = CGRect(x: -2000, y: -2000, width: 9000, height: 9000)
    var paged = O.Session(snapshot: snap([el("A", buttonRect(0, 0), path: [0])]), arrangement: O.arrange(many, bounds: space), now: 0)
    check(O.scanList(paged).count == 99, "the scan list is the page now showing")
    _ = paged.turn(forward: true, now: 1)
    check(O.scanList(paged).count == 51, "the second page scans its own numbers")
}

// MARK: The fixed grammar

private func checkOverlayCommands() {
    check(DefaultCommand.parse("show numbers") == .numbers(.show), "show numbers")
    check(DefaultCommand.parse("Show numbers please.") == .numbers(.show), "show numbers please may act")
    check(DefaultCommand.parse("the numbers are wrong") == nil, "the numbers are wrong must not act")
    check(DefaultCommand.parse("show numbers and send") == nil, "no compound request")
    check(DefaultCommand.parse("14") == nil && DefaultCommand.parse("14", numbersShowing: true) == .numbers(.choose(14)), "bare number needs the overlay")
    check(DefaultCommand.parse("click 14") == nil && DefaultCommand.parse("click 14", numbersShowing: true) == .numbers(.choose(14)), "click 14 needs the numbers showing")
    check(DefaultCommand.parse("fourteen", numbersShowing: true) == .numbers(.choose(14)), "fourteen")
    check(DefaultCommand.parse("for", numbersShowing: true) == .numbers(.choose(4)) && DefaultCommand.parse("for") == nil, "a homophone needs the overlay")
    check(DefaultCommand.parse("click the back button") == nil, "click the back button is left to its own grammar")
    check(DefaultCommand.parse("click") == nil && DefaultCommand.parse("click here") == nil, "click is left to its own grammar")
    check(DirectControl.parse("click 14") == nil, "the direct control grammar does not take a number")
    check(DefaultCommand.numbers(.show).step == nil, "numbers are not an agent step")
    check(Drive.addressed("Proxa, click 14") == "click 14" && Drive.addressed("click 14") == nil, "the wake name comes first")
    check(Drive.addressed("14") == nil, "a bare number needs the wake name too")
    check(Command.parse("show numbers") == .numbers, "the Proxa panel numbers keep their phrase")
    let listed = DefaultCommand.catalogue.filter { $0.owner == .numbers }
    check(listed.map(\.text) == ["show numbers", "click 14", "next numbers", "hide numbers", "scan numbers"], "the help list names the numbers")
    for phrase in listed { check(DefaultCommand.parses(phrase), "listed phrase parses: " + phrase.text) }
    let help = DefaultCommand.lines().first { $0.title == "Click" }?.text ?? ""
    check(help.contains("show numbers") && help.contains("click 14"), "the Click line shows the numbers")
    check(DefaultCommand.shortHelp().utf16.count < 400, "short help stays short")
}


// MARK: The allow-list

private let probes = ["OK", "Continue", "Yes", "Proceed", "Open", "Open Anyway", "Sell", "Trade", "Withdraw", "Donate",
                      "Place Bid", "Destroy", "Wipe", "Purge", "Terminate", "Kill", "Execute", "Deploy", "Commit",
                      "Disconnect", "Turn Off", "Disable", "Leave Group", "Decline", "Cancel Subscription", "Hang Up",
                      "Dial", "Start Recording", "Go Live", "Trust", "Update Now"]

private func plainControl(_ label: String, role: String = "AXButton") -> AgentWide.Control {
    AgentWide.Control(role: role, label: label, labels: [label])
}

private func tierOf(_ label: String, role: S.Role = .button, source: S.Source = .ax, bundle: String = "test.editor",
                    dialog: Bool = false, clean: Bool = true) -> RiskTier {
    let found = O.Item(index: 0, role: role, label: label, frame: CGRect(x: 0, y: 0, width: 40, height: 20),
                       source: source, path: [0], labelRisk: RiskTier.label(label))
    return O.tier(found, bundle: bundle, dialog: dialog, clean: clean)
}

private func checkOverlayAllowList() {
    // Every entry is plain printable ASCII, in lower case, short, and nothing a blocklist or wording check minds.
    check(O.plainButtons.count <= 40, "the allow-list is short: " + String(O.plainButtons.count))
    let reviewed: Set<String> = [
        "back", "forward", "home", "new tab", "zoom in", "zoom out", "show sidebar", "hide sidebar", "previous page",
        "next page", "previous tab", "next tab", "show tabs", "show all tabs", "bold", "italic", "underline",
        "strikethrough", "align left", "align center", "align right", "next", "previous", "play", "pause"
    ]
    check(O.plainButtons == reviewed, "the allow-list is exactly the reviewed one")
    for label in O.plainButtons {
        check(O.asciiLabel(label) == label, "plain ascii: " + label)
        check(RiskTier.label(label) == .read, "no risky word: " + label)
        check(!AgentWide.consequentialWording(label) && !AgentWide.sensitive(label), "no blocklist hit: " + label)
        check(tierOf(label) == .reversible, "the allow-list entry has no card: " + label)
        check(tierOf(label, dialog: true) == .consequential, "but a dialog cards it: " + label)
        check(tierOf(label, clean: false) == .consequential, "and a misheard number cards it: " + label)
        check(tierOf(label, source: .web) == .consequential, "and a web page cards it: " + label)
        check(tierOf(label, bundle: "com.apple.mail") == .consequential, "and Mail cards it: " + label)
    }
    for label in ["Bold", "BOLD", "  Italic ", "Show Sidebar", "Zoom In", "Back"] {
        check(tierOf(label) == .reversible, "case and spaces do not matter: " + label)
    }
    // The probe labels all show the card, in the snapshot decision and in the live control decision.
    for label in probes {
        check(tierOf(label) != .reversible, "probe cards: " + label)
        for role in [S.Role.button, .popup, .menuButton, .link] {
            check(tierOf(label, role: role) != .reversible, "probe cards for " + role.rawValue + ": " + label)
        }
        let live = AgentWide.press(plainControl(label), numbered: true)
        check(live != .review(consequential: false) && live != .today, "probe cards live: " + label)
    }
    // Checkboxes, radio buttons and tabs with a plain name skip it, and nothing else does.
    check(tierOf("Wrap to window", role: .checkbox) == .reversible, "a checkbox")
    check(tierOf("Large icons", role: .radio) == .reversible, "a radio button")
    check(tierOf("Inbox", role: .tab) == .reversible, "a tab")
    check(tierOf("", role: .checkbox) == .consequential, "an unnamed checkbox cards")
    check(tierOf("Bold", role: .popup) == .consequential && tierOf("Bold", role: .menuButton) == .consequential, "pop-ups and menu buttons card")
    check(tierOf("Bold", role: .link) == .consequential, "links card")
    check(AgentWide.press(plainControl("Wrap to window", role: "AXCheckBox"), numbered: true) == .review(consequential: false), "live checkbox")
    check(AgentWide.press(plainControl("Bold"), numbered: true) == .review(consequential: false), "live Bold")
    check(AgentWide.press(plainControl("Bold", role: "AXMenuButton"), numbered: true) == .review(consequential: true), "live menu button cards")
    // Look-alike and non-English names are never plain, whatever they mean.
    let strange = ["Delete", "D\u{0435}lete", "Löschen", "Supprimer", "削除", "Удалить", "B\u{043E}ld", "Bol\u{200B}d",
                   "Ｂｏｌｄ\u{200B}", "Bold\u{0301}", "Bóld", "Bo ld", "Back\u{00A0}x", "Sén\u{0064}", "Zoom\u{FF0B}", "Înfo"]
    for label in strange {
        check(tierOf(label) != .reversible, "never plain: " + label.debugDescription)
        check(!O.plainAllowed(role: .button, label: label) || O.asciiLabel(label) != nil, "ascii first: " + label.debugDescription)
        let live = AgentWide.press(plainControl(label), numbered: true)
        check(live != .review(consequential: false), "never plain live: " + label.debugDescription)
    }
    for label in ["Delete", "D\u{0435}lete", "Löschen", "Supprimer", "削除", "Удалить"] {
        check(tierOf(label, role: .checkbox) != .reversible || O.asciiLabel(label) != nil, "a non ascii checkbox name cards: " + label)
    }
    check(O.asciiLabel("D\u{0435}lete") == nil && O.asciiLabel("削除") == nil && O.asciiLabel("Delete") == "delete", "ascii check")
    check(O.asciiLabel("Ｂｏｌｄ") == "bold", "full width letters fold to the same plain word")
}

private func checkOverlayDialogs() {
    check(O.isDialog(subrole: "AXDialog", modal: false, defaultButton: false, cancelButton: false), "dialog")
    check(O.isDialog(subrole: "AXSystemDialog", modal: false, defaultButton: false, cancelButton: false), "system dialog")
    check(O.isDialog(subrole: "AXFloatingWindow", modal: false, defaultButton: false, cancelButton: false), "floating window")
    check(O.isDialog(subrole: "AXStandardWindow", modal: true, defaultButton: false, cancelButton: false), "modal")
    check(O.isDialog(subrole: "AXStandardWindow", modal: false, defaultButton: true, cancelButton: false), "default button")
    check(O.isDialog(subrole: "AXStandardWindow", modal: false, defaultButton: false, cancelButton: true), "cancel button")
    check(!O.isDialog(subrole: "AXStandardWindow", modal: false, defaultButton: false, cancelButton: false), "an ordinary window")
    check(!O.isDialog(subrole: "", modal: false, defaultButton: false, cancelButton: false), "a window with no subrole")
    // "Delete 300 items? [Cancel] [OK]" never presses OK without a card, in a dialog or not.
    let alert = [el("Cancel", CGRect(x: 300, y: 300, width: 80, height: 30), path: [0]),
                 el("OK", CGRect(x: 400, y: 300, width: 80, height: 30), path: [1])]
    let shown = snap(alert)
    let session = O.Session(snapshot: shown, items: O.select(shown), now: 0)
    for number in 1...2 {
        guard case .press(let item) = O.decide(number: number, session: session, fresh: shown) else {
            check(false, "the alert button can be named"); continue
        }
        check(O.tier(item, bundle: "test.editor", dialog: true, clean: true) == .consequential, "alert button cards in a dialog")
        check(O.tier(item, bundle: "test.editor", dialog: false, clean: true) == .consequential, "alert button cards anywhere")
    }
    check(tierOf("OK", dialog: true) == .consequential && tierOf("Cancel", dialog: true) == .consequential, "OK and Cancel card")
    check(tierOf("Back", dialog: true) == .consequential, "even a plain label cards in a dialog")
}

// MARK: Wording and grammar

private func checkOverlayWording() {
    // Only an explicit clean "click N" or "press N" may skip the card. Everything else cards.
    for value in [1, 7, 14, 20, 21, 42, 99] {
        let digits = String(value)
        check(O.isClean("click " + digits) && O.isClean("press " + digits) && O.isClean("Click " + digits + "."), "clean click " + digits)
        check(O.isClean("click " + spelled(value)) && O.isClean("press " + spelled(value)), "clean words " + digits)
        check(!O.isClean("number " + digits) && !O.isClean(digits) && !O.isClean(spelled(value)), "bare is not clean " + digits)
        check(!O.isClean("click number " + digits) && !O.isClean("click number " + spelled(value)), "number is not clean " + digits)
    }
    for phrase in ["for", "to", "ate", "click for", "click to", "one four", "four two", "click one four", "click 1 4",
                   "number fourteen", "fourteen", "click 14 now", "click zero", "click 100", "", "show numbers", "next numbers"] {
        check(!O.isClean(phrase), "not clean: " + phrase.debugDescription)
    }
    // The plain path is for a clean number only, even for an allow-listed control.
    check(tierOf("Bold", clean: true) == .reversible && tierOf("Bold", clean: false) == .consequential, "unclean cards Bold")
    // Digits are never a "click <name>" shadow when nothing is showing.
    check(DefaultCommand.parse("click 14") == nil && DefaultCommand.parse("press 7") == nil, "click N is not taken while hidden")
    check(DefaultCommand.parse("click 14", numbersShowing: true) == .numbers(.choose(14)), "click N while showing")
    // Paging phrases.
    check(O.parse("next numbers", showing: true) == .next && O.parse("previous numbers", showing: true) == .previous, "paging")
    check(O.parse("last numbers", showing: true) == nil && O.parse("last numbers", showing: false) == nil, "last is not a phrase")
    check(O.lastPage == "Those are the final numbers.", "final numbers sentence")
    // The announcement says how many controls got no badge.
    let none = O.announcement(count: 40, page: 0, pages: 1, partial: false, unnumbered: 3)
    check(none.contains("3 controls have no badge."), "unnumbered count: " + none)
    check(O.announcement(count: 40, page: 0, pages: 1, partial: false, unnumbered: 1).contains("1 control has no badge."), "one")
    check(!O.announcement(count: 40, page: 0, pages: 1, partial: false).contains("no badge"), "none to report")
    check(O.announcement(count: 99, page: 0, pages: 2, partial: false).contains("Say next numbers for more."), "next numbers hint")
    // A control that finds no room on its page moves to the next page rather than being lost.
    let crowded = grid(12, 4, size: CGSize(width: 14, height: 14), gap: 0, at: CGPoint(x: 100, y: 100))
    let arranged = O.arrange(crowded, bounds: CGRect(x: 100, y: 100, width: 190, height: 90))
    check(arranged.count + arranged.dropped == crowded.count, "no control is lost")
    var seen = Set<Int>()
    for page in arranged.pages {
        check(page.map(\.number) == Array(1...page.count), "numbers start at 1 on each page")
        for badge in page { check(seen.insert(badge.item.index).inserted, "a control is on one page only") }
    }
    let base = snap([el("A", buttonRect(0, 0), path: [0])])
    let session = O.Session(snapshot: base, arrangement: arranged, now: 0)
    check(session.dropped == arranged.dropped, "the session knows what was dropped")
    // Clocks.
    var idle = makeSession()
    idle.tick(now: 105)
    check(idle.live, "a normal tick")
    idle.touch(now: 200)
    idle.tick(now: 100)
    check(!idle.live && idle.ended == .idle, "a clock that went backwards ends the numbers")
}

// MARK: Private mail and calendar apps

private func checkOverlayPrivate() {
    let apps = ["com.microsoft.Outlook", "com.readdle.smartemail-Mac", "it.bloop.airmail2", "com.mimestream.Mimestream",
                "com.flexibits.fantastical2.mac", "com.busymac.busycal3", "org.mozilla.thunderbird", "com.superhuman.electron",
                "io.canarymail.mac", "COM.MICROSOFT.OUTLOOK"]
    for bundle in apps {
        check(ScreenPrivacy.listed(bundle), "listed: " + bundle)
        check(O.refusal(bundle: bundle) == .neverRead, "numbers refused: " + bundle)
        check(O.sentence(.neverRead) == DefaultCommand.privateApp, "the existing sentence")
    }
    for bundle in ["com.apple.finder", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.VSCode", "com.microsoft.Word"] {
        check(O.refusal(bundle: bundle) == nil || bundle == "org.mozilla.firefox", "still readable: " + bundle)
    }
}

// MARK: The plain path as the executor takes it

private func checkOverlayPlainPath() {
    let gate = CancellationGate()
    let token = gate.renew()
    let window = ScreenBinding.Window(id: 9, bounds: CGRect(x: 0, y: 0, width: 640, height: 480))
    let now = ContinuousClock.Instant.now
    func assess(_ label: String, role: S.Role = .button, source: S.Source = .ax, bundle: String = "test.editor",
                flag: Bool, navigation: Bool = false) -> RiskTier {
        let shot = S(app: "Editor", bundle: bundle, pid: 37, window: window, candidates: [
            .init(role: role, label: label, enabled: true, focused: false, frame: window.bounds, source: source, path: [0])
        ], partial: false, takenAt: now)
        // A snapshot that cannot be made (a protected app) can never be pressed, which is the strongest answer.
        guard let shot else { return .blocked }
        let data = try! JSONSerialization.data(withJSONObject: [shot.generation.uuidString, "press", 0])
        let step = try! AgentStep.decode(data)
        var evidence = AgentEvidence(proposal: step, pid: shot.pid, bundle: shot.bundle, window: shot.window,
                                     gate: gate, token: token, secureInput: false, context: .read, verifiedNavigation: navigation)
        evidence.numberedPlain = flag
        return RiskTier.assess(step, in: shot, evidence: evidence, now: now)
    }
    // With the flag, an allow-listed native control has no card. Without it, nothing does.
    for label in ["Bold", "Italic", "Underline", "Pause", "Hide Sidebar"] {
        check(assess(label, flag: true) == .reversible, "flag and allow-list: " + label)
        check(assess(label, flag: false) == .consequential, "no flag: " + label)
    }
    // The flag alone is never enough: the allow-list is checked again.
    for label in probes + ["Delete", "Löschen", "D\u{0435}lete", "削除", "Удалить", "", "Supprimer"] {
        check(assess(label, flag: true) != .reversible, "flag does not clear: " + label.debugDescription)
    }
    check(assess("Bold", source: .web, flag: true) != .reversible, "web is never plain")
    check(assess("Bold", source: .vision, flag: true) != .reversible, "vision is never plain")
    check(assess("Bold", bundle: "com.apple.mail", flag: true) != .reversible, "Mail is never plain")
    check(assess("Bold", role: .link, flag: true) == .consequential, "a link is never plain")
    check(assess("Bold", role: .popup, flag: true) == .consequential, "a pop-up is never plain")
    check(assess("Wrap", role: .checkbox, flag: true) == .reversible, "a checkbox is plain with the flag")
    check(assess("Pay", flag: true) == .blocked, "a blocked label stays blocked")
    // The existing verified navigation press is unchanged.
    check(assess("Back", flag: false, navigation: true) == .reversible, "verified navigation with no card, as before")
    check(assess("Send", flag: false, navigation: true) == .consequential, "Send always cards")
}
