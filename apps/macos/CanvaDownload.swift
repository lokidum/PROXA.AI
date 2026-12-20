import AppKit

extension BrowserManual {
    static let exportRoles: Set<String> = ["AXDialog","AXMenu","AXMenuItem","AXPopUpButton","AXListBox"]
    enum DownloadAction: Int {
        case share, settings, format, option, download

        func follows(_ previous: Self?) -> Bool {
            switch previous {
            case nil: self != .option
            case .share: self == .settings
            case .settings: self == .format || self == .download
            case .format: self == .option
            case .option: self == .download
            case .download: false
            }
        }
    }

    struct DownloadStep<Node: Equatable>: Equatable {
        let kind: DownloadAction
        let match: CanvaMatch<Node>
        let scope: Node
        let proof: [Node]
    }

    private static func exportName<T: Tree>(_ tree:T, _ node:T.Node) throws -> String {
        let title = try tree.text(node,"AXTitle") ?? ""
        let detail = try tree.text(node,"AXDescription") ?? ""
        guard title.isEmpty || detail.isEmpty || title == detail else { throw Failure.rejected }
        return (title.isEmpty ? detail : title).lowercased()
    }

    // Discover one editor toolbar or one active, named in-page panel.
    // Keep the full document walk off the main actor.
    static func downloadStep<T: Tree>(_ tree:T, format:CanvaExport) throws -> DownloadStep<T.Node>? {
        let page = try snapshot(tree,controls:true,exporting:true)
        guard format != .invalid, editorAddress(page.address) else { return nil }
        var pending = [(page.area,[T.Node]())], index = 0
        var panels = [(T.Node,[T.Node])](), bars = panels
        while index < pending.count {
            try Task.checkCancellation()
            let (node,path) = pending[index]
            index += 1
            guard path.count < 24, let role = try tree.text(node,"AXRole") else { throw Failure.rejected }
            if node != page.area {
                guard try tree.parent(node) == path.last else { throw Failure.rejected }
                if try tree.flag(node,"AXHidden") { continue }
                if try ["AXDialog","AXMenu"].contains(role) || tree.text(node,"AXSubrole") == "AXDialog" {
                    panels.append((node,path))
                    continue
                }
                guard try !tree.flag(node,"AXModal"), !["AXSheet","AXSystemDialog"].contains(role) else { return nil }
                if role == "AXToolbar" { bars.append((node,path)) }
                guard ["AXGroup","AXToolbar","AXSection","AXLandmark","AXScrollArea","AXSplitGroup"].contains(role),
                      try safe(tree,node) else { continue }
            }
            let children = try tree.children(node,limit:1200-pending.count)
            pending += children.map { ($0,path+[node]) }
        }
        guard panels.count <= 1 else { return nil }
        var result: DownloadStep<T.Node>?
        for (scope,path) in panels.isEmpty ? bars : panels {
            if let step = try inspectDownload(tree,scope:scope,path:path,viewport:page.viewport,format:format) {
                guard result == nil else { return nil }
                result = step
            }
        }
        return result
    }

