import AppKit

extension BrowserManual {
    protocol ToolbarTree: Tree {
        func owned(_ node: Node) throws -> Bool
        func containerEnabled(_ node: Node) throws -> Bool
    }

    /// Retain identity and geometry, never the contents of a control.
    struct ToolbarMatch<Node: Equatable>: Equatable {
        let node: Node
        let window: Node
        let frame: CGRect
        let windowFrame: CGRect
        let role: String
        let path: [Node]
    }

    private static func toolbarContainer<T: ToolbarTree>(_ tree: T, _ node: T.Node) throws -> Bool {
        guard try tree.containerEnabled(node), try !tree.flag(node, "AXModal"),
              try !tree.flag(node, "AXBusy"), try safe(tree, node),
              try tree.text(node, "AXDOMTag") == nil else { return false }
        return true
    }

    /// Only descend from a direct native toolbar into structural groups.
    /// A match is suitable for a visual cue only, never for dispatching an action.
    static func toolbarMatch<T: ToolbarTree>(_ tree: T, requested: String) throws -> ToolbarMatch<T.Node>? {
        try Task.checkCancellation()
        guard let key = SpokenLabel.key(requested) else { return nil }
        let (window, focus) = try tree.focused()
        guard try tree.owned(window), try tree.owned(focus),
              try tree.text(window, "AXRole") == "AXWindow",
              try tree.text(window, "AXSubrole") == "AXStandardWindow",
              try !tree.flag(window, "AXMinimized"), try !tree.flag(window, "AXPrivateBrowsing"),
              try !tree.flag(window, "AXIncognito"), try toolbarContainer(tree, window),
              try !["AXSecureTextField", "AXSecureTextArea"].contains(tree.text(focus, "AXSubrole")),
              let bounds = try tree.frame(window), !bounds.isEmpty else { return nil }
        let dialogs = ["AXSheet", "AXDialog", "AXSystemDialog"]
        var toolbar: T.Node?
        for child in try tree.children(window, limit: 96) {
            try Task.checkCancellation()
            guard try tree.owned(child), let role = try tree.text(child, "AXRole"),
                  !dialogs.contains(role), try !tree.flag(child, "AXModal") else { return nil }
            if role == "AXToolbar" {
                guard toolbar == nil, try tree.parent(child) == window,
                      try toolbarContainer(tree, child) else { return nil }
                toolbar = child
            }
        }
        guard let toolbar, let strip = try tree.frame(toolbar), strip.intersects(bounds) else { return nil }
        var stack = [(toolbar, [window, toolbar], strip.intersection(bounds))]
        var budget = 128
        var match: ToolbarMatch<T.Node>?
        while let (parent, path, viewport) = stack.popLast() {
            try Task.checkCancellation()
            guard path.count <= 9 else { return nil }
            let children = try tree.children(parent, limit: budget)
            budget -= children.count
            for node in children {
                try Task.checkCancellation()
                guard !path.contains(node), try tree.owned(node), try tree.parent(node) == parent,
                      let role = try tree.text(node, "AXRole"), !dialogs.contains(role),
                      try !tree.flag(node, "AXModal") else { return nil }
                if try tree.flag(node, "AXHidden") { continue }
                let subrole = try tree.text(node, "AXSubrole") ?? ""
                guard !subrole.contains("Dialog") else { return nil }
                if subrole.contains("Tab") { continue }
                switch role {
                case "AXGroup", "AXRadioGroup", "AXSplitGroup":
                    guard try toolbarContainer(tree, node), let rect = try tree.frame(node),
                          rect.intersects(viewport) else { continue }
                    stack.append((node, path + [node], rect.intersection(viewport)))
                case "AXButton", "AXRadioButton", "AXMenuButton":
                    guard try safe(tree, node), try tree.text(node, "AXDOMTag") == nil else { continue }
                    let labels = try ["AXTitle", "AXDescription"].compactMap { try tree.text(node, $0) }
                        .filter { !$0.isEmpty }
                    guard labels.contains(where: { SpokenLabel.key($0) == key }) else { continue }
                    guard match == nil, labels.allSatisfy({ SpokenLabel.key($0) == key }),
                          try tree.flag(node, "AXEnabled"), try !tree.flag(node, "AXBusy"),
                          let rect = try tree.frame(node), !rect.isEmpty, viewport.contains(rect) else { return nil }
                    let decorations = try tree.children(node, limit: min(4, budget))
                    budget -= decorations.count
                    for decoration in decorations {
                        guard try tree.owned(decoration), try tree.parent(decoration) == node,
                              try ["AXImage", "AXStaticText"].contains(tree.text(decoration, "AXRole"))
                        else { return nil }
                    }
                    match = ToolbarMatch(node: node, window: window, frame: rect,
                                         windowFrame: bounds, role: role, path: path)
                default: continue
                }
            }
        }
        try Task.checkCancellation()
        let end = try tree.focused()
        guard end.window == window, end.focus == focus, try tree.frame(window) == bounds,
              try tree.frame(toolbar) == strip else { return nil }
        return match
    }
}

extension BrowserManual.LiveTree: BrowserManual.ToolbarTree {
    func owned(_ node: AXUIElement) throws -> Bool {
        var owner: pid_t = 0
        return AXUIElementGetPid(node, &owner) == .success && owner == pid
    }

    func containerEnabled(_ node: AXUIElement) throws -> Bool {
        // Some native containers omit AXEnabled. An explicit false always wins.
        guard let raw = try attribute(node, "AXEnabled") else { return true }
        return raw as? Bool == true
    }
}
