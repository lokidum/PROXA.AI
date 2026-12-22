import ApplicationServices
import Foundation

@main struct BrowserManualCheck {
    private final class Fixture: BrowserManual.PointerTree {
        /// Nil by default: judged like a native app, by the window's own private flags only, so the content
        /// isolation checks below see exactly the reads they did before. A browser bundle runs the shared
        /// private-window rule (core/PrivateWindow.swift) on everything outside the page.
        var bundle: String?
        /// The Chrome version the generated strings came from, shipping exactly the table's locales, so a Chrome
        /// fixture is covered by the locale and version rule unless a check changes these.
        var version: String? = PrivateWindow.chromium["chrome"]?.version
        var locales: Set<String>? = PrivateWindow.chromiumLocales("chrome")
        /// What the owner's Info.plist says about web links. Nil by default, like any fake.
        var urlHandler: PrivateWindow.URLHandler?
        /// Every text attribute read, with its node, so tests can prove which keys were never read.
        var keyReads = [(Int,String)]()
        var selections = [Int:NSRange]()
        var selectionReads = [Int]()
        var changedAfterRange: Int?
        func selectionRange(_ node:Int) -> NSRange? {
            selectionReads.append(node)
            if let changedAfterRange { active = changedAfterRange }
            return selections[node]
        }
        var modalNodes = Set<Int>()
        var frameless = Set<Int>()
        var bars = [Int:Int]()
        var windows = [Int:Int]()
        var positions = [Int:Double]()
        var orientations = [Int:String]()
        var help = [Int:String]()
        var positionReads = [Int]()
        var contentReads = [Int]()
        var afterAreaTitle: ((Fixture) -> Void)?
        var areaTitleReads = 0
        func related(_ node:Int,_ key:String) -> Int? {
            switch key {
            case "AXWindow","AXFocusedWindow": windows[node]
            case "AXVerticalScrollBar": bars[node]
            default: nil
            }
        }
        func position(_ bar:Int) -> Double? {
            positionReads.append(bar)
            return positions[bar]
        }
        func sheetFree(_ window:Int) -> Bool { !dialog }
        var foreign = Set<Int>()
        var disabled = Set<Int>()
        func owned(_ node: Int) -> Bool { !foreign.contains(node) }
        func containerEnabled(_ node: Int) -> Bool { !disabled.contains(node) }
        var parents = [Int:Int]()
        var main: Int?
        var roles = [0:"AXWindow", 1:"AXToolbar", 2:"AXWebArea", 3:"AXGroup", 4:"AXStaticText", 5:"AXTextField",
                     6:"AXGroup", 7:"AXWebArea", 8:"AXStaticText", 9:"AXStaticText", 10:"AXStaticText",
                     11:"AXStaticText", 12:"AXStaticText", 13:"AXStaticText", 14:"AXGroup", 15:"AXStaticText"]
        var links = [0:[1,2], 1:[8], 2:[3,5,6,7,9,10,11,12,13,14,15], 3:[4], 5:[8], 6:[8], 7:[8], 14:[8]]
        var active = 2
        var title = "Practice"
        var url = "https://Guide.Example/tutorial?key=secret#fragment"
        var secondURL: String?
        var reads = 0
        var privateMode = false
        var changedWindow = false
        var secondFocus: Int?
        var values = [Int]()
        var titles = [Int:String]()
        var addresses = [Int:String]()
        var frames = [Int:CGRect]()
        var enabled = Set<Int>()
        var popup = Set<Int>()
        var selectors = [Int:String]()
        var subroles = [Int:String]()
        var descriptions = [Int:String]()
        var identifiers = [Int:String]()
        var writableFields = Set<Int>()
        var hidden = Set<Int>()
        var enumerated = [Int]()
        var tags = [Int:String]()
        var busy = false
        var dialog = false

        func focused() -> (window: Int, focus: Int) {
            reads += 1
            return (changedWindow && reads > 1 ? 99 : 0, reads > 1 ? secondFocus ?? active : active)
        }
        func text(_ node: Int, _ key: String) -> String? {
            keyReads.append((node,key))
            if ["AXValue","AXTitle","AXDescription","AXHelp","AXURL"].contains(key) { contentReads.append(node) }
            if key == "AXTitle", roles[node] == "AXWebArea" {
                areaTitleReads += 1
                let value = titles[node]
                afterAreaTitle?(self)
                return value
            }
            return switch key {
            case "AXOrientation": orientations[node]
            case "AXHelp": help[node]
            case "AXRole": roles[node]
            case "AXTitle": node == 0 ? title : titles[node]
            case "AXDescription": descriptions[node]
            case "AXIdentifier": identifiers[node]
            case "AXSubrole": subroles[node] ?? (node == main ? "AXLandmarkMain" : node == 0 ? "AXStandardWindow" : node == 11 ? "AXSecureTextField" : nil)
            case "AXDOMTag": tags[node] ?? (node == 14 ? "form" : node == 3 && dialog ? "DIALOG" : nil)
            case "AXURL": node == 2 ? (reads > 1 ? secondURL ?? url : url) : addresses[node]
            case "AXValue": selectors[node] ?? value(node)
            default: nil
            }
        }
        func value(_ node: Int) -> String {
            values.append(node)
            return node == 4 ? "Open the piano roll." : node == 9 ? "Adjust the notes." : "private"
        }
        func flag(_ node: Int, _ key: String) -> Bool {
            (key == "AXModal" && modalNodes.contains(node)) || (key == "AXHasPopup" && popup.contains(node)) || (key == "AXFocused" && active == node) || (key == "AXEnabled" && enabled.contains(node)) || (key == "AXBusy" && busy) || (key == "AXEditable" && node == 6) || (key == "AXHidden" && (node == 12 || hidden.contains(node))) ||
                (key == "AXPrivateBrowsing" && privateMode)
        }
        func parent(_ node: Int) -> Int? { parents[node] ?? (node == 4 ? 3 : 2) }
        func children(_ node: Int, limit: Int) throws -> [Int] {
            enumerated.append(node)
            let result = links[node] ?? []
            guard result.count <= limit else { throw BrowserManual.Failure.rejected }
            return result
        }
        func frame(_ node: Int) -> CGRect? { frameless.contains(node) ? nil : frames[node] ?? CGRect(x: node == 10 ? 500 : node == 15 ? 354 : 5, y: 5, width: 350, height: 250) }
        func writable(_ node: Int) -> Bool { node == 13 || writableFields.contains(node) }
    }

    private static func checkGuideFocus() throws {
        func sample(_ tree:Fixture,chrome:Bool = false) throws -> BrowserManual.GuideFocus<Int>? {
            defer {
                if tree.bundle == nil {
                    precondition(tree.contentReads.isEmpty && tree.enumerated.isEmpty && tree.values.isEmpty)
                } else {
                    // A browser window is read for the private-window check only: titles, descriptions and
                    // identifiers of controls, never a value, an address or help text.
                    precondition(tree.values.isEmpty && !tree.keyReads.contains { ["AXValue","AXURL","AXHelp"].contains($0.1) })
                }
            }
            return try BrowserManual.guideFocus(tree,chrome:chrome)
        }
        func native() -> Fixture {
            let t = Fixture()
            t.active = 5
            t.windows[5] = 0
            t.parents[5] = 0
            t.selections[5] = NSRange(location:3,length:4)
            return t
        }
        let tree = native()
        let first = try sample(tree)
        let same = try sample(tree)
        precondition(first != nil && first == same && first?.selection == tree.selections[5])
        tree.selections[5] = NSRange(location:4,length:4)
        let moved = try sample(tree)
        precondition(moved != nil && moved != first)
        for mutate:(Fixture)->Void in [
            { $0.privateMode = true }, { $0.changedWindow = true }, { $0.secondFocus = 9 },
            { $0.subroles[5] = "AXSecureTextField" }, { $0.roles[5] = "AXSecureTextArea" },
            { $0.foreign.insert(5) }, { $0.parents[5] = 2 }, { $0.tags[5] = "input" },
            { $0.windows[5] = 9 }, { $0.dialog = true }
        ] {
            let rejected = native()
            mutate(rejected)
            let evidence = try sample(rejected)
            precondition(evidence == nil && rejected.selectionReads.isEmpty)
        }
        let interrupted = native()
        interrupted.changedAfterRange = 8
        let invalid = try sample(interrupted)
        precondition(invalid == nil && interrupted.selectionReads == [5])
        let browser = Fixture()
        browser.active = 4
        let page = try sample(browser,chrome:true)
        browser.parents[3] = 7
        let replacement = try sample(browser,chrome:true)
        precondition(page?.area == 2 && replacement?.area == 7 && page != replacement)
        browser.active = 5
        let webText = try sample(browser,chrome:true)
        precondition(webText?.area == 2 && browser.selectionReads.isEmpty)
        print("Guide onset, same-window tab and selection changes, secure fields and content isolation passed")
    }

    /// The web readers' page stamp (`BrowserManual.pageStamp`, behind `GuideOnset.stamp`). A regression in the private
    /// windows round made it confirmed-only, so Chrome, which is never confirmed, had no stamp and no web snapshot
    /// could be read at all. A covered Chrome window now gets a stamp that matches the page the readers then take.
    private static func checkPageStamp() throws {
        func stamped(_ mutate: (Fixture) -> Void) throws -> (stamp: Int?, tree: Fixture) {
            let tree = Fixture()
            tree.bundle = "com.google.Chrome"
            mutate(tree)
            return (try BrowserManual.pageStamp(tree, window: 0, area: 2), tree)
        }
        let chrome = try stamped { _ in }
        precondition(chrome.stamp != nil, "a covered Chrome window gets its page stamp")
        // The same page the snapshot readers then take: SnapshotWeb.collect compares exactly this hash.
        let page = try BrowserManual.snapshot(chrome.tree)
        precondition(page.address.hashValue == chrome.stamp, "the stamp matches the page the readers take")
        precondition(BrowserManual.mayRead(chrome.tree, window: 0), "the readers' own gate passes too")
        let brave = try stamped {
            $0.bundle = "com.brave.Browser"
            $0.version = PrivateWindow.chromium["brave"]?.version
            $0.locales = PrivateWindow.chromiumLocales("brave")
        }
        precondition(brave.stamp != nil, "a covered Brave window gets its page stamp")
        let refused: [(String, (Fixture) -> Void)] = [
            ("a private flag", { $0.privateMode = true }),
            ("an English private title", { $0.title = "Example - Google Chrome (Incognito)" }),
            ("a German private title", { $0.title = "Beispiel (anonym)" }),
            ("a Czech private label", { $0.roles[1] = "AXToolbar"; $0.links[1] = [30]; $0.roles[30] = "AXButton"; $0.descriptions[30] = "Anonymní režim" }),
            ("a Polish Guest label", { $0.roles[1] = "AXToolbar"; $0.links[1] = [30]; $0.roles[30] = "AXButton"; $0.descriptions[30] = "Gość" }),
            ("a locale the table lacks", { $0.locales = ["en", "ga"] }),
            ("unreadable locales", { $0.locales = nil }),
            ("no version", { $0.version = nil }),
            ("a version past the margin", { $0.version = "999.0.0.0" }),
            ("an incomplete read", { $0.links[1] = Array(repeating: 8, count: 300) }),
            ("Edge", { $0.bundle = "com.microsoft.edgemac" }),
            ("Safari, not confirmed", { $0.bundle = "com.apple.Safari" }),
            ("Firefox", { $0.bundle = "org.mozilla.firefox" }),
            ("an unknown browser", { $0.bundle = "com.example.newbrowser"; $0.urlHandler = .declaresWeb }),
            ("an app outside the table", { $0.bundle = "com.tinyspeck.slackmacgap"; $0.urlHandler = .notWeb }),
            ("no bundle", { $0.bundle = nil }),
        ]
        for (name, mutate) in refused {
            let found = try stamped(mutate)
            precondition(found.stamp == nil, "no page stamp: " + name)
            precondition(!found.tree.keyReads.contains { $0.1 == "AXURL" }, "no address read before the rule passes: " + name)
        }
        print("Offline page stamp checks passed: Chrome and Brave on the shared gate, private, uncovered, incomplete, Edge, Safari unknown and unknown browsers refused")
    }

