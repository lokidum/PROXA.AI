import Cocoa
import CryptoKit

/// Explicit insertion and search requests fingerprint document text during
/// preparation so a pending review need not retain the original document.
struct WriteIdentity {
    static let maximumLength = DictationInsert.documentLimit
    private let document: SHA256.Digest
    private let payload: SHA256.Digest
    private let isDraft: Bool

    init?(original: String, text: String, state: DocumentState, isDraft: Bool = false) {
        guard state.count <= Self.maximumLength, original.utf16.count == state.count,
              state.selection.length == 0,
              isDraft ? DraftTransfer.accepts(text) : (!text.isEmpty && text.utf16.count <= 1_000 &&
                  text.rangeOfCharacter(from: .controlCharacters) == nil),
              state.selection.location == state.count ||
              original.indices.contains(String.Index(utf16Offset:state.selection.location, in:original))
        else { return nil }
        // A combining mark or join at either edge can make the inserted range
        // impossible to select independently for undo.
        guard let edit = Insertion(original, state.selection, text),
              let range = Range(edit.range, in: edit.after),
              edit.after.indices.contains(range.lowerBound),
              range.upperBound == edit.after.endIndex || edit.after.indices.contains(range.upperBound)
        else { return nil }
        self.isDraft = isDraft
        document = SHA256.hash(data: Data(original.utf8))
        payload = SHA256.hash(data: Data(text.utf8))
    }

    func matches(original: String, text: String) -> Bool {
        original.utf16.count <= Self.maximumLength && text.utf16.count <= (isDraft ? DraftTransfer.maximumLength : 1_000) &&
        document == SHA256.hash(data: Data(original.utf8)) &&
        payload == SHA256.hash(data: Data(text.utf8))
    }
}

func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element,key as CFString,&value) == .success else { return nil }
    return value as? T
}
/// The subrole as `SecureSubrole` reads it: absent only when the app says there is none, unreadable on any
/// failure or timeout, so a slow app can never make a password field look ordinary.
func subroleRead(_ element: AXUIElement) -> SecureSubrole.Read {
    var value: CFTypeRef?
    switch AXUIElementCopyAttributeValue(element, "AXSubrole" as CFString, &value) {
    case .success:
        guard let value else { return .absent }
        guard let text = value as? String else { return .unreadable }
        return .text(text)
    case .noValue, .attributeUnsupported: return .absent
    default: return .unreadable
    }
}
func setAttribute(_ element: AXUIElement, _ key: String, _ value: CFTypeRef) -> Bool {
    AXUIElementSetAttributeValue(element,key as CFString,value) == .success
}

final class Desktop {
    /// Said when the readback after a dictation insert did not match. The text may or may not be there.
    static let unverified = "Could not confirm the text landed. Check the field, or say undo that."
    @MainActor var insertionBounds: ((CGRect, pid_t) -> Void)?

