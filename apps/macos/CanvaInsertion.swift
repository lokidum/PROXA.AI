import AppKit
import Carbon

extension BrowserManual {
    enum CanvaOutcome: String {
        case unavailable = "Check the Canva page and Text panel"
        case downloadRequested = "Download requested. Check Chrome"
        case checkDownload = "Check Canva download settings and file type"
        case sent = "Sent to Canva"
        case placeholder = "Check the new box. No text sent"
        case uncertain = "Check Canva before repeating"
        case selectionChanged = "Check Canva. Text may still be selected"
        case mismatch = "Check the focused box and original words"
        case restored = "Original Canva text restored"
        case revised = "Text verified. Say “Proxa undo Canva edit”"
        case expired = "No matching Canva edit to undo"
        case verified = "Text verified in Canva"
    }

    struct CanvaInventory<Node: Equatable> {
        let original: [Node]
        let page: Node
        let frame: CGRect
    }

    private static func designPage<T: Tree>(_ tree: T, _ node: T.Node) throws -> Bool {
        guard try tree.text(node,"AXRole") == "AXGroup", try safe(tree,node),
              try !tree.flag(node,"AXModal"), try tree.text(node,"AXSubrole")?.contains("Dialog") != true,
              let name = try tree.text(node,"AXTitle") ?? tree.text(node,"AXDescription"),
              name.utf8.count <= 32 else { return false }
        return name.range(of:#"^Page [1-9][0-9]{0,3}( of [1-9][0-9]{0,3})?$"#,
                          options:.regularExpression) == name.startIndex..<name.endIndex
    }

    // Capture every existing handle, including hidden elements. Do not sample
    // document values or infer newness from a focus change alone.
    static func canvaInventory<T: Tree>(_ tree:T, area:T.Node) throws -> CanvaInventory<T.Node>? {
        guard let viewport = try tree.frame(area) else { return nil }
        var nodes = [area], index = 0
        var page: (T.Node,CGRect)?
        while index < nodes.count {
            try Task.checkCancellation()
            let node = nodes[index]
            index += 1
            guard let role = try tree.text(node,"AXRole") else { return nil }
            if node != area && role == "AXWebArea" { continue }
            if role == "AXGroup", let frame = try tree.frame(node), !frame.isEmpty,
               viewport.intersects(frame), try designPage(tree,node) {
                guard page == nil else { return nil }
                page = (node,frame)
            }
            nodes += try tree.children(node,limit:2048-nodes.count)
        }
        guard let page else { return nil }
        return CanvaInventory(original:nodes,page:page.0,frame:page.1)
    }

    static func designField<T: Tree>(_ tree:T, field:T.Node, area:T.Node, inventory:CanvaInventory<T.Node>,
                                     viewport:CGRect) throws -> CGRect? {
        guard !inventory.original.contains(field) else { return nil }
        return try validatedField(tree,field:field,area:area,inventory:inventory,viewport:viewport)
    }

