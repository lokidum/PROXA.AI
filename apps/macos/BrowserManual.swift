import AppKit
import Carbon
import Security

/// One explicitly requested snapshot. No scripting, browser history, pixels or network requests.
enum BrowserManual {
    typealias Result = (reference: LessonReference, name: String)

    /// "Use this guide": Chrome, and Safari only with `proxa.browser.safari` on. `snapshot` then applies the shared
    /// private-window gate, so Safari is read only from a window confirmed not private.
    @MainActor static func read(pid: pid_t) async -> Result? {
        await readPage(pid: pid, chromeOnly: true, safari: SafariWeb.on) { try collect($0) }
    }

    /// `safari` lets a Chrome-only read take Safari too, and is passed only with `proxa.browser.safari` on.
    @MainActor static func readPage<Output: Sendable>(
        pid: pid_t, chromeOnly: Bool, safari: Bool = false, collect: @escaping @Sendable (LiveTree) throws -> Output?
    ) async -> Output? {
        guard !Task.isCancelled, pid > 0, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid,
              app.activationPolicy == .regular, !app.isTerminated,
              let bundle = app.bundleIdentifier,
              !chromeOnly || bundle == "com.google.Chrome" || (safari && bundle == "com.apple.Safari"),
              let requirement = requirement(for: bundle) else { return nil }
        let worker = Task.detached(priority: .userInitiated) { () -> Output? in
            guard !Task.isCancelled, signed(pid, requirement) else { return nil }
            let tree = LiveTree(pid: pid)
            return try? collect(tree)
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard !Task.isCancelled, !app.isTerminated, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let current = NSWorkspace.shared.frontmostApplication, current == app,
              current.processIdentifier == pid, current.bundleIdentifier == bundle else { return nil }
        return result
    }

    static func requirement(for bundle: String) -> String? {
        switch bundle {
        case "com.apple.Safari": #"anchor apple and identifier "com.apple.Safari""#
        case "com.google.Chrome": #"anchor apple generic and identifier "com.google.Chrome" and certificate leaf[subject.OU] = "EQHXZ8M8AV""#
        default: nil
        }
    }

    private static func signed(_ pid: pid_t, _ rule: String) -> Bool {
        var guest: SecCode?
        var requirement: SecRequirement?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
        return SecCodeCheckValidity(guest, [], requirement) == errSecSuccess
    }

    static func host(_ source: String) -> String? {
        guard source.utf8.count <= 8192, !source.contains("\\"), !source.contains(where: { $0.isWhitespace }),
              let parts = URLComponents(string: source), parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, let name = parts.host?.lowercased(),
              name.utf8.count <= 253, name.contains("."), !name.allSatisfy({ $0.isNumber || $0 == "." }),
              name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                  (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-" &&
                      label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { return nil }
        return name
    }

    struct UnavailableAttribute: Error {}
    enum Failure: Error { case rejected }
    protocol Tree {
        associatedtype Node: Hashable
        /// The bundle identifier of the app that owns the tree, for the private-window table. Nil for a fake; the
        /// live tree reports an owner it cannot name as an empty string, which is judged, never skipped.
        var bundle: String? { get }
        /// The owner's version (`CFBundleShortVersionString`), for the Chromium strings check. Nil when unknown.
        var version: String? { get }
        /// The locale folders the owner's bundle ships, for the Chromium strings check. Nil when unknown.
        var locales: Set<String>? { get }
        /// What the owner's Info.plist on disk says about http and https links, for `PrivateWindow.browserKind`.
        /// Nil for a fake: the app is then judged as an ordinary app.
        var urlHandler: PrivateWindow.URLHandler? { get }
        func focused() throws -> (window: Node, focus: Node)
        func text(_ node: Node, _ attribute: String) throws -> String?
        func flag(_ node: Node, _ attribute: String) throws -> Bool
        func parent(_ node: Node) throws -> Node?
        func children(_ node: Node, limit: Int) throws -> [Node]
        /// The first `limit` children, and whether there were more. Unlike `children` it never refuses a long list.
        func childrenCapped(_ node: Node, limit: Int) throws -> (nodes: [Node], cut: Bool)
        func frame(_ node: Node) throws -> CGRect?
        func writable(_ node: Node) throws -> Bool
        /// A Boolean attribute, or nil when it is not published. Never the same as false.
        func optionalFlag(_ node: Node, _ attribute: String) throws -> Bool?
    }

}

extension BrowserManual.Tree {
    var bundle: String? { nil }
    var version: String? { nil }
    var locales: Set<String>? { nil }
    var urlHandler: PrivateWindow.URLHandler? { nil }

    /// Fakes without a long list use the plain read, and a refusal there stays a refusal.
    func childrenCapped(_ node: Node, limit: Int) throws -> (nodes: [Node], cut: Bool) {
        (try children(node, limit: limit), false)
    }

    /// Fakes report a true flag and nothing else: a missing or false flag is never turned into evidence.
    func optionalFlag(_ node: Node, _ attribute: String) throws -> Bool? {
        try flag(node, attribute) ? true : nil
    }
}

extension BrowserManual {
    /// Any `Tree` as values for `PrivateWindow` and `SafariWeb.inspect`. A read that throws marks the whole reading as
    /// failed, so the private-window rule never takes it as complete.
    final class TreeReading<T: Tree>: WebAXReading {
        let tree: T
        private(set) var failed = false
        init(_ tree: T) { self.tree = tree }
        func string(_ node: T.Node, _ key: String) -> String? {
            do { return try tree.text(node, key) } catch { failed = true; return nil }
        }
        func bool(_ node: T.Node, _ key: String) -> Bool? {
            do { return try tree.optionalFlag(node, key) } catch { failed = true; return nil }
        }
        func parent(_ node: T.Node) -> T.Node? {
            do { return try tree.parent(node) } catch { failed = true; return nil }
        }
        func children(_ node: T.Node) -> [T.Node] { someChildren(node, limit: 64) }
        func allChildren(_ node: T.Node) -> [T.Node]? {
            do {
                let found = try tree.childrenCapped(node, limit: 256)
                return found.cut ? nil : found.nodes
            } catch { failed = true; return nil }
        }
        func someChildren(_ node: T.Node, limit: Int) -> [T.Node] {
            do { return try tree.childrenCapped(node, limit: limit).nodes } catch { failed = true; return [] }
        }
    }
}

extension BrowserManual {
    struct Snapshot<Node: Equatable>: Equatable {
        let window: Node
        let area: Node
        let address: String
        let viewport: CGRect
    }

    static func safe<T: Tree>(_ tree: T, _ node: T.Node, button: Bool = false) throws -> Bool {
        // A read that fails or times out throws, which refuses. Only a subrole that is plainly absent passes as "".
        let subrole = try tree.text(node, "AXSubrole") ?? ""
        guard !["AXSecureTextField", "AXSearchField", "AXTextEntryArea", "AXSecureTextArea"].contains(subrole),
              try !tree.flag(node, "AXEditable"), try !tree.flag(node, "AXHidden"),
              try !tree.writable(node) else { return false }
        let tag = try tree.text(node, "AXDOMTag")?.lowercased() ?? ""
        if button && ["canvas","svg","dialog","a"].contains(tag) { return false }
        if button && tag == "button" { return true }
        return !["iframe", "frame", "input", "textarea", "select", "form", "button", "script", "style"].contains(tag)
    }

    /// The private-window verdict for a window of any app, by the layered rule (core/PrivateWindow.swift), and
    /// whether every read behind it succeeded. It judges from outside the page only (the window, its toolbar and its
    /// other controls): these readers promise not to touch page content before their gate passes, and the page could
    /// only ever add a private signal, never confirm a window.
    ///
    /// `scanPage` is for readers that are about to read the page anyway (reading a page aloud): they also look at
    /// headings inside the page for a Chromium browser's own new tab headline.
    static func windowPrivacy<T: Tree>(_ tree: T, window: T.Node, scanPage: Bool = false) -> (verdict: PrivateWindow.Verdict, read: Bool) {
        let reading = TreeReading(tree)
        let verdict = PrivateWindow.windowVerdict(reading, window: window, bundle: tree.bundle,
                                                  language: PrivateWindow.appLanguage, scanPage: scanPage,
                                                  handler: tree.urlHandler)
        return (verdict, !reading.failed)
    }

    /// What one app bundle on disk says, for the private-window rule: its http and https handler entry, its version
    /// and the Chromium locale folders it ships.
    struct BundleFacts: Equatable, Sendable {
        var handler: PrivateWindow.URLHandler
        var version: String?
        var locales: Set<String>?
    }

    /// Bundle facts read from disk, keyed by the outermost app's path and its Info.plist modification date, so an
    /// in-place browser update is read again. A helper inside another app (".../Foo.app/Contents/.../Helper.app") is
    /// judged by Foo.app, and an iPhone or iPad app by the Info.plist its wrapper holds (`PrivateWindow.outermostApp`). An Info.plist that cannot be read is `.unreadable` and is never cached. No network and no
    /// private API.
    final class BundleCache: @unchecked Sendable {
        static let shared = BundleCache()
        private let lock = NSLock()
        private var found = [String: BundleFacts]()

        func facts(_ bundleURL: URL?) -> BundleFacts {
            let unreadable = BundleFacts(handler: .unreadable, version: nil, locales: nil)
            guard let bundleURL else { return unreadable }
            let (app, file) = PrivateWindow.outermostApp(bundleURL)
            guard let stamp = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
            else { return unreadable }
            let key = app.standardizedFileURL.path + "\n" + String(stamp.timeIntervalSinceReferenceDate)
            lock.lock()
            let known = found[key]
            lock.unlock()
            if let known { return known }
            guard let data = try? Data(contentsOf: file),
                  let parsed = try? PropertyListSerialization.propertyList(from: data, format: nil),
                  let info = parsed as? [String: Any] else { return unreadable }
            let result = BundleFacts(handler: PrivateWindow.urlHandler(info),
                                     version: info["CFBundleShortVersionString"] as? String,
                                     locales: PrivateWindow.bundleLocales(app: app))
            lock.lock()
            found[key] = result
            lock.unlock()
            return result
        }
    }

    /// The owner's version and shipped locale folders, for `PrivateWindow.mayRead`.
    static func install<T: Tree>(_ tree: T) -> PrivateWindow.Install {
        PrivateWindow.Install(version: tree.version, locales: tree.locales)
    }

    /// The one private-window gate for every reader built on `Tree`: `PrivateWindow.mayRead`. Safari needs a window
    /// confirmed not private; Chrome and Brave a complete read with no private signal (their features also sit
    /// behind their own switches, and only where their generated strings cover the Mac's language and the running
    /// version); Edge, Firefox, Arc and the other listed browsers never; any other app a window whose own values were
    /// read and say nothing private, unless it is an unknown browser by `PrivateWindow.browserKind` (it declares
    /// itself an http or https handler, or its Info.plist is unreadable and it shows a web area).
    static func mayRead<T: Tree>(_ tree: T, window: T.Node, scanPage: Bool = false) -> Bool {
        let judged = windowPrivacy(tree, window: window, scanPage: scanPage)
        return judged.read && PrivateWindow.mayRead(judged.verdict, bundle: tree.bundle, install: install(tree))
    }

    /// The page stamp for a focused web area (`GuideOnset.pageStamp`): a process-local hash of its address, compared
    /// before and after a web read so a changed page refuses. Never kept past the run, logged or sent. Issued by
    /// `PrivateWindow.stamp`, the one pure rule: Chrome and Brave on the shared gate (a complete read, no private signal
    /// in any locale, generated strings covering the running copy), Safari only when confirmed by both signals, and
    /// nothing for Edge, unknown browsers or a read that failed. The address is read only after that rule passes.
    /// This is the full-read form, used by the offline checks. The live tight paths use the same rule on a verdict kept
    /// from one full read (`GuideOnset.stamp` and `WindowPrivacyMemo` in apps/macos/LivePointerEvidence.swift).
    static func pageStamp<T: Tree>(_ tree: T, window: T.Node, area: T.Node) throws -> Int? {
        let reading = TreeReading(tree)
        let verdict = PrivateWindow.windowVerdict(reading, window: window, bundle: tree.bundle,
                                                  language: PrivateWindow.appLanguage, handler: tree.urlHandler)
        let rule = PrivateWindow.stamp(verdict, bundle: tree.bundle, install: install(tree), read: !reading.failed)
        guard rule.issued else { return nil }
        guard let url = try tree.text(area, "AXURL"), host(url) != nil else { return nil }
        return url.hashValue
    }

    static func snapshot<T: Tree>(_ tree: T, controls: Bool = false, editing: T.Node? = nil, exporting: Bool = false) throws -> Snapshot<T.Node> {
        let (window, focus) = try tree.focused()
        guard mayRead(tree, window: window),
              try !tree.flag(window, "AXModal"), try !tree.flag(window, "AXMinimized"),
              try tree.text(window, "AXSubrole") == "AXStandardWindow",
              let frame = try tree.frame(window) else { throw Failure.rejected }
        var nodes = [window], cursor = 0
        var area: T.Node?
        while cursor < nodes.count {
            try Task.checkCancellation()
            let node = nodes[cursor]
            cursor += 1
            guard let role = try tree.text(node, "AXRole") else { throw Failure.rejected }
            if ["AXSheet","AXDialog","AXSystemDialog"].contains(role) { throw Failure.rejected }
            if role == "AXWebArea" {
                guard area == nil else { throw Failure.rejected }
                area = node
            } else if ["AXWindow", "AXGroup", "AXSplitGroup", "AXScrollArea", "AXTabGroup", "AXLayoutArea"].contains(role) {
                nodes += try tree.children(node, limit: 240 - nodes.count)
            }
        }
        guard let area, try safe(tree, area), try !tree.flag(area, "AXBusy"),
              let address = try tree.text(area, "AXURL"), host(address) != nil,
              let bounds = try tree.frame(area), bounds.intersects(frame) else { throw Failure.rejected }
        // A tab header, omnibox, popover or a nested frame is never the active guide.
        var ancestor = focus
        if let editing {
            guard focus == editing, editorAddress(address),
                  try tree.text(focus,"AXRole") == "AXTextArea",
                  try tree.text(focus,"AXDOMTag")?.lowercased() == "div",
                  try !tree.flag(focus,"AXHidden"), try !tree.flag(focus,"AXModal"),
                  (try tree.text(focus,"AXSubrole") ?? "").isEmpty,
                  let parent = try tree.parent(focus) else { throw Failure.rejected }
            ancestor = parent
        }
        for _ in 0..<24 {
            if ancestor == area { return Snapshot(window: window, area: area, address: address, viewport: frame.intersection(bounds)) }
            guard let role = try tree.text(ancestor, "AXRole"),
                  (exporting && exportRoles.contains(role)) || contentRoles.contains(role) || (controls && (controlContainers.contains(role) || controlRoles.contains(role))),
                  try safe(tree, ancestor, button: controls && ancestor == focus && (controlRoles.contains(role) || (exporting && ["AXMenuItem","AXPopUpButton"].contains(role)))), let parent = try tree.parent(ancestor) else { throw Failure.rejected }
            ancestor = parent
        }
        throw Failure.rejected
    }

    static let contentRoles: Set<String> = [
        "AXStaticText", "AXGroup", "AXParagraph", "AXHeading", "AXLink", "AXList", "AXListItem",
        "AXSection", "AXLandmark", "AXArticle", "AXBlockQuote", "AXDescriptionList"
    ]

    static func collect<T: Tree>(_ tree: T) throws -> Result? {
        try Task.checkCancellation()
        let page = try snapshot(tree)
        var stack = Array(try tree.children(page.area, limit: 640).reversed())
        var discovered = stack.count
        var rows: [String] = []
        var remaining = 32_000
        while let node = stack.popLast() {
            try Task.checkCancellation()
            guard let role = try tree.text(node, "AXRole"), contentRoles.contains(role),
                  try safe(tree, node) else { continue }
            if role == "AXStaticText" {
                guard let rect = try tree.frame(node), !rect.isEmpty, page.viewport.contains(rect),
                      let raw = try tree.text(node, "AXValue"), raw.utf8.count <= min(4096, remaining),
                      !raw.unicodeScalars.contains(where: { $0.properties.generalCategory == .control && ![9,10,13].contains($0.value) })
                else { continue }
                remaining -= raw.utf8.count
                rows.append(raw)
            } else {
                let children = try tree.children(node, limit: 640 - discovered)
                discovered += children.count
                stack.append(contentsOf: children.reversed())
            }
        }
        guard let reference = LessonReference(pages: rows, pdf: false), let name = host(page.address),
              try snapshot(tree) == page else { return nil }
        try Task.checkCancellation()
        let anchor = reference.passages.first.map { String($0.text.prefix(60)) } ?? ""
        let label = anchor.contains("://") || anchor.contains("?") || anchor.contains("@") ? name : name + " · " + anchor
        return (reference, label)
    }

    // Notes can expose a main window with no keyboard focus before Search opens.
    // A failed read or an unsupported attribute is never evidence of this state.
    static func allowsWindowFocus<Node:Equatable>(notesSearch:Bool, error:AXError, window:Node,
                                                   mainWindow:Node?, isMain:Bool) -> Bool {
        notesSearch && error == .noValue && isMain && mainWindow == window
    }

    struct ReadTimeout: Error {}

    struct LiveTree: Tree {
        typealias Node = AXUIElement
        let pid: pid_t
        var bundle: String? { NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "" }
        var facts: BundleFacts { BundleCache.shared.facts(NSRunningApplication(processIdentifier: pid)?.bundleURL) }
        var urlHandler: PrivateWindow.URLHandler? { facts.handler }
        var version: String? { facts.version }
        var locales: Set<String>? { facts.locales }
        var deadline = ContinuousClock.now.advanced(by: .seconds(3))
        var timeout: Float = 0.025
        var notesSearch = false
        var classifyTimeouts = false

        func prepare(_ node: Node) throws {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline, !IsSecureEventInputEnabled(),
                  AXUIElementSetMessagingTimeout(node, timeout) == .success else { throw Failure.rejected }
        }

        func attribute(_ node: Node, _ key: String) throws -> CFTypeRef? {
            try prepare(node)
            var value: CFTypeRef?
            switch AXUIElementCopyAttributeValue(node, key as CFString, &value) {
            case .success: return value
            case .attributeUnsupported, .noValue: return nil
            case .failure where classifyTimeouts: throw UnavailableAttribute()
            case .cannotComplete where classifyTimeouts: throw ReadTimeout()
            default: throw Failure.rejected
            }
        }

        private func element(_ node: Node, _ key: String) throws -> Node {
            guard let raw = try attribute(node, key), CFGetTypeID(raw) == AXUIElementGetTypeID() else { throw Failure.rejected }
            return raw as! Node
        }

        func focused() throws -> (window: Node, focus: Node) {
            let app = AXUIElementCreateApplication(pid)
            guard try flag(app, "AXFrontmost") else { throw Failure.rejected }
            let window = try element(app, "AXFocusedWindow")
            guard notesSearch else { return (window, try element(app, "AXFocusedUIElement")) }
            try prepare(app)
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(app, "AXFocusedUIElement" as CFString, &value)
            if error == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
                return (window, value as! Node)
            }
            guard error == .noValue, value == nil,
                  BrowserManual.allowsWindowFocus(notesSearch:notesSearch, error:error, window:window,
                      mainWindow:try element(app, "AXMainWindow"), isMain:try flag(window, "AXMain"))
            else { throw Failure.rejected }
            return (window, window)
        }

        func text(_ node: Node, _ key: String) throws -> String? {
            let value = try attribute(node, key)
            // A subrole that is present but not text is unreadable, and the callers treat unreadable as secure.
            if key == "AXSubrole", value != nil, !(value is String) { throw Failure.rejected }
            if key == "AXValue", let number = value as? NSNumber, try text(node,"AXRole") == "AXCheckBox" { return number.stringValue }
            if let url = value as? URL { return url.absoluteString }
            return value as? String
        }
        func flag(_ node: Node, _ key: String) throws -> Bool { try attribute(node, key) as? Bool ?? false }
        func optionalFlag(_ node: Node, _ key: String) throws -> Bool? { try attribute(node, key) as? Bool }
        func parent(_ node: Node) throws -> Node? { try element(node, "AXParent") }

        func writable(_ node: Node) throws -> Bool {
            try prepare(node)
            var settable = DarwinBoolean(false)
            switch AXUIElementIsAttributeSettable(node, "AXValue" as CFString, &settable) {
            case .success: return settable.boolValue
            case .attributeUnsupported, .noValue: return false
            case .cannotComplete where classifyTimeouts: throw ReadTimeout()
            default: throw Failure.rejected
            }
        }

        func frame(_ node: Node) throws -> CGRect? {
            guard let origin = try attribute(node, "AXPosition"), let size = try attribute(node, "AXSize"),
                  CFGetTypeID(origin) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
            var point = CGPoint.zero, dimensions = CGSize.zero
            guard AXValueGetValue(origin as! AXValue, .cgPoint, &point),
                  AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
                  point.x.isFinite, point.y.isFinite, (1...100_000).contains(dimensions.width),
                  (1...100_000).contains(dimensions.height) else { return nil }
            return CGRect(origin: point, size: dimensions)
        }

        func children(_ node: Node, limit: Int) throws -> [Node] {
            try elements(node,key:"AXChildren",limit:limit)
        }

        func childrenCapped(_ node: Node, limit: Int) throws -> (nodes: [Node], cut: Bool) {
            try prepare(node)
            var count = 0
            switch AXUIElementGetAttributeValueCount(node, "AXChildren" as CFString, &count) {
            case .success: break
            case .attributeUnsupported, .noValue: return ([], false)
            case .cannotComplete where classifyTimeouts: throw ReadTimeout()
            default: throw Failure.rejected
            }
            if count <= 0 { return ([], false) }
            let take = min(count, limit)
            var values: CFArray?
            try prepare(node)
            let resultCode = AXUIElementCopyAttributeValues(node, "AXChildren" as CFString, 0, take, &values)
            if classifyTimeouts && resultCode == .cannotComplete { throw ReadTimeout() }
            guard resultCode == .success, let result = values as? [Node], result.count == take else { throw Failure.rejected }
            return (result, count > take)
        }

        func elements(_ node:Node, key:String, limit:Int) throws -> [Node] {
            try prepare(node)
            var count = 0
            switch AXUIElementGetAttributeValueCount(node, key as CFString, &count) {
            case .success: break
            case .attributeUnsupported, .noValue: return []
            case .cannotComplete where classifyTimeouts: throw ReadTimeout()
            default: throw Failure.rejected
            }
            if count == 0 { return [] }
            var values: CFArray?
            guard count > 0, count <= limit else { throw Failure.rejected }
            try prepare(node)
            let resultCode = AXUIElementCopyAttributeValues(node, key as CFString, 0, count, &values)
            if classifyTimeouts && resultCode == .cannotComplete { throw ReadTimeout() }
            guard resultCode == .success, let result = values as? [Node], result.count == count else { throw Failure.rejected }
            return result
        }
    }
}

extension BrowserManual {
    struct ResultRow: Equatable, Sendable {
        let title: String
        let url: URL
        let frame: CGRect
    }