    // All AX calls and undo data are confined to this serial queue.
    private let queue = DispatchQueue(label:"co.nunik.proxa.desktop",qos:.userInitiated)
    /// `proxa.dictation.insert.web` and `proxa.browser.safari`, read on every use. Tests replace it before any call.
    var webKeys: () -> (web: Bool, safari: Bool) = { (ExperimentalFlags.effective(WebFieldInsert.key), SafariWeb.on) }
    /// The Safari language folder the private-window rule matches strings against. Tests replace it before any call.
    var browserLanguage: () -> String? = { PrivateWindow.appLanguage }
    private var undo: (AXUIElement,Insertion)? { didSet { if undo == nil { webUndo = false } } }
    /// The held undo came from a plain web input or textarea, so it restores the earlier value while the box still
    /// holds exactly what Proxa wrote (core/WebFieldInsert.swift). A rich editor undoes by range like a native field.
    private var webUndo = false
    private struct Target {
        let pid: pid_t
        let app, window, field: AXUIElement
        let state: DocumentState
        let started: TimeInterval
        let token: UUID
        var write: WriteIdentity?
        /// True only for a field captured for dictation insert (`proxa.dictation.insert`). Every other capture is the
        /// TextEdit one, exactly as before.
        var dictation = false
        /// How a web text box in Chrome, or Safari with its key on, takes the text. Nil for every native field.
        var web: WebFieldInsert.Method?
        /// The web facts the card was decided on and the onset binding, so the write can check them again.
        var webFacts: WebField?
        var webBound: DictationBinding?
        /// The buttons the card was decided on (the onset context's nearby buttons) and whether a consequential
        /// control was seen, so the write can refuse a control that appeared since.
        var webDecided: [String] = []
        var webConsequential = false
    }
    private var target: Target?
    private struct WindowLease {
        let saved: Target
        let snapshot: WindowNumbers
        let frame: CGRect
        let buttons: [WindowChoice:AXUIElement]
    }
    private var windowLease: WindowLease?
    private struct SearchLease {
        let id: UUID
        let saved: Target
        let digest: SHA256.Digest
        let ranges: [NSRange]
    }
    private var searchLease: SearchLease?
    private let gate = CancellationGate()
    func cancellationProbe() -> () -> Bool {
        let token = gate.renew()
        return { [gate] in gate.accepts(token) }
    }
    func cancel(clearUndo: Bool = false) {
        gate.renew()
        queue.async {
            self.target = nil
            self.windowLease = nil
            self.searchLease = nil
            if clearUndo { self.undo = nil }
        }
    }
    private func state(_ field: AXUIElement) -> DocumentState? {
        var cf = CFRange()
        guard let count: Int = attribute(field,"AXNumberOfCharacters"),
              let selection: AXValue = attribute(field,"AXSelectedTextRange"),
              AXValueGetValue(selection,.cfRange,&cf) else { return nil }
        return DocumentState(count, NSRange(location:cf.location,length:cf.length))
    }
    private func current(_ pid: pid_t, dictation: Bool = false) -> Bool {
        let app = NSWorkspace.shared.frontmostApplication
        if dictation {
            guard app?.processIdentifier == pid else { return false }
            if DictationInsert.app(bundle: app?.bundleIdentifier, path: app?.bundleURL?.path) != nil { return true }
            // A web text box: Chrome, or Safari with proxa.browser.safari on, at its system install path. Safari's
            // path is a link into the signed system cryptex, so both sides are resolved before they are compared.
            let bundle = app?.bundleIdentifier
            let keys = webKeys()
            guard keys.web, WebFieldInsert.browserAllowed(bundle, safari: keys.safari), let expected = WebFieldInsert.browserPath(bundle),
                  let actual = app?.bundleURL else { return false }
            return actual.resolvingSymlinksInPath().path == URL(fileURLWithPath: expected).resolvingSymlinksInPath().path
        }
        return app?.processIdentifier == pid && app?.bundleURL?.path == "/System/Applications/TextEdit.app"
    }
    func capture(_ pid: pid_t) {
        let token = gate.renew()
        let started = ProcessInfo.processInfo.systemUptime
        queue.async {
            self.target = nil
            self.windowLease = nil
            self.searchLease = nil
            guard self.gate.accepts(token), self.current(pid), AXIsProcessTrusted() else { return }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app,0.08)
            guard let window: AXUIElement = attribute(app,"AXFocusedWindow"),
                  attribute(window,"AXSubrole") as String? == "AXStandardWindow",
                  let field: AXUIElement = attribute(app,"AXFocusedUIElement"),
                  attribute(field,"AXRole") as String? == "AXTextArea",
                  let state = self.state(field), self.gate.accepts(token),
                  ProcessInfo.processInfo.systemUptime - started < 0.4 else { return }
            self.target = Target(pid:pid,app:app,window:window,field:field,state:state,started:started,token:token)
        }
    }
    /// The focused window and field at speech onset, held so a later insert can prove it is the same field.
    struct DictationBinding {
        let window: AXUIElement
        let field: AXUIElement
        /// For a web text box: the web area (the tab), a process-local stamp of its address and the box's frame.
        var area: AXUIElement? = nil
        var page: Int? = nil
        var frame: CGRect? = nil
    }

    /// The bundle of the app that owns `pid`: the front app's, and only when the front app is that process.
    private func owner(_ pid: pid_t) -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid else { return nil }
        return app.bundleIdentifier
    }

    /// Binds the focused window and field of an in-scope app, or nil. Reads only roles, no text. A web text box also
    /// binds its web area, the address stamp and its frame, so a changed tab, page or layout refuses later.
    func bindDictation(_ pid: pid_t) -> DictationBinding? {
        guard AXIsProcessTrusted(), current(pid, dictation: true) else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.08)
        guard let window: AXUIElement = attribute(app,"AXFocusedWindow"),
              let field: AXUIElement = attribute(app,"AXFocusedUIElement") else { return nil }
        var binding = DictationBinding(window:window,field:field)
        // The page address is read and stamped only in a window the browser says is ordinary, and only for a field
        // inside exactly one web area. Otherwise the binding has no area and the insert refuses later.
        let reading = Reading()
        // The bundle of the process whose window was read, never merely whichever app is in front.
        guard let front = owner(pid), DictationInsert.app(bundle: front) == nil,
              BrowserPrivacy.of(reading, window: window, bundle: front, language: browserLanguage()) == .normal,
              let (area, single) = webArea(field, reading), single,
              let page = pageStamp(area, reading), !reading.failed else { return binding }
        binding.area = area
        binding.page = page
        binding.frame = frame(of:field)
        return binding
    }

    /// Like `capture`, for the field of an in-scope app (`DictationInsert.apps`): a native text field or text area.
    /// The lease, the identity checks and the review are the same ones the TextEdit draft uses. The result is what the
    /// pure gate (`DictationInsert.gate`) decides on, built here from Accessibility reads and never from text. When
    /// the gate refuses, the caller cancels, and nothing is held.
    func captureDictation(_ pid: pid_t, context: WritingContext?, bound: DictationBinding?,
                          completion: @escaping (InsertField?) -> Void) {
        let token = gate.renew()
        let started = ProcessInfo.processInfo.systemUptime
        queue.async {
            self.target = nil
            self.windowLease = nil
            self.searchLease = nil
            func finish(_ reading: InsertField?) {
                DispatchQueue.main.async { completion(reading) }
            }
            guard self.gate.accepts(token), self.current(pid, dictation: true), AXIsProcessTrusted(),
                  let context else { return finish(nil) }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app,0.08)
            guard let window: AXUIElement = attribute(app,"AXFocusedWindow"),
                  attribute(window,"AXSubrole") as String? == "AXStandardWindow",
                  let field: AXUIElement = attribute(app,"AXFocusedUIElement"),
                  let role: String = attribute(field,"AXRole"),
                  let state = self.state(field), self.gate.accepts(token) else { return finish(nil) }
            var reading = InsertField(pid: pid, context: context, role: role)
            let subrole: String? = attribute(field,"AXSubrole")
            reading.secure = subrole?.contains("Secure") == true || role.contains("Secure")
            reading.sheet = !self.noSheet(window)
            reading.length = state.count
            reading.writable = attribute(field,"AXEnabled") as Bool? != false && self.settable(field,"AXSelectedText")
            reading.web = self.isWeb(field)
            if let bound {
                reading.sameWindow = CFEqual(bound.window,window)
                reading.sameField = CFEqual(bound.field,field)
            }
            // A web text box in Chrome, or Safari with its key on. Values for the pure gate only, never the box's text.
            // Every field of an allowed browser goes through the web gate, so the browser's own address field or
            // toolbar is refused there and is never treated as a native field.
            let browser = self.owner(pid)
            let keys = self.webKeys()
            if keys.web, WebFieldInsert.browserAllowed(browser, safari: keys.safari), DictationInsert.app(bundle: browser) == nil, let browser {
                reading.web = true
                let web = self.webField(browser, window: window, field: field, role: role, subrole: subrole, bound: bound)
                reading.webField = web
                reading.writable = attribute(field,"AXEnabled") as Bool? != false && WebFieldInsert.method(web) != nil
            }
            guard self.gate.accepts(token), ProcessInfo.processInfo.systemUptime - started < 0.9 else { return finish(nil) }
            let native = reading.role.map({ DictationInsert.textRoles.contains($0) }) == true && !reading.web
            // A web target is held only for a text box on an https page in a window confirmed ordinary. The pure
            // gate still decides; this only keeps a refused box from ever being writable.
            let webMethod = reading.webField.flatMap { web -> WebFieldInsert.Method? in
                // With no binding this capture is for undo only: the write check below refuses any write through it.
                let fine = WebFieldInsert.fieldRefusal(web, bundle: browser, safari: keys.safari) == nil
                guard fine || (bound == nil && WebFieldInsert.undoAllowed(web)) else { return nil }
                return WebFieldInsert.method(web)
            }
            if native || webMethod != nil, !reading.secure,
               reading.writable, reading.sameWindow, reading.sameField, !reading.sheet {
                var saved = Target(pid:pid,app:app,window:window,field:field,state:state,started:started,token:token)
                saved.dictation = true
                saved.web = native ? nil : webMethod
                if !native, let web = reading.webField,
                   WebFieldInsert.fieldRefusal(web, bundle: browser, safari: keys.safari) == nil {
                    saved.webFacts = web
                    saved.webBound = bound
                    saved.webDecided = context.nearbyButtons
                    saved.webConsequential = reading.consequentialControl
                }
                self.target = saved
            }
            finish(reading)
        }
    }

    /// Desktop-local values for `SafariWeb.inspect`, `BrowserPrivacy` and the web facts. Queue-confined like every
    /// other read here. A read that fails or times out is told apart from one that has no value, as
    /// `SnapshotWeb.LiveReading` does, and any failure marks the whole reading as failed: the gate then refuses.
    private final class Reading: WebAXReading {
        private(set) var failed = false
        func value<T>(_ node: AXUIElement, _ key: String) -> T? {
            var value: CFTypeRef?
            switch AXUIElementCopyAttributeValue(node,key as CFString,&value) {
            case .success: return value as? T
            case .noValue, .attributeUnsupported: return nil
            default:
                failed = true
                return nil
            }
        }
        func string(_ node: AXUIElement, _ key: String) -> String? {
            let raw: AnyObject? = value(node,key)
            if let url = raw as? URL { return url.absoluteString }
            return raw as? String
        }
        func bool(_ node: AXUIElement, _ key: String) -> Bool? { value(node,key) }
        func parent(_ node: AXUIElement) -> AXUIElement? { value(node,"AXParent") }
        func children(_ node: AXUIElement) -> [AXUIElement] { Array((value(node,"AXChildren") as [AXUIElement]? ?? []).prefix(64)) }
        /// Every child for the private-window check, or nil past 256: a list that was cut is not complete.
        func allChildren(_ node: AXUIElement) -> [AXUIElement]? {
            let all: [AXUIElement] = value(node,"AXChildren") ?? []
            return all.count <= 256 ? all : nil
        }
        func someChildren(_ node: AXUIElement, limit: Int) -> [AXUIElement] {
            Array((value(node,"AXChildren") as [AXUIElement]? ?? []).prefix(limit))
        }
    }

    /// The nearest web area above the field, and whether it is the only one up to the window. The walk must reach
    /// the window itself: a page inside another page (a frame or iframe), a parent that cannot be read, or a walk
    /// that ends anywhere but the window is not single. Nil when there is no web area at all.
    private func webArea(_ field: AXUIElement, _ reading: Reading) -> (AXUIElement, Bool)? {
        var node = field
        var found: AXUIElement?
        for _ in 0..<48 {
            let role: String? = reading.value(node,"AXRole")
            if role == "AXWindow" { return found.map { ($0, !reading.failed) } }
            if role == "AXWebArea" {
                if let found { return (found, false) }
                found = node
            }
            guard let parent: AXUIElement = reading.value(node,"AXParent") else { return found.map { ($0, false) } }
            node = parent
        }
        return found.map { ($0, false) }
    }

    /// A process-local change detector for the page address. The address itself is never kept.
    private func pageStamp(_ area: AXUIElement, _ reading: Reading) -> Int? {
        reading.string(area,"AXURL").map { $0.hashValue }
    }

    private func clipped(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return String(text.prefix(200))
    }

    /// The facts `WebFieldInsert.gate` decides on. Privacy and the Safari surface are judged first, from the window's
    /// private flags and title and Safari's structure; a window that is not confirmed ordinary is not read further at
    /// all. Then: roles, the identifier, class and autocomplete words the browser publishes, labels and up to four
    /// short nearby words (classification only, never kept or logged), the web area and its host, the onset binding,
    /// what can be set and the buttons of the form.
    private func webField(_ browser: String, window: AXUIElement, field: AXUIElement, role: String, subrole: String?,
                          bound: DictationBinding?) -> WebField {
        let reading = Reading()
        var web = WebField(browser: browser)
        web.role = role
        web.subrole = subrole
        let language = browserLanguage()
        web.privacy = BrowserPrivacy.of(reading, window: window, bundle: browser, language: language)
        if SafariWeb.isSafari(browser) {
            web.safariSurface = web.privacy == .normal ? SafariWeb.inspect(reading, window: window, focus: field, language: language).surface
                                                       : (web.privacy == .privateWindow ? .privateWindow : .unknownPrivacy)
        }
        guard !web.unread else { return web }
        web.domTag = reading.value(field,"AXDOMTag")
        var hints = [String]()
        for key in ["AXDOMIdentifier", "AXAutocompleteValue"] { if let hint = clipped(reading.value(field,key)) { hints.append(hint) } }
        if let classes: [String] = reading.value(field,"AXDOMClassList") { hints += classes.prefix(12).compactMap { clipped($0) } }
        web.hints = hints
        var labels = [String]()
        for key in ["AXPlaceholderValue", "AXTitle", "AXDescription", "AXHelp"] {
            if let label = clipped(reading.value(field,key)) { labels.append(label) }
        }
        if let title: AXUIElement = reading.value(field,"AXTitleUIElement") {
            for key in ["AXTitle", "AXDescription"] { if let label = clipped(reading.value(title,key)) { labels.append(label) } }
        }
        if let parent: AXUIElement = reading.value(field,"AXParent") {
            var near = 0
            for sibling in reading.children(parent).prefix(16) where near < 4 && !CFEqual(sibling,field) {
                guard reading.value(sibling,"AXRole") as String? == "AXStaticText", let text: String = reading.value(sibling,"AXValue"),
                      text.utf16.count <= 60 else { continue }
                labels.append(text)
                near += 1
            }
        }
        web.labels = labels
        let found = webArea(field, reading)
        web.inPage = found != nil
        web.singleArea = found?.1 == true
        if let (area, _) = found { web.host = reading.string(area,"AXURL").flatMap(SafariWeb.host) }
        // Fail closed: with no onset binding, or one without a web area, nothing proves the same page or frame.
        if let bound, let then = bound.area, let (area, _) = found, let stamp = bound.page {
            web.samePage = CFEqual(area,then) && pageStamp(area, reading) == stamp
            web.sameFrame = bound.frame != nil && frame(of:field) == bound.frame
        }
        web.selectedTextSettable = settable(field,"AXSelectedText")
        web.valueSettable = settable(field,"AXValue")
        let buttons = formButtons(field, area: found?.0, reading)
        web.formButtons = buttons.names
        web.formButtonsComplete = buttons.complete
        web.nearbyButtons = nearbyButtons(field, reading)
        web.readsComplete = !reading.failed
        return web
    }

    /// The controls a button list counts: buttons, links and menu and pop-up buttons can all submit or navigate.
    private static let buttonRoles: Set<String> = ["AXButton", "AXLink", "AXMenuButton", "AXPopUpButton"]

    /// The name of one control, or nil when it has none with a letter in it: such a control is nameless.
    private func controlName(_ node: AXUIElement, _ reading: Reading) -> String? {
        for key in ["AXTitle", "AXDescription"] {
            if let named = clipped(reading.value(node,key)), named.contains(where: { $0.isLetter }) { return named }
        }
        return nil
    }

    /// Control names in the field's form or, when the page marks no form, in its whole web area. Not complete when
    /// the walk up cannot be read, the budget runs out first or a control has no name, and the gate then refuses.
    private func formButtons(_ field: AXUIElement, area: AXUIElement?, _ reading: Reading) -> (names: [String], complete: Bool) {
        guard let area else { return ([], false) }
        var root = field
        var form: AXUIElement?
        var reached = false
        for _ in 0..<48 {
            guard let parent: AXUIElement = reading.value(root,"AXParent") else { return ([], false) }
            if CFEqual(parent,area) { reached = true; break }
            root = parent
            let role: String? = reading.value(root,"AXRole")
            let subrole: String? = reading.value(root,"AXSubrole")
            if role == "AXForm" || subrole?.contains("Form") == true { form = root; reached = true; break }
        }
        guard reached else { return ([], false) }
        var names = [String]()
        var pending = [form ?? area]
        var visited = 0
        var complete = true
        while !pending.isEmpty {
            guard visited < 120, names.count < 12 else { return (names, false) }
            let node = pending.removeFirst()
            visited += 1
            if let role: String = reading.value(node,"AXRole"), Self.buttonRoles.contains(role) {
                if let named = controlName(node, reading) { names.append(named) } else { complete = false }
            }
            let kids = reading.children(node)
            if kids.count > 24 { complete = false }
            pending += kids.prefix(24)
        }
        return (names, complete && !reading.failed)
    }

    /// The controls right next to the box, in the same scope the onset context reads (the parent and its groups,
    /// then the grandparent when the parent has none), so the write can compare them with what the card saw.
    private func nearbyButtons(_ field: AXUIElement, _ reading: Reading) -> [String] {
        var names = [String]()
        var visited = 0
        func scan(_ container: AXUIElement, depth: Int) {
            guard depth >= 0 else { return }
            for child in reading.children(container).prefix(40) where visited < 80 && names.count < 12 {
                visited += 1
                let role: String? = reading.value(child,"AXRole")
                if let role, Self.buttonRoles.contains(role) { names.append(controlName(child, reading) ?? "") }
                else if role == "AXGroup" { scan(child, depth: depth - 1) }
            }
        }
        guard let parent: AXUIElement = reading.value(field,"AXParent") else { return [] }
        scan(parent, depth: 1)
        if names.isEmpty, let grandparent: AXUIElement = reading.value(parent,"AXParent") { scan(grandparent, depth: 1) }
        return names
    }

    private func settable(_ element: AXUIElement, _ key: String) -> Bool {
        var result = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element,key as CFString,&result) == .success && result.boolValue
    }

    /// A web text box shows a DOM tag, or sits inside a web area. Both are refused, so a Chrome page, or any web view,
    /// never reaches the write.
    private func isWeb(_ field: AXUIElement) -> Bool {
        if attribute(field,"AXDOMTag") as String? != nil { return true }
        var node = field
        for _ in 0..<24 {
            if attribute(node,"AXRole") as String? == "AXWebArea" { return true }
            guard let parent: AXUIElement = attribute(node,"AXParent") else { return false }
            node = parent
        }
        return true
    }

    private func isFocused(_ saved: Target, expected: DocumentState? = nil) -> Bool {
        guard gate.accepts(saved.token),
              let active: AXUIElement = attribute(saved.app,"AXFocusedWindow"), CFEqual(saved.window,active),
              let now: AXUIElement = attribute(saved.app,"AXFocusedUIElement"), CFEqual(saved.field,now),
              let owner: AXUIElement = attribute(saved.field,"AXWindow"), CFEqual(owner,saved.window),
              noSheet(saved.window),
              state(saved.field) == (expected ?? saved.state), current(saved.pid, dictation: saved.dictation),
              ProcessInfo.processInfo.systemUptime - saved.started < 25 else { return false }
        return gate.accepts(saved.token)
    }

    /// Use only after capture. Execution consumes the original target without
    /// extending its lease or silently switching to another document.
    func prepareWrite(_ text: String, pid: pid_t, isDraft: Bool = false, completion: @escaping (Bool) -> Void) {
        queue.async {
            defer {
                let token = self.target?.token
                DispatchQueue.main.async { [gate = self.gate] in
                    completion(token.map { gate.accepts($0) } ?? false)
                }
            }
            guard var saved = self.target else { return }
            self.target = nil
            // A web box held only for undo (no onset binding) is never prepared for a write.
            guard saved.pid == pid, saved.write == nil, saved.web == nil || saved.webFacts != nil, AXIsProcessTrusted(),
                  saved.state.count <= WriteIdentity.maximumLength,
                  saved.state.selection.length == 0, self.isFocused(saved),
                  let value: String = attribute(saved.field,"AXValue"),
                  let identity = WriteIdentity(original:value, text:text, state:saved.state, isDraft:isDraft),
                  self.isFocused(saved) else { return }
            saved.write = identity
            self.target = saved
        }
    }

    func execute(_ command: Command, pid: pid_t, completion: @escaping (String)->Void) {
        queue.async {
            let message = self.perform(command,pid:pid)
            DispatchQueue.main.async { completion(message) }
        }
    }
    /// Best effort only. Do not delay the insertion receipt or send
    /// document contents to the UI. AX reports global screen coordinates.
    private func reportBounds(_ range: NSRange, saved: Target) {
        queue.async { [self] in
            guard self.gate.accepts(saved.token), range.length > 0 else { return }
            func line(_ index: Int) -> Int? {
                var value: CFTypeRef?
                guard AXUIElementCopyParameterizedAttributeValue(saved.field,
                    kAXLineForIndexParameterizedAttribute as CFString,
                    NSNumber(value:index), &value) == .success else { return nil }
                return value as? Int
            }
            var input = CFRange(location:range.location, length:range.length)
            var value: CFTypeRef?
            var bounds = CGRect.zero
            guard let first = line(range.location), first >= 0,
                  first == line(NSMaxRange(range) - 1),
                  let parameter = AXValueCreate(.cfRange, &input),
                  AXUIElementCopyParameterizedAttributeValue(saved.field,
                      kAXBoundsForRangeParameterizedAttribute as CFString, parameter, &value) == .success,
                  let value, CFGetTypeID(value) == AXValueGetTypeID(),
                  AXValueGetValue(value as! AXValue, .cgRect, &bounds),
                  bounds.origin.x.isFinite, bounds.origin.y.isFinite,
                  (1...1600).contains(bounds.size.width), (1...80).contains(bounds.size.height),
                  let after = self.state(saved.field), after.count == saved.state.count + range.length,
                  after.selection == range || after.selection == NSRange(location:NSMaxRange(range), length:0),
                  self.isFocused(saved, expected:after) else { return }
            DispatchQueue.main.async { [weak self, bounds, pid = saved.pid, token = saved.token] in
                guard let self, self.gate.accepts(token), self.current(pid) else { return }
                self.insertionBounds?(bounds, pid)
            }
        }
    }

    private func perform(_ command: Command, pid: pid_t) -> String {
        let captured = target
        target = nil
        guard AXIsProcessTrusted() else { return "Allow Accessibility first" }
        guard let saved = captured, saved.pid == pid else { return "Focus a TextEdit document first" }
        let field = saved.field
        func focused(_ expected: DocumentState? = nil) -> Bool {
            isFocused(saved, expected:expected)
        }
        guard focused() else { return "Document or selection changed" }
        func select(_ range: NSRange) -> Bool {
            var cf = CFRange(location:range.location,length:range.length)
            guard let value = AXValueCreate(.cfRange,&cf), focused() else { return false }
            return setAttribute(field,"AXSelectedTextRange",value)
        }
        let refused = "Target changed or unavailable"
        switch command {
        case .scroll(let direction):
            guard let parent: AXUIElement = attribute(field,"AXParent"),
                  let bar: AXUIElement = attribute(parent,"AXVerticalScrollBar"),
                  let value: Double = attribute(bar,"AXValue") else { return "No vertical scroll bar" }
            let target = direction == "top" ? 0 : direction == "bottom" ? 1 : min(1,max(0,value + (direction == "up" ? -0.15 : 0.15)))
            guard focused(), setAttribute(bar,"AXValue",NSNumber(value:target)) else { return refused }
            return "Scroll requested · check document"
        case .select(let whereTo):
            guard let count: Int = attribute(field,"AXNumberOfCharacters"),
                  select(NSRange(location:whereTo == "end" ? count : 0,length:whereTo == "all" ? count : 0)) else { return refused }
            return "Selection requested"
        case .write(let text):
            guard let identity = saved.write,
                  let original: String = attribute(field,"AXValue"),
                  identity.matches(original:original, text:text),
                  let edit = Insertion(original,saved.state.selection,text)
            else { return "Document or insertion changed. Try again." }
            if let method = saved.web {
                // A web text box. Immediately before the write, the facts are read again against the onset binding
                // and must be exactly the ones the card was decided on: page, frame, host, privacy, Safari surface,
                // kind, labels and form buttons. Then one write and a readback. A box that ignored the write is said
                // plainly, and nothing is ever typed or pasted instead. Return is never pressed.
                guard let facts = saved.webFacts, let browser = owner(saved.pid),
                      let role: String = attribute(field,"AXRole") else { return WebFieldInsert.changedBeforeWrite }
                let again = webField(browser, window: saved.window, field: field, role: role,
                                     subrole: attribute(field,"AXSubrole"), bound: saved.webBound)
                guard again == facts, WebFieldInsert.fieldRefusal(again, bundle: browser, safari: webKeys().safari) == nil,
                      WebFieldInsert.method(again) == method,
                      WebFieldInsert.buttonsStillSafe(decided: saved.webDecided + facts.nearbyButtons + facts.formButtons,
                                                      consequential: saved.webConsequential,
                                                      now: again.nearbyButtons + again.formButtons),
                      focused() else { return WebFieldInsert.changedBeforeWrite }
                // The whole value is written from what was read before the checks above, so it is read once more
                // now and must still be exactly that text. Any change in between refuses.
                guard let fresh: String = attribute(field,"AXValue"), fresh.utf16.elementsEqual(original.utf16) else {
                    return WebFieldInsert.changedBeforeWrite
                }
                let wrote = method == .selectedText ? setAttribute(field,"AXSelectedText",text as CFString)
                                                    : setAttribute(field,"AXValue",edit.after as CFString)
                undo = nil
                let after: String? = attribute(field,"AXValue")
                let plain = WebFieldInsert.plainValue(facts)
                if wrote, WebFieldInsert.verified(expected:edit.after, readBack:after) {
                    undo = (field,edit)
                    webUndo = plain
                    return "Inserted · text verified"
                }
                if WebFieldInsert.ignored(before:edit.before, readBack:after) { return WebFieldInsert.ignoredWrite }
                undo = (field,edit)
                webUndo = plain
                return WebFieldInsert.unverifiedWrite
            }
            guard focused(), setAttribute(field,"AXSelectedText",text as CFString) else { return refused }
            undo = nil
            guard let result: String = attribute(field,"AXValue"), edit.matches(result) else {
                // A dictation insert keeps the existing undo on offer. It still removes the text only if the field
                // matches exactly what was inserted, and otherwise says it cannot.
                if saved.dictation { undo = (field,edit); return Desktop.unverified }
                return "Check insertion · undo unavailable"
            }
            undo = (field,edit)
            reportBounds(edit.range, saved:saved)
            return "Inserted · text verified"
        case .undo:
            if webUndo, let (old,edit) = undo, CFEqual(old,field), settable(field,"AXValue") {
                // Restore the earlier value, only while the box holds exactly what Proxa wrote.
                guard let value: String = attribute(field,"AXValue"),
                      let restore = WebFieldInsert.undoValue(written:edit.after, before:edit.before, now:value),
                      focused(), setAttribute(field,"AXValue",restore as CFString) else { return "Cannot safely undo" }
                undo = nil
                guard let restored: String = attribute(field,"AXValue"), restored.utf16.elementsEqual(edit.before.utf16) else {
                    return "Check undo in the web page"
                }
                return "Restored · text verified"
            }
            guard let (old,edit) = undo, CFEqual(old,field),
                  let value: String = attribute(field,"AXValue"), edit.matches(value),
                  select(edit.range), let selected: String = attribute(field,"AXSelectedText"),
                  selected.utf16.elementsEqual(edit.inserted.utf16),
                  let verified: String = attribute(field,"AXValue"), edit.matches(verified),
                  let expected = DocumentState(saved.state.count,edit.range), focused(expected),
                  setAttribute(field,"AXSelectedText","" as CFString) else { return "Cannot safely undo" }
            undo = nil
            guard let restored: String = attribute(field,"AXValue"), restored.utf16.elementsEqual(edit.before.utf16) else { return "Check undo in TextEdit" }
            return "Restored · text verified"
        default: return refused
        }
    }
}