    private static func checkPointerEvidence() throws {
        let point = CGPoint(x:60,y:80)
        func example() -> Fixture {
            let tree = Fixture()
            tree.active = 5
            tree.windows = [5:0,8:0,9:0,4:0]
            tree.parents[5] = 0
            tree.frames[0] = CGRect(x:-500,y:0,width:1000,height:800)
            tree.frames[8] = CGRect(x:40,y:70,width:90,height:24)
            tree.frames[9] = tree.frames[8]
            tree.roles[8] = "AXButton"
            tree.roles[9] = "AXButton"
            tree.selections[5] = NSRange(location:10,length:2)
            return tree
        }
        func proof(_ tree:Fixture, hit:Int = 8, at position:CGPoint? = nil) throws -> BrowserManual.PointerEvidence<Int>? {
            defer { precondition(tree.contentReads.isEmpty && tree.enumerated.isEmpty && tree.values.isEmpty) }
            return try BrowserManual.pointerEvidence(tree,hit:hit,point:position ?? point)
        }
        let tree = example()
        let saved = try proof(tree)
        precondition(saved?.focus == 5 && saved?.hit == 8 && saved?.selection == tree.selections[5] && tree.selectionReads == [5])
        let repeated = try proof(example())
        let replaced = try proof(example(),hit:9)
        let moved = try proof(example(),at:CGPoint(x:61,y:80))
        precondition(saved == repeated && replaced != nil && replaced != saved && moved != nil && moved != saved)
        for mutate:(Fixture) -> Void in [
            { $0.frames[0] = $0.frames[0]?.offsetBy(dx:1,dy:0) },
            { $0.frames[8] = $0.frames[8]?.offsetBy(dx:1,dy:0) },
            { $0.frames[5] = CGRect(x:6,y:5,width:350,height:250) },
            { $0.roles[8] = "AXImage" }, { $0.roles[5] = "AXTextArea" },
            { $0.subroles[8] = "AXCloseButton" }, { $0.active = 4 },
            { $0.selections[5] = NSRange(location:11,length:0) }
        ] {
            let changed = example()
            mutate(changed)
            let comparison = try proof(changed)
            precondition(comparison != nil && comparison != saved)
        }
        for mutate:(Fixture) -> Void in [
            { $0.foreign.insert(0) }, { $0.foreign.insert(8) }, { $0.foreign.insert(5) },
            { $0.parents[5] = 2 }, { $0.parents[5] = 5 },
            { $0.windows[5] = 1 }, { $0.windows[8] = 1 }, { $0.windows[8] = nil },
            { $0.hidden.insert(0) }, { $0.hidden.insert(5) }, { $0.hidden.insert(8) },
            { $0.modalNodes.insert(0) }, { $0.modalNodes.insert(5) }, { $0.modalNodes.insert(8) },
            { $0.subroles[5] = "AXSecureTextField" }, { $0.subroles[8] = "AXSecureTextArea" },
            { $0.subroles[5] = "AXSecureTextArea" }, { $0.subroles[8] = "AXSecureTextField" },
            { $0.frameless.insert(0) }, { $0.frameless.insert(8) }, { $0.frameless.insert(5) },
            { $0.roles[8] = "AXSheet" }, { $0.roles[5] = "AXSecureTextField" }, { $0.roles[8] = "AXMenu" },
            { $0.dialog = true }, { $0.privateMode = true }, { $0.busy = true }, { $0.disabled.insert(8) },
            { $0.frames[0] = .null }, { $0.frames[8] = .infinite }, { $0.frames[5] = .zero },
            { $0.frames[8] = CGRect(x:-100,y:0,width:20,height:20) },
            { $0.frames[5] = CGRect(x:600,y:0,width:20,height:20) },
            { $0.changedWindow = true }, { $0.secondFocus = 4 }
        ] {
            let unsafe = example()
            mutate(unsafe)
            let rejected = try proof(unsafe)
            precondition(rejected == nil && unsafe.selectionReads.isEmpty)
        }
        for range in [nil,NSRange(location:NSNotFound,length:0),NSRange(location:-1,length:4),
                      NSRange(location:1,length:-1),NSRange(location:2,length:Int.max)] {
            let invalid = example()
            invalid.selections[5] = range
            let rejected = try proof(invalid)
            precondition(rejected == nil && invalid.selectionReads == [5])
        }
        for role in ["AXApplication","AXGroup"] {
            let frameless = example()
            frameless.roles[5] = role
            frameless.frameless.insert(5)
            let result = try proof(frameless)
            precondition(result != nil && result?.focusFrame == nil && frameless.selectionReads.isEmpty)
        }
        let changed = example()
        changed.changedAfterRange = 4
        let rejected = try proof(changed)
        precondition(rejected == nil)
        let web = example()
        web.tags[5] = "input"
        let webResult = try proof(web)
        precondition(webResult == nil && web.selectionReads.isEmpty)
        precondition(saved!.sameFocus(as:replaced!))
        let edited = example()
        edited.selections[5] = NSRange(location:14,length:0)
        let shiftedSelection = try proof(edited)!
        precondition(!saved!.sameFocus(as:shiftedSelection))
        let quiet = example()
        quiet.active = 4
        let nonText = try proof(quiet,hit:5)
        precondition(nonText != nil && quiet.selectionReads.isEmpty)
        print("Pointer identity, focus, geometry, selection metadata and privacy checks passed")
    }

    private static func checkResultFocus() throws {
        func example() -> Fixture {
            let tree = Fixture()
            tree.active = 4
            tree.parents = [4:3,3:2,2:20,20:0]
            tree.roles[20] = "AXScrollArea"
            return tree
        }
        for focus in [2,3,4] {
            let tree = example()
            tree.active = focus
            let area = try BrowserManual.nearestArea(tree,from:focus)
            precondition(area == 2)
            let proof = try BrowserManual.resultFocus(tree)
            precondition(proof == .init(window:0,focus:focus,area:2))
            precondition(tree.contentReads.isEmpty && tree.enumerated.isEmpty)
        }
        for mutate: (Fixture) -> Void in [
            { $0.foreign.insert(3) }, { $0.foreign.insert(0) }, { $0.foreign.insert(2) },
            { $0.hidden.insert(3) }, { $0.hidden.insert(2) }, { $0.hidden.insert(20) },
            { $0.disabled.insert(3) }, { $0.busy = true }, { $0.privateMode = true },
            { $0.active = 11 }, { $0.active = 5 }, { $0.active = 6 }, { $0.active = 1 },
            { $0.tags[3] = "iframe" }, { $0.roles[3] = "AXWebArea" }, { $0.roles[3] = "AXRow" },
            { $0.writableFields.insert(3) }, { $0.subroles[3] = "AXSecureTextField" },
            { $0.roles[20] = "AXSheet" }, { $0.dialog = true; $0.active = 2 },
            { $0.changedWindow = true }, { $0.secondFocus = 2 }, { $0.parents[3] = 3 },
            { $0.parents[2] = 21; for n in 21...43 { $0.roles[n] = "AXGroup"; $0.parents[n] = n+1 }; $0.parents[43] = 0 }
        ] {
            let tree = example()
            mutate(tree)
            let proof = try BrowserManual.resultFocus(tree)
            precondition(proof == nil && tree.contentReads.isEmpty && tree.enumerated.isEmpty)
        }
        let reused = example()
        let before = try BrowserManual.nearestArea(reused,from:4)
        reused.parents[3] = 90
        reused.roles[90] = "AXWebArea"
        let after = try BrowserManual.nearestArea(reused,from:4)
        precondition(before == 2 && after == 90 && reused.contentReads.isEmpty)
        print("Browser result focus identity, ancestry, content isolation and stale page checks passed")
    }

    private static func checkButtonBinding() throws {
        func example() -> Fixture {
            let tree = Fixture()
            tree.active = 5
            tree.parents = [1:0,3:1,5:0,8:3,9:3]
            tree.windows = [5:0,8:0,9:0]
            for node in [8,9] {
                tree.roles[node] = "AXButton"
                tree.titles[node] = "Search…"
                tree.frames[node] = CGRect(x:40,y:20,width:70,height:30)
                tree.enabled.insert(node)
            }
            return tree
        }
        func read(_ tree:Fixture, _ node:Int = 8) throws -> BrowserManual.ButtonBinding<Int>? {
            defer {
                precondition(tree.values.isEmpty && tree.positionReads.isEmpty && tree.enumerated.isEmpty)
                precondition(tree.contentReads.allSatisfy { $0 == node })
            }
            return try BrowserManual.bindButton(tree,node:node,name:"search")
        }
        let tree = example()
        guard let original = try read(tree) else { preconditionFailure("Missing native search button") }
        let repeatRead = try read(tree)
        let replacement = try read(example(),9)
        precondition(repeatRead == original && replacement != nil && replacement != original)
        // A valid button can still be a different target after a focus or layout change.
        for mutate: (Fixture) -> Void in [
            { $0.titles[8] = "Search" }, { $0.help[8] = "New action" },
            { $0.descriptions[8] = "Search" },
            { $0.active = 3 }, { $0.parents[8] = 1 }, { $0.roles[8] = "AXMenuButton" },
            { $0.frames[8] = CGRect(x:41,y:20,width:70,height:30) },
            { $0.frames[0] = CGRect(x:5,y:5,width:351,height:250) }
        ] {
            let changed = example()
            mutate(changed)
            let rebound = try read(changed)
            precondition(rebound != original)
        }
        for mutate: (Fixture) -> Void in [
            { $0.titles[8] = "Send" }, { $0.titles[8] = nil }, { $0.descriptions[8] = "Delete" },
            { $0.changedWindow = true }, { $0.windows[8] = 99 }, { $0.dialog = true },
            { $0.foreign.insert(8) }, { $0.foreign.insert(3) }, { $0.foreign.insert(5) },
            { $0.active = 11 }, { $0.subroles[5] = "AXSecureTextArea" }, { $0.subroles[8] = "AXSecureTextField" },
            { $0.parents[3] = 8 }, { $0.hidden.insert(8) }, { $0.hidden.insert(1) },
            { $0.enabled.remove(8) }, { $0.disabled.insert(3) }, { $0.busy = true },
            { $0.frames[8] = .zero }, { $0.frames[8] = CGRect(x:330,y:20,width:70,height:30) },
            { $0.tags[8] = "button" }, { $0.tags[8] = "div" }, { $0.tags[3] = "span" },
            { $0.parents[8] = 2; $0.parents[2] = 0 }
        ] {
            let invalid = example()
            mutate(invalid)
            let result = try read(invalid)
            precondition(result == nil)
        }
        print("Highlighted button identity, focus, bounds, ancestry and content isolation passed")
    }

