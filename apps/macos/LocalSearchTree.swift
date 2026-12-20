import Foundation

extension BrowserManual {
    enum SearchTargetKind: Equatable { case field, reveal }

    struct SearchTarget<Node: Equatable>: Equatable {
        let node: Node
        let window: Node
        let frame: CGRect
        let windowFrame: CGRect
        let kind: SearchTargetKind
    }

    private static func searchWindow<T: Tree>(_ tree:T, window:T.Node) throws -> CGRect? {
        try Task.checkCancellation()
        guard try tree.text(window,"AXRole") == "AXWindow",
              try tree.text(window,"AXSubrole") == "AXStandardWindow",
              try !tree.flag(window,"AXHidden"), try !tree.flag(window,"AXMinimized"),
              try !tree.flag(window,"AXModal"), try !tree.flag(window,"AXBusy"),
              let frame = try tree.frame(window), !frame.isEmpty else { return nil }
        return frame
    }

    static func searchLabel<T: Tree>(_ tree:T, _ node:T.Node, expected:String) throws -> Bool {
        let title = try tree.text(node,"AXTitle") ?? ""
        let detail = try tree.text(node,"AXDescription") ?? ""
        return (!title.isEmpty || !detail.isEmpty) &&
            (title.isEmpty || title.lowercased() == expected) &&
            (detail.isEmpty || detail.lowercased() == expected)
    }

    /// Read native toolbar metadata only. A field that cannot be used must
    /// never turn a request into a press on a neighbouring search button.
    static func searchTarget<T: Tree>(_ tree:T) throws -> SearchTarget<T.Node>? {
        try Task.checkCancellation()
        let (window,focus) = try tree.focused()
        guard let bounds = try searchWindow(tree,window:window),
              try !["AXSecureTextField","AXSecureTextArea"].contains(tree.text(focus,"AXSubrole")) else { return nil }
        var toolbar:T.Node?
        for child in try tree.children(window,limit:96) {
            try Task.checkCancellation()
            let role = try tree.text(child,"AXRole")
            guard !["AXSheet","AXDialog","AXSystemDialog"].contains(role) else { return nil }
            if role == "AXToolbar" {
                guard toolbar == nil, try tree.parent(child) == window, try !tree.flag(child,"AXHidden"),
                      try !tree.flag(child,"AXModal") else { return nil }
                toolbar = child
            }
        }
        guard let toolbar, let strip = try tree.frame(toolbar), strip.intersects(bounds) else { return nil }
        var queue = [(toolbar,0)], cursor = 0, budget = 128
        var fields = [SearchTarget<T.Node>](), buttons = fields
        while cursor < queue.count {
            let (parent,depth) = queue[cursor]
            cursor += 1
            guard depth < 8 else { return nil }
            let children = try tree.children(parent,limit:budget)
            budget -= children.count
            for node in children {
                try Task.checkCancellation()
                guard try tree.parent(node) == parent, let role = try tree.text(node,"AXRole"),
                      try !tree.flag(node,"AXModal") else { return nil }
                if try tree.flag(node,"AXHidden") { continue }
                let kind:SearchTargetKind
                switch role {
                case "AXGroup", "AXRadioGroup", "AXSplitGroup":
                    queue.append((node,depth+1))
                    continue
                case "AXTextField":
                    guard try tree.text(node,"AXSubrole") == "AXSearchField" else { continue }
                    guard try tree.writable(node) else { return nil }
                    kind = .field
                case "AXButton":
                    guard try searchLabel(tree,node,expected:"search") else { continue }
                    guard try !tree.writable(node), try !tree.flag(node,"AXHasPopup") else { return nil }
                    kind = .reveal
                case "AXSheet", "AXDialog", "AXSystemDialog": return nil
                default: continue
                }
                guard try tree.flag(node,"AXEnabled"), let frame = try tree.frame(node),
                      !frame.isEmpty, strip.contains(frame), bounds.contains(frame) else { return nil }
                let target = SearchTarget(node:node,window:window,frame:frame,windowFrame:bounds,kind:kind)
                if kind == .field { fields.append(target) } else { buttons.append(target) }
            }
        }
        let end = try tree.focused()
        guard end.window == window, end.focus == focus, try searchWindow(tree,window:window) == bounds else { return nil }
        if !fields.isEmpty { return fields.count == 1 ? fields[0] : nil }
        return buttons.count == 1 ? buttons[0] : nil
    }

    /// Absence of rows is not evidence. Inspect only a dedicated empty-state
    /// label, never the contents of a row, note, document or text editor.
    static func noSearchResults<T: Tree>(_ tree:T, window:T.Node) throws -> Bool {
        guard let bounds = try searchWindow(tree,window:window),
              try tree.focused().window == window else { throw Failure.rejected }
        var queue = [(window,0,false)], cursor = 0, budget = 128
        var found = false
        while cursor < queue.count {
            let (parent,depth,results) = queue[cursor]
            cursor += 1
            guard depth < 8 else { throw Failure.rejected }
            let children = try tree.children(parent,limit:budget)
            budget -= children.count
            for node in children {
                try Task.checkCancellation()
                guard let role = try tree.text(node,"AXRole"), try tree.parent(node) == parent else { throw Failure.rejected }
                if try tree.flag(node,"AXHidden") { continue }
                guard !["AXSheet","AXDialog","AXSystemDialog"].contains(role),
                      try !tree.flag(node,"AXModal"), try !tree.flag(node,"AXBusy") else { throw Failure.rejected }
                if role == "AXGroup" || role == "AXSplitGroup" {
                    guard try !tree.flag(node,"AXEditable"), try !tree.writable(node) else { continue }
                    let group = try searchLabel(tree,node,expected:"search results")
                    queue.append((node,depth+1,group))
                } else if role == "AXStaticText" {
                    let identifier = try tree.text(node,"AXIdentifier")?.lowercased() ?? ""
                    guard results || ["nosearchresults","nosearchresultslabel"].contains(identifier),
                          try !tree.flag(node,"AXEditable"), try !tree.writable(node),
                          let frame = try tree.frame(node), !frame.isEmpty, bounds.contains(frame) else { continue }
                    let labels = try ["AXTitle","AXDescription","AXValue"].compactMap {
                        try tree.text(node,$0)?.lowercased()
                    }.filter { !$0.isEmpty }
                    guard !labels.isEmpty, labels.allSatisfy({ ["no results","no results found","no search results","no matches"].contains($0) }) else { continue }
                    guard !found else { throw Failure.rejected }
                    found = true
                }
            }
        }
        guard try tree.focused().window == window, try searchWindow(tree,window:window) == bounds else { throw Failure.rejected }
        return found
    }
}
