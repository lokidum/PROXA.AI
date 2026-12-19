import AppKit
import Carbon
import Security

/// One explicitly requested snapshot. No scripting, browser history, pixels or network requests.
enum BrowserManual {
    typealias Result = (reference: LessonReference, name: String)

    @MainActor static func read(pid: pid_t) async -> Result? {
        guard !Task.isCancelled, pid > 0, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid,
              app.activationPolicy == .regular, !app.isTerminated,
              let bundle = app.bundleIdentifier, let requirement = requirement(for: bundle) else { return nil }
        let worker = Task.detached(priority: .userInitiated) { () -> Result? in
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

    enum Failure: Error { case rejected }
    protocol Tree {
        associatedtype Node: Equatable
        func focused() throws -> (window: Node, focus: Node)
        func text(_ node: Node, _ attribute: String) throws -> String?
        func flag(_ node: Node, _ attribute: String) throws -> Bool
        func parent(_ node: Node) throws -> Node?
        func children(_ node: Node, limit: Int) throws -> [Node]
        func frame(_ node: Node) throws -> CGRect?
        func writable(_ node: Node) throws -> Bool
    }

    private struct Snapshot<Node: Equatable>: Equatable {
        let window: Node
        let area: Node
        let address: String
        let viewport: CGRect
    }

    private static func safe<T: Tree>(_ tree: T, _ node: T.Node) throws -> Bool {
        let subrole = try tree.text(node, "AXSubrole") ?? ""
        guard !["AXSecureTextField", "AXSearchField", "AXTextEntryArea", "AXSecureTextArea"].contains(subrole),
              try !tree.flag(node, "AXEditable"), try !tree.flag(node, "AXHidden"),
              try !tree.writable(node) else { return false }
        let tag = try tree.text(node, "AXDOMTag")?.lowercased() ?? ""
        return !["iframe", "frame", "input", "textarea", "select", "form", "button", "script", "style"].contains(tag)
    }

    private static func snapshot<T: Tree>(_ tree: T) throws -> Snapshot<T.Node> {
        let (window, focus) = try tree.focused()
        let title = try tree.text(window, "AXTitle")?.lowercased() ?? ""
        guard !["incognito", "private browsing", "private window", "private mode", "inprivate"].contains(where: title.contains),
              try !tree.flag(window, "AXPrivateBrowsing"), try !tree.flag(window, "AXIncognito"),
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
        for _ in 0..<24 {
            if ancestor == area { return Snapshot(window: window, area: area, address: address, viewport: frame.intersection(bounds)) }
            guard let role = try tree.text(ancestor, "AXRole"), contentRoles.contains(role),
                  try safe(tree, ancestor), let parent = try tree.parent(ancestor) else { throw Failure.rejected }
            ancestor = parent
        }
        throw Failure.rejected
    }

    private static let contentRoles: Set<String> = [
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

    private struct LiveTree: Tree {
        typealias Node = AXUIElement
        let pid: pid_t
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))

        private func prepare(_ node: Node) throws {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline, !IsSecureEventInputEnabled(),
                  AXUIElementSetMessagingTimeout(node, 0.025) == .success else { throw Failure.rejected }
        }

        private func attribute(_ node: Node, _ key: String) throws -> CFTypeRef? {
            try prepare(node)
            var value: CFTypeRef?
            switch AXUIElementCopyAttributeValue(node, key as CFString, &value) {
            case .success: return value
            case .attributeUnsupported, .noValue: return nil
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
            return (try element(app, "AXFocusedWindow"), try element(app, "AXFocusedUIElement"))
        }

        func text(_ node: Node, _ key: String) throws -> String? {
            let value = try attribute(node, key)
            if let url = value as? URL { return url.absoluteString }
            return value as? String
        }
        func flag(_ node: Node, _ key: String) throws -> Bool { try attribute(node, key) as? Bool ?? false }
        func parent(_ node: Node) throws -> Node? { try element(node, "AXParent") }

        func writable(_ node: Node) throws -> Bool {
            try prepare(node)
            var settable = DarwinBoolean(false)
            switch AXUIElementIsAttributeSettable(node, "AXValue" as CFString, &settable) {
            case .success: return settable.boolValue
            case .attributeUnsupported, .noValue: return false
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
            try prepare(node)
            var count = 0
            switch AXUIElementGetAttributeValueCount(node, "AXChildren" as CFString, &count) {
            case .success: break
            case .attributeUnsupported, .noValue: return []
            default: throw Failure.rejected
            }
            if count == 0 { return [] }
            var values: CFArray?
            guard count > 0, count <= limit,
                  AXUIElementCopyAttributeValues(node, "AXChildren" as CFString, 0, count, &values) == .success,
                  let result = values as? [Node], result.count == count else { throw Failure.rejected }
            return result
        }
    }
}
