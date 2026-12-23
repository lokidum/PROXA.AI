import AppKit
import Carbon

/// Reads the main text of the front Chrome page from its accessibility web area, for "read this page" and for a
/// position fingerprint while scrolling to an edge. No network, no script, no pixels, and never a private window,
/// a secure field or a form. What this reads is data: it is spoken and shown, and never parsed as a command.
extension BrowserManual {
    /// The private-window judgement for the front window, by the shared helper (`windowPrivacy`) with the owner's
    /// real bundle, so the same table, language and version rule applies here: the flags, the title, the toolbar
    /// controls, private words on any control and, because this reader reads the page next, a Chromium browser's own
    /// new tab headline in the page. Chrome publishes no flag for Incognito or Guest and no known profile identifier,
    /// so today this is never `.notPrivate` for Chrome. `allowed` is `PrivateWindow.mayRead`.
    static func privacy<T: Tree>(_ tree: T, window: T.Node) -> (verdict: PrivateWindow.Verdict, allowed: Bool) where T.Node: Hashable {
        let judged = windowPrivacy(tree, window: window, scanPage: true)
        let allowed = judged.read && PrivateWindow.mayRead(judged.verdict, bundle: tree.bundle, install: install(tree))
        return (judged.verdict, allowed)
    }

    /// The front window's privacy signal, judged once before a scroll run. Nothing else is read.
    static func frontPrivacy<T: Tree>(_ tree: T) throws -> PrivateWindow.Signal where T.Node: Hashable {
        let (window, _) = try tree.focused()
        let judged = privacy(tree, window: window)
        guard judged.allowed || judged.verdict.signal == .privateWindow else { return .unknown }
        return judged.verdict.signal
    }

    /// What looking at the front window gave. A private signal is its own answer: it is the only case that is
    /// reported with the private-window sentence.
    enum PageLook<Node> {
        case page(area: Node, viewport: CGRect, address: String)
        case privateWindow
        case unreadable
    }

    /// The web area of the front standard window, with the address it showed. A window that looks private (see
    /// `PrivateWindow`) is `.privateWindow`. A modal or sheet, an unreadable window, a busy page, a window with more
    /// nodes or toolbar buttons than were checked, gives `.unreadable`: an unchecked window is never taken as ordinary.
    static func pageArea<T: Tree>(_ tree: T) throws -> PageLook<T.Node> where T.Node: Hashable {
        let (window, _) = try tree.focused()
        guard try !tree.flag(window, "AXModal"), try !tree.flag(window, "AXMinimized"),
              try tree.text(window, "AXSubrole") == "AXStandardWindow",
              let frame = try tree.frame(window) else { return .unreadable }
        var nodes = [window], cursor = 0
        var area: T.Node?
        while cursor < nodes.count {
            try Task.checkCancellation()
            let node = nodes[cursor]
            cursor += 1
            guard let role = try tree.text(node, "AXRole") else { return .unreadable }
            if ["AXSheet", "AXDialog", "AXSystemDialog"].contains(role) { return .unreadable }
            if role == "AXWebArea" {
                guard area == nil else { return .unreadable }
                area = node
            } else if ["AXWindow", "AXGroup", "AXSplitGroup", "AXScrollArea", "AXTabGroup", "AXLayoutArea", "AXToolbar"].contains(role) {
                nodes += try tree.children(node, limit: 240 - nodes.count)
            }
        }
        // Any private signal is its own answer. A window whose controls could not all be checked is refused, not read.
        let judged = privacy(tree, window: window)
        if judged.verdict.signal == .privateWindow { return .privateWindow }
        guard judged.allowed else { return .unreadable }
        guard let area, try safe(tree, area), try !tree.flag(area, "AXBusy"),
              let address = try tree.text(area, "AXURL"), host(address) != nil,
              let bounds = try tree.frame(area), bounds.intersects(frame) else { return .unreadable }
        return .page(area: area, viewport: frame.intersection(bounds), address: address)
    }

