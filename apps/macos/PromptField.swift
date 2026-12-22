import AppKit
import Carbon

/// Read-only prompt guidance. This proof is deliberately unrelated to the
/// clickable toolbar lease. Never fetch a field value, selection or screenshot.
enum PromptField {
    static let label = "Prompt"

    static func requested(_ phrase:String) -> Bool {
        let text = phrase.replacingOccurrences(of:"’",with:"'")
        if ["where is the prompt","where is the prompt box","where is the prompt field",
            "point to the prompt box","circle the prompt field"].contains(text) { return true }
        guard let prefix = ["where do i ","where can i ","where should i "].first(where:text.hasPrefix) else { return false }
        let rest = String(text.dropFirst(prefix.count))
        guard let verb = ["write ","type ","enter ","put "].first(where:rest.hasPrefix) else { return false }
        let object = String(rest.dropFirst(verb.count))
        guard let noun = ["a prompt","the prompt","my prompt"].first(where:object.hasPrefix) else { return false }
        return [""," here"," on this screen"," on my screen"," in this app"," in this window",
                " on what's open on my screen right now"," on what is open on my screen right now",
                " on what's open on my screen"," on what is open on my screen"].contains(String(object.dropFirst(noun.count)))
    }

    private static func recognised(_ raw:String) -> Bool {
        guard raw.utf8.count <= 72, raw.rangeOfCharacter(from:.controlCharacters) == nil else { return false }
        let text = raw.lowercased().trimmingCharacters(in:.whitespaces)
            .trimmingCharacters(in:CharacterSet(charactersIn:".…"))
        return ["prompt","ai prompt","prompt input","prompt box","prompt field","enter a prompt","enter your prompt",
                "type a prompt","write a prompt","ask anything","ask chatgpt","message chatgpt",
                "ask gemini","message claude","ask copilot","describe your idea","describe your design"].contains(text)
    }

    struct Match<Node:Equatable>: Equatable {
        let window:Node
        let focus:Node
        let bounds:CGRect
        let path:[Node]
        let frame:CGRect
        let role:String
        let labels:[String]
        let address:String?
    }

    private static let containers:Set<String> = ["AXGroup","AXToolbar","AXRadioGroup","AXSplitGroup","AXScrollArea","AXLayoutArea","AXTabGroup",
        "AXList","AXListItem","AXSection","AXLandmark","AXForm","AXArticle","AXWebArea"]
    private static let secure:Set<String> = ["AXSecureTextField","AXSecureTextArea"]

    private static func match<T:BrowserManual.ToolbarTree>(_ tree:T, chrome:Bool, named:String? = nil,nativeOnly:Bool = false) throws -> Match<T.Node>? {
        try scan(tree,chrome:chrome,named:named,nativeOnly:nativeOnly)?.first
    }

