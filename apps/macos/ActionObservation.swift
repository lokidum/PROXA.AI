import AppKit

extension BrowserManual {
    protocol ObservationTree: ToolbarTree {
        func related(_ node:Node,_ key:String) throws -> Node?
        func position(_ bar:Node) throws -> Double?
        func sheetFree(_ window:Node) throws -> Bool
    }

    struct Anchor<Node:Equatable>: Equatable {
        let window:Node
        let focus:Node
        let bounds:CGRect
        let control:Node
        let frame:CGRect
        let bar:Node?
    }

    /// Follow only the ancestry of the hit. Never enumerate or read document text.
    static func observation<T:ObservationTree>(_ tree:T, window:T.Node, hit:T.Node, point:CGPoint,
                                               scrolling:Bool, expected:Anchor<T.Node>? = nil) throws
        -> (Anchor<T.Node>, ActionEvidence.Sample)? {
        let pair = try tree.focused()
        guard pair.window == window, try tree.owned(window), try tree.owned(pair.focus),
              try tree.text(window,"AXSubrole") == "AXStandardWindow", try tree.sheetFree(window),
              try !tree.flag(window,"AXModal"), try !tree.flag(window,"AXMinimized"),
              try !["AXSecureTextField","AXSecureTextArea"].contains(tree.text(pair.focus,"AXSubrole")),
              let bounds = try tree.frame(window), bounds.contains(point) else { return nil }
        var node = hit
        for _ in 0..<10 {
            try Task.checkCancellation()
            guard node != window, try tree.owned(node), try !tree.flag(node,"AXHidden"),
                  let role = try tree.text(node,"AXRole"),
                  !["AXSheet","AXDialog","AXMenu","AXSystemDialog"].contains(role) else { return nil }
            if scrolling && role != "AXScrollArea" {
                guard let parent = try tree.parent(node) else { return nil }
                node = parent
                continue
            }
            guard try tree.related(node,"AXWindow") == window, let rect = try tree.frame(node),
                  rect.contains(point), try !tree.flag(node,"AXBusy") else { return nil }
            let bar = scrolling ? try tree.related(node,"AXVerticalScrollBar") : nil
            let anchor = Anchor(window:window,focus:pair.focus,bounds:bounds,control:node,frame:rect,bar:bar)
            guard expected == nil || expected == anchor else { return nil }
            let sample:ActionEvidence.Sample
            if scrolling {
                guard let bar, try tree.owned(bar), try tree.related(bar,"AXWindow") == window,
                      try tree.parent(bar) == node, try tree.text(bar,"AXRole") == "AXScrollBar",
                      try !tree.flag(bar,"AXHidden"), try tree.text(bar,"AXOrientation") == "AXVerticalOrientation",
                      try tree.related(node,"AXVerticalScrollBar") == bar,
                      let value = try tree.position(bar), (0...1).contains(value) else { return nil }
                sample = .scroll(value)
            } else {
                guard role == "AXButton", try tree.flag(node,"AXEnabled"), try safe(tree,node),
                      try tree.text(node,"AXDOMTag") == nil else { return nil }
                var ancestor = node
                for _ in 0..<10 {
                    guard let parent = try tree.parent(ancestor), try tree.owned(parent) else { return nil }
                    ancestor = parent
                    if ancestor == window { break }
                    guard try ["AXGroup","AXToolbar","AXSplitGroup"].contains(tree.text(ancestor,"AXRole")),
                          try !tree.flag(ancestor,"AXHidden") else { return nil }
                }
                guard ancestor == window else { return nil }
                let names = try ["AXTitle","AXDescription","AXHelp"].compactMap { try tree.text(node,$0) }
                    .filter { !$0.isEmpty }.map { $0.lowercased().trimmingCharacters(in:.whitespaces) }
                guard let name = names.first, ["show sidebar","hide sidebar"].contains(name),
                      names.allSatisfy({ $0 == name }) else { return nil }
                sample = .sidebar(showing:name == "hide sidebar")
            }
            let end = try tree.focused()
            guard end.window == window, end.focus == pair.focus, try tree.sheetFree(window) else { return nil }
            return (anchor,sample)
        }
        return nil
    }
}

extension BrowserManual.LiveTree: BrowserManual.ObservationTree {
    func related(_ node:Node,_ key:String) throws -> Node? {
        guard let value = try attribute(node,key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! Node)
    }

    func position(_ bar:Node) throws -> Double? {
        guard try text(bar,"AXRole") == "AXScrollBar", let value = try attribute(bar,"AXValue"),
              CFGetTypeID(value) == CFNumberGetTypeID() else { return nil }
        return (value as? NSNumber)?.doubleValue
    }

    func sheetFree(_ window:Node) throws -> Bool {
        guard let value = try attribute(window,"AXSheets") else { return true }
        return (value as? [Node])?.isEmpty == true
    }
}
