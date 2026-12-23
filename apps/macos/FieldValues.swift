import AppKit
import CryptoKit

/// A window tree that can say what a control holds, whatever kind of value that is.
protocol FieldTree: BrowserManual.Tree {
    /// The control's value as text that is always the same for the same value. Nil when it holds none. Throws
    /// `FieldValues.UnknownKind` for a kind that has no such text, and anything else when it cannot be read.
    func stored(_ node: Node) throws -> String?
}

extension BrowserManual.LiveTree: FieldTree {
    func stored(_ node: Node) throws -> String? {
        guard let raw = try attribute(node, "AXValue") else { return nil }
        guard let text = FieldValues.described(raw) else { throw FieldValues.UnknownKind() }
        return text
    }
}

/// Whether the parts of a window that a person can edit hold what they held when a card was shown. A press such as Send
/// acts on what is in them, and the card does not show it. Only one digest of all the values is kept, in memory, for
/// as long as the card and its step last, and only compared. No value is kept, shown, logged or sent.
///
/// The wide reading covers text fields, tick boxes, radio buttons, pop-up menus, date pickers, any other control whose
/// text can be set, and every value inside a web page or part of one that can be edited. When it cannot be taken, the
/// narrow one covers the text fields only. Values that change by themselves (a slider that follows a video, progress,
/// levels) and where the window is scrolled to are in neither.
enum FieldValues {
    static let nodeLimit = 600
    static let byteLimit = 1_000_000

    enum Kind: Equatable, Sendable { case wide, narrow }
    /// A digest and how it was taken. Two of different kinds are never equal.
    struct Reading: Equatable, Sendable {
        let kind: Kind
        let digest: SHA256.Digest
    }
    /// The value is there, but is of a kind this has no text for.
    struct UnknownKind: Error {}

    private static let secure: Set<String> = ["AXSecureTextField", "AXSecureTextArea"]
    private static let fields: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXSecureTextField", "AXSecureTextArea"]
    private static let choices: Set<String> = ["AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXDateTimeArea", "AXDateField", "AXTimeField"]
    /// Never compared, with everything inside them.
    private static let moving: Set<String> = ["AXSlider", "AXProgressIndicator", "AXLevelIndicator", "AXRelevanceIndicator", "AXBusyIndicator",
                                              "AXValueIndicator", "AXScrollBar", "AXSplitter"]

    private struct Place<Node> {
        let node: Node
        let path: String
        /// In a web page, and in a part of one that can be edited.
        let web: Bool
        let editable: Bool
    }

    /// The values so far.
    private struct Sum {
        var hash = SHA256()
        var bytes = 0

        /// False when there is too much.
        mutating func add(_ text: String) -> Bool {
            let data = Data(text.utf8)
            bytes += data.count
            guard bytes <= FieldValues.byteLimit else { return false }
            // The length first, so two values can never run together into the same bytes as two others.
            let length = String(data.count) + ":"
            hash.update(data: Data(length.utf8))
            hash.update(data: data)
            return true
        }

        mutating func add(_ path: String, _ role: String, _ mark: String, _ value: String = "") -> Bool {
            for part in [path, role, mark, value] {
                if !add(part) { return false }
            }
            return true
        }
    }

    /// Nil when any part of the window could not be read, or there is too much of it. A password field is counted and
    /// never read. A text field whose value is of an unknown kind ends a wide reading, and is only counted in a narrow one.
    static func digest<T: FieldTree>(_ tree: T, window: T.Node, kind: Kind = .wide) -> SHA256.Digest? {
        var sum = Sum()
        do {
            var queue: [Place<T.Node>] = [Place(node: window, path: "0", web: false, editable: false)]
            var next = 0
            while next < queue.count {
                let place = queue[next]
                next += 1
                guard next <= nodeLimit else { return nil }
                let role = try tree.text(place.node, "AXRole") ?? ""
                let web = place.web || role == "AXWebArea"
                var inside = false
                if kind == .narrow {
                    if fields.contains(role) {
                        guard try narrow(tree, place, role, &sum) else { return nil }
                        continue
                    }
                } else {
                    if moving.contains(role) { continue }
                    switch try wide(tree, place, role, web: web, &sum) {
                    case .tooMuch: return nil
                    case .done: continue
                    case .descend: break
                    case .editable: inside = true
                    }
                }
                let list = try tree.childrenCapped(place.node, limit: nodeLimit)
                guard !list.cut, queue.count + list.nodes.count <= nodeLimit else { return nil }
                for (index, child) in list.nodes.enumerated() {
                    let path = place.path + "." + String(index)
                    queue.append(Place(node: child, path: path, web: web, editable: inside))
                }
            }
        } catch { return nil }
        return sum.hash.finalize()
    }

    private static func isSecure<T: FieldTree>(_ tree: T, _ node: T.Node, _ role: String) throws -> Bool {
        let kind = try tree.text(node, "AXSubrole") ?? ""
        return secure.contains(kind) || secure.contains(role)
    }