    private static func scan<T:BrowserManual.ToolbarTree>(_ tree:T, chrome:Bool, named:String? = nil,
        nativeOnly:Bool = false, discover:Bool = false) throws -> [Match<T.Node>]? {
        let (window,focus) = try tree.focused()
        guard try tree.owned(window), try tree.owned(focus),
              try tree.text(window,"AXRole") == "AXWindow", try tree.text(window,"AXSubrole") == "AXStandardWindow",
              try !tree.flag(window,"AXMinimized"), BrowserManual.mayRead(tree,window:window),
              let bounds = try tree.frame(window),
              let role = try tree.text(focus,"AXRole"), !secure.contains(role),
              !secure.contains(try tree.text(focus,"AXSubrole") ?? "") else { return nil }
        var stack = [(window,[window],bounds)]
        var budget = 320
        var results = [Match<T.Node>]()
        var area:T.Node?
        var address:String?
        while let (parent,path,clip) = stack.popLast() {
            try Task.checkCancellation()
            guard path.count <= 24, try tree.containerEnabled(parent), try !tree.flag(parent,"AXHidden"),
                  try !tree.flag(parent,"AXModal"), try !tree.flag(parent,"AXBusy") else { return nil }
            let children = try tree.children(parent,limit:min(96,budget))
            budget -= children.count
            for child in children {
                guard try tree.owned(child), let role = try tree.text(child,"AXRole") else { return nil }
                if try tree.flag(child,"AXHidden") { continue }
                guard !["AXSheet","AXDialog","AXSystemDialog"].contains(role), !secure.contains(role),
                      try !tree.flag(child,"AXModal") else { return nil }
                let input = role == "AXTextField" || role == "AXTextArea"
                let field = input || ((discover || named != nil) && ["AXButton","AXMenuButton","AXRadioButton","AXCheckBox"].contains(role))
                guard field || containers.contains(role) else { continue }
                guard !path.contains(child), try tree.parent(child) == parent else { return nil }
                let sub = try tree.text(child,"AXSubrole") ?? ""
                guard !secure.contains(sub), !sub.contains("Dialog") else { return nil }
                let tag = try tree.text(child,"AXDOMTag")?.lowercased() ?? ""
                guard !["iframe","frame"].contains(tag) else { return nil }
                if role == "AXWebArea" {
                    if nativeOnly { continue }
                    guard chrome, area == nil, let url = try tree.text(child,"AXURL"),
                          BrowserManual.host(url) != nil else { return nil }
                    area = child
                    address = url
                }
                guard let rect = try tree.frame(child), rect.intersects(clip) else { continue }
                if !field {
                    stack.append((child,path + [child],clip.intersection(rect)))
                    continue
                }
                if nativeOnly && (input || !tag.isEmpty) { continue }
                guard !chrome || nativeOnly || area.map(path.contains) == true, sub.isEmpty || sub == "AXTextEntryArea",
                      try tree.flag(child,"AXEnabled"), try !tree.flag(child,"AXBusy") else { continue }
                if discover && input { continue }
                if input {
                    guard try tree.writable(child) || tree.flag(child,"AXEditable") else { continue }
                }
                let keys = input ? ["AXTitle","AXDescription","AXPlaceholderValue"] : ["AXTitle","AXDescription"]
                let labels = try keys.compactMap { try tree.text(child,$0) }
                    .filter { !$0.isEmpty }
                func matches(_ text:String) -> Bool {
                    if let named { return SpokenLabel.key(text) == named }
                    return recognised(text)
                }
                if discover {
                    guard let first = labels.first, let key = SpokenLabel.key(first),
                          labels.allSatisfy({ SpokenLabel.key($0) == key }), clip.contains(rect) else { continue }
                    guard results.count < 20 else { return nil }
                } else {
                    guard labels.contains(where:matches) else { continue }
                    guard results.isEmpty, labels.allSatisfy(matches), clip.contains(rect) else { return nil }
                }
                results.append(Match(window:window,focus:focus,bounds:bounds,path:path + [child],frame:rect,
                               role:role,labels:labels,address:address))
            }
        }
        guard !results.isEmpty else { return nil }
        var node = focus
        let root = area ?? window
        for _ in 0..<24 {
            if node == root { break }
            guard try tree.owned(node), let parent = try tree.parent(node) else { return nil }
            node = parent
        }
        guard node == root else { return nil }
        if let area, try tree.text(area,"AXURL") != address { return nil }
        return results
    }

    struct Options: @unchecked Sendable, Equatable {
        let matches:[Match<AXUIElement>]
    }