    // These retained handles are only compared for identity. AX reads never
    // leave the isolated worker and no element is pressed or otherwise acted on.
    fileprivate struct PageIdentity: Equatable, @unchecked Sendable {
        let window: AXUIElement
        let area: AXUIElement
    }

    struct ResultPage: Equatable, Sendable {
        let address: String
        let viewport: CGRect
        let rows: [ResultRow]
        var isCanva: Bool { BrowserManual.galleries.contains(address) }
        fileprivate var identity: PageIdentity?

        init(address: String, viewport: CGRect, rows: [ResultRow]) {
            self.address = address
            self.viewport = viewport
            self.rows = rows
        }
    }

    /// Immutable AX handles are compared by identity. No selected text, page
    /// titles, result rows or pixels are read by the synchronous onset check.
    struct ChromeOnset: @unchecked Sendable {
        let window:AXUIElement
        let focus:AXUIElement
        let area:AXUIElement
    }

    @MainActor static func chromeOnset(pid:pid_t) -> ChromeOnset? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return nil }
        let tree = LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(16)),timeout:0.003)
        do {
            let pair = try tree.focused()
            guard try tree.owned(pair.window), try tree.owned(pair.focus),
                  try !["AXSecureTextField","AXSecureTextArea"].contains(tree.text(pair.focus,"AXSubrole")),
                  let area = try nearestArea(tree,from:pair.focus),
                  ContinuousClock.now < tree.deadline else { return nil }
            return ChromeOnset(window:pair.window,focus:pair.focus,area:area)
        } catch { return nil }
    }

    struct ResultBinding: @unchecked Sendable, Equatable {
        let focus:ResultFocus<AXUIElement>
        let page:Snapshot<AXUIElement>
    }

    enum ChromeBinding: Sendable {
        case editor(CanvaPageBinding)
        case results(ResultBinding)
    }

    static func boundResults<T:ObservationTree>(_ tree:T, focus:ResultFocus<T.Node>,
                                            page:Snapshot<T.Node>, gallery:Bool) throws -> ResultPage? {
        guard try resultFocus(tree) == focus, focus.window == page.window, focus.area == page.area else { return nil }
        let result = gallery ? try collectTemplates(tree,expected:page) : try collectResults(tree,expected:page)
        guard try resultFocus(tree) == focus else { return nil }
        return result
    }

    @MainActor static func results(pid:pid_t, binding:ResultBinding, gallery:Bool) async -> ResultPage? {
        await readPage(pid:pid,chromeOnly:true) { tree -> ResultPage? in
            guard var result = try boundResults(tree,focus:binding.focus,page:binding.page,gallery:gallery) else { return nil }
            result.identity = PageIdentity(window:binding.page.window,area:binding.page.area)
            return result
        }
    }

    @MainActor static func resultStillCurrent(pid:pid_t,binding:ResultBinding) -> Bool {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return false }
        let tree = LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(24)),timeout:0.004)
        do {
            let pair = try tree.focused()
            guard pair.window == binding.focus.window, pair.focus == binding.focus.focus,
                  try nearestArea(tree,from:pair.focus) == binding.focus.area, try tree.sheetFree(pair.window),
                  try !tree.flag(binding.focus.area,"AXBusy"),
                  try tree.text(binding.focus.area,"AXURL") == binding.page.address,
                  let bounds = try tree.frame(binding.focus.area), let frame = try tree.frame(binding.focus.window),
                  bounds.intersection(frame) == binding.page.viewport else { return false }
            let end = try tree.focused()
            return end.window == pair.window && end.focus == pair.focus && ContinuousClock.now < tree.deadline
        } catch { return false }
    }

    private static let galleries: Set<String> = [
        "https://www.canva.com/templates/", "https://www.canva.com/posters/templates/",
        "https://www.canva.com/presentations/templates/", "https://www.canva.com/instagram-posts/templates/"
    ]

    static func templateURL(_ raw: String) -> URL? {
        let pattern = #"^https://www[.]canva[.]com/templates/E[A-Za-z0-9_-]{10}-[a-z0-9]+(-[a-z0-9]+)*/$"#
        guard raw.utf8.count <= 350, raw.range(of: pattern, options: .regularExpression) == raw.startIndex..<raw.endIndex
        else { return nil }
        return URL(string: raw)
    }

    // Gallery cards can be labelled links without headings. Never infer a
    // destination from nearby text or read values from the design editor.
    static func collectTemplates<T: Tree>(
        _ tree: T, expected:Snapshot<T.Node>? = nil
    ) throws -> ResultPage? {
        try Task.checkCancellation()
        let page = try snapshot(tree)
        guard expected == nil || expected == page else { return nil }
        guard galleries.contains(page.address) else { return nil }
        let budget = 1_280
        var stack = try tree.children(page.area, limit: budget)
        var count = stack.count
        var rows = [ResultRow]()
        while let node = stack.popLast() {
            try Task.checkCancellation()
            guard let role = try tree.text(node, "AXRole"), try !tree.flag(node, "AXHidden") else { continue }
            let subrole = try tree.text(node, "AXSubrole")
            let tag = try tree.text(node, "AXDOMTag")?.lowercased()
            if role == "AXDialog" || subrole == "AXDialog" || subrole == "AXApplicationDialog" ||
                tag == "dialog" { return nil }
            guard contentRoles.contains(role), role != "AXStaticText", try safe(tree, node) else { continue }
            if role == "AXLink" {
                guard let frame = try tree.frame(node), !frame.isEmpty, page.viewport.contains(frame),
                      let raw = try tree.text(node, "AXURL"), let url = templateURL(raw),
                      let title = try resultTitle(tree.text(node, "AXTitle")) ?? resultTitle(tree.text(node, "AXDescription"))
                else { continue }
                rows.append(ResultRow(title: title, url: url, frame: frame))
                continue
            }
            let children = try tree.children(node, limit: budget - count)
            count += children.count
            stack.append(contentsOf: children)
        }
        return try choices(rows, tree: tree, page: page)
    }

    private enum Engine { case google, youtube, news }

    // Compare the original authority with the parsed DNS name. This excludes
    // ports, credentials, escaped hostnames, IP literals and Unicode lookalikes.
    private static func webAddress(_ raw: String) -> (String, URLComponents)? {
        guard raw.utf8.count <= 4096, raw.hasPrefix("https://"), let name = host(raw),
              raw.dropFirst(8).prefix(while: { !"/?#".contains($0) }).lowercased() == name,
              let decoded = raw.removingPercentEncoding, !decoded.contains("\\"),
              decoded.unicodeScalars.allSatisfy({ !$0.properties.isDefaultIgnorableCodePoint && !CharacterSet.controlCharacters.contains($0) }),
              let parts = URLComponents(string: raw), parts.port == nil,
              let suffix = name.split(separator: ".").last, suffix.count >= 2,
              suffix.allSatisfy({ $0.isASCII && $0.isLetter }),
              !name.split(separator: ".").contains(where: { $0.hasPrefix("xn--") }),
              !["local", "localhost", "internal", "home", "lan", "intranet", "arpa", "onion", "test", "invalid", "example"].contains(suffix)
        else { return nil }
        return (name, parts)
    }

    private static func engine(_ source: String) -> Engine? {
        guard let (name, parts) = webAddress(source), parts.fragment == nil else { return nil }
        let engine: Engine
        switch (name, parts.percentEncodedPath) {
        case ("www.google.com", "/search"), ("www.google.com.au", "/search"): engine = .google
        case ("www.youtube.com", "/results"): engine = .youtube
        default: return nil
        }
        let key = engine == .google ? "q" : "search_query"
        let queries = parts.queryItems?.filter { $0.name == key } ?? []
        guard queries.count == 1, let value = queries[0].value,
              !value.replacingOccurrences(of: "+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return engine
    }

    private static func destination(_ raw: String, engine: Engine) -> URL? {
        guard let (name, parts) = webAddress(raw) else { return nil }
        let items = parts.queryItems ?? []
        if engine == .news {
            // This destination is only evidence of a headline, never a navigation target.
            let path = parts.percentEncodedPath.split(separator:"/",omittingEmptySubsequences:false)
            guard name == "news.google.com", parts.fragment == nil,
                  path.count == 3, path[0].isEmpty, ["read","articles"].contains(path[1]),
                  (8...2048).contains(path[2].utf8.count),
                  path[2].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
            else { return nil }
            return parts.url
        }
        if engine == .youtube || name == "www.youtube.com" || name == "youtube.com" {
            let ids = items.filter { $0.name == "v" }
            guard ["www.youtube.com", "youtube.com"].contains(name), parts.percentEncodedPath == "/watch",
                  ids.count == 1, let id = ids[0].value, id.utf8.count == 11,
                  id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
            else { return nil }
            return URL(string: "https://www.youtube.com/watch?v=" + id)
        }
        let blocked = ["google.com", "google.com.au", "googleadservices.com", "googlesyndication.com",
                       "doubleclick.net", "youtu.be", "youtube.com", "bit.ly", "t.co", "tinyurl.com", "goo.gl"]
        let path = parts.path.lowercased()
        let redirects = ["url", "redirect", "redirector", "out", "aclk", "pagead", "adclick", "linkout"]
        let targetKeys = ["url", "redirect", "redirect_uri", "redirect_url", "target", "destination", "dest", "next", "continue", "return", "returnto"]
        guard !blocked.contains(where: { name == $0 || name.hasSuffix("." + $0) }),
              !name.split(separator: ".").contains("google"),
              !path.contains("://"), !path.contains("%"), !path.hasPrefix("//"),
              !path.split(separator: "/").contains(where: { redirects.contains(String($0)) }),
              !items.contains(where: { targetKeys.contains($0.name.lowercased()) || $0.value?.contains("//") == true }),
              ![".dmg", ".pkg", ".zip", ".exe", ".mobileconfig", ".app"].contains(where: path.hasSuffix),
              let url = parts.url, url.host?.lowercased() == name else { return nil }
        return url
    }

    private static func resultTitle(_ raw: String?) -> String? {
        guard let raw, raw.utf8.count <= 1024, !raw.unicodeScalars.contains(where: {
            $0.properties.isDefaultIgnorableCodePoint || CharacterSet.controlCharacters.contains($0)
        }) else { return nil }
        let title = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.isEmpty || title.count > 240 ? nil : title
    }

    static func canvaQuery(_ address:String, page:CanvaPage) -> Bool {
        // Decode form spaces before percent escapes, so a literal %2B stays a plus.
        guard engine(address) == .google,
              let query = URLComponents(string:address.replacingOccurrences(of:"+",with:"%20"))?.queryItems,
              let value = query.first(where: { $0.name == "q" })?.value else { return false }
        return value == page.rawValue
    }

    private static func sponsored(_ raw:String) -> Bool {
        let words = raw.prefix(1024).lowercased().split { !$0.isLetter }
        return words.contains { ["sponsored","promoted","advertisement","ad","ads"].contains($0) }
    }

    private static func appropriateCanvaTitle(_ title:String, page:CanvaPage) -> Bool {
        let words = Set(title.lowercased().split { !$0.isLetter })
        guard words.contains("canva"), !sponsored(title) else { return false }
        switch page {
        case .home: return true
        case .templates: return words.contains("templates")
        case .instagram: return words.contains("instagram") && words.contains("templates")
        case .posters: return !words.isDisjoint(with:["poster","posters"]) && words.contains("templates")
        case .presentations: return !words.isDisjoint(with:["presentation","presentations"]) && words.contains("templates")
        }
    }

    static func boundCanvaHit<T:ObservationTree>(_ tree:T, focus:ResultFocus<T.Node>,
                                                snapshot:Snapshot<T.Node>, page:CanvaPage) throws -> ResultRow? {
        guard canvaQuery(snapshot.address,page:page), focus.window == snapshot.window, focus.area == snapshot.area,
              try resultFocus(tree) == focus,
              let row = try collectResults(tree,expected:snapshot,official:page)?.rows.first,
              try resultFocus(tree) == focus else { return nil }
        try Task.checkCancellation()
        return row
    }

    @MainActor static func canvaHit(pid:pid_t, binding:ResultBinding, page:CanvaPage) async -> ResultRow? {
        await readPage(pid:pid,chromeOnly:true) { tree in
            try boundCanvaHit(tree,focus:binding.focus,snapshot:binding.page,page:page)
        }
    }

    /// A new focused web area with the expected address and title is evidence
    /// of the destination only. Do not inspect the page body or retain its title.
    static func arrivalSample<T:ObservationTree>(_ tree:T, from origin:Snapshot<T.Node>, page:CanvaPage)
        throws -> (focus:ResultFocus<T.Node>, page:Snapshot<T.Node>, titleID:Int)? {
        try Task.checkCancellation()
        let address = BrowserCommand.canva(page).destination.absoluteString
        guard canvaQuery(origin.address,page:page),
              let focus = try resultFocus(tree), focus.window == origin.window, focus.area != origin.area,
              try tree.text(focus.area,"AXURL") == address else { return nil }
        let visible = try snapshot(tree)
        guard visible.window == focus.window, visible.area == focus.area, visible.address == address,
              !visible.viewport.isEmpty, try resultFocus(tree) == focus,
              let title = try resultTitle(tree.text(focus.area,"AXTitle")),
              appropriateCanvaTitle(title,page:page) else { return nil }
        let words = title.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator:" ")
        let blocked = ["error","404","403","not found","access denied","unavailable","log in",
                       "login","sign in","sign up","loading","redirecting","captcha","verify you are human"]
        guard !blocked.contains(where: { (" " + words + " ").contains(" " + $0 + " ") }),
              try snapshot(tree) == visible, try resultFocus(tree) == focus,
              try tree.text(focus.area,"AXURL") == address,
              try resultTitle(tree.text(focus.area,"AXTitle")) == title,
              try resultFocus(tree) == focus else { return nil }
        try Task.checkCancellation()
        return (focus,visible,title.hashValue)
    }

    struct ArrivalSample: Equatable, Sendable {
        let binding: ResultBinding
        // Per-process comparison only. No page titles in receipts or history.
        let titleID: Int
    }

    @MainActor static func canvaArrival(pid:pid_t, from:ResultBinding, page:CanvaPage) async -> ArrivalSample? {
        guard from.focus.window == from.page.window, from.focus.area == from.page.area else { return nil }
        return await readPage(pid:pid,chromeOnly:true) { tree in
            guard let sample = try arrivalSample(tree,from:from.page,page:page) else { return nil }
            return ArrivalSample(binding:ResultBinding(focus:sample.focus,page:sample.page),titleID:sample.titleID)
        }
    }

    private static func guideEngine(_ address:String, command:BrowserCommand) -> Engine? {
        let expected: Engine
        switch command {
        case .search: expected = .google
        case .youtube: expected = .youtube
        case .news:
            guard let (name,parts) = webAddress(address), name == "news.google.com",
                  parts.percentEncodedPath == "/home", parts.fragment == nil else { return nil }
            let region = ["hl":"en-AU","gl":"AU","ceid":"AU:en"]
            var seen = Set<String>()
            for item in parts.queryItems ?? [] {
                guard seen.insert(item.name).inserted, let value = region[item.name], item.value == value else { return nil }
            }
            return .news
        default: return nil
        }
        // Form encoding treats + as a space. Decode %2B only after that conversion.
        guard engine(address) == expected, let query = command.query,
              let items = URLComponents(string:address.replacingOccurrences(of:"+",with:"%20"))?.queryItems else { return nil }
        let key = expected == .google ? "q" : "search_query"
        let terms = items.filter { $0.name == key }
        guard terms.count == 1, terms.first?.value == query else { return nil }
        return expected
    }

    static func guideSample<T:ObservationTree>(_ tree:T, focus:ResultFocus<T.Node>, command:BrowserCommand)
        throws -> (page:Snapshot<T.Node>, titleID:Int)? {
        try Task.checkCancellation()
        guard try resultFocus(tree) == focus else { return nil }
        let page = try snapshot(tree)
        guard page.window == focus.window, page.area == focus.area,
              guideEngine(page.address,command:command) != nil,
              try resultFocus(tree) == focus,
              let rows = try collectResults(tree,expected:page,guide:command)?.rows, !rows.isEmpty,
              try resultFocus(tree) == focus else { return nil }
        try Task.checkCancellation()
        var identity = Hasher()
        if command == .news {
            guard rows.count >= 2, rows[0].title.lowercased() != rows[1].title.lowercased(),
                  rows[0].url.path != rows[1].url.path, !rows[0].frame.intersects(rows[1].frame) else { return nil }
        }
        for row in rows.prefix(command == .news ? 2 : 1) {
            identity.combine(row.title)
            identity.combine(row.url.absoluteString)
            identity.combine(row.frame.minX)
            identity.combine(row.frame.minY)
            identity.combine(row.frame.width)
            identity.combine(row.frame.height)
        }
        return (page,identity.finalize())
    }

    @MainActor static func guideArrival(pid:pid_t, onset:ChromeOnset, command:BrowserCommand) async -> ArrivalSample? {
        await readPage(pid:pid,chromeOnly:true) { tree -> ArrivalSample? in
            let focus = ResultFocus(window:onset.window,focus:onset.focus,area:onset.area)
            guard let sample = try guideSample(tree,focus:focus,command:command) else { return nil }
            return ArrivalSample(binding:ResultBinding(focus:focus,page:sample.page),titleID:sample.titleID)
        }
    }

    /// Only a visible heading paired with a visible link is a choice. Chrome
    /// can nest either role inside the other, with groups between them.
    static func collectResults<T: Tree>(
        _ tree: T, expected:Snapshot<T.Node>? = nil, official:CanvaPage? = nil, guide:BrowserCommand? = nil
    ) throws -> ResultPage? {
        try Task.checkCancellation()
        let page = try snapshot(tree)
        guard expected == nil || expected == page else { return nil }
        let provider: Engine?
        if let guide {
            guard official == nil, expected != nil else { return nil }
            provider = guideEngine(page.address,command:guide)
        } else { provider = engine(page.address) }
        guard let engine = provider else { return nil }
        if let official, !canvaQuery(page.address,page:official) { return nil }
        let canonical = official.map { BrowserCommand.canva($0).destination.absoluteString }
        var officialLinks = 0
        typealias Link = (url: URL, frame: CGRect, title: String?)
        typealias Heading = (frame: CGRect, title: String?)
        let budget = 1_280
        var stack: [(T.Node, Link?, Heading?, ResultRow?)] = try tree.children(page.area, limit: budget).reversed().map { ($0, nil, nil, nil) }
        var count = stack.count
        var rows = [ResultRow]()
        while let (node, inheritedLink, inheritedHeading, labelledRow) = stack.popLast() {
            try Task.checkCancellation()
            guard try !tree.flag(node,"AXHidden"), let role = try tree.text(node,"AXRole") else { continue }
            let subrole = try tree.text(node,"AXSubrole") ?? ""
            guard !["AXDialog","AXSheet","AXSystemDialog"].contains(role), !subrole.contains("Dialog"),
                  try !tree.flag(node,"AXModal"), try tree.text(node,"AXDOMTag")?.lowercased() != "dialog" else { return nil }
            guard contentRoles.contains(role), try safe(tree, node) else { continue }
            if official != nil || (guide != nil && labelledRow != nil) {
                // Inspect exposed ad markers on visible, non-editable content only.
                // No page text is retained beyond this request.
                let bounds = try tree.frame(node)
                if let bounds, !bounds.intersects(page.viewport) { continue }
                if role == "AXStaticText" {
                    guard let bounds, !bounds.isEmpty, page.viewport.contains(bounds) else { continue }
                    if let raw = try tree.text(node,"AXValue") {
                        guard !sponsored(raw) else { return nil }
                        if let labelledRow {
                            guard bounds.intersects(labelledRow.frame), let text = resultTitle(raw),
                                  labelledRow.title.lowercased().contains(text.lowercased()) else { return nil }
                        }
                    }
                }
                for key in ["AXTitle","AXDescription"] {
                    if let raw = try tree.text(node,key), sponsored(raw) { return nil }
                }
            }
            var link = inheritedLink
            var heading = inheritedHeading
            if role == "AXLink" || role == "AXHeading" {
                guard let frame = try tree.frame(node), !frame.isEmpty, page.viewport.contains(frame) else { continue }
                let name = try tree.text(node,"AXTitle")
                let description = try tree.text(node,"AXDescription")
                let title = resultTitle(name) ?? resultTitle(description)
                if official != nil || guide != nil {
                    for raw in [name,description].compactMap({ $0 }) where !raw.isEmpty {
                        guard let label = resultTitle(raw), label.lowercased() == title?.lowercased() else { return nil }
                    }
                }
                if role == "AXLink" {
                    guard link == nil, let raw = try tree.text(node, "AXURL"),
                          let url = destination(raw, engine: engine) else { continue }
                    if raw == canonical {
                        officialLinks += 1
                        guard officialLinks == 1 else { return nil }
                    }
                    link = (url, frame, title)
                } else {
                    heading = (frame, title)
                }
            } else if role == "AXStaticText" {
                guard let link, let headingFrame = heading?.frame, let frame = try tree.frame(node),
                      !frame.isEmpty, page.viewport.contains(frame),
                      frame.intersects(headingFrame.intersection(link.frame)) else { continue }
                heading?.title = try resultTitle(tree.text(node, "AXValue"))
            } else if let frame = try tree.frame(node), !frame.isEmpty, !frame.intersects(page.viewport) {
                continue
            }
            var label = labelledRow
            if let pair = link, let header = heading, let title = header.title ?? pair.title,
               pair.frame.intersects(header.frame) {
                let row = ResultRow(title:title,url:pair.url,frame:header.frame)
                if guide != nil {
                    guard !sponsored(title) else { continue }
                    if let one = header.title, let two = pair.title, one.lowercased() != two.lowercased() { continue }
                }
                rows.append(row)
                if official == nil && guide == nil { continue }
                if guide != nil || pair.url.absoluteString == canonical {
                    if let one = header.title, let two = pair.title, one.lowercased() != two.lowercased() { return nil }
                    label = row
                }
                // Still inspect descendants for a conflicting, modal or sponsored label.
                link = nil
                heading = nil
            }
            if role == "AXStaticText" { continue }
            let children = try tree.children(node, limit: budget - count)
            count += children.count
            stack.append(contentsOf: children.reversed().map { ($0, link, heading, label) })
        }
        if let official {
            // Never infer uniqueness from the numbered list. It removes duplicates
            // and displays only the first three rows.
            let hits = rows.filter { $0.url.absoluteString == canonical }
            guard officialLinks == 1, hits.count == 1, let hit = hits.first,
                  appropriateCanvaTitle(hit.title,page:official),
                  !rows.contains(where: { $0 != hit && $0.frame.intersects(hit.frame) }),
                  try snapshot(tree) == page else { return nil }
            return ResultPage(address:page.address,viewport:page.viewport,rows:[hit])
        }
        return try choices(rows, tree: tree, page: page)
    }

    private static func choices<T: Tree>(_ collected: [ResultRow], tree: T, page: Snapshot<T.Node>) throws -> ResultPage? {
        var rows = collected
        guard !rows.isEmpty, try snapshot(tree) == page else { return nil }
        try Task.checkCancellation()
        rows.sort { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
        var seen = Set<URL>()
        let choices = rows.filter { seen.insert($0.url).inserted }
        return ResultPage(address: page.address, viewport: page.viewport, rows: Array(choices.prefix(3)))
    }
}

