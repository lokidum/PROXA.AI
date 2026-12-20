import AppKit

extension BrowserManual {
    struct EditingTarget: @unchecked Sendable {
        let node: AXUIElement
        let frame: CGRect
        let selection: NSRange
    }

    struct CanvaUndo: @unchecked Sendable {
        let binding: CanvaPageBinding
        let page: AXUIElement
        let before: String
        let after: String
        let expiry: ContinuousClock.Instant

        func matches(_ current: CanvaPageBinding) -> Bool {
            ContinuousClock.now < expiry && binding.window == current.window && binding.area == current.area &&
                binding.address == current.address && binding.editing?.node == current.editing?.node
        }
    }

    static func singleSelection(_ tree:LiveTree, _ field:AXUIElement) throws -> NSRange? {
        func decode(_ raw:CFTypeRef) -> NSRange? {
            var range = CFRange()
            guard CFGetTypeID(raw) == AXValueGetTypeID(), AXValueGetValue(raw as! AXValue,.cfRange,&range),
                  (0...240).contains(range.location), (0...240-range.location).contains(range.length) else { return nil }
            return NSRange(location:range.location,length:range.length)
        }
        guard let raw = try tree.attribute(field,"AXSelectedTextRange"), let single = decode(raw) else { return nil }
        if let multiple = try tree.attribute(field,"AXSelectedTextRanges") {
            guard let ranges = multiple as? [AnyObject], ranges.count == 1, decode(ranges[0]) == single else { return nil }
        }
        return single
    }

    static func revisionAllowed(value:String, spoken:String, selection:NSRange, undo:Bool) -> Bool {
        let length = value.utf16.count
        guard (1...240).contains(length), (0...length).contains(selection.location),
              selection.length == 0 || selection == NSRange(location:0,length:length),
              !value.unicodeScalars.contains(where:{
                  $0.properties.isDefaultIgnorableCodePoint || CharacterSet.controlCharacters.contains($0) ||
                  CharacterSet.newlines.contains($0)
              }) else { return false }
        if undo { return value.utf16.elementsEqual(spoken.utf16) }
        return value.lowercased().utf16.elementsEqual(spoken.lowercased().utf16)
    }

    private struct RevisionCheck: @unchecked Sendable {
        let inventory: CanvaInventory<AXUIElement>
        let value: String
        let window: CGRect
    }

    private static func editableValue(_ tree:LiveTree, binding:CanvaPageBinding,
                                      inventory:CanvaInventory<AXUIElement>, moved:Bool = false) throws -> String? {
        guard let target = binding.editing, inventory.original.contains(target.node),
              let frame = try validatedField(tree,field:target.node,area:binding.area,inventory:inventory,viewport:binding.viewport),
              moved || frame == target.frame, try tree.text(binding.area,"AXURL") == binding.address,
              try !tree.flag(binding.area,"AXBusy"), try !tree.flag(binding.window,"AXModal") else { return nil }
        let (window,focus) = try tree.focused()
        guard window == binding.window, focus == target.node else { return nil }
        return try visibleText(tree,focus:focus,rect:frame)
    }

    @MainActor static func commitRevision(previous:String,replacement:String,selection:NSRange,
                                          current:(NSRange)->Bool,select:()->Bool,send:()->Bool,
                                          readback:() async ->String?) async -> CanvaOutcome {
        let full = NSRange(location:0,length:previous.utf16.count)
        guard !Task.isCancelled, revisionAllowed(value:previous,spoken:previous,selection:selection,undo:true),
              !replacement.isEmpty, replacement.utf16.count <= 240,
              !previous.utf16.elementsEqual(replacement.utf16) else { return .mismatch }
        if selection != full {
            guard current(selection) else { return .mismatch }
            guard select() else { return .selectionChanged }
            await Task.yield()
        }
        let outcome = await commitCanva(text:replacement,previous:previous,authorised:{ current(full) },
                                       send:send,readback:readback)
        if outcome == .placeholder { return selection == full ? .mismatch : .selectionChanged }
        return outcome
    }

    @MainActor static func reviseCanva(_ request:CanvaRevision, undo:CanvaUndo?, binding:CanvaPageBinding,
                                       pid:pid_t, authorised:@escaping @MainActor (CGPoint,CGRect)->Bool)
        async -> (CanvaOutcome,CanvaUndo?) {
        guard let target = binding.editing, editorAddress(binding.address) else { return (.mismatch,nil) }
        let source:String, replacement:String
        switch request {
        case .change(let from,let to): source = from; replacement = to
        case .undo:
            guard let undo, undo.matches(binding) else { return (.expired,nil) }
            source = undo.after
            replacement = undo.before
        case .invalid: return (.mismatch,nil)
        }
        let prepared: RevisionCheck? = await readPage(pid:pid,chromeOnly:true) { tree in
            guard try sameEditor(tree,binding:binding,field:target.node),
                  let inventory = try canvaInventory(tree,area:binding.area),
                  request != .undo || inventory.page == undo?.page,
                  let frame = try tree.frame(binding.window),
                  let value = try editableValue(tree,binding:binding,inventory:inventory),
                  !value.utf16.elementsEqual(replacement.utf16),
                  try singleSelection(tree,target.node) == target.selection,
                  revisionAllowed(value:value,spoken:source,selection:target.selection,undo:request == .undo)
            else { return nil }
            var settable = DarwinBoolean(false)
            guard AXUIElementIsAttributeSettable(target.node,kAXSelectedTextAttribute as CFString,&settable) == .success,
                  settable.boolValue else { return nil }
            return RevisionCheck(inventory:inventory,value:value,window:frame.integral)
        }
        guard let prepared else { return (.mismatch,nil) }
        let point = CGPoint(x:target.frame.midX,y:target.frame.midY)
        let full = NSRange(location:0,length:prepared.value.utf16.count)
        func current(_ selection:NSRange) -> Bool {
            let tree = LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(32)),timeout:0.004)
            guard !Task.isCancelled, authorised(point,prepared.window),
                  let value = try? editableValue(tree,binding:binding,inventory:prepared.inventory),
                  value.utf16.elementsEqual(prepared.value.utf16),
                  (try? singleSelection(tree,target.node)) == selection,
                  (try? tree.text(binding.area,"AXURL")) == binding.address,
                  let final = try? tree.focused(), final.window == binding.window, final.focus == target.node,
                  request != .undo || undo?.matches(binding) == true,
                  authorised(point,prepared.window), ContinuousClock.now < tree.deadline else { return false }
            return true
        }
        let outcome = await commitRevision(previous:prepared.value,replacement:replacement,selection:target.selection,
                                           current:current,select:{
            var range = CFRange(location:0,length:full.length)
            guard let encoded = AXValueCreate(.cfRange,&range) else { return false }
            return AXUIElementSetAttributeValue(target.node,kAXSelectedTextRangeAttribute as CFString,encoded) == .success
        },send:{
            AXUIElementSetAttributeValue(target.node,kAXSelectedTextAttribute as CFString,replacement as CFString) == .success
        },readback:{
            let result: String? = await readPage(pid:pid,chromeOnly:true) { reader in
                guard try sameEditor(reader,binding:binding,field:target.node) else { return nil }
                return try editableValue(reader,binding:binding,inventory:prepared.inventory,moved:true)
            }
            return authorised(point,prepared.window) ? result : nil
        })
        guard outcome == .verified else { return (outcome,nil) }
        if request == .undo { return (.restored,nil) }
        return (.revised,CanvaUndo(binding:binding,page:prepared.inventory.page,before:prepared.value,
                                   after:replacement,expiry:.now.advanced(by:.seconds(30))))
    }
}
