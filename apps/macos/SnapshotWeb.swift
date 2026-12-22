import AppKit
import Carbon

/// A signed, focused Chrome page is evidence for discovery only. Keep the full
/// address local to the two identity checks, never in a snapshot or model input.
/// Safari takes the same path only with `proxa.browser.safari` on, and only when `SafariWeb.inspect`
/// finds an ordinary window with its focus on the page (no Reader view, address field or Safari sheet).
enum SnapshotWeb {
    private static let controls: [String:ScreenSnapshot.Role] = [
        "AXButton":.button, "AXMenuButton":.menuButton, "AXRadioButton":.radio,
        "AXCheckBox":.checkbox, "AXPopUpButton":.popup, "AXSlider":.slider,
        "AXTextField":.field, "AXTextArea":.field, "AXComboBox":.field,
        "AXSearchField":.field, "AXLink":.link, "AXTab":.tab
    ]
    private static let groups: Set<String> = [
        "AXGroup","AXRadioGroup","AXScrollArea","AXList","AXListItem","AXSection",
        "AXLandmark","AXArticle","AXForm","AXToolbar","AXTabGroup","AXTable","AXRow",
        "AXCell","AXGrid","AXParagraph","AXHeading"
    ]

    /// A node's role, and whether it is the kind of web dialog a bundled recipe's dialog step may read into
    /// (core/PackWebDialog.swift). With `dialogs` off this is exactly `inspect`, and a dialog refuses as it always did.
    private static func look<T:SnapshotTree>(_ tree:T,_ node:T.Node,dialogs:Bool) throws -> (role:String,dialog:Bool)? {
        guard dialogs else { return try inspect(tree,node).map { ($0,false) } }
        guard try tree.owned(node), let role = try tree.text(node,"AXRole"), !role.isEmpty else { return nil }
        let sub = try tree.text(node,"AXSubrole") ?? ""
        let tag = try tree.text(node,"AXDOMTag") ?? ""
        switch PackWebDialog.kind(role:role,subrole:sub,tag:tag,modal:try tree.flag(node,"AXModal")) {
        case .plain: return (role,false)
        case .dialog: return (role,true)
        case .frame, .refused: return nil
        }
    }

    private static func inspect<T:SnapshotTree>(_ tree:T,_ node:T.Node) throws -> String? {
        guard try tree.owned(node), let role = try tree.text(node,"AXRole"), !role.isEmpty,
              !role.contains("Secure"), !role.contains("Dialog"), !role.contains("Frame"),
              role != "AXSheet", try !tree.flag(node,"AXModal") else { return nil }
        let sub = try tree.text(node,"AXSubrole") ?? ""
        let tag = try tree.text(node,"AXDOMTag")?.lowercased() ?? ""
        guard !sub.contains("Secure"), !sub.contains("Frame"), !sub.contains("Dialog"),
              !["iframe","frame","dialog","object","embed"].contains(tag) else { return nil }
        return role
    }