    private static func checkActionObservation() throws {
        func example() -> Fixture {
            let tree = Fixture()
            tree.parents = [1:0,3:1,8:3,9:3,4:20,20:21,21:0,22:20,23:21,24:20]
            tree.windows = [8:0,9:0,20:0,21:0,22:0,23:0,24:0]
            tree.roles[20] = "AXScrollArea"
            tree.roles[21] = "AXScrollArea"
            tree.bars = [20:22,21:23]
            for bar in [22,23,24] {
                tree.roles[bar] = "AXScrollBar"
                tree.orientations[bar] = "AXVerticalOrientation"
            }
            tree.positions = [22:0.1,23:0.9,24:0.4]
            for button in [8,9] {
                tree.roles[button] = "AXButton"
                tree.titles[button] = "Show Sidebar"
                tree.enabled.insert(button)
            }
            return tree
        }
        typealias Anchor = BrowserManual.Anchor<Int>
        func read(_ tree:Fixture, _ hit:Int = 4, expected:Anchor? = nil) throws -> (Anchor,ActionEvidence.Sample)? {
            let scrolling = hit == 4
            defer {
                precondition(tree.enumerated.isEmpty && tree.values.isEmpty)
                precondition(tree.contentReads.allSatisfy { !scrolling && [8,9].contains($0) })
                precondition(tree.positionReads.allSatisfy { scrolling && $0 == 22 })
            }
            return try BrowserManual.observation(tree,window:0,hit:hit,point:CGPoint(x:40,y:30),
                                                scrolling:scrolling,expected:expected)
        }
        let scroll = example()
        guard let (area,first) = try read(scroll) else { preconditionFailure("Missing inner scroll area") }
        precondition(area.control == 20 && area.bar == 22 && first == .scroll(0.1))
        scroll.positions[22] = 0.35
        let moved = try read(scroll,expected:area)
        precondition(moved?.1 == .scroll(0.35))
        for mutate: (Fixture) -> Void in [
            { $0.roles[22] = "AXTextField" }, { $0.orientations[22] = "AXHorizontalOrientation" },
            { $0.bars[20] = nil }, { $0.parents[22] = 21 }, { $0.windows[22] = 99 },
            { $0.windows[20] = 99 }, { $0.foreign.insert(22) }, { $0.foreign.insert(20) },
            { $0.foreign.insert(4) }, { $0.active = 11 }, { $0.subroles[2] = "AXSecureTextArea" },
            { $0.dialog = true }, { $0.hidden.insert(22) }, { $0.hidden.insert(20) },
            { $0.busy = true }, { $0.parents[4] = 4 }, { $0.frames[20] = .zero }
        ] {
            let tree = example()
            mutate(tree)
            let result = try read(tree)
            precondition(result == nil && tree.positionReads.isEmpty)
        }
        for mutate: (Fixture) -> Void in [
            { $0.bars[20] = 24 }, { $0.parents[4] = 21 }, { $0.active = 3 },
            { $0.frames[20] = CGRect(x:6,y:5,width:350,height:250) },
            { $0.changedWindow = true }, { $0.positions[22] = .nan }, { $0.positions[22] = 1.1 }
        ] {
            let tree = example()
            mutate(tree)
            let result = try read(tree,expected:area)
            precondition(result == nil)
        }
        let sidebar = example()
        guard let (button,before) = try read(sidebar,8) else { preconditionFailure("Missing sidebar button") }
        precondition(before == .sidebar(showing:false) && button.control == 8)
        sidebar.titles[8] = "Hide Sidebar"
        let after = try read(sidebar,8,expected:button)
        precondition(after?.1 == .sidebar(showing:true))
        let replacement = try read(sidebar,9,expected:button)
        precondition(replacement == nil)
        for mutate: (Fixture) -> Void in [
            { $0.descriptions[8] = "Hide Sidebar" }, { $0.help[8] = "Show menu" },
            { $0.roles[8] = "AXTextField" }, { $0.parents[8] = 2 }, { $0.foreign.insert(3) },
            { $0.enabled.remove(8) }, { $0.hidden.insert(3) }, { $0.changedWindow = true }
        ] {
            let tree = example()
            mutate(tree)
            let result = try read(tree,8,expected:button)
            precondition(result == nil)
        }
        print("Scroll and sidebar observation identity, secure focus and content isolation passed")
    }

    private static func checkSpokenToolbar() throws {
        func example() -> Fixture {
            let tree = Fixture()
            tree.parents = [1:0, 2:0, 3:1, 5:1, 8:3, 9:3, 20:8]
            tree.links = [0:[1,2], 1:[3,5], 3:[8], 8:[20], 2:[9], 5:[9]]
            tree.roles[8] = "AXButton"
            tree.roles[9] = "AXButton"
            tree.roles[20] = "AXImage"
            tree.enabled = [8,9]
            tree.descriptions[8] = "Colour Balance…"
            tree.titles[9] = "Colour balance"
            tree.frames[8] = CGRect(x:30, y:12, width:70, height:24)
            return tree
        }
        for role in ["AXButton", "AXMenuButton", "AXRadioButton"] {
            let tree = example()
            tree.roles[8] = role
            let found = try BrowserManual.toolbarMatch(tree, requested:"colour balance")
            precondition(found?.node == 8 && found?.path == [0,1,3] && found?.role == role)
            precondition(tree.values.isEmpty && !tree.enumerated.contains(2) && !tree.enumerated.contains(5))
            tree.frames[8]?.origin.x += 1
            let moved = try BrowserManual.toolbarMatch(tree, requested:"Colour balance")
            precondition(moved != nil && found != moved)
            tree.links[3] = [9]
            tree.frames[9] = tree.frames[8]
            let replaced = try BrowserManual.toolbarMatch(tree, requested:"Colour balance")
            precondition(replaced != nil && moved != replaced)
        }
        for mutate: (Fixture) -> Void in [
            { $0.descriptions[8] = "Colour balance tools" }, { $0.titles[8] = "Other" },
            { $0.links[3] = [8,9] }, { $0.enabled.remove(8) }, { $0.disabled.insert(3) },
            { $0.hidden.insert(1) }, { $0.hidden.insert(8) }, { $0.active = 11 },
            { $0.writableFields.insert(8) }, { $0.writableFields.insert(3) },
            { $0.roles[3] = "AXTabGroup" }, { $0.subroles[8] = "AXTabButton" },
            { $0.roles[3] = "AXDocument" }, { $0.roles[3] = "AXWebArea" },
            { $0.roles[3] = "AXButton" }, { $0.roles[20] = "AXButton" },
            { $0.roles[2] = "AXSheet" }, { $0.subroles[0] = "AXDialog" },
            { $0.busy = true }, { $0.changedWindow = true }, { $0.privateMode = true },
            { $0.foreign.insert(8) }, { $0.foreign.insert(3) }, { $0.parents[8] = 1 },
            { $0.frames[8] = .zero }, { $0.frames[3] = CGRect(x:8,y:10,width:30,height:20) },
            { $0.links[3] = Array(repeating:8,count:129) }
        ] {
            let tree = example()
            mutate(tree)
            let rejected = try? BrowserManual.toolbarMatch(tree, requested:"Colour balance")
            precondition(rejected == nil && tree.values.isEmpty)
        }
        print("Spoken toolbar labels, identity, bounds and content isolation checks passed")
    }

    private static func checkSearchWrapper() {
        let field = CGRect(x:40,y:20,width:150,height:24)
        let window = CGRect(x:0,y:0,width:300,height:200)
        let panel = CGRect(x:0,y:field.maxY+3,width:262,height:179)
        precondition(BrowserManual.searchPopover(panel,anchor:field,role:"AXPopover",actual:panel))
        for role in ["AXWindow","AXSheet","AXGroup","AXMenu"] {
            precondition(!BrowserManual.searchPopover(panel,anchor:field,role:role,actual:panel))
        }
        precondition(!BrowserManual.searchPopover(panel,anchor:field,role:"AXPopover",actual:nil))
        precondition(!BrowserManual.searchPopover(panel,anchor:field,role:"AXPopover",actual:panel.offsetBy(dx:1,dy:0)))
        for invalid in [panel.offsetBy(dx:150,dy:0),panel.offsetBy(dx:0,dy:-4),panel.offsetBy(dx:0,dy:14),
                        panel.insetBy(dx:-200,dy:0),CGRect.zero] {
            precondition(!BrowserManual.searchPopoverBounds(invalid,anchor:field))
        }
        let padded = field.insetBy(dx:-4,dy:-8)
        func accepts(parent:Int? = 3, children:[Int] = [5], frame:CGRect? = nil,
                     focus:Int = 0, notes:Bool = true, kind:BrowserManual.SearchTargetKind = .field,
                     bounds:CGRect? = nil) -> Bool {
            let target = BrowserManual.SearchTarget(node:5,window:0,frame:field,
                                                    windowFrame:bounds ?? window,kind:kind)
            return BrowserManual.searchWrapper(target,hit:3,parent:parent,children:children,
                                               frame:frame ?? padded,focus:focus,notesSearch:notes)
        }
        precondition(accepts() && accepts(frame:field.insetBy(dx:-8,dy:-12)))
        precondition(!accepts(children:[5,8]) && !accepts(children:[]) && !accepts(children:[8]))
        precondition(!accepts(parent:8) && !accepts(parent:nil))
        precondition(!accepts(frame:field.insetBy(dx:-9,dy:-8)))
        precondition(!accepts(frame:field.insetBy(dx:-4,dy:-13)))
        precondition(!accepts(frame:padded.offsetBy(dx:5,dy:0)))
        precondition(!accepts(notes:false) && !accepts(focus:5) && !accepts(kind:.reveal))
        precondition(!accepts(bounds:field))
    }

    private static func checkSearchPanelRead() {
        typealias Read = BrowserManual.SearchPanelRead<Int>
        let samples: [Read.Sample] = [.matched, .timeout, .mismatch]
        let fronts: [Int?] = [10, 11, nil]
        // A missing or replaced panel invalidates even a successful AX reply.
        // A late reply cannot revive an accepted or rejected observation.
        for first in samples {
            for front in fronts {
                for second in samples {
                    for nextFront in fronts {
                        var read = Read(panel:10)
                        let initial: Read.Decision
                        switch first {
                        case _ where front != 10: initial = .reject
                        case .matched: initial = .accept
                        case .timeout: initial = .retry
                        case .mismatch: initial = .reject
                        }
                        precondition(read.observe(first,front:front) == initial)
                        let next: Read.Decision
                        if initial == .retry, nextFront == 10, case .matched = second {
                            next = .accept
                        } else {
                            next = .reject
                        }
                        precondition(read.observe(second,front:nextFront) == next)
                        precondition(read.observe(.matched,front:10) == .reject)
                    }
                }
            }
        }
    }

    private static func checkSearchReadback() {
        var panels = BrowserManual.SearchPanelBinding<Int>()
        precondition(panels.observe(nil) && panels.observe(10) && panels.observe(10))
        precondition(!panels.observe(11) && panels.previous == 10)
        precondition(panels.observe(nil) && panels.observe(nil))
        precondition(!panels.observe(10) && !panels.observe(11))
        typealias Readback = BrowserManual.SearchReadback
        let samples: [Readback.Sample] = [.matched, .mismatch, .timeout]
        // Three observations exhaust the longest budget. A fourth checks
        // that every possible late callback is rejected after termination.
        var sequences: [[Readback.Sample]] = [[]]
        for _ in 0..<4 {
            sequences = sequences.flatMap { prefix in samples.map { prefix + [$0] } }
        }
        for notes in [false, true] {
            for sequence in sequences {
                var reader = Readback(notes:notes)
                var closed = false
                for (index, sample) in sequence.enumerated() {
                    let expected: Readback.Decision
                    switch sample {
                    case _ where closed: expected = .reject
                    case .matched: expected = .verified
                    case .mismatch: expected = .reject
                    case .timeout: expected = notes && index < 2 ? .retry : .reject
                    }
                    let actual = reader.observe(sample)
                    precondition(actual == expected, "Unexpected search readback at observation \(index) for \(sequence)")
                    closed = expected != .retry
                }
            }
        }
    }