// Numbered window controls never re-resolve a choice against another target.
// AX references remain on the desktop queue. Only geometry leaves that queue.
extension Desktop {
    private func frame(of element: AXUIElement) -> CGRect? {
        var point = CGPoint.zero
        var size = CGSize.zero
        guard let position: AXValue = attribute(element,"AXPosition"),
              let dimensions: AXValue = attribute(element,"AXSize"),
              AXValueGetValue(position,.cgPoint,&point), AXValueGetValue(dimensions,.cgSize,&size),
              point.x.isFinite, point.y.isFinite, (1...100_000).contains(size.width),
              (1...100_000).contains(size.height) else { return nil }
        return CGRect(origin:point,size:size)
    }

    private func noSheet(_ window:AXUIElement) -> Bool {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(window,"AXSheets" as CFString,&value) {
        case .success: return (value as? [AXUIElement])?.isEmpty == true
        case .noValue, .attributeUnsupported:
            // A standard window need not publish AXSheets. Require the focused
            // text field to belong to the exact original window as well.
            return true
        default: return false
        }
    }

    private func available(_ saved:Target, frame expected:CGRect, deadline:TimeInterval) -> Bool {
        guard gate.accepts(saved.token), ProcessInfo.processInfo.systemUptime < deadline,
              AXIsProcessTrusted(), isFocused(saved),
              attribute(saved.window,"AXSubrole") as String? == "AXStandardWindow",
              attribute(saved.window,"AXMinimized") as Bool? == false,
              frame(of:saved.window) == expected,
              current(saved.pid), ProcessInfo.processInfo.systemUptime < deadline else { return false }
        return gate.accepts(saved.token)
    }