extension BrowserManual {
    private static let controlRoles: Set<String> = ["AXButton", "AXTab", "AXRadioButton"]
    private static let controlContainers: Set<String> = ["AXToolbar", "AXTabGroup", "AXScrollArea", "AXSplitGroup", "AXSidebar"]

    static func editorAddress(_ address: String) -> Bool {
        let pattern = #"^https://www[.]canva[.]com/design/[A-Za-z0-9_-]{6,64}(/[A-Za-z0-9_-]{6,128})?/edit$"#
        return address.utf8.count <= 240 && address.range(of: pattern, options: .regularExpression) == address.startIndex..<address.endIndex
    }

    // Capture handles and selection metadata only. Read the field after an explicit edit request.
    struct CanvaPageBinding: @unchecked Sendable {
        let window: AXUIElement
        let area: AXUIElement
        let address: String
        let viewport: CGRect
        let editing: EditingTarget?
    }

    @MainActor static func bindChrome(pid:pid_t, onset:ChromeOnset) async -> ChromeBinding? {
        await readPage(pid:pid,chromeOnly:true) { tree -> ChromeBinding? in
            let pair = try tree.focused()
            guard pair.window == onset.window, pair.focus == onset.focus,
                  try nearestArea(tree,from:pair.focus) == onset.area else { return nil }
            let focus = pair.focus
            let editing = try tree.text(focus,"AXRole") == "AXTextArea" ? focus : nil
            let page = try snapshot(tree, controls: true, editing: editing, exporting: editing == nil)
            guard page.window == onset.window, page.area == onset.area, try tree.focused().focus == focus else { return nil }
            if galleries.contains(page.address) || engine(page.address) != nil {
                guard editing == nil, let anchor = try resultFocus(tree),
                      anchor.window == page.window, anchor.focus == focus, anchor.area == page.area else { return nil }
                return .results(ResultBinding(focus:anchor,page:page))
            }
            guard templateURL(page.address) != nil || editorAddress(page.address) else { return nil }
            var target: EditingTarget?
            if let editing {
                guard let frame = try tree.frame(editing), page.viewport.contains(frame),
                      let range = try singleSelection(tree,editing), try tree.focused().focus == editing else { return nil }
                target = EditingTarget(node:editing,frame:frame,selection:range)
            }
            return .editor(CanvaPageBinding(window:page.window,area:page.area,address:page.address,viewport:page.viewport,editing:target))
        }
    }