    private static func checkLocalSearch() throws {
        checkSearchPanelRead()
        checkSearchReadback()
        checkSearchWrapper()
        // Notes can expose its main window before it assigns keyboard focus.
        // Only explicit absence may stand in for the missing control.
        let errors: [AXError] = [.noValue, .success, .cannotComplete, .attributeUnsupported,
                                 .invalidUIElement, .apiDisabled, .failure]
        for error in errors {
            for notesSearch in [true, false] {
                for isMain in [true, false] {
                    for mainWindow in [42, 43, nil] as [Int?] {
                        let allowed = BrowserManual.allowsWindowFocus(notesSearch:notesSearch, error:error,
                            window:42, mainWindow:mainWindow, isMain:isMain)
                        let expected = notesSearch && error == .noValue && isMain && mainWindow == 42
                        precondition(allowed == expected, "Unexpected search window fallback")
                    }
                }
            }
        }
        func example() -> Fixture {
            let tree = Fixture()
            tree.active = 30
            tree.links = [0:[1,20,30],1:[3],3:[5,8],20:[21],30:[31]]
            tree.parents = [1:0,3:1,5:3,8:3,20:0,21:20,30:0,31:30]
            tree.roles[8] = "AXButton"
            tree.roles[20] = "AXGroup"
            tree.roles[21] = "AXStaticText"
            tree.roles[30] = "AXTextArea"
            tree.roles[31] = "AXStaticText"
            tree.subroles[5] = "AXSearchField"
            tree.descriptions[8] = "Search"
            tree.descriptions[20] = "Search Results"
            tree.identifiers[21] = "NoSearchResults"
            tree.selectors[21] = "No Results"
            tree.selectors[31] = "No Results"
            tree.writableFields = [5,30]
            tree.enabled = [5,8]
            return tree
        }
        let tree = example()
        let field = try BrowserManual.searchTarget(tree)
        precondition(field?.node == 5 && field?.kind == .field && field?.window == 0)
        precondition(tree.values.isEmpty && !tree.enumerated.contains(20) && !tree.enumerated.contains(30))
        tree.links[3] = [8]
        tree.active = 0
        tree.subroles[8] = "AXSearchField"
        let reveal = try BrowserManual.searchTarget(tree)
        precondition(reveal?.kind == .reveal && reveal?.node == 8)
        tree.titles[8] = "Delete"
        let conflict = try BrowserManual.searchTarget(tree)
        for foreign in [0,1,3,5,30] {
            let invalid = example()
            invalid.foreign.insert(foreign)
            let rejected = try? BrowserManual.searchTarget(invalid)
            precondition(rejected == nil)
        }
        precondition(conflict == nil)
        tree.titles[8] = nil
        for mutate:(Fixture)->Void in [
            { $0.subroles[30] = "AXSecureTextArea" },
            { $0.subroles[5] = "AXSecureTextField"; $0.links[3] = [5] },
            { $0.writableFields.remove(5) }, { $0.enabled.remove(5) },
            { $0.links[3] = [5,5] }, { $0.links[3] = [8,8] },
            { $0.links[3] = [8]; $0.titles[8] = "Share" },
            { $0.links[3] = [8]; $0.popup = [8] },
            { $0.links[3] = [8]; $0.enabled.remove(8) },
            { $0.roles[1] = "AXGroup" }, { $0.parents[5] = 20 }, { $0.parents[1] = 3 },
            { $0.roles[20] = "AXSheet" }, { $0.subroles[0] = "AXDialog" },
            { $0.hidden.insert(1) }, { $0.hidden.insert(3) }, { $0.active = 11 },
            { $0.changedWindow = true }, { $0.busy = true },
            { $0.frames[5] = CGRect(x:500,y:10,width:100,height:20) },
            { $0.links[3] = Array(repeating:5,count:129) }
        ] {
            let invalid = example()
            mutate(invalid)
            let rejected = try? BrowserManual.searchTarget(invalid)
            precondition(rejected == nil && invalid.values.isEmpty)
        }
        let notes = example()
        notes.roles[20] = "AXSplitGroup"
        notes.descriptions[20] = nil
        notes.links[20] = [22,23,24]
        notes.roles[22] = "AXScrollArea"
        notes.roles[23] = "AXSplitter"
        notes.roles[24] = "AXScrollArea"
        for id in 22...24 { notes.parents[id] = 20 }
        notes.links[24] = [21]
        notes.parents[21] = 24
        notes.links[0]?.append(25)
        notes.roles[25] = "AXStaticText"
        notes.parents[25] = 0
        let notesStatus = try BrowserManual.searchStatus(notes,window:0)
        precondition(notesStatus == .unknown && !notes.enumerated.contains(24))
        precondition(!notes.contentReads.contains(21) && !notes.contentReads.contains(25))
        notes.links[20]?.append(26)
        notes.roles[26] = "AXStaticText"
        notes.parents[26] = 27
        notes.roles[27] = "AXUnknown"
        notes.parents[27] = 20
        let rejectedLayout = try? BrowserManual.searchStatus(notes,window:0)
        precondition(rejectedLayout == nil && !notes.contentReads.contains(26))
        let status = example()
        let empty = try BrowserManual.noSearchResults(status,window:0)
        precondition(empty && !status.enumerated.contains(30) && status.values.isEmpty)
        status.descriptions[20] = nil
        status.identifiers[21] = "NoSearchResultsLabel"
        let dedicated = try BrowserManual.noSearchResults(status,window:0)
        precondition(dedicated)
        for mutate:(Fixture)->Void in [
            { $0.identifiers[21] = nil }, { $0.roles[20] = "AXList" },
            { $0.roles[20] = "AXTable" }, { $0.roles[20] = "AXRow" },
            { $0.roles[20] = "AXDocument" }, { $0.roles[20] = "AXScrollArea" },
            { $0.hidden.insert(21) }, { $0.hidden.insert(20) }, { $0.changedWindow = true },
            { $0.roles[21] = "AXTextArea" }, { $0.selectors[21] = "No results for today" },
            { $0.frames[21] = CGRect(x:500,y:10,width:20,height:20) },
            { $0.writableFields.insert(21) }, { $0.titles[21] = "Private note" },
            { $0.links[20] = [] }, { $0.links[20] = [21,21] }
        ] {
            let invalid = example()
            mutate(invalid)
            let empty = (try? BrowserManual.noSearchResults(invalid,window:0)) == true
            precondition(!empty && !invalid.enumerated.contains(30) && invalid.values.isEmpty)
        }
        for foreign in [0,20,21,30] {
            let tree = example()
            tree.foreign.insert(foreign)
            let result = try? BrowserManual.searchStatus(tree,window:0)
            precondition(result == nil && !tree.contentReads.contains(foreign))
        }
        let shifted = example()
        let stale = try? BrowserManual.searchStatus(shifted,window:0,expectedFocus:5)
        precondition(stale == nil && shifted.contentReads.isEmpty)
        let ambiguous = example()
        ambiguous.links[20] = [21,22]
        ambiguous.parents[22] = 20
        ambiguous.roles[22] = "AXStaticText"
        ambiguous.selectors[22] = "12 results"
        let conflictStatus = try? BrowserManual.searchStatus(ambiguous,window:0)
        precondition(conflictStatus == nil && !ambiguous.contentReads.contains(22))
        var sequence = BrowserManual.SearchEvidence(baseline:.count(4))
        for sample:BrowserManual.SearchStatus? in [.count(4),.count(4),.empty,nil,.empty,.count(5),.unknown,.count(5)] {
            precondition(sequence.observe(sample) == .unknown)
        }
        precondition(sequence.observe(.count(5)) == .count(5))
        precondition(sequence.observe(.empty) == .unknown)
        precondition(sequence.observe(.empty) == .empty)
        let original = field!
        func allowed(_ target:BrowserManual.SearchTarget<Int>,_ focus:Int,_ status:BrowserManual.SearchStatus?,
                     _ value:String?) -> Bool {
            BrowserManual.canTransferSearch(from:original,to:target,focus:focus,status:status,query:"café",value:value)
        }
        precondition(allowed(original,original.node,.empty,"café"))
        for changed:String? in [nil,"","edited","cafe\u{301}"] {
            precondition(!allowed(original,original.node,.empty,changed))
        }
        for changed:BrowserManual.SearchStatus? in [nil,.unknown,.count(2)] {
            precondition(!allowed(original,original.node,changed,"café"))
        }
        precondition(!allowed(original,999,.empty,"café"))
        let replaced = BrowserManual.SearchTarget(node:999,window:original.window,frame:original.frame,
                                                   windowFrame:original.windowFrame,kind:.field)
        precondition(!allowed(replaced,999,.empty,"café"))
        var absent = false
        let loading = example()
        loading.links[3] = []
        let noControl = try BrowserManual.searchTarget(loading,missing:{ absent = true })
        precondition(noControl == nil && absent)
        loading.links[3] = [5,5]
        let duplicate = try BrowserManual.searchTarget(loading,missing:{ fatalError("ambiguous field retried") })
        precondition(duplicate == nil)
        let button = reveal!
        let otherWindow = BrowserManual.SearchTarget(node:original.node,window:99,frame:original.frame,
                                                     windowFrame:original.windowFrame,kind:.field)
        let moved = BrowserManual.SearchTarget(node:original.node,window:original.window,frame:original.frame,
                                               windowFrame:original.windowFrame.offsetBy(dx:1,dy:0),kind:.field)
        for newFocus in [30,original.node] {
            var animating = BrowserManual.SearchReadiness(after:button,focus:30)
            for sample in [button,button,nil,nil] {
                precondition(animating.observe(sample,focus:30) == .wait)
            }
            precondition(animating.observe(original,focus:newFocus) == .wait)
            precondition(animating.observe(original,focus:newFocus) == .ready)
            precondition(animating.observe(original,focus:newFocus) == .reject)
        }
        for sample in [button,nil,original] {
            var changed = BrowserManual.SearchReadiness(after:button,focus:30)
            precondition(changed.observe(sample,focus:31) == .reject)
            precondition(changed.observe(original,focus:30) == .reject)
        }
        var lost = BrowserManual.SearchReadiness(after:button,focus:30)
        precondition(lost.observe(original,focus:30) == .wait)
        precondition(lost.observe(button,focus:30) == .reject)
        for target in [button,original] {
            var delayed = BrowserManual.SearchReadiness<Int>()
            precondition(delayed.observe(nil,focus:30) == .wait)
            precondition(delayed.observe(nil,focus:30) == .wait)
            precondition(delayed.observe(target,focus:30) == .wait)
            precondition(delayed.observe(target,focus:30) == .ready)
            precondition(delayed.observe(target,focus:30) == .reject)
        }
        for first in [nil,original] {
            var changedFocus = BrowserManual.SearchReadiness<Int>()
            precondition(changedFocus.observe(first,focus:30) == .wait)
            precondition(changedFocus.observe(original,focus:31) == .reject)
            precondition(changedFocus.observe(original,focus:30) == .reject)
        }
        for replacement in [nil,replaced,otherWindow,moved,button] {
            var changed = BrowserManual.SearchReadiness<Int>()
            precondition(changed.observe(original,focus:30) == .wait)
            precondition(changed.observe(replacement,focus:30) == .reject)
            precondition(changed.observe(original,focus:30) == .reject)
        }
        for focus in [30,original.node] {
            precondition(BrowserManual.acceptsReveal(from:button,focus:30,to:original,newFocus:focus))
        }
        precondition(!BrowserManual.acceptsReveal(from:button,focus:30,to:original,newFocus:31))
        for replacement in [otherWindow,moved,button] {
            precondition(!BrowserManual.acceptsReveal(from:button,focus:30,to:replacement,newFocus:30))
        }
        precondition(!BrowserManual.acceptsReveal(from:original,focus:30,to:original,newFocus:30))
        func counted() -> Fixture {
            let tree = example()
            tree.identifiers[21] = "SearchResultsCountLabel"
            tree.selectors[21] = "12 results"
            tree.identifiers[31] = "SearchResultsCountLabel"
            tree.selectors[31] = "22 results"
            return tree
        }
        // Wrapping a conflicting label in an unnamed group must not hide
        // the conflict or grant access to the unlabelled text.
        for role in ["AXGroup","AXSplitGroup"] {
            for count in [false,true] {
                let nested = count ? counted() : example()
                nested.links[20] = [21,22]
                nested.parents[22] = 20
                nested.roles[22] = role
                nested.links[22] = [23]
                nested.parents[23] = 22
                nested.roles[23] = "AXStaticText"
                nested.selectors[23] = count ? "No results" : "12 results"
                let result = try? BrowserManual.searchStatus(nested,window:0)
                precondition(result == nil && nested.enumerated.contains(22))
                precondition(!nested.contentReads.contains(23) && !nested.enumerated.contains(30))
                precondition(nested.values.isEmpty)
            }
        }
        print("Delayed Search, focus, replacement, reveal and nested status conflicts passed")
        for (label,count) in [("1 result",1),("12 results",12),("1 Search Result",1),("345 search results",345)] {
            let tree = counted()
            tree.selectors[21] = label
            tree.descriptions[20] = nil
            let evidence = try BrowserManual.searchStatus(tree,window:0)
            precondition(evidence == .count(count) && !tree.contentReads.contains(31) && !tree.enumerated.contains(30))
        }
        for label in ["0 results","2 result","1 results","1,000 results","12 results for shopping",
                      "12 results ","+12 results","012 results","１２ results","1000000 results","No results"] {
            let tree = counted()
            tree.selectors[21] = label
            let evidence = try? BrowserManual.searchStatus(tree,window:0)
            precondition(evidence == nil)
        }
        for mutate:(Fixture)->Void in [
            { $0.identifiers[21] = nil }, { $0.identifiers[21] = "DocumentCount" },
            { $0.titles[21] = "13 results" }, { $0.descriptions[21] = "No results" },
            { $0.links[20] = [21,21] }, { $0.busy = true }, { $0.changedWindow = true },
            { $0.hidden.insert(21) }, { $0.writableFields.insert(21) }, { $0.active = 11 },
            { $0.frames[21] = CGRect(x:500,y:10,width:20,height:20) },
            { $0.roles[20] = "AXDocument" }, { $0.roles[20] = "AXRow" },
            { $0.links[20] = [21,22]; $0.parents[22] = 20; $0.roles[22] = "AXStaticText"; $0.selectors[22] = "No results" }
        ] {
            let tree = counted()
            mutate(tree)
            let evidence = try? BrowserManual.searchStatus(tree,window:0)
            precondition(evidence == nil || evidence == .unknown)
            precondition(!tree.contentReads.contains(31) && !tree.enumerated.contains(30))
            if tree.roles[20] != "AXGroup" { precondition(!tree.contentReads.contains(21)) }
        }
        print("Dedicated result counts, conflicting labels and document isolation passed")
        print("Local toolbar search, reveal, content isolation and explicit empty status checks passed")
    }