    private func control(_ choice:WindowChoice, window:AXUIElement, frame bounds:CGRect) -> (AXUIElement,CGRect)? {
        var names: CFArray?
        guard let button: AXUIElement = attribute(window,choice.key),
              attribute(button,"AXRole") as String? == "AXButton",
              attribute(button,"AXSubrole") as String? == choice.key,
              attribute(button,"AXEnabled") as Bool? == true,
              AXUIElementCopyActionNames(button,&names) == .success,
              (names as? [String])?.contains("AXPress") == true,
              let rect = frame(of:button), bounds.contains(rect),
              WindowNumbers.validFrame(rect) else { return nil }
        return (button,rect)
    }

    func prepareNumbers(pid:pid_t, completion:@escaping (WindowNumbers?) -> Void) {
        queue.async { [self] in
            let lease = makeWindowLease(pid)
            windowLease = lease
            let snapshot = lease?.snapshot
            let token = lease?.saved.token
            DispatchQueue.main.async { [gate] in
                guard let snapshot, let token, gate.accepts(token),
                      ProcessInfo.processInfo.systemUptime < snapshot.deadline else { completion(nil); return }
                completion(snapshot)
            }
        }
    }

    private func makeWindowLease(_ pid:pid_t) -> WindowLease? {
        guard let saved = target else { return nil }
        target = nil
        let deadline = min(saved.started + 25,ProcessInfo.processInfo.systemUptime + 15)
        guard saved.pid == pid, saved.write == nil, gate.accepts(saved.token),
              let bounds = frame(of:saved.window), available(saved,frame:bounds,deadline:deadline) else { return nil }
        var buttons = [WindowChoice:AXUIElement]()
        var frames = [WindowChoice:CGRect]()
        for choice in [WindowChoice.zoom,.minimise] {
            guard gate.accepts(saved.token) else { return nil }
            guard let (button,rect) = control(choice,window:saved.window,frame:bounds) else { continue }
            buttons[choice] = button
            frames[choice] = rect
        }
        guard !buttons.isEmpty, available(saved,frame:bounds,deadline:deadline) else { return nil }
        let snapshot = WindowNumbers(id:UUID(),pid:pid,deadline:deadline,frames:frames)
        guard snapshot.hasValidGeometry else { return nil }
        return WindowLease(saved:saved,snapshot:snapshot,frame:bounds,buttons:buttons)
    }