    static func sameEditor(_ tree:LiveTree, binding:CanvaPageBinding, field:AXUIElement) throws -> Bool {
        let current = try snapshot(tree,controls:true,editing:field)
        return current.window == binding.window && current.area == binding.area &&
            current.address == binding.address && current.viewport == binding.viewport
    }

    struct CanvaMatch<Node: Equatable>: Equatable {
        let node: Node
        let path: [Node]
        let frame: CGRect
        let label: String
        let role: String
    }

    private static func controlLabel<T: Tree>(_ tree: T, node: T.Node, action: CanvaControl) throws -> String? {
        let allowed: Set<String> = switch action {
        case .customise: ["customize this template", "customise this template"]
        case .text: ["text"]
        case .heading: ["add a heading"]
        case .textBox: ["add a text box"]
        }
        let labels = try ["AXTitle","AXDescription"].compactMap { try tree.text(node,$0) }
            .filter { !$0.isEmpty }.map { $0.lowercased() }
        guard let first = labels.first, allowed.contains(first), labels.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    private static func panel<T: Tree>(_ tree: T, _ node: T.Node, role: String, action: CanvaControl) throws -> Bool {
        if role == "AXTabGroup" && action == .text { return true }
        if role == "AXToolbar" || role == "AXSidebar" { return true }
        let subrole = try tree.text(node,"AXSubrole")
        if subrole == "AXLandmarkComplementary" || subrole == "AXTabPanel" { return true }
        return false
    }

    static func findCanva<T: Tree>(_ tree: T, action: CanvaControl) throws -> CanvaMatch<T.Node>? {
        let page = try snapshot(tree, controls: true)
        guard action == .customise ? templateURL(page.address) != nil : editorAddress(page.address) else { return nil }
        let budget = 1280
        var stack: [(T.Node,[T.Node],Bool)] = [(page.area,[],false)]
        var visited = 1
        var match: CanvaMatch<T.Node>?
        while let (node,path,inPanel) = stack.popLast() {
            try Task.checkCancellation()
            var panelFound = inPanel
            if node != page.area {
                guard let role = try tree.text(node,"AXRole"), try !tree.flag(node,"AXHidden") else { continue }
                let subrole = try tree.text(node,"AXSubrole") ?? ""
                let tag = try tree.text(node,"AXDOMTag")?.lowercased()
                let modal = try tree.flag(node,"AXModal")
                if ["AXDialog","AXSheet","AXSystemDialog"].contains(role) || subrole.contains("Dialog") ||
                    tag == "dialog" || modal { return nil }
                if controlRoles.contains(role) {
                    guard (action == .text || role == "AXButton"), action == .customise || panelFound,
                          try safe(tree,node,button:true), try tree.flag(node,"AXEnabled"),
                          let label = try controlLabel(tree,node:node,action:action),
                          let frame = try tree.frame(node), !frame.isEmpty, page.viewport.contains(frame)
                    else { continue }
                    guard match == nil else { return nil }
                    match = CanvaMatch(node:node,path:path,frame:frame,label:label,role:role)
                    continue
                }
                guard (contentRoles.contains(role) || controlContainers.contains(role)),
                      !["AXLink","AXStaticText","AXArticle","AXBlockQuote"].contains(role),
                      tag != "canvas", tag != "svg", try safe(tree,node) else { continue }
                if try panel(tree,node,role:role,action:action) { panelFound = true }
            }
            guard path.count < 40 else { return nil }
            let children = try tree.children(node,limit:budget-visited)
            visited += children.count
            let ancestors = path + [node]
            stack.append(contentsOf:children.map { ($0,ancestors,panelFound) })
        }
        guard let match, try snapshot(tree,controls:true) == page else { return nil }
        return match
    }

    static func revalidateCanva<T: Tree>(_ tree: T, match: CanvaMatch<T.Node>, action: CanvaControl,
                                         area: T.Node) throws -> Bool {
        guard try tree.text(match.node,"AXRole") == match.role,
              try tree.flag(match.node,"AXEnabled"), try safe(tree,match.node,button:true),
              try !tree.flag(match.node,"AXModal"), try controlLabel(tree,node:match.node,action:action) == match.label,
              try tree.frame(match.node) == match.frame else { return false }
        var cursor = match.node
        var qualified = action == .customise
        for ancestor in match.path.reversed() {
            guard try tree.parent(cursor) == ancestor, try safe(tree,ancestor),
                  try !tree.flag(ancestor,"AXModal") else { return false }
            cursor = ancestor
            if ancestor == area { continue }
            guard let role = try tree.text(ancestor,"AXRole"), contentRoles.contains(role) || controlContainers.contains(role),
                  !["AXLink","AXStaticText","AXArticle","AXBlockQuote"].contains(role),
                  try tree.text(ancestor,"AXSubrole")?.contains("Dialog") != true,
                  !["canvas","svg","dialog"].contains(try tree.text(ancestor,"AXDOMTag")?.lowercased() ?? "") else { return false }
            if try panel(tree,ancestor,role:role,action:action) { qualified = true }
        }
        return cursor == area && qualified
    }

    private struct PreparedCanva: @unchecked Sendable {
        let match: CanvaMatch<AXUIElement>
        let inventory: CanvaInventory<AXUIElement>?
        let focus: AXUIElement
        let windowFrame: CGRect
        let expiry: ContinuousClock.Instant
    }

    static func visible(_ tree: LiveTree, _ match: CanvaMatch<AXUIElement>) throws -> Bool {
        let app = AXUIElementCreateApplication(tree.pid)
        guard AXUIElementSetMessagingTimeout(app,tree.timeout) == .success else { return false }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app,Float(match.frame.midX),Float(match.frame.midY),&hit) == .success,
              let hit else { return false }
        if hit != match.node {
            guard let role = try tree.text(hit,"AXRole"), ["AXStaticText","AXImage"].contains(role),
                  try safe(tree,hit), try tree.parent(hit) == match.node else { return false }
        }
        var actions: CFArray?
        return AXUIElementCopyActionNames(match.node,&actions) == .success && (actions as? [String])?.contains("AXPress") == true
    }