    private static func scope<T:SnapshotTree>(_ tree:T, expected:BrowserManual.GuideFocus<T.Node>,
                                               bounds:CGRect, dialogs:Bool = false) throws -> BrowserManual.Snapshot<T.Node>? {
        try Task.checkCancellation()
        let (window,focus) = try tree.focused()
        guard window == expected.window, focus == expected.focus, let area = expected.area,
              try inspect(tree,window) == "AXWindow", try tree.text(window,"AXSubrole") == "AXStandardWindow",
              try tree.containerEnabled(window), try !tree.flag(window,"AXBusy"),
              try tree.frame(window)?.integral == bounds.integral, try !tree.flag(window,"AXHidden"),
              try !tree.flag(window,"AXMinimized"), let title = try tree.text(window,"AXTitle"),
              (1...4096).contains(title.utf8.count), !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        else { return nil }
        // The shared gate, `PrivateWindow.mayRead`: any private signal refuses (the flags, the title, the toolbar
        // controls, private words on any control and Chrome's own new tab headline), and so does a read that failed
        // or did not finish. Chrome is never confirmed ordinary, so this reader proceeds on unknown after a complete
        // read with no private signal, behind its own switches (docs/Readiness.md); Safari is also checked by
        // `safariPage`.
        // The owner's real bundle, its shipped locales and the running version go through the same rule as every
        // other reader, so a locale or version the generated strings do not cover refuses here too.
        let reading = PagedReading(tree)
        let verdict = PrivateWindow.windowVerdict(reading,window:window,bundle:tree.bundle,
                                                  language:PrivateWindow.appLanguage,handler:tree.urlHandler)
        guard PrivateWindow.mayRead(verdict,bundle:tree.bundle,install:BrowserManual.install(tree)),
              !reading.failed else { return nil }

        var node = focus
        var seen = Set<T.Node>()
        var reached = false
        while node != window {
            // In a dialog step's read the focus may sit inside the page's own dialog. Above the web area nothing changes.
            guard seen.count < 32, seen.insert(node).inserted, let role = try look(tree,node,dialogs:dialogs && !reached)?.role,
                  node != focus || role == expected.role, try !tree.flag(node,"AXHidden"),
                  try !tree.flag(node,"AXBusy"), try tree.containerEnabled(node),
                  let parent = try tree.parent(node) else { return nil }
            if node == area {
                guard role == "AXWebArea", try BrowserManual.safe(tree,node) else { return nil }
                reached = true
            } else if reached {
                guard ["AXGroup","AXSplitGroup","AXScrollArea","AXTabGroup","AXLayoutArea"].contains(role),
                      try tree.text(node,"AXDOMTag") == nil else { return nil }
            } else {
                guard groups.contains(role) || controls[role] != nil || role == "AXStaticText" else { return nil }
            }
            node = parent
        }
        guard reached, let address = try tree.text(area,"AXURL"), BrowserManual.host(address) != nil,
              let frame = try tree.frame(area), !frame.isInfinite, frame.intersects(bounds) else { return nil }
        return .init(window:window,area:area,address:address,viewport:frame.intersection(bounds))
    }