    private static func checkCanvaDownload() throws {
        func editor() -> Fixture {
            let tree = Fixture()
            tree.url = "https://www.canva.com/design/DAG12345678/Abc_123-abc/edit"
            tree.links = [0:[1,2],2:[20],20:[21]]
            tree.parents = [20:2,21:20]
            tree.roles[20] = "AXToolbar"
            tree.roles[21] = "AXButton"
            tree.titles[21] = "Share"
            tree.tags[21] = "button"
            tree.enabled = [21]
            tree.popup = [21]
            return tree
        }
        func settings(_ format: String = "PNG") -> Fixture {
            let tree = editor()
            tree.roles[20] = "AXDialog"
            tree.titles[20] = "Download"
            tree.titles[21] = "Download"
            tree.popup = []
            tree.links[20] = [22,23,21]
            for (node,title,value) in [(22,"File type",format),(23,"Select pages","All pages")] {
                tree.roles[node] = "AXPopUpButton"
                tree.titles[node] = title
                tree.selectors[node] = value
                tree.parents[node] = 20
                tree.enabled.insert(node)
            }
            return tree
        }
        let toolbar = editor()
        let share = try BrowserManual.downloadStep(toolbar,format:.png)
        precondition(share?.kind == .share && toolbar.values.isEmpty)
        toolbar.popup = []
        let unsafeShare = try? BrowserManual.downloadStep(toolbar,format:.png)
        precondition(unsafeShare == nil)
        let panel = editor()
        panel.roles[20] = "AXDialog"
        panel.titles[20] = "Share this design"
        panel.titles[21] = "Download"
        panel.popup = []
        let direct = try? BrowserManual.downloadStep(panel,format:.png)
        precondition(direct == nil)
        panel.popup = [21]
        let entry = try BrowserManual.downloadStep(panel,format:.png)
        precondition(entry?.kind == .settings)
        let menu = settings("JPG")
        let format = try BrowserManual.downloadStep(menu,format:.png)
        precondition(format?.kind == .format)
        menu.links[20]?.append(24)
        menu.roles[24] = "AXListBox"
        menu.titles[24] = "File type"
        menu.parents[24] = 20
        menu.links[24] = [25]
        menu.roles[25] = "AXListItem"
        menu.titles[25] = "PNG"
        menu.parents[25] = 24
        menu.enabled.insert(25)
        let choice = try BrowserManual.downloadStep(menu,format:.png)
        precondition(choice?.kind == .option)
        menu.titles[25] = "PNG with watermark"
        let wrongChoice = try? BrowserManual.downloadStep(menu,format:.png)
        precondition(wrongChoice == nil)
        let png = settings()
        let final = try BrowserManual.downloadStep(png,format:.png)
        precondition(final?.kind == .download && png.values.isEmpty)
        png.selectors[22] = "PDF Standard"
        let changed = try? BrowserManual.downloadStep(png,format:.png)
        precondition(changed?.kind != .download)
        let pdf = settings("PDF Standard")
        let missingNotes = try? BrowserManual.downloadStep(pdf,format:.pdf)
        precondition(missingNotes?.kind != .download)
        pdf.links[20]?.append(26)
        pdf.roles[26] = "AXCheckBox"
        pdf.titles[26] = "Include notes"
        pdf.parents[26] = 20
        pdf.enabled.insert(26)
        pdf.selectors[26] = "0"
        let withoutNotes = try BrowserManual.downloadStep(pdf,format:.pdf)
        precondition(withoutNotes?.kind == .download)
        pdf.selectors[26] = "1"
        let withNotes = try? BrowserManual.downloadStep(pdf,format:.pdf)
        precondition(withNotes?.kind != .download)
        for mutate: (Fixture) -> Void in [
            { $0.links[20]?.append(27); $0.roles[27] = "AXButton"; $0.parents[27] = 20
              $0.enabled.insert(27); $0.titles[27] = "Download"; $0.tags[27] = "button" },
            { $0.links[20]?.append(28); $0.roles[28] = "AXStaticText"; $0.parents[28] = 20
              $0.titles[28] = "Pay and download $5" },
            { $0.links[20]?.append(40); $0.roles[40] = "AXList"; $0.parents[40] = 20
              $0.links[40] = [41]; $0.roles[41] = "AXListItem"; $0.parents[41] = 40
              $0.links[41] = [42]; $0.roles[42] = "AXStaticText"; $0.parents[42] = 41
              $0.titles[42] = "Pay $5" },
            { $0.popup = [21] },
            { $0.titles[21] = "Pay and download" }, { $0.enabled.remove(21) },
            { $0.links[20] = [21,22] }, { $0.selectors[23] = "Custom" },
            { $0.links[20] = [21,23] }, { $0.titles[20] = "Publish" },
            { $0.privateMode = true }, { $0.busy = true }, { $0.active = 1 },
            { $0.url = "https://www.canva.com/design/DAG12345678/view" }
        ] {
            let tree = settings()
            mutate(tree)
            let step = try? BrowserManual.downloadStep(tree,format:.png)
            precondition(step?.kind != .download)
        }
        var sequence = BrowserManual.DownloadSequence<Int>()
        func move(_ original:BrowserManual.DownloadStep<Int>, _ id:Int, _ scope:Int) -> BrowserManual.DownloadStep<Int> {
            let m = original.match
            return .init(kind:original.kind,match:.init(node:id,path:[2,scope],frame:m.frame,label:m.label,role:m.role),
                         scope:scope,proof:original.proof)
        }
        precondition(sequence.accept(share!))
        precondition(!sequence.accept(share!))
        precondition(!sequence.accept(move(final!,30,31)))
        precondition(sequence.accept(move(entry!,30,31)))
        precondition(!sequence.accept(move(final!,30,32)))
        precondition(!sequence.accept(move(final!,33,31)))
        precondition(sequence.accept(move(format!,34,32)))
        precondition(!sequence.accept(move(choice!,35,39)))
        precondition(sequence.accept(move(choice!,35,32)))
        precondition(sequence.accept(move(final!,33,32)))
        precondition(!sequence.accept(move(final!,36,32)))
        let invalid = try? BrowserManual.downloadStep(settings(),format:.invalid)
        precondition(invalid == nil)
        print("Canva export format, pages, notes, price, ambiguity and scope checks passed")
    }

    private static func checkCanvaInsertion() throws {
        func example() -> Fixture {
            let tree = Fixture()
            tree.main = 3
            tree.roles[4] = "AXGroup"
            tree.titles[4] = "Page 1 of 2"
            tree.links = [2:[3],3:[4],4:[12]]
            tree.roles[12] = "AXTextArea"
            tree.roles[30] = "AXTextArea"
            tree.tags[30] = "DIV"
            tree.enabled = [30]
            tree.parents = [30:4,4:3,3:2]
            tree.active = 30
            return tree
        }
        let tree = example()
        guard let inventory = try BrowserManual.canvaInventory(tree,area:2) else { preconditionFailure() }
        precondition(inventory.original.contains(12) && !inventory.original.contains(30))
        func valid(_ tree:Fixture) throws -> Bool {
            try BrowserManual.designField(tree,field:30,area:2,inventory:inventory,viewport:tree.frame(2)!) != nil
        }
        let accepted = try valid(tree)
        precondition(accepted && tree.values.isEmpty)
        tree.links[4] = [12,30]
        let old = try BrowserManual.canvaInventory(tree,area:2)!
        let refused = try BrowserManual.designField(tree,field:30,area:2,inventory:old,viewport:tree.frame(2)!)
        precondition(refused == nil)
        for change:(Fixture)->Void in [
            { $0.active = 3 }, { $0.main = nil }, { $0.enabled = [] }, { $0.parents[30] = 3 },
            { $0.titles[30] = "Add a comment" }, { $0.titles[3] = "Comments" },
            { $0.roles[30] = "AXTextField" }, { $0.tags[30] = "INPUT" }, { $0.tags[3] = "form" },
            { $0.roles[3] = "AXWebArea" }, { $0.roles[3] = "AXToolbar" }, { $0.parents[30] = 11 },
            { $0.frames[30] = CGRect(x:500,y:0,width:50,height:20) }, { $0.titles[4] = "Page notes" }
        ] {
            let bad = example()
            change(bad)
            let ok = try valid(bad)
            precondition(!ok && bad.values.isEmpty)
        }
        for (action,value) in [(CanvaControl.heading,"Add a heading"),(.textBox,"Your paragraph text")] {
            let full = NSRange(location:0,length:value.utf16.count)
            precondition(BrowserManual.replaceable(value,selection:full,action:action))
            precondition(!BrowserManual.replaceable(value,selection:NSRange(location:0,length:1),action:action))
            precondition(!BrowserManual.replaceable(value,selection:full,action:action == .heading ? .textBox : .heading))
            precondition(BrowserManual.replaceable("",selection:NSRange(location:0,length:0),action:action))
            precondition(!BrowserManual.replaceable("Existing",selection:NSRange(location:0,length:8),action:action))
        }
        print("Canva field identity, ancestry, privacy, focus, visibility and selection checks passed")
    }