    static func validatedField<T: Tree>(_ tree:T, field:T.Node, area:T.Node, inventory:CanvaInventory<T.Node>,
                                        viewport:CGRect) throws -> CGRect? {
        guard try tree.text(field,"AXRole") == "AXTextArea",
              try tree.text(field,"AXDOMTag")?.lowercased() == "div",
              try tree.flag(field,"AXEnabled"), try tree.flag(field,"AXFocused"),
              try !tree.flag(field,"AXHidden"), try !tree.flag(field,"AXModal"),
              (try tree.text(field,"AXSubrole") ?? "").isEmpty,
              let frame = try tree.frame(field), !frame.isEmpty, viewport.contains(frame),
              inventory.frame.contains(frame) else { return nil }
        let permitted = ["", "text", "heading", "text box", "add a heading", "your paragraph text", "add a text box"]
        for key in ["AXTitle","AXDescription","AXPlaceholderValue","AXHelp"] {
            guard permitted.contains(try tree.text(field,key)?.lowercased() ?? "") else { return nil }
        }
        var cursor = field
        var pageFound = false, mainFound = false
        for _ in 0..<24 {
            guard let parent = try tree.parent(cursor) else { return nil }
            if parent == area { return pageFound && mainFound ? frame : nil }
            guard let role = try tree.text(parent,"AXRole"),
                  ["AXGroup","AXLandmark","AXScrollArea","AXSection"].contains(role),
                  try safe(tree,parent), try !tree.flag(parent,"AXModal"),
                  !["dialog","aside","nav","header","footer"].contains(try tree.text(parent,"AXDOMTag")?.lowercased() ?? "")
            else { return nil }
            for key in ["AXTitle","AXDescription"] {
                guard let name = try tree.text(parent,key) else { continue }
                guard name.utf8.count <= 128, !["comment","reply","chat","search","message","notes","caption","prompt"]
                    .contains(where:name.lowercased().contains) else { return nil }
            }
            let subrole = try tree.text(parent,"AXSubrole") ?? ""
            guard ["","AXLandmarkMain","AXLandmarkRegion"].contains(subrole) else { return nil }
            if parent == inventory.page {
                guard try designPage(tree,parent), try tree.frame(parent) == inventory.frame else { return nil }
                pageFound = true
            } else if pageFound && subrole == "AXLandmarkMain" { mainFound = true }
            cursor = parent
        }
        return nil
    }

    static func replaceable(_ value:String, selection:NSRange, action:CanvaControl) -> Bool {
        guard selection.location == 0, selection.length == value.utf16.count else { return false }
        switch action {
        case .heading: return value.isEmpty || value == "Add a heading"
        case .textBox: return value.isEmpty || value == "Your paragraph text" || value == "Add a text box"
        default: return false
        }
    }

    private struct Field: @unchecked Sendable {
        let node: AXUIElement
        let frame: CGRect
        let window: CGRect
        let value: String
    }

    private enum Lookup: @unchecked Sendable {
        case waiting, settling(AXUIElement), ready(Field)
    }

    static func visibleText(_ tree:LiveTree, focus:AXUIElement, rect:CGRect) throws -> String? {
        let app = AXUIElementCreateApplication(tree.pid)
        var hit: AXUIElement?
        guard AXUIElementSetMessagingTimeout(app,tree.timeout) == .success,
              AXUIElementCopyElementAtPosition(app,Float(rect.midX),Float(rect.midY),&hit) == .success,
              let hit else { return nil }
        if hit != focus {
            guard try tree.text(hit,"AXRole") == "AXStaticText", try tree.parent(hit) == focus else { return nil }
        }
        guard let count = try tree.attribute(focus,"AXNumberOfCharacters") as? Int, (0...240).contains(count),
              let value = try tree.text(focus,"AXValue"), count == value.utf16.count else { return nil }
        return value
    }

    private static func inspect(_ tree:LiveTree, binding:CanvaPageBinding, inventory:CanvaInventory<AXUIElement>,
                                action:CanvaControl, previous:AXUIElement, button:AXUIElement,
                                expected:AXUIElement? = nil) throws -> Lookup? {
        let (window,focus) = try tree.focused()
        guard window == binding.window, try !tree.flag(window,"AXModal"),
              try !tree.flag(window,"AXMinimized"), try !tree.flag(binding.area,"AXBusy"),
              try tree.text(binding.area,"AXURL") == binding.address, try safe(tree,binding.area),
              let win = try tree.frame(window), let bounds = try tree.frame(binding.area),
              win.intersection(bounds) == binding.viewport else { return nil }
        if focus == previous || focus == button || focus == binding.area { return .waiting }
        guard expected == nil || expected == focus,
              let rect = try designField(tree,field:focus,area:binding.area,inventory:inventory,viewport:binding.viewport)
        else { return nil }
        guard let value = try visibleText(tree,focus:focus,rect:rect) else { return nil }
        if expected == nil {
            var settable = DarwinBoolean(false)
            var range = CFRange()
            guard try tree.text(focus,"AXRole") == "AXTextArea",
                  AXUIElementIsAttributeSettable(focus,kAXSelectedTextAttribute as CFString,&settable) == .success,
                  settable.boolValue, let raw = try tree.attribute(focus,"AXSelectedTextRange"),
                  CFGetTypeID(raw) == AXValueGetTypeID(), AXValueGetValue(raw as! AXValue,.cfRange,&range),
                  range.location >= 0, range.length >= 0 else { return nil }
            if !replaceable(value,selection:NSRange(location:range.location,length:range.length),action:action) {
                guard range.length == 0, replaceable(value,selection:NSRange(location:0,length:value.utf16.count),action:action)
                else { return nil }
                return .settling(focus)
            }
        }
        return .ready(Field(node:focus,frame:rect,window:win.integral,value:value))
    }