    private static func collect<T:SnapshotMenuTree>(_ tree:T, pid:pid_t, window:ScreenBinding.Window,
        expected:BrowserManual.GuideFocus<T.Node>, pageStamp:Int, deadline:ContinuousClock.Instant, limit:Int? = nil,
        app:String = "Chrome", bundle:String = "com.google.Chrome", dialogs:Bool = false) throws -> ScreenSnapshot? {
        let safari = SafariWeb.isSafari(bundle)
        // Only Chrome, and only for a bundled recipe's dialog step: every other reader passes false.
        guard !dialogs || bundle == SafariWeb.chromeBundle else { return nil }
        let start = ContinuousClock.now
        let cutoff = deadline.advanced(by:.milliseconds(-110))
        guard start < cutoff, let page = try scope(tree,expected:expected,bounds:window.bounds,dialogs:dialogs),
              page.address.hashValue == pageStamp, let host = BrowserManual.host(page.address) else { return nil }
        var entries = [ScreenSnapshot.Element]()
        // The last value marks a hidden subtree, walked in a dialog step's read for its shape only.
        var pending = [(page.area,[Int](),page.viewport,true,false)]
        var seen:Set<T.Node> = [page.window,page.area]
        var partial = false
        var cursor = 0
        // A dialog step counts more nodes, to prove the page's shape, and keeps only the dialog's controls.
        let budget = dialogs ? PackWebDialog.nodeBudget : 1024
        var remaining = min(budget,max(0,limit ?? budget))
        var visits = [PackWebDialog.Visit]()
        do {
            // A dialog step's snapshot holds the dialog's controls alone, so the menu bar is not read for it.
            if dialogs {} else if let menus = try SnapshotMenu.top(tree) { entries = menus } else { partial = true }
            walk: while cursor < pending.count {
                try Task.checkCancellation()
                guard ContinuousClock.now < cutoff else { partial = true; break }
                let (parent,path,clip,enabled,hiddenAbove) = pending[cursor]
                cursor += 1
                let count = try tree.childCount(parent)
                guard count >= 0 else { return nil }
                if count == 0 { continue }
                guard path.count < 32 else { partial = true; continue }
                var offset = 0
                while offset < count {
                    guard remaining > 0, ContinuousClock.now < cutoff else { partial = true; break walk }
                    let size = min(count-offset,32,remaining)
                    let children = try tree.page(parent,offset:offset,count:size)
                    guard children.count == size else { partial = true; break walk }
                    remaining -= size
                    for (index,node) in children.enumerated() {
                        try Task.checkCancellation()
                        guard ContinuousClock.now < cutoff else { partial = true; break walk }
                        guard seen.insert(node).inserted, let found = try look(tree,node,dialogs:dialogs),
                              found.role != "AXWebArea", found.role != "AXWindow", try tree.parent(node) == parent else { return nil }
                        let role = found.role
                        if try hiddenAbove || tree.flag(node,"AXHidden") {
                            guard dialogs else { continue }
                            // A dialog step walks a hidden subtree for its shape only: a dialog or a frame there refuses,
                            // and nothing in it is kept (core/PackWebDialog.swift).
                            switch PackWebDialog.hidden(found.dialog ? .dialog : .plain,children:try tree.childCount(node)) {
                            case .refuse: return nil
                            case .leaf: continue
                            case .walk:
                                pending.append((node,path + [offset+index],clip,false,true))
                                continue
                            }
                        }
                        if found.dialog {
                            // A second dialog refuses at once.
                            visits.append(.init(kind:.dialog,path:path + [offset+index]))
                            guard visits.count == 1 else { return nil }
                        }
                        guard controls[role] != nil || groups.contains(role) else {
                            if try tree.childCount(node) > 0 { partial = true }
                            continue
                        }
                        guard let frame = try tree.frame(node), !frame.isInfinite, frame.intersects(clip),
                              frame.width > 0, frame.height > 0 else { partial = true; continue }
                        let location = path + [offset+index]
                        let ready = try enabled && !tree.flag(node,"AXBusy")
                        if let kind = controls[role] {
                            if try tree.childCount(node) > 0 { partial = true }
                            // A dialog step keeps the dialog's controls alone. The rest of the page is only counted.
                            if dialogs, !(visits.first.map { PackWebDialog.inside(location,dialog:$0.path) } ?? false) { continue }
                            var label = ("",RiskTier.read)
                            if [.button,.menuButton,.checkbox,.radio].contains(kind),
                               try !tree.flag(node,"AXEditable"), try !tree.writable(node) {
                                label = try SnapshotReader.controlName(tree,node)
                                // Safari's password, passkey, AutoFill and Apple Pay words are never numbered or pressed.
                                if safari, SafariWeb.protectedLabel(label.0) { label.1 = .blocked }
                            }
                            entries.append(.init(role:kind,label:label.0,enabled:try ready && tree.flag(node,"AXEnabled"),
                                focused:node == expected.focus,frame:frame,source:.web,path:location,labelRisk:label.1))
                        } else {
                            pending.append((node,location,clip.intersection(frame),try ready && tree.containerEnabled(node),false))
                        }
                    }
                    offset += size
                }
                if try tree.childCount(parent) != count { partial = true }
            }
        } catch is BrowserManual.ReadTimeout { partial = true }
        try Task.checkCancellation()
        guard ContinuousClock.now < deadline, try scope(tree,expected:expected,bounds:window.bounds,dialogs:dialogs) == page,
              ContinuousClock.now < deadline else { return nil }
        if dialogs {
            // Exactly one dialog, a full read, and only the controls inside it (core/PackWebDialog.swift).
            guard let inside = PackWebDialog.pick(entries,visits:visits,partial:partial) else { return nil }
            return ScreenSnapshot(app:app,bundle:bundle,pid:pid,window:window,host:host,
                                  candidates:inside,partial:false,takenAt:start)
        }
        return ScreenSnapshot(app:app,bundle:bundle,pid:pid,window:window,host:host,
                              candidates:entries,partial:partial,takenAt:start)
    }