    @MainActor static func pressCanva(_ action: CanvaControl, binding: CanvaPageBinding, pid: pid_t, text: String?,
                                      authorised: @escaping @MainActor (CGPoint,CGRect) -> Bool) async -> CanvaOutcome {
        guard binding.editing == nil else { return .unavailable }
        let pressBy = ContinuousClock.now.advanced(by:.milliseconds(text == nil ? 3000 : 1800))
        let prepared: PreparedCanva? = await readPage(pid:pid,chromeOnly:true) { tree in
            let start = try snapshot(tree,controls:true)
            guard start.window == binding.window, start.area == binding.area, start.address == binding.address,
                  start.viewport == binding.viewport, let match = try findCanva(tree,action:action) else { return nil }
            let inventory = text == nil ? nil : try canvaInventory(tree,area:binding.area)
            if text != nil && inventory == nil { return nil }
            let page = try snapshot(tree,controls:true)
            guard page.window == binding.window, page.area == binding.area, page.address == binding.address,
                  page.viewport == binding.viewport, let frame = try tree.frame(page.window),
                  try visible(tree,match) else { return nil }
            let focus = try tree.focused().focus
            return PreparedCanva(match:match,inventory:inventory,focus:focus,windowFrame:frame.integral,expiry:.now.advanced(by:.milliseconds(120)))
        }
        guard let prepared else { return .unavailable }
        let match = prepared.match
        let centre = CGPoint(x:match.frame.midX,y:match.frame.midY)
        guard authorised(centre,prepared.windowFrame) else { return .unavailable }
        let tree = LiveTree(pid:pid,deadline:min(prepared.expiry,.now.advanced(by:.milliseconds(32))),timeout:0.004)
        do {
            let (window,focus) = try tree.focused()
            guard window == binding.window, focus == prepared.focus, try tree.text(binding.area,"AXURL") == binding.address,
                  try !tree.flag(binding.area,"AXBusy"),
                  try revalidateCanva(tree,match:match,action:action,area:binding.area),
                  try visible(tree,match), authorised(centre,prepared.windowFrame),
                  !Task.isCancelled, ContinuousClock.now < min(pressBy,tree.deadline) else { return .unavailable }
            guard AXUIElementPerformAction(match.node,kAXPressAction as CFString) == .success else { return .uncertain }
            guard let text, let inventory = prepared.inventory else { return .sent }
            return await fillCanva(action:action,text:text,binding:binding,pid:pid,inventory:inventory,
                                   previousFocus:prepared.focus,button:match.node,authorised:authorised)
        } catch { return .unavailable }
    }
}
