import Foundation

extension BrowserManual {
    struct ResultFocus<Node: Equatable>: Equatable {
        let window: Node
        let focus: Node
        let area: Node
    }

    /// Fast identity sample only. The signed worker must still validate the full ancestry.
    static func nearestArea<T:ToolbarTree>(_ tree:T, from focus:T.Node) throws -> T.Node? {
        var node = focus
        for _ in 0..<24 {
            try Task.checkCancellation()
            guard try tree.owned(node), let role = try tree.text(node,"AXRole") else { return nil }
            if role == "AXWebArea" { return node }
            guard !["AXWindow","AXSheet","AXDialog","AXSystemDialog","AXSecureTextField"].contains(role),
                  let parent = try tree.parent(node), parent != node else { return nil }
            node = parent
        }
        return nil
    }

    /// Check the focus path without reading any page text, address or result rows.
    /// The caller must separately match the area against the trusted page snapshot.
    static func resultFocus<T: ObservationTree>(_ tree: T) throws -> ResultFocus<T.Node>? {
        try Task.checkCancellation()
        let (window, focus) = try tree.focused()
        guard try tree.owned(window), try tree.text(window,"AXRole") == "AXWindow",
              try tree.text(window,"AXSubrole") == "AXStandardWindow",
              try !tree.flag(window,"AXMinimized"), try !tree.flag(window,"AXPrivateBrowsing"),
              try !tree.flag(window,"AXIncognito"), try !tree.flag(window,"AXModal"),
              try !tree.flag(window,"AXBusy"), try !tree.flag(window,"AXHidden") else { return nil }

        let content: Set<String> = ["AXStaticText","AXGroup","AXParagraph","AXHeading","AXLink",
                                    "AXList","AXListItem","AXSection","AXLandmark","AXArticle",
                                    "AXBlockQuote","AXDescriptionList"]
        let containers: Set<String> = ["AXGroup","AXSplitGroup","AXScrollArea","AXTabGroup","AXLayoutArea"]
        var area: T.Node?
        var node = focus
        var seen = [T.Node]()
        for _ in 0..<24 {
            try Task.checkCancellation()
            if node == window { break }
            guard !seen.contains(node), try tree.owned(node), let role = try tree.text(node,"AXRole"),
                  try !tree.flag(node,"AXBusy"), try !tree.flag(node,"AXModal"),
                  try tree.containerEnabled(node), try safe(tree,node) else { return nil }
            let subrole = try tree.text(node,"AXSubrole") ?? ""
            guard !subrole.contains("Dialog"), !subrole.contains("Frame"),
                  try tree.text(node,"AXDOMTag")?.lowercased() != "dialog" else { return nil }
            if role == "AXWebArea" {
                guard area == nil else { return nil }
                area = node
            } else if !(area == nil ? content : containers).contains(role) { return nil }
            seen.append(node)
            guard let parent = try tree.parent(node) else { return nil }
            node = parent
        }
        guard node == window, let area else { return nil }
        guard try tree.sheetFree(window) else { return nil }
        try Task.checkCancellation()
        let end = try tree.focused()
        guard end.window == window, end.focus == focus else { return nil }
        return ResultFocus(window:window,focus:focus,area:area)
    }
}