    /// AX identities stay here. Only short button labels enter the local classifier.
    @MainActor static func suggest(_ goal:String,origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset) async -> Proof? {
        let pid = origin.pid, chrome = origin.bundle == "com.google.Chrome"
        func current() -> Bool {
            !Task.isCancelled && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
            MacWorkspace().active == origin && binding.isCurrent(for:pid) && LearningScreen.resourceApp(pid) != nil
        }
        guard current(), TaskMatcher.available else { return nil }
        let lookup:@Sendable () throws -> Options? = {
            let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(650)),timeout:0.018)
            guard try onset.matches(tree), let matches = try scan(tree,chrome:chrome,discover:true),
                  matches.first?.focus == onset.focus.focus, matches.first?.window == onset.focus.window,
                  onset.focus.area.map({ matches.first?.path.contains($0) == true }) ?? true,
                  try onset.matches(tree),
                  matches.first?.bounds.integral == binding.window.bounds.integral,
                  ContinuousClock.now < tree.deadline else { return nil }
            return Options(matches:matches)
        }
        let options:Options?
        if chrome {
            options = await BrowserManual.readPage(pid:pid,chromeOnly:true) { _ in try lookup() }
        } else {
            let worker = Task.detached(priority:.userInitiated,operation:lookup)
            options = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        }
        guard let options, current() else { return nil }
        let labels = options.matches.compactMap { $0.labels.first.flatMap(SpokenLabel.key) }
        guard labels.count == options.matches.count else { return nil }
        let id = await TaskMatcher.control(goal,labels)
        guard current(), id > 0, id <= labels.count,
              let proof = await locate(origin,binding:binding,onset:onset,named:labels[id-1],expected:options),
              proof.match == options.matches[id-1], current() else { return nil }
        return proof
    }

    struct Proof: @unchecked Sendable, Equatable {
        let options:Options?
        let match:Match<AXUIElement>
        let frame:CGRect
    }

    // A hit test is part of the same read as the attribute checks. A transport
    // timeout may restart that read, but a different hit must end it immediately.
    private static func hitSucceeded(_ code:AXError,classify:Bool) throws -> Bool {
        if classify && code == .cannotComplete { throw BrowserManual.ReadTimeout() }
        return code == .success
    }

    private static func nativeRead<T>(retry:Bool,until deadline:ContinuousClock.Instant,
                                      lookup:() throws -> T?) throws -> T? {
        do { return try lookup() }
        catch is BrowserManual.ReadTimeout {
            guard retry, !Task.isCancelled, ContinuousClock.now < deadline else { return nil }
            #if DEBUG
            if CommandLine.arguments.contains("--guide-fixture") { print("Retrying timed out native control read") }
            #endif
            return try lookup()
        }
    }

    private static func rejected(_ reason:StaticString) -> Proof? {
        #if DEBUG
        if !Task.isCancelled, CommandLine.arguments.contains("--guide-fixture") {
            print("Control proof unavailable",reason)
        }
        #endif
        return nil
    }

    private static func inspect(_ tree:BrowserManual.LiveTree,chrome:Bool,top:CGFloat,bounds:CGRect,named:String?,nativeOnly:Bool,expected:Options?) throws -> Proof? {
        let result:Match<AXUIElement>
        if let expected {
            guard let named, let fresh = try scan(tree,chrome:chrome,discover:true),
                  fresh == expected.matches else { return rejected("candidates") }
            let matching = fresh.filter { $0.labels.first.flatMap(SpokenLabel.key) == named }
            guard matching.count == 1, let only = matching.first else { return nil }
            result = only
        } else {
            guard let found = try match(tree,chrome:chrome,named:named,nativeOnly:nativeOnly) else { return nil }
            result = found
        }
        guard result.bounds.integral == bounds.integral,
              let field = result.path.last, let owner = try tree.attribute(field,"AXWindow"),
              CFEqual(owner,result.window) else { return nil }
        let app = AXUIElementCreateApplication(tree.pid)
        let rect = result.frame
        try tree.prepare(app)
        var hit:AXUIElement?
        let status = AXUIElementCopyElementAtPosition(app,Float(rect.midX),Float(rect.midY),&hit)
        guard try hitSucceeded(status,classify:tree.classifyTimeouts),
              let hit, try tree.owned(hit) else { return rejected("hit") }
        if hit != field {
            guard try tree.parent(hit) == field, try tree.text(hit,"AXRole") == "AXStaticText" else { return rejected("hit identity") }
        }
        let end = try tree.focused()
        guard end.window == result.window, end.focus == result.focus,
              try tree.frame(end.window) == result.bounds, try tree.frame(field) == rect,
              try tree.flag(field,"AXEnabled"), try !tree.flag(field,"AXHidden"),
              ContinuousClock.now < tree.deadline else { return nil }
        return Proof(options:expected,match:result,frame:CGRect(x:rect.minX,y:top-rect.maxY,width:rect.width,height:rect.height))
    }

    @MainActor static func locate(_ origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,named:String? = nil,nativeOnly:Bool = false,expected:Options? = nil) async -> Proof? {
        let pid = origin.pid
        func current() -> Bool {
            !Task.isCancelled && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
            MacWorkspace().active == origin && binding.isCurrent(for:pid) && LearningScreen.resourceApp(pid) != nil
        }
        guard current(), let top = binding.displays.first?.frame.maxY else { return nil }
        let chrome = origin.bundle == "com.google.Chrome"
        let proof:Proof?
        let budget = ContinuousClock.now.advanced(by:.milliseconds(650))
        let lookup:@Sendable () throws -> Proof? = {
            let tree = BrowserManual.LiveTree(pid:pid,deadline:chrome ? .now.advanced(by:.milliseconds(650)) : budget,timeout:0.018,
                                              classifyTimeouts:!chrome && expected != nil)
            guard try onset.matches(tree) else { return rejected("initial focus") }
            guard let proof = try inspect(tree,chrome:chrome,top:top,bounds:binding.window.bounds,named:named,
                                          nativeOnly:nativeOnly,expected:expected),
                  proof.match.window == onset.focus.window, proof.match.focus == onset.focus.focus,
                  // Native toolbar controls are siblings of the page. The page
                  // itself must still agree with both focus samples.
                  nativeOnly || (onset.focus.area.map({ proof.match.path.contains($0) }) ?? true),
                  try onset.matches(tree), ContinuousClock.now < tree.deadline else { return rejected("inspection or final focus") }
            return proof
        }
        if chrome {
            proof = await BrowserManual.readPage(pid:pid,chromeOnly:true) { _ in try lookup() }
        } else {
            let worker = Task.detached(priority:.userInitiated) {
                try nativeRead(retry:expected != nil,until:budget,lookup:lookup)
            }
            proof = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        }
        guard let proof else { return rejected("lookup") }
        guard current() else { return rejected("window or access") }
        guard LearningScreen.guideFrame(origin:origin,id:binding.window.id,bounds:proof.match.bounds,
                                        rect:proof.match.frame) == proof.frame else { return rejected("visibility or bounds") }
        return proof
    }
}

