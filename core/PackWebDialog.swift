import Foundation

/// When one step of a bundled web recipe may bind a control inside a dialog on the page, and which controls its
/// snapshot then holds. Pure values: the native reader (apps/macos/SnapshotWeb.swift) walks the page and reports what
/// it met, and this decides. Every other reader (read this page, the agent's snapshot, Guide) keeps refusing a dialog
/// exactly as before, because only a recipe step that asks for one ever reads in this mode.
///
/// All of these must hold, or the step reads nothing:
/// 1. The step says `"dialog": true`, is a plain press, and belongs to a pack in the bundled table. A person's own file
///    that says it is refused when it is read (core/PackFile.swift).
/// 2. The page is Chrome, and its host is exactly one of Swift's trusted hosts that the pack names (`PackWeb`).
/// 3. The page holds exactly one dialog, inside the page's own web area. A frame, an embed or an object anywhere the
///    read walks refuses the whole read, as it always did, and so does an alert dialog, a sheet or a modal that is not a
///    dialog. In this mode the read also walks hidden subtrees, for their shape only (`hidden`): a dialog, a frame, an
///    object or an embed there, or a child count that cannot be read, refuses, and nothing in them is kept. So
///    "anywhere" means the whole page, not only the part that is showing.
/// 4. The page was read in full, within `nodeBudget` nodes and the reader's usual time. A partial read cannot prove
///    there is only one dialog. Nodes outside the dialog are counted for this and never kept.
///
/// The snapshot then holds only the web controls inside that dialog, so a label outside it never binds. Exact label,
/// exactly one match, the review card naming the host, the warning line, the private window gate before and after the
/// card and the same element pin after the card all apply unchanged.
enum PackWebDialog {
    static let userFile = "a recipe step expects a dialog, which only the notes inside Proxa may do"

    /// What a dialog step's read does with a hidden node, or any node under one. Hidden subtrees are walked for the
    /// page's shape only, inside the same node and time budget, and nothing in them is ever kept.
    enum Hidden: Equatable, Sendable {
        /// A dialog, a frame or anything else refused, or a child count that could not be read: the whole read refuses.
        case refuse
        /// Nothing under it.
        case leaf
        /// Walk its children for shape.
        case walk
    }

    static func hidden(_ kind: Kind, children: Int) -> Hidden {
        guard kind == .plain, children >= 0 else { return .refuse }
        return children == 0 ? .leaf : .walk
    }

    /// How many page nodes a dialog step's read may walk to prove the page's shape. The ordinary reader stops at 1,024
    /// and keeps what it finds; this read keeps only the dialog's controls, so it can afford to count more. The time
    /// budget is unchanged, so a page too big to walk in time still refuses.
    static let nodeBudget = 4096

    /// How long a dialog step waits for the page to settle into its dialog after the step before it. Stop ends it.
    static let settleWait: Duration = .seconds(2)

    /// What one node of the page is, for a dialog step's read.
    enum Kind: Equatable, Sendable {
        /// Anything the ordinary web reader already accepts.
        case plain
        /// A dialog that a dialog step may read into: a web group with the dialog subrole, or a dialog element.
        case dialog
        /// A frame, an embed or an object. Always refuses the whole read.
        case frame
        /// Secure input, a sheet, an alert dialog, a native dialog role or a modal that is not a dialog.
        case refused
    }

    /// One node met while walking the page in a dialog step's read, by its place under the web area.
    struct Visit: Equatable, Sendable {
        let kind: Kind
        let path: [Int]
    }

    /// The same refusals as the ordinary web reader, with one exception: a web dialog (an ARIA dialog, which Chrome
    /// reports as a group with the subrole AXApplicationDialog, or a dialog element) is `.dialog`. An alert dialog is
    /// still refused, because it asks for a decision.
    static func kind(role: String, subrole: String, tag: String, modal: Bool) -> Kind {
        let tag = tag.lowercased()
        if role.contains("Frame") || subrole.contains("Frame") || ["iframe", "frame", "object", "embed"].contains(tag) { return .frame }
        if role.isEmpty || role.contains("Secure") || subrole.contains("Secure") || role == "AXSheet" { return .refused }
        let alert = subrole.contains("Alert")
        if role == "AXGroup", !alert, subrole == "AXApplicationDialog" || tag == "dialog" { return .dialog }
        if role.contains("Dialog") || subrole.contains("Dialog") || tag == "dialog" || modal { return .refused }
        return .plain
    }

    /// Whether this step may read into a dialog on this page. `pack` is the bundled pack that owns the page, from
    /// `PackWeb.trustedPack`, and `step` must be one of that pack's own recipe steps.
    static func mayRead(_ step: AppPack.Step, pack: AppPack?, bundle: String, host: String?, in trusted: AppPacks) -> Bool {
        guard step.dialog == true, step.op == "press", let pack, let host,
              let owner = PackWeb.trustedPack(bundle: bundle, host: host, in: trusted), owner == pack,
              PackWeb.owns(pack, bundle: bundle, host: host),
              let id = pack.id, trusted.pack(id: id) == pack else { return false }
        return (pack.typedRecipes ?? []).contains { $0.steps.contains(step) }
    }

    /// The place of the one dialog, or nil when the read must refuse: partial, any frame or refused node, or not
    /// exactly one dialog.
    static func onlyDialog(_ visits: [Visit], partial: Bool) -> [Int]? {
        guard !partial, !visits.contains(where: { $0.kind == .frame || $0.kind == .refused }) else { return nil }
        let dialogs = visits.filter { $0.kind == .dialog }
        guard dialogs.count == 1 else { return nil }
        return dialogs[0].path
    }

    /// True for a place strictly inside the dialog at `dialog`.
    static func inside(_ path: [Int], dialog: [Int]) -> Bool {
        path.count > dialog.count && Array(path.prefix(dialog.count)) == dialog
    }

    /// The web controls inside the dialog, and nothing else: no menu bar item, no control elsewhere on the page.
    static func keep(_ elements: [ScreenSnapshot.Element], dialog: [Int]) -> [ScreenSnapshot.Element] {
        elements.filter { $0.source == .web && inside($0.path, dialog: dialog) }
    }

    /// The controls a dialog step's snapshot is built from, from everything one full read of the page found and what
    /// the walk met. Nil refuses. Kept before the snapshot is built, so its size limit counts the dialog alone.
    static func pick(_ found: [ScreenSnapshot.Element], visits: [Visit], partial: Bool) -> [ScreenSnapshot.Element]? {
        guard let dialog = onlyDialog(visits, partial: partial) else { return nil }
        return keep(found, dialog: dialog)
    }
}