    /// One node and what is under it, with flags and without text for any node the flags forbid. A long list of
    /// children is cut, not refused; `cut` says that happened. With a viewport, a node drawn outside it is kept
    /// as a bare marker, so a long article still shows the rows that are in view.
    private static func pageNode<T: Tree>(_ tree: T, _ node: T.Node, depth: Int, budget: inout Int, cut: inout Bool,
                                          viewport: CGRect?) throws -> PageNode? {
        guard depth < 14, budget > 0 else { cut = true; return nil }
        try Task.checkCancellation()
        budget -= 1
        guard let role = try tree.text(node, "AXRole") else { return nil }
        var out = PageNode(role)
        out.subrole = try tree.text(node, "AXSubrole") ?? ""
        out.tag = try tree.text(node, "AXDOMTag")?.lowercased() ?? ""
        out.editable = try tree.flag(node, "AXEditable")
        out.hidden = try tree.flag(node, "AXHidden")
        out.writable = try tree.writable(node)
        out.secure = PageText.secureSubroles.contains(out.subrole)
        // A node that is not to be read is kept as a bare marker: no text, no children.
        guard !PageText.unsafe(out), !PageText.furniture(out) else { return out }
        if let viewport, role != "AXStaticText", let box = try tree.frame(node), !viewport.intersects(box) { return out }
        if role == "AXStaticText" {
            if let raw = try tree.text(node, "AXValue"), raw.utf8.count <= 4096 { out.text = raw }
            if viewport != nil { out.frame = try tree.frame(node) ?? .zero }
            return out
        }
        if role == "AXHeading", let number = try tree.text(node, "AXValue"), let value = Int(number) { out.level = value }
        let kids = try tree.childrenCapped(node, limit: 160)
        if kids.cut { cut = true }
        for child in kids.nodes {
            if let made = try pageNode(tree, child, depth: depth + 1, budget: &budget, cut: &cut, viewport: viewport) {
                out.children.append(made)
            }
        }
        return out
    }

    private static func pageTree<T: Tree>(_ tree: T, area: T.Node, viewport: CGRect?, budget: Int,
                                          rootLimit: Int) throws -> (root: PageNode, cut: Bool) {
        var root = PageNode("AXWebArea")
        var left = budget
        var cut = false
        let kids = try tree.childrenCapped(area, limit: rootLimit)
        if kids.cut { cut = true }
        for child in kids.nodes {
            if let made = try pageNode(tree, child, depth: 0, budget: &left, cut: &cut, viewport: viewport) {
                root.children.append(made)
            }
        }
        return (root, cut)
    }

    /// The readable rows of the page for "read this page". The private judgement is made before the first text is
    /// read and again after the last, and the page must be the same one both times. A long page is cut, and says so.
    static func readableBlocks<T: Tree>(_ tree: T) throws -> PageRead where T.Node: Hashable {
        guard case .page(let area, _, let address) = try pageArea(tree) else {
            if case .privateWindow = try pageArea(tree) { return .privateWindow }
            return .unreadable
        }
        let built = try pageTree(tree, area: area, viewport: nil, budget: 3000, rootLimit: 640)
        switch try pageArea(tree) {
        case .privateWindow: return .privateWindow
        case .unreadable: return .unreadable
        case .page(let again, _, let addressAgain):
            guard again == area, addressAgain == address else { return .unreadable }
        }
        return .blocks(PageText.blocks(from: built.root), cut: built.cut)
    }

    /// What identifies the page and what its visible text looks like now. A change of address is a change of tab
    /// or page, and ends a scroll run.
    struct ViewStamp: Equatable, Sendable {
        let address: String
        let print: Int
    }

    static func viewFingerprint<T: Tree>(_ tree: T) throws -> ViewStamp? where T.Node: Hashable {
        guard case .page(let area, let viewport, let address) = try pageArea(tree) else { return nil }
        let built = try pageTree(tree, area: area, viewport: viewport, budget: 600, rootLimit: 1500)
        guard let print = PageText.fingerprint(of: built.root, viewport: viewport) else { return nil }
        return ViewStamp(address: address, print: print)
    }
}