extension PromptField {
    private struct Fixture:BrowserManual.ToolbarTree {
        var duplicate = false
        var hidden = false
        var enabled = true
        var secureFocus = false
        var role = "AXTextArea"
        var label = "Enter your prompt…"
        var chrome = false
        var privateWindow = false
        var sibling = false
        /// A Chrome fixture names Chrome, so the shared private-window gate judges it as the browser it stands for.
        var bundle:String? { chrome ? "com.google.Chrome" : nil }
        var version:String? { chrome ? PrivateWindow.chromium["chrome"]?.version : nil }
        var locales:Set<String>? { chrome ? PrivateWindow.chromiumLocales("chrome") : nil }
        func focused() -> (window:Int,focus:Int) { (0,1) }
        func owned(_ node:Int) -> Bool { true }
        func containerEnabled(_ node:Int) -> Bool { true }
        func parent(_ node:Int) -> Int? { node == 1 || sibling ? 0 : 1 }
        func children(_ node:Int,limit:Int) -> [Int] { sibling ? (node == 0 ? [1,2] : []) : node == 0 ? [1] : duplicate ? [2,3] : [2] }
        func writable(_ node:Int) -> Bool { node >= 2 }
        func frame(_ node:Int) -> CGRect? { CGRect(x:0,y:0,width:200,height:60) }
        func flag(_ node:Int,_ key:String) -> Bool {
            key == "AXEnabled" ? enabled : key == "AXHidden" && node >= 2 && hidden
        }
        func text(_ node:Int,_ key:String) -> String? {
            precondition(key != "AXValue" && key != "AXSelectedText")
            switch key {
            case "AXRole": return node == 0 ? "AXWindow" : node == 1 ? (chrome ? "AXWebArea" : "AXGroup") : role
            case "AXSubrole": return node == 0 ? "AXStandardWindow" : node == 1 && secureFocus ? "AXSecureTextField" : nil
            case "AXURL": return "https://example.com/"
            case "AXTitle" where node == 0: return privateWindow ? "Incognito" : "Example"
            case "AXTitle" where node >= 2: return label
            case "AXPlaceholderValue": return label
            default: return nil
            }
        }
    }

