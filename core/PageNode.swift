import Foundation

/// One node of a web area as native code read it, with the flags Accessibility gave and nothing else. The
/// decisions about what to read aloud, and what the visible text looks like, are made here from this value alone.
/// Native code never reads the text of a node whose flags already forbid it, and this code drops such a node and
/// everything under it again, so a field's contents cannot reach the page text from either side.
struct PageNode: Sendable {
    var role: String
    var subrole = ""
    var tag = ""
    var text = ""
    var level = 0
    var secure = false
    var editable = false
    var hidden = false
    var writable = false
    var frame = CGRect.zero
    var children = [PageNode]()

    init(_ role: String, text: String = "", tag: String = "", subrole: String = "", level: Int = 0,
         frame: CGRect = .zero, children: [PageNode] = []) {
        self.role = role
        self.text = text
        self.tag = tag
        self.subrole = subrole
        self.level = level
        self.frame = frame
        self.children = children
    }
}

/// What reading a page gave. A private signal and a real failure are different answers with different sentences.
enum PageRead: Sendable {
    case blocks([PageText.Block], cut: Bool)
    case privateWindow
    case unreadable

    /// The sentence for a read that gave no text. Nil when there is text.
    var failureLine: String? {
        switch self {
        case .blocks: return nil
        case .privateWindow: return PageText.privateWindow
        case .unreadable: return PageText.cantRead
        }
    }
}

extension PageText {
    static let contentRoles: Set<String> = [
        "AXStaticText", "AXGroup", "AXParagraph", "AXHeading", "AXLink", "AXList", "AXListItem",
        "AXSection", "AXLandmark", "AXArticle", "AXBlockQuote", "AXDescriptionList"
    ]
    static let secureSubroles: Set<String> = ["AXSecureTextField", "AXSearchField", "AXTextEntryArea", "AXSecureTextArea"]
    static let controlTags: Set<String> = ["iframe", "frame", "input", "textarea", "select", "form", "button", "script", "style"]
    static let furnitureTags: Set<String> = ["nav", "header", "footer", "aside", "form", "menu"]
    static let furnitureSubroles: Set<String> = [
        "AXLandmarkNavigation", "AXLandmarkBanner", "AXLandmarkContentInfo", "AXLandmarkComplementary",
        "AXLandmarkSearch", "AXLandmarkForm"
    ]

    /// A node that is never read, nor anything under it.
    static func unsafe(_ node: PageNode) -> Bool {
        node.secure || node.editable || node.hidden || node.writable || secureSubroles.contains(node.subrole) ||
            controlTags.contains(node.tag.lowercased()) || !contentRoles.contains(node.role)
    }

    static func furniture(_ node: PageNode) -> Bool {
        furnitureTags.contains(node.tag.lowercased()) || furnitureSubroles.contains(node.subrole)
    }

    /// All static text under a node, joined with spaces. A forbidden node and everything under it is skipped.
    static func inlineText(_ node: PageNode, depth: Int = 0) -> String {
        guard depth < 10, !unsafe(node) else { return "" }
        if node.role == "AXStaticText" { return node.text.utf8.count <= 4096 ? node.text : "" }
        var parts = [String]()
        for child in node.children {
            let part = inlineText(child, depth: depth + 1)
            if !part.isEmpty { parts.append(part) }
        }
        return parts.joined(separator: " ")
    }

    /// The readable rows of a page, in order. Navigation, banners, footers, side panels, forms and every control are
    /// left out, with all that is under them.
    static func blocks(from root: PageNode) -> [Block] {
        var found = [Block]()
        var characters = 0
        func add(_ node: PageNode, _ kind: Kind) {
            let text = inlineText(node)
            guard !text.isEmpty else { return }
            characters += text.count
            found.append(Block(kind, text))
        }
        func walk(_ node: PageNode, depth: Int) {
            guard depth < 14, found.count < maxBlocks, characters < maxCharacters * 2 else { return }
            guard !unsafe(node), !furniture(node) else { return }
            switch node.role {
            case "AXHeading": add(node, .heading((1...6).contains(node.level) ? node.level : 2))
            case "AXParagraph", "AXBlockQuote": add(node, .paragraph)
            case "AXListItem": add(node, .listItem)
            case "AXLink": add(node, .link)
            case "AXStaticText": add(node, .paragraph)
            default:
                if node.tag.lowercased() == "p" { add(node, .paragraph); return }
                for child in node.children { walk(child, depth: depth + 1) }
            }
        }
        for child in root.children { walk(child, depth: 0) }
        return found
    }

    /// A hash of the visible text rows and where they sit, so a scroll that moved the page changes it. Rows outside
    /// the viewport count for nothing. Nil when no row is visible.
    static func fingerprint(of root: PageNode, viewport: CGRect) -> Int? {
        var rows = [(top: Int, text: String)]()
        func walk(_ node: PageNode, depth: Int) {
            guard depth < 14, rows.count < 48, !unsafe(node) else { return }
            if node.role == "AXStaticText" {
                if !node.frame.isEmpty, viewport.intersects(node.frame) {
                    rows.append((Int(node.frame.minY.rounded()), node.text))
                }
                return
            }
            for child in node.children { walk(child, depth: depth + 1) }
        }
        for child in root.children { walk(child, depth: 0) }
        guard !rows.isEmpty else { return nil }
        return ScrollEnd.fingerprint(rows)
    }
}