    /// `dialogs` is true only for a bundled recipe's dialog step (apps/macos/PackRecipeFlow.swift and the executor's
    /// fresh read for that step). Every other reader leaves it off and refuses a dialog exactly as before.
    @MainActor static func read(_ origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                                dialogs:Bool = false) async -> ScreenSnapshot? {
        let end = ContinuousClock.now.advanced(by:.milliseconds(650))
        let safari = SafariWeb.isSafari(origin.bundle)
        if dialogs, safari { return nil }
        let allowSafari = safari && SafariWeb.on
        let app = safari ? "Safari" : "Chrome"
        let bundle = safari ? SafariWeb.bundle : SafariWeb.chromeBundle
        func current() -> Bool {
            !Task.isCancelled && SafariWeb.readsPages(origin.bundle,safari:allowSafari) && onset.pid == origin.pid &&
            onset.focus.area != nil && LearningScreen.allowed(origin) && AXIsProcessTrusted() &&
            !IsSecureEventInputEnabled() && MacWorkspace().active == origin &&
            LearningScreen.resourceApp(origin.pid) != nil && binding.isCurrent(for:origin.pid) &&
            ContinuousClock.now < end
        }
        // Gate, not confirmed: the stamp is issued on the shared gate (`PrivateWindow.stamp`), and `scope` checks
        // `PrivateWindow.mayRead` again on every read. Safari is stamped only when confirmed and is also checked by
        // `safariPage`.
        guard current(), let stamp = onset.pageStamp else { return nil }
        // The window verdict kept on the main actor, taken now and checked again inside the read with a fresh
        // cheap read of the window's own flags and title.
        let kept = WindowPrivacyMemo.entry(pid:origin.pid,window:onset.focus.window)
        let result = await BrowserManual.readPage(pid:origin.pid,chromeOnly:true,safari:allowSafari) { signed -> ScreenSnapshot? in
            var tree = signed
            tree.deadline = end
            tree.timeout = 0.009
            tree.classifyTimeouts = true
            guard try GuideOnset.stamp(tree,focus:onset.focus,kept:kept) == stamp, try onset.matches(tree), try tree.sheetFree(onset.focus.window),
                  !safari || safariPage(tree,onset:onset),
                  let snapshot = try collect(tree,pid:origin.pid,window:binding.window,expected:onset.focus,pageStamp:stamp,deadline:end,
                                             app:app,bundle:bundle,dialogs:dialogs),
                  try tree.sheetFree(onset.focus.window), try onset.matches(tree),
                  !safari || safariPage(tree,onset:onset),
                  try GuideOnset.stamp(tree,focus:onset.focus,kept:kept) == stamp else { return nil }
            return snapshot
        }
        return current() ? result : nil
    }
}

extension SnapshotWeb {
    /// Any snapshot tree as values for `PrivateWindow`, read by paging as the snapshot itself is. A read that throws
    /// marks the whole reading as failed.
    final class PagedReading<T: SnapshotTree>: WebAXReading {
        let tree: T
        private(set) var failed = false
        init(_ tree: T) { self.tree = tree }
        func string(_ node: T.Node, _ key: String) -> String? {
            do { return try tree.text(node,key) } catch { failed = true; return nil }
        }
        func bool(_ node: T.Node, _ key: String) -> Bool? {
            do { return try tree.optionalFlag(node,key) } catch { failed = true; return nil }
        }
        func parent(_ node: T.Node) -> T.Node? {
            do { return try tree.parent(node) } catch { failed = true; return nil }
        }
        func children(_ node: T.Node) -> [T.Node] { someChildren(node,limit:64) }
        func allChildren(_ node: T.Node) -> [T.Node]? {
            do {
                let count = try tree.childCount(node)
                guard count <= 256 else { return nil }
                return try pages(node,count)
            } catch { failed = true; return nil }
        }
        func someChildren(_ node: T.Node, limit: Int) -> [T.Node] {
            do {
                let count = min(try tree.childCount(node),limit)
                return try pages(node,count)
            } catch { failed = true; return [] }
        }
        private func pages(_ node: T.Node, _ count: Int) throws -> [T.Node] {
            var found = [T.Node]()
            var offset = 0
            while offset < count {
                let size = min(32,count-offset)
                let page = try tree.page(node,offset:offset,count:size)
                guard page.count == size else { throw BrowserManual.Failure.rejected }
                found += page
                offset += size
            }
            return found
        }
    }

