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
        let (window,focus) = try tree.focused()
        guard try tree.owned(window), try tree.owned(focus),
              try tree.text(window,"AXRole") == "AXWindow", try tree.text(window,"AXSubrole") == "AXStandardWindow",
              try !tree.flag(window,"AXMinimized"), try !tree.flag(window,"AXPrivateBrowsing"),
              try !tree.flag(window,"AXIncognito"), let bounds = try tree.frame(window),
              let role = try tree.text(focus,"AXRole"), !secure.contains(role),
              !secure.contains(try tree.text(focus,"AXSubrole") ?? "") else { return nil }
        if chrome {
            guard let title = try tree.text(window,"AXTitle")?.lowercased(),
                  !["incognito","private window","private browsing","private mode","inprivate"].contains(where:title.contains)
            else { return nil }
        }
        var stack = [(window,[window],bounds)]
        var budget = 320
        var result:Match<T.Node>?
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
                let field = input || (named != nil && ["AXButton","AXMenuButton","AXRadioButton","AXCheckBox"].contains(role))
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
                guard labels.contains(where:matches) else { continue }
                guard result == nil, labels.allSatisfy(matches), clip.contains(rect) else { return nil }
                result = Match(window:window,focus:focus,bounds:bounds,path:path + [child],frame:rect,
                               role:role,labels:labels,address:address)
            }
        }
        guard let result else { return nil }
        var node = focus
        let root = area ?? window
        for _ in 0..<24 {
            if node == root { break }
            guard try tree.owned(node), let parent = try tree.parent(node) else { return nil }
            node = parent
        }
        guard node == root else { return nil }
        if let area, try tree.text(area,"AXURL") != address { return nil }
        return result
    }

    struct Proof: @unchecked Sendable, Equatable {
        let match:Match<AXUIElement>
        let frame:CGRect
    }

    private static func inspect(_ tree:BrowserManual.LiveTree,chrome:Bool,top:CGFloat,bounds:CGRect,named:String?,nativeOnly:Bool) throws -> Proof? {
        guard let result = try match(tree,chrome:chrome,named:named,nativeOnly:nativeOnly), result.bounds.integral == bounds.integral,
              let field = result.path.last, let owner = try tree.attribute(field,"AXWindow"),
              CFEqual(owner,result.window) else { return nil }
        let app = AXUIElementCreateApplication(tree.pid)
        let rect = result.frame
        try tree.prepare(app)
        var hit:AXUIElement?
        guard AXUIElementCopyElementAtPosition(app,Float(rect.midX),Float(rect.midY),&hit) == .success,
              let hit, try tree.owned(hit) else { return nil }
        if hit != field {
            guard try tree.parent(hit) == field, try tree.text(hit,"AXRole") == "AXStaticText" else { return nil }
        }
        let end = try tree.focused()
        guard end.window == result.window, end.focus == result.focus,
              try tree.frame(end.window) == result.bounds, try tree.frame(field) == rect,
              try tree.flag(field,"AXEnabled"), try !tree.flag(field,"AXHidden"),
              ContinuousClock.now < tree.deadline else { return nil }
        return Proof(match:result,frame:CGRect(x:rect.minX,y:top-rect.maxY,width:rect.width,height:rect.height))
    }

    @MainActor static func locate(_ origin:AppIdentity,binding:ScreenBinding,named:String? = nil,nativeOnly:Bool = false) async -> Proof? {
        let pid = origin.pid
        func current() -> Bool {
            !Task.isCancelled && AXIsProcessTrusted() && !IsSecureEventInputEnabled() &&
            MacWorkspace().active == origin && binding.isCurrent(for:pid) && LearningScreen.resourceApp(pid) != nil
        }
        guard current(), let top = binding.displays.first?.frame.maxY else { return nil }
        let chrome = origin.bundle == "com.google.Chrome"
        let proof:Proof?
        let lookup:@Sendable () throws -> Proof? = {
            let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(650)),timeout:0.018)
            return try inspect(tree,chrome:chrome,top:top,bounds:binding.window.bounds,named:named,nativeOnly:nativeOnly)
        }
        if chrome {
            proof = await BrowserManual.readPage(pid:pid,chromeOnly:true) { _ in try lookup() }
        } else {
            let worker = Task.detached(priority:.userInitiated,operation:lookup)
            proof = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        }
        guard let proof, current(),
              LearningScreen.guideFrame(origin:origin,id:binding.window.id,bounds:proof.match.bounds,
                                        rect:proof.match.frame) == proof.frame else { return nil }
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
        func focused() -> (window:Int,focus:Int) { (0,1) }
        func owned(_ node:Int) -> Bool { true }
        func containerEnabled(_ node:Int) -> Bool { true }
        func parent(_ node:Int) -> Int? { node == 1 ? 0 : 1 }
        func children(_ node:Int,limit:Int) -> [Int] { node == 0 ? [1] : duplicate ? [2,3] : [2] }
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
        func accepts(_ tree:Fixture) -> Bool { (try? match(tree,chrome:tree.chrome)) != nil }
        let custom = Fixture(role:"AXButton",label:"Colour balance",chrome:true)
        precondition((try? match(custom,chrome:true,named:"colour balance"))?.path.last == 2)
        precondition((try? match(custom,chrome:true,named:"brightness")) == nil)
        precondition((try? match(custom,chrome:true,named:"colour balance",nativeOnly:true)) == nil)
        let native = Fixture(role:"AXButton",label:"Colour balance")
        precondition((try? match(native,chrome:true,named:"colour balance",nativeOnly:true))?.path.last == 2)
        precondition(accepts(Fixture()) && accepts(Fixture(role:"AXTextField",chrome:true)))
        precondition(!accepts(Fixture(duplicate:true)) && !accepts(Fixture(hidden:true)))
        precondition(!accepts(Fixture(enabled:false)) && !accepts(Fixture(secureFocus:true)))
        precondition(!accepts(Fixture(role:"AXButton")) && !accepts(Fixture(label:"Password")))
        precondition(!accepts(Fixture(chrome:true,privateWindow:true)))
    }
}