    private static func checkControls() throws {
        let preview = "https://www.canva.com/templates/EAF20274ikI-art-show/"
        let editor = "https://www.canva.com/design/DAG12345678/Abc_123-abc/edit"
        func example(_ label: String, _ url: String = editor) -> Fixture {
            let tree = Fixture()
            tree.url = url
            tree.links = [0:[1,2],2:[3],3:[4]]
            tree.roles[3] = "AXToolbar"
            tree.roles[4] = "AXButton"
            tree.enabled = [4]
            tree.tags[4] = "BUTTON"
            tree.titles[4] = label
            return tree
        }
        for (action,label) in [(CanvaControl.customise,"Customise this template"),(.customise,"Customize this template"),
                               (.text,"Text"),(.heading,"Add a heading"),(.textBox,"Add a text box")] {
            let url = action == .customise ? preview : editor
            let tree = example(label,url)
            if action == .customise { tree.roles[3] = "AXGroup" }
            if action == .text { tree.roles[4] = "AXTab" }
            let found = try BrowserManual.findCanva(tree,action:action)
            precondition(found?.node == 4 && tree.values.isEmpty)
            if let found {
                let valid = try BrowserManual.revalidateCanva(tree,match:found,action:action,area:2)
                precondition(valid)
                tree.tags[4] = "svg"
                let changed = try BrowserManual.revalidateCanva(tree,match:found,action:action,area:2)
                precondition(!changed)
                tree.tags[4] = "button"
                tree.roles[3] = "AXGroup"
                if action != .customise {
                    let lostPanel = try BrowserManual.revalidateCanva(tree,match:found,action:action,area:2)
                    precondition(!lostPanel)
                }
            }
            tree.url = action == .customise ? editor : preview
            let wrong = try BrowserManual.findCanva(tree,action:action)
            precondition(wrong == nil)
        }
        let tabs = example("Text")
        tabs.roles[3] = "AXTabGroup"
        tabs.roles[4] = "AXTab"
        let tab = try BrowserManual.findCanva(tabs,action:.text)
        precondition(tab?.node == 4)
        precondition(BrowserManual.editorAddress("https://www.canva.com/design/DAG12345678/edit"))
        for url in [editor+"?share=1",editor+"#x",editor+"/",editor+"\n",editor+"/../edit",
                    editor.replacingOccurrences(of:"www.",with:"account@www."),
                    editor.replacingOccurrences(of:"canva.com",with:"canva.com.evil.com"),
                    editor.replacingOccurrences(of:"/edit",with:"/view")] {
            precondition(!BrowserManual.editorAddress(url))
        }
        for mutate: (Fixture) -> Void in [
            { $0.roles[3] = "AXGroup" }, { $0.tags[3] = "canvas" }, { $0.tags[3] = "iframe" },
            { $0.roles[3] = "AXWebArea" }, { $0.roles[3] = "AXDialog" }, { $0.tags[3] = "form" },
            { $0.tags[4] = "canvas" }, { $0.tags[4] = "svg" }, { $0.roles[4] = "AXLink" }, { $0.enabled = [] }, { $0.changedWindow = true },
            { $0.secondURL = editor.replacingOccurrences(of:"DAG",with:"DAH") },
            { $0.titles[4] = "Add a heading and publish" }, { $0.busy = true }, { $0.privateMode = true },
            { $0.frames[4] = CGRect(x:340,y:10,width:100,height:20) },
            { $0.links[3] = [4,9]; $0.roles[9] = "AXButton"; $0.enabled.insert(9); $0.titles[9] = "Add a heading" },
            { $0.links[3] = [6]; $0.links[6] = [4] }, { $0.links[3] = [3] }
        ] {
            let tree = example("Add a heading")
            mutate(tree)
            let found = try? BrowserManual.findCanva(tree,action:.heading)
            precondition(found == nil && tree.values.isEmpty)
        }
        print("Canva preview, editor, panel scope, ambiguity, focus and document checks passed")
    }

    private static func checkTemplates() throws {
        let base = "https://www.canva.com/"
        let link = base + "templates/EAF20274ikI-art-show/"
        let gallery = base + "posters/templates/"
        func sample() -> Fixture {
            let tree = Fixture()
            tree.url = gallery
            tree.links[2] = [3,5,6,7,14]
            tree.links[3] = [20,21,22,23,24,10,11,12,13]
            for id in tree.links[3]! + [8] {
                tree.roles[id] = "AXLink"
                tree.addresses[id] = link
                tree.titles[id] = "Art show"
            }
            for id in 20...24 {
                tree.frames[id] = CGRect(x:10,y:20+(24-id)*35,width:140,height:30)
                tree.addresses[id] = link.dropLast().description + "-\(id)/"
            }
            tree.addresses[23] = tree.addresses[24]
            return tree
        }
        let original = sample()
        original.parents[2] = 0
        let focus = try BrowserManual.resultFocus(original)!
        let page = try BrowserManual.snapshot(original)
        let listing = try BrowserManual.boundResults(original,focus:focus,page:page,gallery:true)
        precondition(listing?.isCanva == true)
        let other = sample()
        other.parents[2] = 0
        other.url = base + "presentations/templates/"
        let wrong = try BrowserManual.boundResults(other,focus:focus,page:page,gallery:true)
        precondition(wrong == nil && !other.enumerated.contains(2))
        for path in ["templates/","posters/templates/","presentations/templates/","instagram-posts/templates/"] {
            let tree = sample()
            tree.url = base + path
            let page = try BrowserManual.collectTemplates(tree)
            precondition(page?.isCanva == true && tree.values.isEmpty)
            precondition(page?.rows.map { $0.url.absoluteString } == [24,22,21].map { tree.addresses[$0]! })
            let general = try BrowserManual.collectResults(tree)
            precondition(general == nil)
        }
        for bad in [link+"?next=a", link+"#a", link+"\\", link+"\n", link+"../", base+"design/123/",
                    base+"templates/E1-art/", base+"templates/EAF20274ikI-%61rt/", base+"login/",
                    link.replacingOccurrences(of:"canva.com",with:"canva.com.evil.com"),
                    link.replacingOccurrences(of:"www.",with:"me@www.")] {
            precondition(BrowserManual.templateURL(bad) == nil)
        }
        for change: (Fixture) -> Void in [
            { $0.busy = true }, { $0.changedWindow = true }, { $0.secondURL = base+"templates/" },
            { $0.url = gallery+"?edit" }, { $0.url = "https://www.google.com/search?q=art" },
            { $0.dialog = true }, { $0.roles[3] = "AXDialog" }, { $0.links[3] = [10,11,12,13] }, { $0.titles = [:] },
            { $0.links[3] = Array(repeating:20,count:1300) }
        ] {
            let tree = sample()
            change(tree)
            let page = try? BrowserManual.collectTemplates(tree)
            precondition(page == nil && tree.values.isEmpty)
        }
    }

    private static func checkCanvaArrival() throws {
        func observe(_ requested:CanvaPage = .home, _ change:(Fixture)->Void = { _ in }) -> (Bool,Int) {
            let tree = Fixture()
            tree.bundle = "com.google.Chrome"
            tree.links[0] = [1,7]
            tree.active = 7
            tree.parents[7] = 0
            tree.addresses[7] = BrowserCommand.canva(requested).destination.absoluteString
            tree.titles[7] = requested.rawValue
            let search = BrowserCommand.searchCanva(requested,follow:true).destination.absoluteString
            let origin = BrowserManual.Snapshot(window:0,area:2,address:search,viewport:tree.frame(0)!)
            change(tree)
            let result = try? BrowserManual.arrivalSample(tree,from:origin,page:requested)
            precondition(tree.values.isEmpty && !tree.enumerated.contains(7) && tree.selectionReads.isEmpty)
            return (result?.focus.area == 7 && result?.page.address == BrowserCommand.canva(requested).destination.absoluteString,
                    tree.areaTitleReads)
        }
        for page in CanvaPage.allCases { precondition(observe(page) == (true,2)) }
        for invalid:(Fixture)->Void in [
            { $0.addresses[7] = "https://www.canva.com.evil.org/" },
            { $0.addresses[7] = "https://www.canva.com/?redirect=external" },
            { $0.addresses[7] = "https://www.canva.com/templates/" },
            { $0.active = 2; $0.links[0] = [2]; $0.parents[2] = 0; $0.url = "https://www.canva.com/" },
            { $0.privateMode = true }, { $0.title = "Incognito" }, { $0.dialog = true },
            { $0.modalNodes.insert(7) }, { $0.busy = true }, { $0.foreign.insert(7) },
            { $0.subroles[7] = "AXSecureTextField" }, { $0.hidden.insert(7) },
            { $0.changedWindow = true }, { $0.secondFocus = 5 }, { $0.frameless.insert(7) }
        ] { precondition(observe(.home,invalid) == (false,0)) }
        for label in ["Canvas","Canva sign in","Canva loading","Canva 404","Canva error",
                      "Canva\u{200b}","Canva " + String(repeating:"a",count:240)] {
            precondition(!observe(.home,{ $0.titles[7] = label }).0)
        }
        precondition(!observe(.posters,{ $0.titles[7] = "Canva presentation templates" }).0)
        for change:(Fixture)->Void in [
            { $0.active = 5 }, { $0.dialog = true }, { $0.privateMode = true }, { $0.busy = true },
            { $0.addresses[7] = "https://www.canva.com/login/" },
            { $0.titles[7] = "Canva designs" },
            { $0.frames[7] = CGRect(x:6,y:5,width:300,height:200) }
        ] { precondition(!observe(.home,{ $0.afterAreaTitle = change }).0) }
        print("Canva arrival window, area, exact address, title, privacy and late changes passed")
    }

