import Foundation

extension BrowserManual {
    protocol PointerTree: ObservationTree {
        func selectionRange(_ node:Node) throws -> NSRange?
    }

    struct PointerEvidence<Node:Equatable>: Equatable {
        let window: Node
        let focus: Node
        let hit: Node
        let point: CGPoint
        let bounds: CGRect
        let frame: CGRect
        let role: String
        let subrole: String?
        let focusFrame: CGRect?
        let focusRole: String
        let focusSubrole: String?
        let focusTag: String?
        let selection: NSRange?

        func sameFocus(as other:Self) -> Bool {
            window == other.window && bounds == other.bounds && focus == other.focus &&
            focusFrame == other.focusFrame && focusRole == other.focusRole && focusSubrole == other.focusSubrole &&
            focusTag == other.focusTag && selection == other.selection
        }
    }

    /// Bind the exact AX hit and focus without reading selected text, labels or values.
    /// Both AX frames and the supplied hit point are in Window Server coordinates.
    static func pointerEvidence<T:PointerTree>(_ tree:T,hit:T.Node,point:CGPoint) throws -> PointerEvidence<T.Node>? {
        try Task.checkCancellation()
        guard point.x.isFinite, point.y.isFinite else { return nil }
        let (window,focus) = try tree.focused()
        func valid(_ rect:CGRect) -> Bool {
            !rect.isNull && !rect.isInfinite && rect.origin.x.isFinite && rect.origin.y.isFinite &&
            rect.size.width > 0 && rect.size.height > 0 && rect.maxX.isFinite && rect.maxY.isFinite
        }
        func inspect(_ node:T.Node) throws -> (role:String,subrole:String?,frame:CGRect?)? {
            try Task.checkCancellation()
            guard try tree.owned(node), let role = try tree.text(node,"AXRole"), !role.isEmpty,
                  !["AXSheet","AXDialog","AXSystemDialog","AXMenu","AXMenuItem","AXSecureTextField","AXSecureTextArea"].contains(role),
                  try !tree.flag(node,"AXHidden"), try !tree.flag(node,"AXModal"), try !tree.flag(node,"AXBusy"),
                  try tree.containerEnabled(node) else { return nil }
            let frame = try tree.frame(node)
            if let frame {
                guard valid(frame) else { return nil }
            } else if node != focus || ["AXTextArea","AXTextField"].contains(role) { return nil }
            let subrole = try tree.text(node,"AXSubrole")
            guard subrole?.contains("Secure") != true, subrole?.contains("Dialog") != true else { return nil }
            if node != window {
                let relation = role == "AXApplication" ? "AXFocusedWindow" : "AXWindow"
                guard role != "AXWindow", try tree.related(node,relation) == window else { return nil }
            }
            return (role,subrole,frame)
        }
        guard let host = try inspect(window), host.role == "AXWindow", host.subrole == "AXStandardWindow",
              let bounds = host.frame, bounds.contains(point), try !tree.flag(window,"AXMinimized"),
              try !tree.flag(window,"AXPrivateBrowsing"), try !tree.flag(window,"AXIncognito"),
              try tree.sheetFree(window) else { return nil }
        let focused = try focus == window ? host : inspect(focus)
        guard let focused, focused.frame?.intersects(bounds) != false else { return nil }
        let target = try hit == focus ? focused : hit == window ? host : inspect(hit)
        guard let target, target.role != "AXApplication", let frame = target.frame, frame.contains(point) else { return nil }
        let tag = try tree.text(focus,"AXDOMTag")
        var selection: NSRange?
        if ["AXTextField","AXTextArea"].contains(focused.role) {
            // Some web inputs omit AXDOMTag. Prove a native ancestry before reading offsets.
            guard tag == nil else { return nil }
            selection = try nativeSelection(tree,focus:focus,window:window)
            guard selection != nil else { return nil }
        }
        try Task.checkCancellation()
        let end = try tree.focused()
        guard end.window == window, end.focus == focus, try tree.sheetFree(window) else { return nil }
        return PointerEvidence(window:window,focus:focus,hit:hit,point:point,bounds:bounds,
                               frame:frame,role:target.role,subrole:target.subrole,
                               focusFrame:focused.frame,focusRole:focused.role,focusSubrole:focused.subrole,
                               focusTag:tag,selection:selection)
    }
}

extension BrowserManual {
    private static func nativeSelection<T:PointerTree>(_ tree:T,focus:T.Node,window:T.Node) throws -> NSRange? {
        var parent = focus
        for _ in 0..<16 {
            guard let next = try tree.parent(parent), try tree.owned(next) else { return nil }
            parent = next
            if parent == window { break }
            guard let role = try tree.text(parent,"AXRole"),
                  ["AXGroup","AXSplitGroup","AXScrollArea","AXToolbar","AXLayoutArea","AXTabGroup"].contains(role)
            else { return nil }
        }
        guard parent == window else { return nil }
        let before = try tree.focused()
        guard before.window == window, before.focus == focus else { return nil }
        try Task.checkCancellation()
        guard let range = try tree.selectionRange(focus), range.location != NSNotFound,
              range.location >= 0, range.length >= 0, range.length < NSNotFound - range.location else { return nil }
        return range
    }

    /// No names, text, addresses, pixel data or document content.
    struct GuideFocus<Node:Equatable>:Equatable {
        let window:Node
        let focus:Node
        let role:String
        let area:Node?
        let selection:NSRange?
    }

    static func guideFocus<T:PointerTree>(_ tree:T,chrome:Bool) throws -> GuideFocus<T.Node>? {
        try Task.checkCancellation()
        let (window,focus) = try tree.focused()
        guard try tree.owned(window), try tree.owned(focus),
              try tree.text(window,"AXSubrole") == "AXStandardWindow",
              try !tree.flag(window,"AXPrivateBrowsing"), try !tree.flag(window,"AXIncognito"),
              try !tree.flag(window,"AXModal"), try !tree.flag(window,"AXMinimized"),
              let role = try tree.text(focus,"AXRole"), !role.contains("Secure"),
              try tree.text(focus,"AXSubrole")?.contains("Secure") != true else { return nil }
        var area:T.Node?
        var selection:NSRange?
        if chrome {
            guard let found = try nearestArea(tree,from:focus) else { return nil }
            area = found
        } else if ["AXTextField","AXTextArea"].contains(role) {
            guard try tree.text(focus,"AXDOMTag") == nil,
                  try tree.related(focus,"AXWindow") == window,
                  try tree.sheetFree(window) else { return nil }
            selection = try nativeSelection(tree,focus:focus,window:window)
            guard selection != nil else { return nil }
        }
        let end = try tree.focused()
        guard end.focus == focus, end.window == window else { return nil }
        return GuideFocus(window:window,focus:focus,role:role,area:area,selection:selection)
    }
}