    /// The live tree as values for `SafariWeb.inspect`. Any read that fails marks the whole inspection as failed.
    final class LiveReading: WebAXReading {
        let tree: BrowserManual.LiveTree
        private(set) var failed = false
        init(_ tree: BrowserManual.LiveTree) { self.tree = tree }
        func string(_ node: AXUIElement, _ key: String) -> String? {
            do { return try tree.text(node,key) } catch { failed = true; return nil }
        }
        func bool(_ node: AXUIElement, _ key: String) -> Bool? {
            do { return try tree.attribute(node,key) as? Bool } catch { failed = true; return nil }
        }
        func parent(_ node: AXUIElement) -> AXUIElement? {
            do { return try tree.parent(node) } catch { failed = true; return nil }
        }
        func children(_ node: AXUIElement) -> [AXUIElement] {
            do {
                let count = try tree.childCount(node)
                guard count <= 64 else { failed = true; return [] }
                var found = [AXUIElement]()
                var offset = 0
                while offset < count {
                    let size = min(32,count-offset)
                    let page = try tree.page(node,offset:offset,count:size)
                    guard page.count == size else { failed = true; return found }
                    found += page
                    offset += size
                }
                return found
            } catch { failed = true; return [] }
        }
        /// Every child for the private-window check, or nil past 256. A long list is incomplete, not a failure.
        func allChildren(_ node: AXUIElement) -> [AXUIElement]? {
            do {
                let found = try tree.childrenCapped(node,limit:256)
                return found.cut ? nil : found.nodes
            } catch { failed = true; return nil }
        }
        func someChildren(_ node: AXUIElement, limit: Int) -> [AXUIElement] {
            do { return try tree.childrenCapped(node,limit:limit).nodes } catch { failed = true; return [] }
        }
    }

    /// The surface of the front Safari window, for a view-only wheel scroll: nil when it could not be read, which the
    /// caller refuses. Reads only what `SafariWeb.inspect` reads. Called only with `proxa.browser.safari` on.
    @MainActor static func safariSurface(pid: pid_t) async -> SafariWeb.Surface? {
        await BrowserManual.readPage(pid: pid, chromeOnly: true, safari: true) { tree -> SafariWeb.Surface? in
            let (window, focus) = try tree.focused()
            let reading = LiveReading(tree)
            let found = SafariWeb.inspect(reading, window: window, focus: focus, language: PrivateWindow.appLanguage)
            return reading.failed ? nil : found.surface
        }
    }

    /// The Safari window is ordinary, nothing of Safari's own is over the page, and the focus is in the same web area.
    static func safariPage(_ tree:BrowserManual.LiveTree,onset:GuideOnset) -> Bool {
        let reading = LiveReading(tree)
        let found = SafariWeb.inspect(reading,window:onset.focus.window,focus:onset.focus.focus,language:PrivateWindow.appLanguage)
        return !reading.failed && found.surface == .page && found.area != nil && found.area == onset.focus.area
    }

