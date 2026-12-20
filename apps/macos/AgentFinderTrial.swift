#if DEBUG
import AppKit
import Carbon

@MainActor extension App {
    /// The launcher owns a disposable Finder folder. Never open the sample,
    /// inspect document contents, log a path or activate another window.
    func agentFinderTrial(_ path:String) async -> Never {
        func fail(_ code:Int32,_ stage:String) -> Never {
            print("Finder trial stopped",stage)
            exit(code)
        }
        let sample = "ProxaSampleCobalt462.txt"
        func canonical(_ value:String) -> String {
            var result = value
            if result.hasPrefix("/tmp/") { result = "/private" + result }
            if result.hasSuffix("/") { result.removeLast() }
            return result
        }
        let root = canonical(path)
        guard root.range(of:#"^/private/tmp/proxa-finder\.[A-Za-z0-9]{6}$"#,options:.regularExpression) == root.startIndex..<root.endIndex,
              let folder = try? FileManager.default.attributesOfItem(atPath:root),
              folder[.type] as? FileAttributeType == .typeDirectory,
              folder[.ownerAccountID] as? UInt32 == getuid(),
              let initialID = folder[.systemFileNumber] as? UInt64 else { fail(2,"fixture directory") }
        func fixture() -> Bool {
            let manager = FileManager.default
            guard let folder = try? manager.attributesOfItem(atPath:root),
                  folder[.type] as? FileAttributeType == .typeDirectory,
                  folder[.systemFileNumber] as? UInt64 == initialID,
                  let names = try? manager.contentsOfDirectory(atPath:root),
                  names.contains(sample), names.allSatisfy({ $0 == sample || $0 == ".DS_Store" }),
                  let item = try? manager.attributesOfItem(atPath:root+"/"+sample),
                  item[.type] as? FileAttributeType == .typeRegular,
                  item[.ownerAccountID] as? UInt32 == getuid(),
                  item[.referenceCount] as? Int == 1 else { return false }
            return true
        }
        guard fixture() else { fail(3,"fixture metadata") }
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { fail(4,"access") }
        guard let origin = MacWorkspace().active, origin.name == "Finder",
              origin.path == "/System/Library/CoreServices/Finder.app",
              origin.bundle == "com.apple.finder" else { fail(5,"system Finder") }
        await GuideOnset.prepare(origin)?.value
        guard let original = ScreenBinding.frontWindow(origin.pid),
              let binding = ScreenBinding(window:original,displays:ScreenBinding.currentDisplays(),pointer:.zero,visible:false)
        else { fail(6,"window binding") }
        guard let onset = GuideOnset.capture(origin,deadline:.now.advanced(by:.milliseconds(80))),
              onset.focus.area == nil else { fail(7,"initial focus") }
        let handle = onset.focus.window

        let basename = URL(fileURLWithPath:root).lastPathComponent
        let created = folder[.creationDate] as? Date
        func exactPath(_ raw:String) -> Bool {
            guard raw.utf8.count <= 512 else { return false }
            if raw.hasPrefix("/") { return canonical(raw) == root }
            guard let url = URL(string:raw), url.isFileURL,
                  ["","localhost"].contains(url.host ?? ""), url.user == nil, url.password == nil,
                  url.port == nil, url.query == nil, url.fragment == nil else { return false }
            return canonical(url.path) == root
        }

        // Finder can omit AXDocument. Never fall back on a read error, malformed
        // value or conflicting path. The alternative requires a fresh mktemp
        // directory and exactly one matching owned Finder window, on every check.
        var requiresPath = false
        func folderMatches(_ tree:BrowserManual.LiveTree,initial:Bool = false) -> Bool {
            do {
                if let document = try tree.attribute(handle,"AXDocument") {
                    guard let raw = (document as? URL)?.absoluteString ?? document as? String else { return false }
                    if !raw.isEmpty {
                        guard exactPath(raw) else { return false }
                        requiresPath = true
                        return true
                    }
                }
                guard !requiresPath, let created, (0...120).contains(Date().timeIntervalSince(created)),
                      try tree.text(handle,"AXTitle") == basename,
                      try tree.flag(handle,"AXMain"), try tree.owned(handle),
                      try tree.text(handle,"AXSubrole") == "AXStandardWindow",
                      try !tree.flag(handle,"AXMinimized"), fixture() else { return false }
                // The initial unique title binds the exact AX and CG identities.
                // Never reselect by title after binding or scan unrelated windows
                // during every preflight poll.
                if !initial { return true }
                let finder = AXUIElementCreateApplication(origin.pid)
                let windows = try tree.elements(finder,key:"AXWindows",limit:32)
                guard windows.contains(handle), Set(windows).count == windows.count else { return false }
                for other in windows where other != handle {
                    guard try tree.owned(other),
                          try tree.text(other,"AXTitle") != basename else { return false }
                }
                let final = try tree.focused()
                return final.window == handle && final.focus == onset.focus.focus &&
                    ScreenBinding.frontWindow(origin.pid)?.id == original.id
            } catch { return false }
        }
        func pinned() -> Bool {
            guard !Task.isCancelled, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  MacWorkspace().active == origin, binding.displays == ScreenBinding.currentDisplays(),
                  ScreenBinding.frontWindow(origin.pid)?.id == original.id else { return false }
            let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(45)),timeout:0.006)
            return (try? tree.owned(handle) && tree.sheetFree(handle) && onset.matches(tree)) == true &&
                folderMatches(tree) && fixture()
        }
        // Independent observations from Window Server and Accessibility. A
        // success message from the executor alone never proves restoration.
        func prove(_ window:ScreenBinding.Window) -> Bool {
            guard pinned() else { return false }
            let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(60)),timeout:0.008)
            return ScreenBinding.frontWindow(origin.pid) == window &&
                (try? tree.frame(handle)) == window.bounds && pinned()
        }
        guard folderMatches(.init(pid:origin.pid),initial:true) else { fail(8,"fixture path or unique Finder title") }
        guard prove(original) else { fail(9,"initial identity and frame") }
        print("Finder fixture identity, focus and frame verified")

        func captureInventory(_ context:ScreenBinding) async -> ScreenSnapshot? {
            for _ in 0..<3 {
                guard prove(context.window) else { return nil }
                if let snapshot = await SnapshotReader.read(origin,binding:context,onset:onset),
                   prove(context.window) { return snapshot }
                try? await Task.sleep(for:.milliseconds(100))
            }
            return nil
        }
        if let inventory = await captureInventory(binding) {
            guard let overview = agentExecutor.describe(inventory,origin:origin,onset:onset,binding:binding),
              !overview.speech.isEmpty, prove(original) else { fail(11,"description") }
            print("Finder description verified, controls",inventory.elements.count,"partial",inventory.partial)
        } else { print("Finder inventory unavailable. Testing window geometry independently") }
        guard prove(original),
              let screen = await SnapshotReader.forAction(.moveWindow,origin:origin,binding:binding,onset:onset),
              !screen.partial, prove(original) else { fail(12,"scoped move proof") }

        guard let top = binding.displays.first?.frame.maxY,
              binding.displays.contains(where:{ display in
                  let rect = display.visible
                  return CGRect(x:rect.minX,y:top-rect.maxY,width:rect.width,height:rect.height).contains(original.bounds)
              }) else { fail(20,"move skipped for a window outside visible bounds") }
        let options = ["centre","left","right","top","bottom"].compactMap { direction -> (AgentStep,CGRect)? in
            guard let step = try? AgentStep.local(.moveWindow,[direction],in:screen),
                  let frame = AgentGeometry.destination(for:step,in:binding),
                  frame.size == original.bounds.size else { return nil }
            return (step,frame)
        }
        guard let (move,target) = options.min(by:{ a,b in
            let frame = original.bounds
            return hypot(a.1.minX-frame.minX,a.1.minY-frame.minY) < hypot(b.1.minX-frame.minX,b.1.minY-frame.minY)
        }) else { fail(20,"move skipped without a safe destination") }
        let moved = ScreenBinding.Window(id:original.id,bounds:target)
        guard let movedBinding = ScreenBinding(window:moved,displays:binding.displays,pointer:.zero,visible:false),
              prove(original) else { fail(12,"move preparation") }
        let outcome = await agentExecutor.perform(move,screen:screen,origin:origin,binding:binding,
                                                  onset:onset,app:self,authorised:pinned)
        guard case .verified = outcome else {
            if outcome == .refused, prove(original) { fail(13,"move refused, original verified") }
            fail(14,"move unverified")
        }
        guard prove(moved), moved != original else { fail(15,"independent move check") }
        print("Finder move independently verified")
        func undoSnapshot() async -> ScreenSnapshot? {
            for delay in [90,180] {
                do { try await Task.sleep(for:.milliseconds(delay)) } catch { return nil }
                guard prove(moved) else { return nil }
                if let fresh = await SnapshotReader.forAction(.undo,origin:origin,binding:movedBinding,onset:onset) {
                    return fresh
                }
            }
            return nil
        }
        guard let fresh = await undoSnapshot(),
              !fresh.partial,
              let undo = try? AgentStep.local(.undo,in:fresh), prove(moved) else { fail(16,"undo preparation") }
        let restored = await agentExecutor.perform(undo,screen:fresh,origin:origin,binding:movedBinding,
                                                    onset:onset,app:self,authorised:pinned)
        guard case .verified = restored else { fail(17,"undo unverified") }
        guard prove(original) else { fail(18,"restored frame") }
        try? await Task.sleep(for:.milliseconds(200))
        guard prove(original) else { fail(19,"delayed restoration") }
        print("Finder undo and exact original frame independently verified")
        exit(0)
    }
}
#endif