    /// One text field. False when there is too much.
    private static func narrow<T: FieldTree>(_ tree: T, _ place: Place<T.Node>, _ role: String, _ sum: inout Sum) throws -> Bool {
        if try isSecure(tree, place.node, role) { return sum.add(place.path, role, "secure") }
        do {
            guard let value = try tree.stored(place.node) else { return sum.add(place.path, role, "none") }
            return sum.add(place.path, role, "value", value)
        } catch is UnknownKind {
            return sum.add(place.path, role, "unknown")
        }
    }

    private enum Next { case tooMuch, done, descend, editable }

    /// One control of any kind, and whether to look inside it.
    private static func wide<T: FieldTree>(_ tree: T, _ place: Place<T.Node>, _ role: String, web: Bool, _ sum: inout Sum) throws -> Next {
        let listed = fields.contains(role) || choices.contains(role)
        var editable = place.editable
        if !listed, !editable {
            let settable = try tree.writable(place.node)
            if web { editable = settable }
            if web, !editable { editable = try tree.flag(place.node, "AXEditable") }
            if !editable {
                guard settable else { return .descend }
                // A control of another kind counts only for text that can be set, never for a number or a chosen tab.
                if try isSecure(tree, place.node, role) { return sum.add(place.path, role, "secure") ? .done : .tooMuch }
                guard let text = try settableText(tree, place.node) else { return .descend }
                return sum.add(place.path, role, "value", text) ? .descend : .tooMuch
            }
        }
        // Whether it is a password field is known before anything is read from it.
        if try isSecure(tree, place.node, role) { return sum.add(place.path, role, "secure") ? .done : .tooMuch }
        if let value = try tree.stored(place.node) {
            guard sum.add(place.path, role, "value", value) else { return .tooMuch }
            return listed ? .done : .editable
        }
        // An editable part of a page, or a field that does not say its text, may keep it in the parts inside.
        return sum.add(place.path, role, "none") ? .editable : .tooMuch
    }

    private static func settableText<T: FieldTree>(_ tree: T, _ node: T.Node) throws -> String? {
        do {
            guard let value = try tree.stored(node), value.hasPrefix("text ") else { return nil }
            return value
        } catch is UnknownKind { return nil }
    }

    /// The reading for a card: a wide one, or a narrow one when that cannot be taken. With `kind`, only that kind, to
    /// compare with an earlier one. The tree is made new for each, so each has its own time.
    static func reading<T: FieldTree>(as kind: Kind? = nil, window: T.Node, make: () -> T?) -> Reading? {
        var kinds: [Kind] = [.wide, .narrow]
        if let kind { kinds = [kind] }
        for kind in kinds {
            guard !Task.isCancelled, let tree = make() else { return nil }
            if let sum = digest(tree, window: window, kind: kind) { return Reading(kind: kind, digest: sum) }
        }
        return nil
    }

    /// A value as text that is the same each time it is read. Nil for a kind that has none, which counts as unreadable.
    static func described(_ raw: CFTypeRef) -> String? {
        let kind = CFGetTypeID(raw)
        if kind == CFStringGetTypeID() {
            guard let text = raw as? String else { return nil }
            return "text " + text
        }
        if kind == CFAttributedStringGetTypeID() {
            guard let text = raw as? NSAttributedString else { return nil }
            return "text " + text.string
        }
        if kind == CFBooleanGetTypeID() || kind == CFNumberGetTypeID() {
            guard let number = raw as? NSNumber else { return nil }
            return "number " + number.stringValue
        }
        if kind == CFURLGetTypeID() {
            guard let url = raw as? URL else { return nil }
            return "link " + url.absoluteString
        }
        if kind == CFDateGetTypeID() {
            guard let date = raw as? Date else { return nil }
            return "date " + String(date.timeIntervalSinceReferenceDate)
        }
        // The chosen tab of a tab group. Equal elements have equal hashes.
        if kind == AXUIElementGetTypeID() { return "element " + String(CFHash(raw)) }
        if kind == AXValueGetTypeID() { return described(value: raw as! AXValue) }
        return nil
    }

    private static func described(value: AXValue) -> String? {
        var range = CFRange(location: 0, length: 0)
        if AXValueGetValue(value, .cfRange, &range) { return "range " + String(range.location) + " " + String(range.length) }
        var point = CGPoint.zero
        if AXValueGetValue(value, .cgPoint, &point) { return "point " + NSStringFromPoint(point) }
        var size = CGSize.zero
        if AXValueGetValue(value, .cgSize, &size) { return "size " + NSStringFromSize(size) }
        var rect = CGRect.zero
        if AXValueGetValue(value, .cgRect, &rect) { return "area " + NSStringFromRect(rect) }
        return nil
    }

    /// Off the main thread, for `budget` at most, and for a card once more that long when the wide reading fails.
    static func read(pid: pid_t, window: AXUIElement, budget: Duration, as kind: Kind? = nil) async -> Reading? {
        let worker = Task.detached(priority: .userInitiated) { () -> Reading? in
            return reading(as: kind, window: window) { () -> BrowserManual.LiveTree? in
                let tree = BrowserManual.LiveTree(pid: pid, deadline: .now.advanced(by: budget), timeout: 0.012)
                guard (try? tree.owned(window)) == true else { return nil }
                return tree
            }
        }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }

    /// False when the fields were read for the card and now differ, or cannot be read in the same way.
    static func same(_ card: Reading?, _ now: Reading?) -> Bool { card == nil || card == now }
}