    // No retry after a timeout. Chrome may already have applied the change.
    @MainActor static func commitCanva(text:String, previous:String, authorised:()->Bool,
                                       send:()->Bool, readback:() async -> String?) async -> CanvaOutcome {
        guard !Task.isCancelled, !text.isEmpty, text.utf16.count <= 240,
              !previous.utf16.elementsEqual(text.utf16), authorised() else { return .placeholder }
        guard send(), !Task.isCancelled, let value = await readback(), !Task.isCancelled,
              value.utf16.elementsEqual(text.utf16) else { return .uncertain }
        return .verified
    }

    @MainActor static func fillCanva(action:CanvaControl,text:String,binding:CanvaPageBinding,pid:pid_t,
                                    inventory:CanvaInventory<AXUIElement>,previousFocus:AXUIElement,button:AXUIElement,
                                    authorised:@escaping @MainActor (CGPoint,CGRect)->Bool) async -> CanvaOutcome {
        guard editorAddress(binding.address), !text.isEmpty, text.utf16.count <= 240 else { return .placeholder }
        let until = ContinuousClock.now.advanced(by:.milliseconds(900))
        var pinned: AXUIElement?
        while !Task.isCancelled && ContinuousClock.now < until {
            let result: Lookup? = await readPage(pid:pid,chromeOnly:true) { tree in
                try inspect(tree,binding:binding,inventory:inventory,action:action,previous:previousFocus,button:button)
            }
            guard let result, !Task.isCancelled, ContinuousClock.now < until else { return .placeholder }
            switch result {
            case .settling(let node):
                guard pinned == nil || pinned == node else { return .placeholder }
                pinned = node
                do { try await Task.sleep(for:.milliseconds(60)) } catch { return .placeholder }
            case .waiting:
                guard pinned == nil else { return .placeholder }
                do { try await Task.sleep(for:.milliseconds(60)) } catch { return .placeholder }
            case .ready(let target):
                let point = CGPoint(x:target.frame.midX,y:target.frame.midY)
                let tree = LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(32)),timeout:0.004)
                guard pinned == nil || pinned == target.node, authorised(point,target.window),
                      case .ready(let fresh) = try? inspect(tree,binding:binding,inventory:inventory,action:action,
                                                           previous:previousFocus,button:button),
                      fresh.node == target.node, fresh.frame == target.frame, fresh.window == target.window,
                      fresh.value == target.value else { return .placeholder }
                return await commitCanva(text:text,previous:target.value,authorised:{
                    guard authorised(point,target.window),
                          (try? tree.text(binding.area,"AXURL")) == binding.address,
                          let final = try? tree.focused(), final.window == binding.window, final.focus == target.node
                    else { return false }
                    return !Task.isCancelled && ContinuousClock.now < min(tree.deadline,until)
                },send:{
                    AXUIElementSetAttributeValue(target.node,kAXSelectedTextAttribute as CFString,text as CFString) == .success
                },readback:{
                    let value: String? = await readPage(pid:pid,chromeOnly:true) { reader in
                        guard case .ready(let after) = try inspect(reader,binding:binding,inventory:inventory,action:action,
                                                                   previous:previousFocus,button:button,expected:target.node)
                        else { return nil }
                        return after.value
                    }
                    return authorised(point,target.window) ? value : nil
                })
            }
        }
        return .placeholder
    }
}