    private func valid(_ lease:WindowLease) -> Bool {
        let saved = lease.saved
        guard gate.accepts(saved.token), ProcessInfo.processInfo.systemUptime < lease.snapshot.deadline else { return false }
        for (choice,original) in lease.buttons {
            guard gate.accepts(saved.token),
                  let (now,rect) = control(choice,window:saved.window,frame:lease.frame),
                  CFEqual(now,original), rect == lease.snapshot.frames[choice] else { return false }
        }
        return available(saved,frame:lease.frame,deadline:lease.snapshot.deadline)
    }

    func validateNumbers(id:UUID, completion:@escaping (Bool) -> Void) {
        queue.async { [self] in
            guard let lease = windowLease, lease.snapshot.id == id else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            let allowed = valid(lease)
            if !allowed { windowLease = nil }
            let token = lease.saved.token
            let deadline = lease.snapshot.deadline
            DispatchQueue.main.async { [gate] in
                completion(allowed && gate.accepts(token) && ProcessInfo.processInfo.systemUptime < deadline)
            }
        }
    }

    func performNumber(id:UUID, choice:WindowChoice, completion:@escaping (String) -> Void) {
        queue.async { [self] in
            guard let lease = windowLease, lease.snapshot.id == id else {
                DispatchQueue.main.async { completion("Window controls expired") }
                return
            }
            windowLease = nil
            guard let button = lease.buttons[choice], valid(lease),
                  let (latest,rect) = control(choice,window:lease.saved.window,frame:lease.frame),
                  CFEqual(latest,button), rect == lease.snapshot.frames[choice], current(lease.saved.pid),
                  lease.snapshot.accepts(choice,id:id,pid:lease.saved.pid,now:ProcessInfo.processInfo.systemUptime),
                  gate.accepts(lease.saved.token) else {
                DispatchQueue.main.async { completion("Window changed or unavailable") }
                return
            }
            // A timeout may mean the press already took effect. Never retry.
            let pressed = AXUIElementPerformAction(button,"AXPress" as CFString) == .success
            queue.asyncAfter(deadline:.now()+0.4) { [self] in
                let window = lease.saved.window
                let message: String
                if !gate.accepts(lease.saved.token) { message = "Stopped" }
                else if pressed, choice == .minimise, attribute(window,"AXMinimized") as Bool? == true {
                    message = "TextEdit minimised"
                } else if pressed, choice == .zoom, let after = frame(of:window), after.size != lease.frame.size {
                    message = "TextEdit resized"
                } else { message = "Could not verify the change. Check TextEdit." }
                DispatchQueue.main.async { completion(message) }
            }
        }
    }
}

