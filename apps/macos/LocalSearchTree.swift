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
    static func searchTarget<T: ToolbarTree>(_ tree:T, missing:() -> Void = {}) throws -> SearchTarget<T.Node>? {
        try Task.checkCancellation()
        let (window,focus) = try tree.focused()
        guard try tree.owned(window), try tree.owned(focus), let bounds = try searchWindow(tree,window:window),
              try !["AXSecureTextField","AXSecureTextArea"].contains(tree.text(focus,"AXSubrole")) else { return nil }
        var toolbar:T.Node?
        for child in try tree.children(window,limit:96) {
            try Task.checkCancellation()
            guard try tree.owned(child) else { return nil }
            let role = try tree.text(child,"AXRole")
            guard !["AXSheet","AXDialog","AXSystemDialog"].contains(role) else { return nil }
            if role == "AXToolbar" {
                guard toolbar == nil, try tree.parent(child) == window, try !tree.flag(child,"AXHidden"),
                      try !tree.flag(child,"AXModal") else { return nil }
                toolbar = child
            }
        }
        guard let toolbar else { missing(); return nil }
        guard let strip = try tree.frame(toolbar), strip.intersects(bounds) else { return nil }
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
                guard try tree.owned(node), try tree.parent(node) == parent, let role = try tree.text(node,"AXRole"),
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
        if buttons.isEmpty { missing() }
        return buttons.count == 1 ? buttons[0] : nil
    }

    static func searchPopover(_ rect:CGRect, anchor:CGRect, role:String?, actual:CGRect?) -> Bool {
        role == "AXPopover" && actual == rect && searchPopoverBounds(rect,anchor:anchor)
    }

    static func searchPopoverBounds(_ rect:CGRect, anchor:CGRect) -> Bool {
        !rect.isEmpty && !anchor.isEmpty && rect.height >= 16 &&
        rect.width <= 600 && rect.height <= 600 && rect.minY >= anchor.maxY &&
        rect.minY <= anchor.maxY + 16 && rect.minX <= anchor.midX && rect.maxX >= anchor.midX
    }

    // An unfocused Notes search can hit its padded, single-child wrapper.
    // This can authorise focus only. Writing still requires a direct field hit.
    static func searchWrapper<Node:Equatable>(_ field:SearchTarget<Node>, hit:Node,
        parent:Node?, children:[Node], frame:CGRect, focus:Node, notesSearch:Bool) -> Bool {
        notesSearch && field.kind == .field && focus != field.node && parent == hit &&
        children == [field.node] && frame.contains(field.frame) && field.windowFrame.contains(frame) &&
        field.frame.insetBy(dx:-8,dy:-12).contains(frame)
    }

    /// A missing toolbar may arrive later. Once a control is visible, losing
    /// or replacing it ends this attempt. A ready decision is single use.
    struct SearchReadiness<Node:Equatable> {
        enum Decision { case wait, ready, reject }
        private var firstFocus:Node?
        private var candidate:SearchTarget<Node>?
        private var closed = false
        private var reveal:(button:SearchTarget<Node>,focus:Node)?

        init() {}
        init(after button:SearchTarget<Node>,focus:Node) {
            reveal = (button,focus)
        }

        mutating func observe(_ target:SearchTarget<Node>?,focus:Node) -> Decision {
            guard !closed else { return .reject }
            if let reveal {
                if target == nil || target == reveal.button {
                    guard focus == reveal.focus else { closed = true; return .reject }
                    return .wait
                }
                guard let target, BrowserManual.acceptsReveal(from:reveal.button,focus:reveal.focus,
                                                               to:target,newFocus:focus) else {
                    closed = true
                    return .reject
                }
                self.reveal = nil
            }
            if let firstFocus, firstFocus != focus { closed = true; return .reject }
            firstFocus = focus
            if let candidate {
                closed = true
                return candidate == target ? .ready : .reject
            }
            candidate = target
            return .wait
        }
    }

    static func acceptsReveal<Node:Equatable>(from button:SearchTarget<Node>,focus:Node,
                                               to field:SearchTarget<Node>,newFocus:Node) -> Bool {
        button.kind == .reveal && field.kind == .field && button.window == field.window &&
        button.windowFrame == field.windowFrame && (newFocus == focus || newFocus == field.node)
    }

    enum SearchStatus: Equatable, Sendable {
        case unknown, empty, count(Int)
    }

    /// Once a panel has closed, a later panel belongs to a different interaction.
    struct SearchPanelBinding<Panel:Equatable> {
        private(set) var previous:Panel?
        private var closed = false

        mutating func observe(_ panel:Panel?) -> Bool {
            guard let panel else {
                if previous != nil { closed = true }
                return true
            }
            guard !closed, previous == nil || previous == panel else { return false }
            previous = panel
            return true
        }
    }

    struct SearchPanelRead<Panel:Equatable> {
        enum Sample: Sendable { case matched, mismatch, timeout }
        enum Decision { case accept, retry, reject }
        private let panel:Panel
        private var retried = false
        private var closed = false

        init(panel:Panel) { self.panel = panel }

        mutating func observe(_ sample:Sample, front:Panel?) -> Decision {
            guard !closed else { return .reject }
            closed = true
            guard front == panel else { return .reject }
            if sample == .timeout && !retried {
                retried = true
                closed = false
                return .retry
            }
            return sample == .matched ? .accept : .reject
        }
    }

    /// Only transport timeouts permit another observation of the same field.
    struct SearchReadback {
        enum Sample: Sendable { case matched, mismatch, timeout }
        enum Decision { case verified, reject, retry }
        private var retries:Int
        private var closed = false

        init(notes:Bool) { retries = notes ? 2 : 0 }

        mutating func observe(_ sample:Sample) -> Decision {
            guard !closed else { return .reject }
            if sample == .timeout && retries > 0 {
                retries -= 1
                return .retry
            }
            closed = true
            return sample == .matched ? .verified : .reject
        }
    }

    /// A pre-existing label does not establish the outcome of a new search.
    struct SearchEvidence {
        let baseline:SearchStatus
        private var previous = SearchStatus.unknown

        init(baseline:SearchStatus) { self.baseline = baseline }

        mutating func observe(_ sample:SearchStatus?) -> SearchStatus {
            let next = sample ?? .unknown
            defer { previous = next }
            return next != baseline && next == previous ? next : .unknown
        }
    }

    static func canTransferSearch<Node:Equatable>(from original:SearchTarget<Node>, to current:SearchTarget<Node>,
                                                   focus:Node,status:SearchStatus?,query:String,value:String?) -> Bool {
        original.kind == .field && current == original && focus == original.node && status == .empty &&
        !query.isEmpty && value?.utf16.elementsEqual(query.utf16) == true
    }

    static func noSearchResults<T: ToolbarTree>(_ tree:T, window:T.Node) throws -> Bool {
        try searchStatus(tree,window:window) == .empty
    }

    private static func resultCount(_ label:String) -> Int? {
        let digits = label.prefix { $0.isASCII && $0.isNumber }
        guard (1...6).contains(digits.count), let count = Int(digits), count > 0 else { return nil }
        let noun = count == 1 ? "result" : "results"
        guard label == "\(count) \(noun)" || label == "\(count) search \(noun)" else { return nil }
        return count
    }

    /// Never infer totals by counting rows. Only dedicated count labels can
    /// establish a positive result, even inside a named search results group.
    static func searchStatus<T: ToolbarTree>(_ tree:T, window:T.Node, expectedFocus:T.Node? = nil) throws -> SearchStatus {
        let start = try tree.focused()
        guard start.window == window, expectedFocus == nil || start.focus == expectedFocus,
              try tree.owned(window), try tree.owned(start.focus), let bounds = try searchWindow(tree,window:window),
              try !["AXSecureTextField","AXSecureTextArea"].contains(tree.text(start.focus,"AXSubrole"))
        else { throw Failure.rejected }
        var queue = [(window,0,false)], cursor = 0, budget = 128
        var found = SearchStatus.unknown
        while cursor < queue.count {
            let (parent,depth,results) = queue[cursor]
            cursor += 1
            guard depth < 8 else { throw Failure.rejected }
            let children = try tree.children(parent,limit:budget)
            budget -= children.count
            for node in children {
                try Task.checkCancellation()
                guard try tree.owned(node), let role = try tree.text(node,"AXRole"), try tree.parent(node) == parent else { throw Failure.rejected }
                if try tree.flag(node,"AXHidden") { continue }
                guard !["AXSheet","AXDialog","AXSystemDialog"].contains(role),
                      try !tree.flag(node,"AXModal"), try !tree.flag(node,"AXBusy") else { throw Failure.rejected }
                if role == "AXGroup" || role == "AXSplitGroup" {
                    guard try !tree.flag(node,"AXEditable"), try !tree.writable(node) else { continue }
                    let group = try searchLabel(tree,node,expected:"search results")
                    queue.append((node,depth+1,results || group))
                } else if role == "AXStaticText" {
                    let identifier = try tree.text(node,"AXIdentifier")?.lowercased() ?? ""
                    let countLabel = ["searchresultscount","searchresultscountlabel","searchresultcount","searchresultcountlabel"].contains(identifier)
                    let emptyLabel = ["nosearchresults","nosearchresultslabel"].contains(identifier)
                    // Ambiguous text in a results group can contradict a status.
                    // Refuse it without reading its contents.
                    guard emptyLabel || countLabel else {
                        if results { throw Failure.rejected }
                        continue
                    }
                    guard try !tree.flag(node,"AXEditable"), try !tree.writable(node),
                          let frame = try tree.frame(node), !frame.isEmpty, bounds.contains(frame) else { throw Failure.rejected }
                    let labels = try ["AXTitle","AXDescription","AXValue"].compactMap {
                        try tree.text(node,$0)?.lowercased()
                    }.filter { !$0.isEmpty }
                    let status: SearchStatus
                    if countLabel {
                        guard let label = labels.first, let count = resultCount(label),
                              labels.allSatisfy({ resultCount($0) == count }) else { throw Failure.rejected }
                        status = .count(count)
                    } else {
                        let empty = ["no results","no results found","no search results","no matches"]
                        guard !labels.isEmpty, labels.allSatisfy(empty.contains) else { throw Failure.rejected }
                        status = .empty
                    }
                    guard found == .unknown else { throw Failure.rejected }
                    found = status
                }
            }
        }
        try Task.checkCancellation()
        let end = try tree.focused()
        guard end.window == window, end.focus == start.focus,
              try searchWindow(tree,window:window) == bounds else { throw Failure.rejected }
        return found
    }
}
