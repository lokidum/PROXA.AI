import AppKit
import Carbon
import CryptoKit

/// A single reviewed native TextEdit edit. No pasteboard, key events, return
/// key, focus changes or compensating writes. Only the review sees the edit.
@MainActor enum AgentField {
    fileprivate struct State:Equatable {
        let document:DocumentState
        let digest:SHA256.Digest

        init?(_ value:String,_ selection:NSRange) {
            guard let state = DocumentState(value.utf16.count,selection),
                  let range = Range(selection,in:value),
                  range.lowerBound == value.endIndex || value.indices.contains(range.lowerBound),
                  range.upperBound == value.endIndex || value.indices.contains(range.upperBound) else { return nil }
            document = state
            digest = SHA256.hash(data:Data(value.utf8))
        }
    }

    fileprivate struct Edit {
        let before:State
        let after:State
        let detail:String
        let replacement:String?
        var key:String { replacement == nil ? "AXSelectedTextRange" : "AXSelectedText" }

        private static func safe(_ text:String) -> Bool {
            guard text.utf8.count <= 1024, RiskTier.label(text) != .blocked,
                  !text.contains("@"), !text.contains("://"),
                  !text.unicodeScalars.contains(where:{ $0.properties.isDefaultIgnorableCodePoint }),
                  text.range(of:#"(?i)\b(secret|token|password|pin|api[ _-]?key|verification code)\b|(?:\d[ -]?){6}"#,
                             options:.regularExpression) == nil else { return false }
            return true
        }

        init?(_ step:AgentStep,original:String,selection:NSRange) {
            guard Self.safe(original), let initial = State(original,selection) else { return nil }
            let count = initial.document.count
            let next:State?
            let description:String
            let text:String?
            switch step.op {
            case .type:
                guard let literal = step.text, Self.safe(literal),
                      WriteIdentity(original:original,text:literal,state:initial.document) != nil,
                      let insertion = Insertion(original,selection,literal), Self.safe(insertion.after)
                else { return nil }
                next = State(insertion.after,NSRange(location:NSMaxRange(insertion.range),length:0))
                description = "Insert \(String(reflecting:literal)) at UTF-16 offset \(selection.location) in the focused TextEdit draft."
                text = literal
            case .select:
                let range:NSRange
                if step.arguments.last == .word("all") {
                    range = NSRange(location:0,length:count)
                } else {
                    guard step.arguments.count == 3, case .number(let start) = step.arguments[1],
                          case .number(let length) = step.arguments[2] else { return nil }
                    range = NSRange(location:start,length:length)
                }
                guard range.length > 0, range != selection else { return nil }
                next = State(original,range)
                description = "Select \(range.length) UTF-16 units at offset \(range.location) in the focused TextEdit draft."
                text = nil
            case .clear:
                // Never select in one write and delete in another. A replacement
                // of the entire AXValue could also strip rich text formatting.
                guard count > 0, selection == NSRange(location:0,length:count) else { return nil }
                next = State("",NSRange(location:0,length:0))
                description = "Clear the entire selected TextEdit draft \(String(reflecting:original))."
                text = ""
            default: return nil
            }
            guard let next, description.count <= 240 else { return nil }
            before = initial
            after = next
            detail = description
            replacement = text
        }
    }

    @MainActor final class Proof {
        fileprivate let origin:AppIdentity
        fileprivate let binding:ScreenBinding
        fileprivate let onset:GuideOnset
        fileprivate let item:ScreenSnapshot.Element
        fileprivate let edit:Edit
        fileprivate let deadline:ContinuousClock.Instant
        fileprivate var consumed = false
        /// Set only for typing that `proxa.agent.act.wide` allowed outside a TextEdit draft.
        let wide:Bool
        private let wideDetail:String?
        var detail:String { wideDetail ?? edit.detail }
        /// The field's contents and selection as they were read for the card, as a digest that is compared in memory
        /// and never shown or logged. A re-read after a late approval must find exactly this (core/ReRead.swift).
        var stamp:String {
            let d = edit.before.document
            return "\(d.count):\(d.selection.location):\(d.selection.length):" + edit.before.digest.description
        }
        var risk:RiskTier { .consequential }
        /// The inverse of a verified wide insertion, recorded by the executor.
        var undo:AgentWide.Undo {
            guard wide, let text = edit.replacement, !text.isEmpty else { return .none }
            return .typed(text:text,at:edit.before.document.selection.location)
        }