// Search keeps AX references and selectable ranges on the desktop queue.
// The caller can approve one preview index, never an arbitrary document range.
extension Desktop {
    func prepareSearch(_ query: String, pid: pid_t, completion: @escaping (SearchSnapshot?) -> Void) {
        queue.async { [self] in
            searchLease = nil
            let captured = target
            target = nil
            guard let saved = captured, saved.pid == pid, saved.write == nil,
                  saved.state.count <= WriteIdentity.maximumLength,
                  ProcessInfo.processInfo.systemUptime < saved.started + 23,
                  AXIsProcessTrusted(), isFocused(saved),
                  let original: String = attribute(saved.field,"AXValue"),
                  original.utf16.count == saved.state.count else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let matches = DocumentSearch.matches(in: original, query: query)
            let snapshot = SearchSnapshot(id: UUID(), pid: pid, deadline: saved.started + 23,
                                          matches: matches.map(\.preview))
            guard isFocused(saved), AXIsProcessTrusted(), gate.accepts(saved.token),
                  ProcessInfo.processInfo.systemUptime < snapshot.deadline else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            if !matches.isEmpty {
                searchLease = SearchLease(id: snapshot.id, saved: saved,
                                          digest: SHA256.hash(data: Data(original.utf8)),
                                          ranges: matches.map(\.range))
            }
            DispatchQueue.main.async { [gate, token = saved.token] in
                guard gate.accepts(token), ProcessInfo.processInfo.systemUptime < snapshot.deadline else {
                    completion(nil)
                    return
                }
                completion(snapshot)
            }
        }
    }