    static func inspectDownload<T: Tree>(_ tree:T, scope:T.Node, path:[T.Node], viewport:CGRect,
                                         format:CanvaExport) throws -> DownloadStep<T.Node>? {
        guard let role = try tree.text(scope,"AXRole"), try safe(tree,scope),
              let area = path.first, try tree.parent(scope) == path.last else { return nil }
        let toolbar = role == "AXToolbar"
        guard try toolbar || ["AXDialog","AXMenu"].contains(role) || tree.text(scope,"AXSubrole") == "AXDialog" else { return nil }
        let name = toolbar ? "" : try exportName(tree,scope)
        let settings = name == "download"
        guard toolbar || ["share","share this design","download"].contains(name) else { return nil }
        let wanted = format == .png ? "png" : "pdf standard"
        let focus = try tree.focused().focus
        var focusOK = focus == area || focus == scope
        var pending = [(scope,path)], index = 0
        var buttons = [CanvaMatch<T.Node>](), options = buttons, selectors = buttons
        var pages = [T.Node](), notes = [T.Node](), lists = [T.Node]()
        var current: String?
        while index < pending.count {
            try Task.checkCancellation()
            let (node,parents) = pending[index]
            index += 1
            guard parents.count < 32, let type = try tree.text(node,"AXRole"),
                  try tree.parent(node) == parents.last else { throw Failure.rejected }
            if try tree.flag(node,"AXHidden") { continue }
            if node != scope {
                if node == focus { focusOK = true }
                guard !["AXDialog","AXMenu","AXWebArea","AXSheet","AXAlert","AXSystemDialog"].contains(type),
                      try !tree.flag(node,"AXModal"), try tree.text(node,"AXSubrole") != "AXDialog" else { return nil }
                let listOption = type == "AXListItem" && lists.contains(where:parents.contains)
                let button = listOption || ["AXButton","AXMenuItem","AXPopUpButton","AXCheckBox"].contains(type)
                guard try safe(tree,node,button:button) else {
                    if settings { return nil }
                    continue
                }
                let label = try exportName(tree,node)
                if settings {
                    let warning = ["pay","purchase","upgrade","watermark","trial","premium","pro content","fix issues",
                                   "warning","license","licence","$","€","£","checkout","subscribe","publish","invite"]
                    let value = type == "AXStaticText" ? try tree.text(node,"AXValue") ?? "" : ""
                    if warning.contains(where:(label+" "+value.lowercased()).contains) { return nil }
                    if type == "AXListBox" {
                        guard label == "file type" else { return nil }
                        lists.append(node)
                    }
                    if label == "include notes" {
                        guard type == "AXCheckBox", try tree.text(node,"AXValue") == "0" else { return nil }
                        notes.append(node)
                    }
                    if ["select pages","pages"].contains(label) {
                        guard ["AXPopUpButton","AXButton"].contains(type),
                              try tree.text(node,"AXValue")?.lowercased() == "all pages" else { return nil }
                        pages.append(node)
                    }
                }
                if button {
                    let entry = toolbar ? "share" : "download"
                    let target = label == entry && ["AXButton","AXMenuItem"].contains(type)
                    let selector = settings && label == "file type" && ["AXPopUpButton","AXButton"].contains(type)
                    let option = settings && label == wanted && type == "AXListItem" && lists.contains(where:parents.contains)
                    if settings {
                        let parts = try tree.children(node,limit:16)
                        for part in parts {
                            guard try tree.parent(part) == node,
                                  ["AXStaticText","AXImage"].contains(try tree.text(part,"AXRole") ?? ""),
                                  try tree.children(part,limit:0).isEmpty else { return nil }
                        }
                        guard pending.count + parts.count <= 180 else { return nil }
                        pending += parts.map { ($0,parents+[node]) }
                    }
                    guard target || selector || option else { continue }
                    guard try tree.flag(node,"AXEnabled"), let rect = try tree.frame(node), viewport.contains(rect),
                          try tree.text(node,"AXURL") == nil else { return nil }
                    let match = CanvaMatch(node:node,path:parents,frame:rect,label:label,role:type)
                    if selector {
                        current = try tree.text(node,"AXValue")?.lowercased()
                        selectors.append(match)
                    } else if option { options.append(match) }
                    else { buttons.append(match) }
                    continue
                }
                if !settings && !["AXGroup","AXSection","AXScrollArea","AXList","AXListBox","AXLandmark","AXListItem"].contains(type) { continue }
            }
            let children = try tree.children(node,limit:180-pending.count)
            pending += children.map { ($0,parents+[node]) }
        }
        guard focusOK, buttons.count <= 1, selectors.count <= 1, pages.count <= 1, notes.count <= 1 else { return nil }
        if !lists.isEmpty {
            guard lists.count == 1, options.count == 1 else { return nil }
            return DownloadStep(kind:.option,match:options[0],scope:scope,proof:lists)
        }
        guard let button = buttons.first else { return nil }
        if toolbar {
            guard button.role == "AXButton", try tree.flag(button.node,"AXHasPopup") else { return nil }
            return DownloadStep(kind:.share,match:button,scope:scope,proof:[])
        }
        if !settings {
            guard try tree.flag(button.node,"AXHasPopup") else { return nil }
            return DownloadStep(kind:.settings,match:button,scope:scope,proof:[])
        }
        guard let selector = selectors.first, let current, ["png","pdf standard","pdf print","jpg","mp4 video","gif","svg"].contains(current) else { return nil }
        if current != wanted {
            return DownloadStep(kind:.format,match:selector,scope:scope,proof:[button.node])
        }
        guard button.role == "AXButton", try !tree.flag(button.node,"AXHasPopup"), pages.count == 1, format != .pdf || notes.count == 1 else { return nil }
        return DownloadStep(kind:.download,match:button,scope:scope,proof:[selector.node]+pages+notes)
    }
}