    private final class Fixture: SnapshotMenuTree {
        var edges = [0:[1],1:[2,3,4,5],6:[7],7:[8]]
        var roles = [0:"AXWindow",1:"AXWebArea",2:"AXButton",3:"AXTextField",4:"AXStaticText",
                     5:"AXLink",6:"AXApplication",7:"AXMenuBar",8:"AXMenuBarItem"]
        var title:String? = "Example"
        var address = "https://example.org/private?q=secret"
        var foreign:Int?
        var secure = false
        var iframe = false
        var incognito = false
        var changedURL = false
        var busy = false
        var disabled = false
        var focusedNode = 1
        var changedTab = false
        /// Groups reported as ARIA dialogs, for a bundled recipe's dialog step.
        var dialogNodes = Set<Int>()
        /// Nil: judged as an app outside the browser table. A browser bundle runs the shared private-window rule.
        var bundle:String?
        var version:String? = PrivateWindow.chromium["chrome"]?.version
        var locales:Set<String>? = PrivateWindow.chromiumLocales("chrome")
        var reads = 0
        let bounds = CGRect(x:0,y:0,width:800,height:600)
        func focused() -> (window:Int,focus:Int) {
            reads += 1
            return (0,changedTab && reads > 1 ? 9 : focusedNode)
        }
        func menuRoot() -> (app:Int,bar:Int)? { (6,7) }
        func owned(_ node:Int) -> Bool { node != foreign }
        func containerEnabled(_ node:Int) -> Bool { node != 0 || !disabled }
        func parent(_ node:Int) -> Int? { edges.first(where:{ $0.value.contains(node) })?.key }
        func children(_ node:Int,limit:Int) -> [Int] { preconditionFailure("Use paging") }
        /// The capped read the shared private-window rule uses on a browser window: the first children, and whether
        /// there were more. The web readers themselves still page.
        func childrenCapped(_ node:Int,limit:Int) -> (nodes:[Int],cut:Bool) {
            let all = edges[node] ?? []
            return (Array(all.prefix(limit)),all.count > limit)
        }
        func childCount(_ node:Int) -> Int { edges[node]?.count ?? 0 }
        func page(_ node:Int,offset:Int,count:Int) -> [Int] {
            precondition((1...32).contains(count))
            return Array((edges[node] ?? []).dropFirst(offset).prefix(count))
        }
        func frame(_ node:Int) -> CGRect? { node < 2 ? bounds : CGRect(x:30,y:40,width:50,height:22) }
        func writable(_ node:Int) -> Bool { false }
        func flag(_ node:Int,_ key:String) -> Bool { key == "AXEnabled" || key == "AXBusy" && busy || key == "AXIncognito" && incognito }
        func text(_ node:Int,_ key:String) -> String? {
            switch key {
            case "AXRole": return roles[node] ?? "AXStaticText"
            case "AXDOMTag": return iframe && node == 4 ? "iframe" : nil
            case "AXSubrole":
                if dialogNodes.contains(node) { return "AXApplicationDialog" }
                return node == 0 ? "AXStandardWindow" : secure && node == 3 ? "AXSecureTextField" : nil
            case "AXURL" where node == 1: return changedURL && reads > 1 ? "https://example.org/changed" : address
            case "AXTitle" where node == 0: return title
            case "AXTitle" where node == 2: return "Save"
            case "AXDescription" where node == 2: return "Pay $50"
            case "AXHelp" where node == 2: return nil
            case "AXTitle" where node == 8: return "File"
            case "AXTitle" where node == 11: return "Download"
            case "AXTitle" where node >= 10, "AXDescription" where node >= 10, "AXHelp" where node >= 10: return nil
            // The private-window check reads identifiers and the labels of controls, never a value.
            case "AXIdentifier": return nil
            case "AXTitle" where node == 3 || node == 5, "AXDescription" where node == 3 || node == 5: return nil
            default: preconditionFailure("Unexpected content access")
            }
        }
    }