    private static func checkResults() throws {
        let google = "https://www.google.com/search?q=coastal+walks&hl=en"
        let youtube = "https://www.youtube.com/results?search_query=ocean"
        let target = "https://www.parks.gov.au/trails?region=south"
        func example() -> Fixture {
            let tree = Fixture()
            tree.url = google
            tree.roles[20] = "AXHeading"
            tree.roles[21] = "AXLink"
            tree.links[2] = [20]
            tree.links[20] = [21]
            tree.addresses[21] = target
            tree.titles[21] = "  Southern   walks  "
            tree.frames[21] = CGRect(x: 10, y: 130, width: 230, height: 30)
            tree.frames[20] = tree.frames[21]
            return tree
        }
        func rejects(_ change: (Fixture) -> Void) {
            let tree = example()
            change(tree)
            let result = try? BrowserManual.collectResults(tree)
            precondition(result == nil, "Invalid result was accepted")
        }
        func guide(_ command:BrowserCommand, _ address:String, _ link:String,
                   unread:Bool = false, change:(Fixture)->Void = { _ in }) -> Int? {
            let tree = example()
            tree.parents[2] = 0
            tree.url = address
            tree.addresses[21] = link
            if command == .news {
                tree.links[2] = [20,22]
                tree.roles[22] = "AXHeading"
                tree.roles[23] = "AXLink"
                tree.links[22] = [23]
                tree.addresses[23] = "https://news.google.com/articles/AnotherArticle"
                tree.titles[23] = "Second story"
                tree.frames[22] = CGRect(x:10,y:175,width:230,height:30)
                tree.frames[23] = tree.frames[22]
            }
            let anchor = BrowserManual.ResultFocus(window:0,focus:2,area:2)
            change(tree)
            let sample = try? BrowserManual.guideSample(tree,focus:anchor,command:command)
            precondition(tree.selectionReads.isEmpty && tree.values.isEmpty)
            if unread { precondition(!tree.enumerated.contains(2) && !tree.contentReads.contains(21)) }
            return sample?.titleID
        }
        let watch = "https://www.youtube.com/watch?v=abc123ABC_9"
        let news = BrowserCommand.news.destination.absoluteString
        let story = "https://news.google.com/read/Abcde_123-"
        for (command,address,link) in [(BrowserCommand.search("coastal walks"),google,target),
                                      (.youtube("ocean"),youtube,watch),(.news,news,story)] {
            let first = guide(command,address,link)
            precondition(first != nil && guide(command,address,link) == first)
            let changedTitle = guide(command,address,link) { $0.titles[21] = "Different headline" }
            let changedFrame = guide(command,address,link) { $0.frames[20]?.origin.x += 5 }
            precondition(changedTitle != nil && changedTitle != first && changedFrame != nil && changedFrame != first)
            for invalid:(Fixture)->Void in [
                { $0.privateMode = true }, { $0.dialog = true }, { $0.busy = true },
                { $0.foreign.insert(2) }, { $0.active = 5 }, { $0.secondFocus = 5 }, { $0.hidden.insert(2) },
                { $0.changedWindow = true }, { $0.url = "https://example.org/" }
            ] { precondition(guide(command,address,link,unread:true,change:invalid) == nil) }
            for invalid:(Fixture)->Void in [
                { $0.links[2] = [] }, { $0.addresses[21] = "javascript:void(0)" }, { $0.hidden.insert(20) },
                { $0.titles[21] = "Sponsored result" }, { $0.titles[20] = "Different heading" },
                { $0.frames[21]?.origin.x = 700 }, { $0.modalNodes.insert(20) },
                { $0.tags[20] = "input" }, { $0.links[2] = [5,6,13] },
                { $0.links[21] = [4]; $0.frames[4] = $0.frames[21]; $0.selectors[4] = "Sponsored" },
                { $0.links[21] = [4]; $0.frames[4] = $0.frames[21]; $0.selectors[4] = "Other title" },
                { $0.links[21] = [3]; $0.tags[3] = "dialog" }
            ] { precondition(guide(command,address,link,change:invalid) == nil) }
        }
        precondition(guide(.search("C++ tips"),"https://www.google.com.au/search?q=C%2B%2B+tips",target) != nil)
        precondition(guide(.search("coastal walks"),google,target) != guide(.search("coastal walks"),google,"https://example.org/"))
        precondition(guide(.news,"https://news.google.com/home",story) != nil)
        precondition(guide(.news,news,story) { $0.links[2] = [20] } == nil)
        precondition(guide(.news,news,story) { $0.addresses[23] = story + "?hl=en" } == nil)
        precondition(guide(.news,news,story) { $0.titles[23] = "Southern walks" } == nil)
        precondition(guide(.news,news,story) { $0.titles[23] = "Changed story" } != guide(.news,news,story))
        precondition(guide(.news,news,target) == nil && guide(.youtube("ocean"),youtube,target) == nil)
        for (command,address) in [(BrowserCommand.search("C++ tips"),"https://www.google.com/search?q=C+++tips"),
                                  (.search("coastal walks"),google+"&q=coastal+walks"),(.search("ocean"),youtube),
                                  (.youtube("ocean"),youtube+"&search_query=ocean"),(.youtube("Ocean"),youtube),
                                  (.news,"https://news.google.com.evil.example/home"),(.news,"https://news.google.com/search"),
                                  (.news,news+"&gl=AU"),(.news,news+"#fragment"),(.newTab,google),(.canva(.home),google)] {
            precondition(guide(command,address,target,unread:true) == nil)
        }
        rejects { $0.url = news; $0.addresses[21] = story }
        print("Google, YouTube and News guide queries, visible headings, identity and privacy passed")
        func canva(_ page:CanvaPage = .home) -> Fixture {
            let tree = example()
            tree.parents[2] = 0
            tree.url = BrowserCommand.searchCanva(page,follow:true).destination.absoluteString
            tree.addresses[21] = BrowserCommand.canva(page).destination.absoluteString
            tree.titles[21] = page.rawValue
            return tree
        }
        for requested in CanvaPage.allCases {
            let tree = canva(requested)
            let focus = try BrowserManual.resultFocus(tree)!
            let snapshot = try BrowserManual.snapshot(tree)
            let hit = try BrowserManual.boundCanvaHit(tree,focus:focus,snapshot:snapshot,page:requested)
            precondition(hit?.url == BrowserCommand.canva(requested).destination)
        }
        precondition(BrowserManual.canvaQuery("https://www.google.com.au/search?q=Canva+templates&hl=en",page:.templates))
        for bad in ["Canva%2Btemplates","Canva+templates+free","Canva+templates&q=Canva+templates","canva+templates"] {
            precondition(!BrowserManual.canvaQuery("https://www.google.com/search?q=" + bad,page:.templates))
        }
        let sample = canva()
        let anchor = try BrowserManual.resultFocus(sample)!
        let origin = try BrowserManual.snapshot(sample)
        for change:(Fixture)->Void in [
            { $0.active = 3 }, { $0.privateMode = true }, { $0.frames[2] = CGRect(x:5,y:5,width:300,height:250) },
            { $0.secondURL = google }, { $0.url = youtube }, { $0.addresses[21] = "https://www.canva.com.evil.org/" },
            { $0.addresses[21] = "https://www.canva.com/?ad=yes" }, { $0.titles[21] = "Canvas" },
            { $0.titles[21] = "Sponsored Canva" }, { $0.descriptions[21] = "Different label" },
            { $0.titles[20] = "Unrelated" }, { $0.links[2] = [20,20] },
            { $0.links[2] = [20,4]; $0.selectors[4] = "Sponsored" },
            { $0.links[2] = [20,3]; $0.tags[3] = "dialog" },
            { $0.links[2] = [20,3]; $0.modalNodes.insert(3) },
            { $0.links[2] = [20,3]; $0.subroles[3] = "AXApplicationDialog" },
            { $0.links[21] = [4]; $0.selectors[4] = "Other destination"; $0.frames[4] = $0.frames[21] },
            { $0.links[21] = [4]; $0.titles[21] = nil; $0.selectors[4] = "Canva"
              $0.frames[4] = CGRect(x:10,y:65,width:70,height:20) }
        ] {
            let tree = canva()
            change(tree)
            let hit = try? BrowserManual.boundCanvaHit(tree,focus:anchor,snapshot:origin,page:.home)
            precondition(hit == nil,"Unexpected Canva match")
        }
        print("Official Canva search identity, unique visible result, labels, ads and dialogs passed")
        let original = example()
        original.parents[2] = 0
        let focus = try BrowserManual.resultFocus(original)!
        let page = try BrowserManual.snapshot(original)
        let bound = try BrowserManual.boundResults(original,focus:focus,page:page,gallery:false)
        precondition(bound?.rows.first?.url.absoluteString == target)
        for mutate:(Fixture)->Void in [
            { $0.active = 3; $0.parents[3] = 2 },
            { $0.active = 70; $0.roles[70] = "AXWebArea"; $0.parents[70] = 0
              $0.addresses[70] = google; $0.links[0] = [1,70]; $0.links[70] = [20] },
            { $0.url = youtube }, { $0.privateMode = true }, { $0.hidden.insert(2) },
            { $0.frames[2] = CGRect(x:40,y:50,width:200,height:110) },
            { $0.foreign.insert(2) }, { $0.secondFocus = 3 }
        ] {
            let changed = example()
            changed.parents[2] = 0
            mutate(changed)
            let rejected = try? BrowserManual.boundResults(changed,focus:focus,page:page,gallery:false)
            precondition(rejected == nil && !changed.contentReads.contains(21) &&
                         !changed.enumerated.contains(2) && !changed.enumerated.contains(70))
        }
        print("Same-window tab, focus, viewport and address changes blocked before reading result rows")
        let tree = example()
        let single = try BrowserManual.collectResults(tree)
        precondition(single?.rows.count == 1 && single?.rows.first?.title == "Southern walks")
        precondition(single?.rows.first?.url.absoluteString == target && tree.reads == 2)
        precondition(tree.values.isEmpty)
        let many = example()
        for (offset, slug) in ["one", "two", "one", "three", "four"].enumerated() {
            let id = 30 + offset * 2
            many.roles[id] = "AXLink"
            many.roles[id + 1] = "AXHeading"
            many.links[2]?.append(id)
            many.links[id] = [id + 1]
            let frame = CGRect(x: 15, y: 20 + 30 * offset, width: 200, height: 22)
            many.frames[id] = frame
            many.frames[id + 1] = frame
            many.titles[id + 1] = slug
            many.addresses[id] = "https://www.parks.gov.au/" + slug
        }
        let list = try BrowserManual.collectResults(many)
        precondition(list?.rows.map(\.title) == ["one", "two", "three"])
        let video = example()
        video.url = youtube
        video.addresses[21] = "https://www.youtube.com/watch?v=ABCdef_12-3&list=playlist"
        let videos = try BrowserManual.collectResults(video)
        precondition(videos?.rows.first?.url.absoluteString == "https://www.youtube.com/watch?v=ABCdef_12-3")
        for url in ["https://www.youtube.com/redirect?v=ABCdef_12-3", "https://www.youtube.com/watch?v=ABCdef_12-3&v=ABCdef_12-3",
                    "https://www.youtube.com/watch?v=short", "https://www.youtube.com/watch?v=ABCdef_12%2F3", target] {
            rejects { $0.url = youtube; $0.addresses[21] = url }
        }
        for url in ["https://evil.example.org/search?q=walks", "https://www.google.com.evil.org/search?q=walks",
                    "https://www.google.com/search?q=walks&q=other", "https://www.google.com/search?q=+++",
                    "https://www.google.com/search", "https://www.google.com/maps?q=walks",
                    "https://www.youtube.com/results?q=walks", "https://www.google.com:443/search?q=walks",
                    "https://www.google.com/search?q=%00", "https://www.%67oogle.com/search?q=walks"] { rejects { $0.url = url } }
        for url in ["javascript:alert(1)", "file:///tmp/test", "http://www.parks.gov.au/", "https://127.0.0.1/",
                    "https://[::1]/", "https://0x7f.0.0.1/", "https://host.local/", "https://localhost/",
                    "https://admin@www.parks.gov.au/", "https://www.parks.gov.au:443/", "https://www.%70arks.gov.au/",
                    "https://google.com/url?url=other", "https://www.google.co.uk/url?q=other", "https://ads.doubleclick.net/path",
                    "https://www.googleadservices.com/pagead/aclk", "https://www.parks.gov.au/redirect?next=other",
                    "https://www.parks.gov.au/%0Dpath", "https://www.parks.gov.au/%5Chost",
                    "https://www.parks.gov.au/?url=https%3A%2F%2Fother.org", "https://www.parks.gov.au/get.pkg"] {
            rejects { $0.addresses[21] = url }
        }
        rejects { $0.changedWindow = true }
        rejects { $0.busy = true }
        rejects { $0.privateMode = true }
        rejects { $0.secondURL = google + "&page=2" }
        rejects { $0.links[0] = [1, 2, 7] }
        rejects { $0.links[2] = [21] }
        rejects { $0.links[2] = [14]; $0.links[14] = [20] }
        rejects { $0.links[2] = [6]; $0.links[6] = [20] }
        rejects { $0.links[2] = [12]; $0.links[12] = [20] }
        rejects { $0.links[2] = [7]; $0.links[7] = [20] }
        rejects { $0.links[2] = Array(repeating: 20, count: 1_281) }
        rejects { $0.titles[21] = String(repeating: "x", count: 241) }
        rejects { $0.titles[21] = "Hidden\u{202e}host" }
        rejects { $0.frames[21] = CGRect(x: 300, y: 130, width: 110, height: 30) }
        rejects { $0.frames[20] = CGRect(x: 10, y: 200, width: 110, height: 30) }
        let changed = example()
        changed.addresses[21] = "https://www.parks.gov.au/other"
        let reread = try BrowserManual.collectResults(changed)
        precondition(single != reread)
        print("Offline Chrome result visibility, ordering, scope and destination checks passed")
    }