extension BrowserManual {
    struct DownloadSequence<Node: Equatable> {
        private(set) var last: DownloadStep<Node>?
        private var pressed = [Node]()

        mutating func accept(_ step:DownloadStep<Node>) -> Bool {
            guard !Task.isCancelled, step.kind.follows(last?.kind), !pressed.contains(step.match.node) else { return false }
            if let last {
                let enteringPanel = last.kind == .share || last.kind == .settings
                guard enteringPanel == (last.scope != step.scope) else { return false }
            }
            pressed.append(step.match.node)
            last = step
            return true
        }
    }

    private struct PreparedDownload: @unchecked Sendable {
        let step: DownloadStep<AXUIElement>
        let focus: AXUIElement
        let frame: CGRect
        let expiry: ContinuousClock.Instant
    }

    @MainActor static func exportCanva(_ format:CanvaExport, binding:CanvaPageBinding, pid:pid_t,
                                      authorised:@escaping @MainActor (CGPoint,CGRect) -> Bool) async -> CanvaOutcome {
        guard format != .invalid, binding.editing == nil, editorAddress(binding.address) else { return .checkDownload }
        let original = Snapshot(window:binding.window,area:binding.area,address:binding.address,viewport:binding.viewport)
        let deadline = ContinuousClock.now.advanced(by:.seconds(12))
        var sequence = DownloadSequence<AXUIElement>()
        var polls = 0
        while polls < 16 {
            polls += 1
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return .checkDownload }
            let prepared: PreparedDownload? = await readPage(pid:pid,chromeOnly:true) { tree in
                guard try snapshot(tree,controls:true,exporting:true) == original,
                      let step = try downloadStep(tree,format:format),
                      try snapshot(tree,controls:true,exporting:true) == original,
                      let frame = try tree.frame(binding.window), try visible(tree,step.match) else { return nil }
                return PreparedDownload(step:step,focus:try tree.focused().focus,frame:frame.integral,
                                        expiry:.now.advanced(by:.milliseconds(120)))
            }
            guard let prepared else { return .checkDownload }
            if sequence.last == prepared.step {
                do { try await Task.sleep(for:.milliseconds(180)) } catch { return .checkDownload }
                continue
            }
            guard sequence.accept(prepared.step) else { return .checkDownload }
            let step = prepared.step, match = step.match
            let centre = CGPoint(x:match.frame.midX,y:match.frame.midY)
            guard authorised(centre,prepared.frame), let index = match.path.firstIndex(of:step.scope) else { return .checkDownload }
            let tree = LiveTree(pid:pid,deadline:min(prepared.expiry,.now.advanced(by:.milliseconds(32))),timeout:0.004)
            do {
                let path = Array(match.path.prefix(index))
                for (parent,child) in zip(path,path.dropFirst()) {
                    guard try tree.parent(child) == parent, try safe(tree,child), try !tree.flag(child,"AXModal") else { return .checkDownload }
                }
                guard try snapshot(tree,controls:true,exporting:true) == original,
                      try inspectDownload(tree,scope:step.scope,path:path,viewport:binding.viewport,format:format) == step,
                      try visible(tree,match), try tree.focused().focus == prepared.focus,
                      try tree.text(binding.area,"AXURL") == binding.address,
                      authorised(centre,prepared.frame), !Task.isCancelled,
                      ContinuousClock.now < min(deadline,tree.deadline) else { return .checkDownload }
                guard AXUIElementPerformAction(match.node,kAXPressAction as CFString) == .success else { return .uncertain }
                if step.kind == .download { return .downloadRequested }
                // Poll only an unchanged panel. Never repeat a press on a slow transition.
                try await Task.sleep(for:.milliseconds(400))
            } catch { return .checkDownload }
        }
        return .checkDownload
    }
}