        fileprivate init(origin:AppIdentity,binding:ScreenBinding,onset:GuideOnset,
                         item:ScreenSnapshot.Element,edit:Edit,deadline:ContinuousClock.Instant,wideDetail:String? = nil) {
            self.origin = origin
            self.binding = binding
            self.onset = onset
            self.item = item
            self.edit = edit
            self.deadline = deadline
            self.wideDetail = wideDetail
            wide = wideDetail != nil
        }
    }

    private static func ready(_ origin:AppIdentity,_ binding:ScreenBinding,wide:Bool = false) -> Bool {
        !Task.isCancelled && (wide ? !AgentWide.refusedApp(origin.bundle) : origin.name == "TextEdit") &&
            origin.pid != getpid() &&
            AXIsProcessTrusted() && !IsSecureEventInputEnabled() && MacWorkspace().active == origin &&
            NSEvent.pressedMouseButtons == 0 &&
            NSEvent.modifierFlags.intersection([.control,.option,.shift,.command]).isEmpty &&
            binding.isCurrent(for:origin.pid)
    }

    /// Rebind by the original child slots, not by labels. Validate the exact
    /// owned native focus and standard window before touching any field value.
    private static func sample(_ origin:AppIdentity,_ binding:ScreenBinding,_ onset:GuideOnset,
                               _ item:ScreenSnapshot.Element,selection:NSRange,
                               writeKey:String?,wide:Bool = false) -> String? {
        let fieldRole = onset.focus.role
        guard ready(origin,binding,wide:wide), onset.pid == origin.pid,
              wide ? AgentWide.fieldRoles.contains(fieldRole) : fieldRole == "AXTextArea",
              onset.focus.area == nil, item.role == .field, item.source == .ax,
              item.enabled, item.focused, item.labelRisk != .blocked else { return nil }
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(55)),timeout:0.006)
        let window = onset.focus.window
        let field = onset.focus.focus
        do {
            func draft() throws -> Bool {
                // A wide step may type into any native field, so it needs no untitled draft.
                if wide { return true }
                var document:CFTypeRef?
                try tree.prepare(window)
                return AXUIElementCopyAttributeValue(window,"AXDocument" as CFString,&document) == .noValue &&
                    document == nil
            }
            func focused() throws -> Bool {
                let pair = try tree.focused()
                return try pair.window == window && pair.focus == field && tree.sheetFree(window) &&
                    tree.related(field,"AXWindow") == window && tree.selectionRange(field) == selection
            }
            guard try tree.owned(window), try tree.text(window,"AXSubrole") == "AXStandardWindow",
                  try !tree.flag(window,"AXModal"), try !tree.flag(window,"AXMinimized"),
                  try tree.frame(window) == binding.window.bounds,
                  try draft(), try focused() else { return nil }
            var node = window
            for slot in item.path {
                guard let next = try tree.page(node,offset:slot,count:1).first,
                      try tree.owned(next), try tree.parent(next) == node,
                      try tree.text(next,"AXDOMTag") == nil,
                      try !tree.flag(next,"AXHidden"), try !tree.flag(next,"AXBusy"),
                      try !tree.flag(next,"AXModal"), try tree.containerEnabled(next),
                      let role = try tree.text(next,"AXRole"),
                      next == field ? (wide ? role == fieldRole : role == "AXTextArea") :
                        (["AXGroup","AXSplitGroup","AXScrollArea","AXLayoutArea"].contains(role) ||
                         wide && ["AXToolbar","AXTabGroup"].contains(role))
                else { return nil }
                node = next
            }
            guard node == field, try tree.flag(field,"AXEnabled"),
                  wide ? ["","AXSearchField"].contains(try tree.text(field,"AXSubrole") ?? "") :
                    (try tree.text(field,"AXSubrole") ?? "").isEmpty,
                  let frame = try tree.frame(field), frame == item.frame,
                  frame.intersects(binding.window.bounds), try tree.writable(field),
                  let count = try tree.attribute(field,"AXNumberOfCharacters") as? Int,
                  (0...1024).contains(count), DocumentState(count,selection) != nil else { return nil }
            if let writeKey {
                var settable = DarwinBoolean(false)
                try tree.prepare(field)
                guard AXUIElementIsAttributeSettable(field,writeKey as CFString,&settable) == .success,
                      settable.boolValue else { return nil }
            }
            guard try focused(), let value = try tree.attribute(field,"AXValue") as? String,
                  value.utf16.count == count, try focused(), try draft(), ContinuousClock.now < tree.deadline,
                  ready(origin,binding,wide:wide) else { return nil }
            return value
        } catch { return nil }
    }

    static func prepare(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity,
                        binding:ScreenBinding,onset:GuideOnset,wide:Bool = false) async -> Proof? {
        // Today's TextEdit draft first, so the key never changes what runs today.
        if let proof = await prepareToday(step,screen:screen,origin:origin,binding:binding,onset:onset) { return proof }
        guard wide, step.op == .type else { return nil }
        return await prepareWide(step,screen:screen,origin:origin,binding:binding,onset:onset)
    }

    /// Any native focused text field in the bound window, always reviewed with
    /// the full text shown. The decision is AgentWide.field.
    private static func prepareWide(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity,
                                    binding:ScreenBinding,onset:GuideOnset) async -> Proof? {
        let deadline = screen.takenAt.advanced(by:.seconds(8))
        guard step.op == .type, screen.generation == step.generation,
              screen.pid == origin.pid, screen.bundle == origin.bundle, screen.window == binding.window,
              !screen.partial, !screen.windowOnly, screen.host == nil, let index = step.target,
              let item = screen.element(screen.id(index)), item.source == .ax, screen.elements.filter(\.focused).count == 1,
              let selection = onset.focus.selection, ready(origin,binding,wide:true), ContinuousClock.now < deadline,
              onset.current(origin) else { return nil }
        let buttons = screen.elements.filter { [.button,.menuButton].contains($0.role) }.map { (label:$0.label,risk:$0.labelRisk) }
        let field = AgentWide.Field(role:onset.focus.role,focused:item.focused,enabled:item.enabled,
                                    web:item.source != .ax || screen.host != nil || onset.focus.area != nil,
                                    secure:IsSecureEventInputEnabled(),
                                    protectedApp:AgentWide.refusedApp(origin.bundle),ownApp:origin.pid == getpid())
        guard case .review(let consequential) = AgentWide.field(field,text:step.text,buttons:buttons,bundle:origin.bundle),
              let text = step.text,
              let detail = AgentWide.typeDetail(app:origin.name ?? screen.app,text:text,consequential:consequential),
              let original = sample(origin,binding,onset,item,selection:selection,writeKey:"AXSelectedText",wide:true),
              let edit = Edit(step,original:original,selection:selection), ContinuousClock.now < deadline else { return nil }
        return Proof(origin:origin,binding:binding,onset:onset,item:item,edit:edit,deadline:deadline,wideDetail:detail)
    }

    private static func prepareToday(_ step:AgentStep,screen:ScreenSnapshot,origin:AppIdentity,
                                     binding:ScreenBinding,onset:GuideOnset) async -> Proof? {
        let deadline = screen.takenAt.advanced(by:.seconds(8))
        guard [.type,.select,.clear].contains(step.op), screen.generation == step.generation,
              screen.pid == origin.pid, screen.bundle == origin.bundle, screen.window == binding.window,
              !screen.partial, !screen.windowOnly, screen.host == nil, let index = step.target,
              let item = screen.element(screen.id(index)), screen.elements.filter(\.focused).count == 1,
              let selection = onset.focus.selection, ready(origin,binding), ContinuousClock.now < deadline,
              await Task.detached(priority:.userInitiated,operation:{ EditorControls.signedSystemApp(origin) }).value,
              onset.current(origin),
              let original = sample(origin,binding,onset,item,selection:selection,
                                    writeKey:step.op == .select ? "AXSelectedTextRange" : "AXSelectedText"),
              let edit = Edit(step,original:original,selection:selection), ContinuousClock.now < deadline else { return nil }
        return Proof(origin:origin,binding:binding,onset:onset,item:item,edit:edit,deadline:deadline)
    }

    static func perform(_ proof:Proof,reviewed:Bool,current:@MainActor () -> Bool) async -> Bool? {
        guard !proof.consumed else { return nil }
        proof.consumed = true
        let edit = proof.edit
        let wide = proof.wide
        func valid() -> Bool {
            ContinuousClock.now < proof.deadline && current() && ready(proof.origin,proof.binding,wide:wide)
        }
        guard reviewed, valid() else { return nil }
        let value:CFTypeRef
        if let replacement = edit.replacement { value = replacement as CFString }
        else {
            let selection = edit.after.document.selection
            var range = CFRange(location:selection.location,length:selection.length)
            guard let encoded = AXValueCreate(.cfRange,&range) else { return nil }
            value = encoded
        }
        let old = edit.before.document.selection
        guard proof.onset.current(proof.origin),
              let original = sample(proof.origin,proof.binding,proof.onset,proof.item,selection:old,writeKey:edit.key,wide:wide),
              State(original,old) == edit.before, valid() else { return nil }
        let field = proof.onset.focus.focus
        // A messaging timeout may mean the write took effect. Only observe.
        let status = AXUIElementSetAttributeValue(field,edit.key as CFString,value)
        guard status == .success || status == .cannotComplete else { return false }
        let expected = edit.after.document.selection
        for delay in [60,150] {
            do { try await Task.sleep(for:.milliseconds(delay)) } catch { return false }
            guard valid() else { return false }
            if let result = sample(proof.origin,proof.binding,proof.onset,proof.item,selection:expected,writeKey:nil,wide:wide),
               State(result,expected) == edit.after, valid() { return true }
            // A wide field is verified by reading the inserted text back at the insertion point.
            if wide, let text = edit.replacement,
               let result = sample(proof.origin,proof.binding,proof.onset,proof.item,selection:expected,writeKey:nil,wide:true),
               AgentWide.landed(result,inserted:text,at:old.location), valid() { return true }
        }
        return false
    }

    static func check() {
        func edit(_ name:String,_ args:[Any],_ value:String,_ start:Int,_ length:Int) -> Edit? {
            let data = try! JSONSerialization.data(withJSONObject:[UUID().uuidString,name,0] + args)
            return Edit(try! AgentStep.decode(data),original:value,selection:NSRange(location:start,length:length))
        }
        let insert = edit("type",[" go "],"AB",1,0)
        precondition(insert?.after == State("A go B",NSRange(location:5,length:0)))
        precondition(insert?.before != State("AC",NSRange(location:1,length:0)))
        precondition(insert?.before != State("AB",NSRange(location:0,length:0)))
        precondition(edit("type",["x"],"AB",0,1) == nil)
        precondition(edit("type",["\u{301}"],"AB",1,0) == nil)
        precondition(edit("type",["x"],"Password",0,0) == nil)
        precondition(edit("type",["123456"],"",0,0) == nil)
        precondition(edit("type",[String(repeating:"a",count:240)],"",0,0) == nil)
        precondition(edit("select",[1,1],"a🦘b",0,0) == nil)
        precondition(edit("select",[1,2],"a🦘b",0,0)?.after.document.selection == NSRange(location:1,length:2))
        precondition(edit("select",[0,1],"e\u{301}b",0,0) == nil)
        precondition(edit("select",["all"],"AB",0,0)?.after.document.selection == NSRange(location:0,length:2))
        precondition(edit("select",["all"],"AB",0,2) == nil)
        precondition(edit("select",[1,4],"AB",0,0) == nil)
        precondition(edit("clear",[],"AB",0,1) == nil)
        precondition(edit("clear",[],"AB",0,2)?.after == State("",NSRange(location:0,length:0)))
        precondition(edit("clear",[],"",0,0) == nil)
        precondition(edit("clear",[],"api key",0,7) == nil)
    }
}