    @MainActor private static func checkRevisions() async {
        let caret = NSRange(location:2,length:0), full = NSRange(location:0,length:3)
        for (source,selection,undo,valid) in [
            ("red",caret,false,true),("red",full,true,false),("Red",full,true,true),
            ("Red",NSRange(location:1,length:2),false,false),("Red",NSRange(location:4,length:0),false,false),
            ("Re",caret,false,false),("Red ",caret,false,false)
        ] {
            precondition(BrowserManual.revisionAllowed(value:"Red",spoken:source,selection:selection,undo:undo) == valid)
        }
        for (initial,validAfter,successful,readback,expected) in [
            (caret,true,true,"Blue",BrowserManual.CanvaOutcome.verified),
            (full,true,true,"Blue",.verified), (caret,false,true,"Blue",.selectionChanged),
            (caret,true,false,"Blue",.uncertain), (caret,true,true,"BLUE",.uncertain)
        ] {
            var selections = 0, writes = 0
            let outcome = await BrowserManual.commitRevision(previous:"Red",replacement:"Blue",selection:initial,
                current:{ $0 == caret || ($0 == full && validAfter) },
                select:{ selections += 1; return true },send:{ writes += 1; return successful },readback:{ readback })
            precondition(outcome == expected && selections == (initial == caret ? 1 : 0))
            precondition(writes == (validAfter ? 1 : 0))
        }
        let cancelled = await BrowserManual.commitRevision(previous:"Red",replacement:"Blue",selection:caret,
            current:{ _ in false },select:{ preconditionFailure() },send:{ preconditionFailure() },readback:{ nil })
        precondition(cancelled == .mismatch)
        print("Canva full-field replacement, exact undo, changed selection and uncertain writes passed")
    }

    @MainActor private static func checkWrites() async {
        for (allowed,previous,sent,result,expected) in [
            (true,"",true,"Café",BrowserManual.CanvaOutcome.verified),
            (false,"",true,"Café",.placeholder), (true,"Café",true,"Café",.placeholder),
            (true,"",false,"Café",.uncertain), (true,"",true,"Cafe\u{301}",.uncertain),
            (true,"",true,"Different",.uncertain)
        ] {
            var writes = 0, reads = 0
            let outcome = await BrowserManual.commitCanva(text:"Café",previous:previous,authorised:{ allowed },
                send:{ writes += 1; return sent },readback:{ reads += 1; return result })
            precondition(outcome == expected && writes == (expected == .placeholder ? 0 : 1))
            precondition(reads == (sent ? writes : 0))
        }
        let cancelled = Task { @MainActor in
            await BrowserManual.commitCanva(text:"Hello",previous:"",authorised:{ true },
                send:{ preconditionFailure("Cancelled write") },readback:{ nil })
        }
        cancelled.cancel()
        let outcome = await cancelled.value
        precondition(outcome == .placeholder)
        print("Canva cancellation, single write, timeout and exact UTF-16 readback passed")
    }

    static func main() async throws {
        await checkWrites()
        await checkRevisions()
        try checkResults()
        try checkCanvaArrival()
        try checkTemplates()
        try checkControls()
        try checkCanvaInsertion()
        try checkCanvaDownload()
        try checkLocalSearch()
        try checkSpokenToolbar()
        try checkButtonBinding()
        try checkGuideFocus()
        try checkPointerEvidence()
        try checkPageStamp()
        try checkResultFocus()
        try checkActionObservation()
        let example = Fixture()
        example.bundle = "com.google.Chrome"
        example.active = 4
        let result = try BrowserManual.collect(example)
        precondition(result?.name == "guide.example · Open the piano roll." && example.reads == 2)
        precondition(example.values == [4,9])
        precondition(result?.reference.passages.map(\.text) == ["Open the piano roll.", "Adjust the notes."])
        precondition(BrowserManual.requirement(for: "com.apple.Safari") != nil)
        precondition(BrowserManual.requirement(for: "com.google.Chrome") != nil)
        precondition(BrowserManual.requirement(for: "com.google.Chrome.fake") == nil)
        for raw in ["file:///tmp/a", "http://guide.example", "https://user:pass@guide.example",
                    "https://127.0.0.1", "https://localhost", "javascript:x", "https://bad..example"] {
            precondition(BrowserManual.host(raw) == nil)
        }
        func reject(_ mutate: (Fixture) -> Void) {
            let tree = Fixture()
            tree.bundle = "com.google.Chrome"
            mutate(tree)
            let response = try? BrowserManual.collect(tree)
            precondition(response == nil)
        }
        // "Use this guide" goes through the shared private-window gate (PrivateWindow.mayRead).
        let named = Fixture()
        named.bundle = "com.google.Chrome"
        named.active = 4
        named.roles[1] = "AXToolbar"; named.links[1] = [30]; named.roles[30] = "AXPopUpButton"; named.titles[30] = "Sam"
        let namedResult = try BrowserManual.collect(named)
        precondition(namedResult != nil, "an ordinary Chrome profile button is read")
        reject { $0.roles[1] = "AXToolbar"; $0.links[1] = [30]; $0.roles[30] = "AXPopUpButton"; $0.titles[30] = "Incognito (2)" }
        reject { $0.roles[1] = "AXToolbar"; $0.links[1] = [30]; $0.roles[30] = "AXButton"; $0.descriptions[30] = "Guest" }
        reject { $0.links[1] = Array(repeating: 8, count: 300) }
        reject { $0.bundle = "com.apple.Safari" }
        reject { $0.bundle = "org.mozilla.firefox" }
        reject { $0.bundle = "company.thebrowser.Browser" }
        reject { $0.bundle = "org.torproject.torbrowser" }
        // Outside English: Chrome's own strings for Czech, Polish and German, and a copy the table does not cover.
        reject { $0.roles[1] = "AXToolbar"; $0.links[1] = [30]; $0.roles[30] = "AXButton"; $0.descriptions[30] = "Anonymní režim" }
        reject { $0.roles[1] = "AXToolbar"; $0.links[1] = [30]; $0.roles[30] = "AXButton"; $0.descriptions[30] = "Gość" }
        reject { $0.title = "Beispiel (anonym)" }
        reject { $0.roles[1] = "AXToolbar"; $0.links[1] = [30]; $0.roles[30] = "AXButton"; $0.descriptions[30] = "Anonymní (2)" }
        reject { $0.roles[1] = "AXToolbar"; $0.links[1] = [30]; $0.roles[30] = "AXButton"; $0.descriptions[30] = "Jste v\u{00A0}anonymním režimu" }
        reject { $0.roles[1] = "AXToolbar"; $0.links[1] = [30]; $0.roles[30] = "AXButton"; $0.descriptions[30] = "Anonymní režim, tlačítko" }
        reject { $0.locales = ["en", "ga"] }
        reject { $0.locales = nil }
        reject { $0.version = nil }
        reject { $0.version = String((PrivateWindow.major($0.version) ?? 0) + PrivateWindow.chromiumMargin + 1) + ".0.0.0" }
        reject { $0.bundle = "com.microsoft.edgemac" }
        reject { $0.bundle = "com.brave.Browser"; $0.title = "Example (Private)" }
        reject { $0.bundle = "com.openai.atlas" }
        reject { $0.bundle = "ai.perplexity.comet" }
        // A browser is an app that declares itself an http or https handler, or one whose Info.plist could not be
        // read and that shows a web area. Electron apps with their own schemes are read as before.
        reject { $0.bundle = "com.example.newbrowser"; $0.urlHandler = .declaresWeb }
        reject { $0.bundle = ""; $0.urlHandler = .unreadable }
        for (bundle, handler) in [("com.apple.mail", PrivateWindow.URLHandler.notWeb),
                                  ("com.tinyspeck.slackmacgap", .notWeb), ("com.microsoft.VSCode", .notWeb)] {
            let app = Fixture()
            app.bundle = bundle
            app.urlHandler = handler
            precondition(BrowserManual.mayRead(app, window: 0), "an app showing its own web view is read: " + bundle)
            precondition(!app.keyReads.contains { $0.0 != 0 }, "an ordinary app is judged by its window only: " + bundle)
        }
        let unknown = Fixture()
        unknown.bundle = "com.example.mystery"
        unknown.urlHandler = .unreadable
        precondition(!BrowserManual.mayRead(unknown, window: 0), "an unreadable Info.plist with a web area is never read")
        precondition(!unknown.keyReads.contains { $0.1 != "AXRole" && $0.1 != "AXSubrole" && $0.0 != 0 },
                     "the web area search reads roles only")
        reject { $0.active = 5 }
        reject { $0.active = 7 }
        reject { $0.active = 1 }
        reject { $0.active = 6 }
        reject { $0.privateMode = true }
        reject { $0.title = "New Incognito window" }
        reject { $0.title = "Private Browsing" }
        reject { $0.title = "Example - Google Chrome (Incognito)" }
        reject { $0.links[0] = [1,2,7] }
        reject { $0.links[0] = [1] }
        reject { $0.links[2] = Array(repeating: 3, count: 641) }
        reject { $0.secondURL = "https://guide.example/other" }
        reject { $0.changedWindow = true }
        reject { $0.links[3] = [3] }
        let cancelled = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try BrowserManual.searchTarget(Fixture()); fatalError("Search cancellation ignored") }
            catch is CancellationError {}
            do { _ = try BrowserManual.noSearchResults(Fixture(),window:0); fatalError("Status cancellation ignored") }
            catch is CancellationError {}
            do { _ = try BrowserManual.collect(Fixture()); fatalError("Cancellation ignored") }
            catch is CancellationError {}
            do { _ = try BrowserManual.collectResults(Fixture()); fatalError("Result cancellation ignored") }
            catch is CancellationError {}
        }
        try await cancelled.value
        print("Offline browser guide checks passed for focus, privacy, scope, bounds and cancellation")
    }
}