/// Speaks a page one part at a time through the app's own `ReadAloud`, so Stop halts it at once. The parts, the
/// position and every rule about skipping and pausing are in core/PageText.swift.
@MainActor final class PageReader {
    private let speech: ReadAloud
    /// Shows a line. The second value is true for a status line that may be announced; a caption of the text being
    /// spoken is never announced, because the same words are already being spoken.
    private let show: (String, Bool) -> Void
    private var units = [PageText.Unit]()
    private var session = PageText.Session(count: 0)

    init(speech: ReadAloud, show: @escaping (String, Bool) -> Void) {
        self.speech = speech
        // Every line the reader shows is a caption of what is spoken, or a line the caller announces itself: shown
        // only, never added to the turn's announcements (apps/macos/BubbleState.swift).
        self.show = { line, announce in BubbleFeedback.asCaption { show(line, announce) } }
    }

    var active: Bool { session.state == .speaking || session.state == .paused }

    func begin(_ page: PageText.Page) {
        stop()
        units = page.units
        session = PageText.Session(count: units.count)
        perform(session.begin())
    }

    /// A reading control. Nothing is being read when idle, and that is said plainly.
    func apply(_ voice: PageText.Voice) {
        perform(session.apply(voice))
    }

    /// Ends a reading at once when its key is turned off, including by "Turn all experimental features off".
    func watchKey() {
        NotificationCenter.default.addObserver(forName: ExperimentalFlags.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if !ExperimentalFlags.effective(PageText.key) { self?.stop() }
            }
        }
    }

    func stop() {
        session.stop()
        units = []
        speech.stop()
    }

    private func perform(_ action: PageText.Session.Action) {
        switch action {
        case .speak(let index): speak(index)
        case .pause:
            _ = speech.pause()
            show("Reading paused", true)
        case .resume:
            _ = speech.resume()
            show("Reading", true)
        case .finish(let line):
            units = []
            show(line, true)
        case .say(let line): show(line, true)
        }
    }

    private func speak(_ index: Int) {
        guard units.indices.contains(index) else { return }
        let unit = units[index]
        show(String(unit.text.prefix(160)), false)
        let started = speech.start(unit.text, teaching: false, progress: { _ in }, finished: { [weak self] in
            guard let self, self.session.state == .speaking, self.session.index == index else { return }
            self.perform(self.session.unitFinished())
        })
        // A card has the floor. The reading ends rather than waiting unheard.
        if !started { stop() }
    }
}

/// The two read-tier agent steps. Both return fixed wording to the planner loop, which filters it again.
@MainActor enum AgentPageMac {
    static func read(origin: AppIdentity, app: App, current: @MainActor () -> Bool) async -> AgentExecutor.Result {
        guard ExperimentalFlags.effective(PageText.key) else { return .refused }
        guard origin.bundle == "com.google.Chrome" else { return .unverified(PageText.notChrome) }
        let read = await BrowserManual.readPage(pid: origin.pid, chromeOnly: true) { try BrowserManual.readableBlocks($0) }
        guard current() else { return .cancelled }
        // No answer at all (not signed, a read that failed) is a plain failure, never the private-window sentence.
        guard let read else { return .unverified(PageText.cantRead) }
        guard case .blocks(let blocks, let cut) = read else { return .unverified(read.failureLine ?? PageText.cantRead) }
        guard let page = PageText.extract(blocks) else { return .unverified(PageText.nothing) }
        app.pageReader.begin(page)
        return .verified(PageText.resultLine(page, cut: cut))
    }

    /// Searches the manual of the named app, with the same machinery and the same gates as the Learn path.
    static func lookup(_ step: AgentStep, current: @MainActor () -> Bool) async -> AgentExecutor.Result {
        guard case .text(let name)? = step.arguments.first, case .text(let topic)? = step.arguments.last,
              let question = ManualLookup.question(app: name, topic: topic) else { return .refused }
        let found = await ManualLookupMac.search(app: name, question: question)
        guard current() else { return .cancelled }
        guard let found else { return .unverified(ManualLookup.unavailable) }
        return .verified(ManualLookup.result(app: name, excerpts: found.excerpts, issue: found.issue,
                                             publisherSkipped: found.publisherSkipped))
    }
}