    static func check() {
        func hitSequence(_ errors:[AXError],retry:Bool = true,expired:Bool = false) -> (Bool,Int) {
            var reads = 0
            let deadline = ContinuousClock.now.advanced(by:.seconds(expired ? -1 : 1))
            let found:Bool? = try? nativeRead(retry:retry,until:deadline) {
                defer { reads += 1 }
                return try hitSucceeded(errors[reads],classify:retry)
            }
            return (found == true,reads)
        }
        precondition(hitSequence([.cannotComplete,.success]) == (true,2))
        precondition(hitSequence([.cannotComplete,.cannotComplete]) == (false,2))
        precondition(hitSequence([.cannotComplete],expired:true) == (false,1))
        precondition(hitSequence([.cannotComplete],retry:false) == (false,1))
        precondition(hitSequence([.invalidUIElement]) == (false,1))
        precondition(hitSequence([.apiDisabled]) == (false,1))
        precondition(hitSequence([.cannotComplete,.noValue]) == (false,2))
        func accepts(_ tree:Fixture) -> Bool { (try? match(tree,chrome:tree.chrome)) != nil }
        func candidates(_ tree:Fixture) -> Int {
            (try? scan(tree,chrome:tree.chrome,discover:true))?.count ?? 0
        }
        precondition(candidates(Fixture()) == 0)
        precondition(candidates(Fixture(role:"AXButton",label:"Volume")) == 1)
        precondition(candidates(Fixture(role:"AXButton",label:"Password")) == 0)
        precondition(candidates(Fixture(secureFocus:true,role:"AXButton",label:"Volume")) == 0)
        precondition(candidates(Fixture(role:"AXButton",label:"Volume",chrome:true,privateWindow:true)) == 0)
        precondition(candidates(Fixture(hidden:true,role:"AXButton",label:"Volume")) == 0)
        precondition(candidates(Fixture(duplicate:true,role:"AXButton",label:"Volume")) == 2)
        precondition(!TaskMatcher.unique(1,task:"change size",labels:["page size","font size"]))
        precondition(!TaskMatcher.unique(2,task:"sound",labels:["volume","volume"]))
        precondition(!TaskMatcher.unique(Int.min,task:"sound",labels:["volume"]))
        precondition(TaskMatcher.unique(1,task:"sound",labels:["volume","crop"]))
        let custom = Fixture(role:"AXButton",label:"Colour balance",chrome:true)
        precondition((try? match(custom,chrome:true,named:"colour balance"))?.path.last == 2)
        precondition((try? match(custom,chrome:true,named:"brightness")) == nil)
        precondition((try? match(custom,chrome:true,named:"colour balance",nativeOnly:true)) == nil)
        let sibling = Fixture(role:"AXButton",label:"Colour balance",chrome:true,sibling:true)
        precondition((try? match(sibling,chrome:true,named:"colour balance",nativeOnly:true))?.path == [0,2])
        precondition((try? match(sibling,chrome:true,named:"colour balance")) == nil)
        let native = Fixture(role:"AXButton",label:"Colour balance")
        precondition((try? match(native,chrome:true,named:"colour balance",nativeOnly:true))?.path.last == 2)
        precondition(accepts(Fixture()) && accepts(Fixture(role:"AXTextField",chrome:true)))
        precondition(!accepts(Fixture(duplicate:true)) && !accepts(Fixture(hidden:true)))
        precondition(!accepts(Fixture(enabled:false)) && !accepts(Fixture(secureFocus:true)))
        precondition(!accepts(Fixture(role:"AXButton")) && !accepts(Fixture(label:"Password")))
        precondition(!accepts(Fixture(chrome:true,privateWindow:true)))
    }
}