    static func check() {
        func read(_ tree:Fixture,limit:Int = 1024,dialogs:Bool = false) -> ScreenSnapshot? {
            try? collect(tree,pid:42,window:.init(id:8,bounds:tree.bounds),
                expected:.init(window:0,focus:tree.focusedNode,role:tree.roles[tree.focusedNode]!,area:1,selection:nil),
                pageStamp:Fixture().address.hashValue,
                deadline:.now.advanced(by:.milliseconds(650)),limit:limit,dialogs:dialogs)
        }
        // A page with one ARIA dialog (node 10) holding a Download button (node 11).
        func withDialog(_ more:Bool = false) -> Fixture {
            let tree = Fixture()
            tree.edges[1] = [2,3,4,5,10] + (more ? [12] : [])
            tree.edges[10] = [11]
            tree.roles[10] = "AXGroup"
            tree.roles[11] = "AXButton"
            tree.roles[12] = "AXGroup"
            tree.dialogNodes = more ? [10,12] : [10]
            return tree
        }
        // Every ordinary reader refuses a dialog exactly as before.
        precondition(read(withDialog()) == nil)
        // A dialog step's read holds the dialog's controls alone: no page control, no menu bar item.
        let inside = read(withDialog(),dialogs:true)
        precondition(inside?.partial == false && inside?.elements.map(\.label) == ["Download"] && inside?.elements.first?.path == [4,0])
        // Two dialogs, a frame anywhere, or no dialog at all refuse the dialog step.
        precondition(read(withDialog(true),dialogs:true) == nil)
        let framed = withDialog()
        framed.iframe = true
        precondition(read(framed,dialogs:true) == nil)
        precondition(read(Fixture(),dialogs:true) == nil)
        // A covered Chrome window: the page stamp is issued on the shared gate and the page is read. Before, the
        // stamp needed a confirmed window, which Chrome never is, so no Chrome snapshot could be read at all.
        let chrome = Fixture()
        chrome.bundle = SafariWeb.chromeBundle
        let chromeStamp = try? BrowserManual.pageStamp(chrome,window:0,area:1)
        precondition(chromeStamp == Fixture().address.hashValue)
        precondition(read(chrome)?.host == "example.org")
        // Edge and a Safari window that is not confirmed get neither a stamp nor a snapshot.
        for bundle in ["com.microsoft.edgemac",SafariWeb.bundle] {
            let other = Fixture()
            other.bundle = bundle
            let stamp = try? BrowserManual.pageStamp(other,window:0,area:1)
            precondition(stamp == nil && read(other) == nil)
        }
        let base = read(Fixture())
        precondition(base?.host == "example.org" && base?.partial == false && base?.elements.count == 4)
        precondition(base?.elements.first(where: { $0.label == "Save" })?.labelRisk == .blocked)
        precondition(base?.elements.filter({ !$0.label.isEmpty }).map(\.label).sorted() == ["File","Save"])
        let json = try? base?.modelJSON()
        precondition(json?.contains("secret") == false && json?.contains("example.org") == false)
        let field = Fixture()
        field.focusedNode = 3
        precondition(read(field)?.elements.first?.role == .field)
        let paged = Fixture()
        paged.edges[1] = Array(10...50) + [2]
        precondition(read(paged)?.elements.contains(where: { $0.path == [41] && $0.label == "Save" }) == true)
        precondition(read(paged,limit:32)?.partial == true)
        for change: (Fixture) -> Void in [
            { $0.busy = true }, { $0.disabled = true }, { $0.address = "https://example.org/other" },
            { $0.iframe = true }, { $0.secure = true }, { $0.incognito = true },
            { $0.changedTab = true }, { $0.changedURL = true }, { $0.title = nil },
            { $0.title = "Incognito" }, { $0.title = " " }, { $0.roles[4] = "AXWebArea" },
            { $0.foreign = 2 }, { $0.foreign = 1 }, { $0.edges[1] = [1] },
            { $0.address = "http://example.org" }, { $0.address = "https://user@example.org" }
        ] {
            // Judged as Chrome, the browser these readers serve: a live tree always names its owner, and the private
            // signals (the window title, the Incognito flag) are browser rules.
            let tree = Fixture()
            tree.bundle = SafariWeb.chromeBundle
            change(tree)
            precondition(read(tree) == nil)
        }
    }
}
