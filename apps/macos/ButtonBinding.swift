import AppKit

extension BrowserManual {
    /// A name is never enough to identify a button after a layout change.
    struct ButtonBinding<Node:Equatable>: Equatable {
        let node:Node
        let window:Node
        let focus:Node
        let path:[Node]
        let role:String
        let metadata:[String?]
        let name:String
        let frame:CGRect
        let bounds:CGRect
    }

    static func bindButton<T:ObservationTree>(_ tree:T,node:T.Node,name:String) throws -> ButtonBinding<T.Node>? {
        let pair = try tree.focused()
        let root = pair.window
        guard try tree.owned(root), try tree.owned(pair.focus), try tree.owned(node),
              try tree.text(root,"AXSubrole") == "AXStandardWindow", try tree.sheetFree(root),
              try !tree.flag(root,"AXModal"), try !tree.flag(root,"AXMinimized"),
              try !["AXSecureTextField","AXSecureTextArea"].contains(tree.text(pair.focus,"AXSubrole")),
              try tree.related(node,"AXWindow") == root,
              let role = try tree.text(node,"AXRole"), ["AXButton","AXRadioButton","AXMenuButton"].contains(role),
              try tree.flag(node,"AXEnabled"), try !tree.flag(node,"AXBusy"),
              try safe(tree,node), try tree.text(node,"AXDOMTag") == nil,
              let bounds = try tree.frame(root), let frame = try tree.frame(node),
              !frame.isEmpty, bounds.contains(frame) else { return nil }
        var path = [node]
        var cursor = node
        for _ in 0..<10 {
            try Task.checkCancellation()
            guard let parent = try tree.parent(cursor), try tree.owned(parent), !path.contains(parent) else { return nil }
            cursor = parent
            if parent == root { break }
            guard try ["AXToolbar","AXGroup","AXSplitGroup","AXRadioGroup"].contains(tree.text(parent,"AXRole")),
                  try tree.containerEnabled(parent), try !tree.flag(parent,"AXHidden"),
                  try !tree.flag(parent,"AXBusy"), try !tree.flag(parent,"AXModal"),
                  try tree.text(parent,"AXDOMTag") == nil else { return nil }
            path.append(parent)
        }
        guard cursor == root else { return nil }
        let metadata = try ["AXTitle","AXDescription","AXHelp"].map { try tree.text(node,$0) }
        let labels = metadata.prefix(2).compactMap { $0 }.filter { !$0.isEmpty }
        guard !labels.isEmpty, labels.allSatisfy({ value in
            var text = value.trimmingCharacters(in:.whitespaces)
            if text.hasSuffix("…") { text.removeLast() }
            else if text.hasSuffix("...") { text.removeLast(3) }
            return text.lowercased() == name.lowercased()
        }) else { return nil }
        let end = try tree.focused()
        guard end.window == root, end.focus == pair.focus else { return nil }
        return ButtonBinding(node:node,window:root,focus:pair.focus,path:path,role:role,metadata:metadata,name:name,frame:frame,bounds:bounds)
    }
}