    /// Check the focused document without fetching any more document text.
    func validateSearch(id:UUID,completion:@escaping (Bool)->Void) {
        queue.async { [self] in
            guard let lease = searchLease, lease.id == id else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            let valid = AXIsProcessTrusted() && isFocused(lease.saved)
            if !valid { searchLease = nil }
            DispatchQueue.main.async { [gate,token = lease.saved.token] in
                completion(valid && gate.accepts(token))
            }
        }
    }

    func selectMatch(id: UUID, index: Int, completion: @escaping (Bool) -> Void) {
        queue.async { [self] in
            guard let lease = searchLease, lease.id == id else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            searchLease = nil
            let verified = selectMatch(lease, index: index)
            DispatchQueue.main.async { [gate, token = lease.saved.token] in
                completion(verified && gate.accepts(token))
            }
        }
    }

    private func selectMatch(_ lease: SearchLease, index: Int) -> Bool {
        let saved = lease.saved
        guard lease.ranges.indices.contains(index), AXIsProcessTrusted(), isFocused(saved) else { return false }
        let range = lease.ranges[index]
        var selection = CFRange(location: range.location, length: range.length)
        guard range.length > 0, let expected = DocumentState(saved.state.count, range),
              let value = AXValueCreate(.cfRange, &selection),
              let original: String = attribute(saved.field,"AXValue"),
              original.utf16.count == saved.state.count,
              SHA256.hash(data: Data(original.utf8)) == lease.digest,
              let span = Range(range, in: original),
              isFocused(saved), AXIsProcessTrusted(), gate.accepts(saved.token),
              ProcessInfo.processInfo.systemUptime < saved.started + 25,
              setAttribute(saved.field,"AXSelectedTextRange",value) else { return false }
        // A failed readback does not mean the setter failed. Never retry it.
        guard gate.accepts(saved.token), AXIsProcessTrusted(), isFocused(saved, expected:expected),
              let selected: String = attribute(saved.field,"AXSelectedText"),
              selected.utf16.elementsEqual(original[span].utf16),
              let after: String = attribute(saved.field,"AXValue"),
              after.utf16.count == saved.state.count,
              SHA256.hash(data: Data(after.utf8)) == lease.digest else { return false }
        return isFocused(saved, expected:expected) && AXIsProcessTrusted() && gate.accepts(saved.token)
    }
}
