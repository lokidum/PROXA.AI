import AppKit
import Carbon
import ScreenCaptureKit
import Vision

/// A lesson may point at a control, never authorise a click. No window titles,
/// field values, raw OCR strings or images leave this reader.
struct LearningSnapshot: Sendable {
    let app: String
    let labels: [String]
    let status: String
    let pid: pid_t
    let targets: [String:CGPoint]
    fileprivate var window: LearningWindow? = nil
    fileprivate var usedVision = false
    fileprivate var anchors: [String:LearningScreen.Anchor] = [:]
    fileprivate var displays: [ScreenBinding.Display] = []
    fileprivate var originalHit: LearningScreen.Hit? = nil
    fileprivate var pointedAt: CGPoint? = nil
}

fileprivate struct LearningWindow: Equatable, Sendable {
    let id: CGWindowID
    let frame: CGRect
    let top: CGFloat
    let owner: AppIdentity
}

@MainActor enum LearningScreen {
    private static let visionKey = "proxa.learning.vision"

    /// The editor list is deliberately narrower for pixels than Accessibility.
    nonisolated private static func supportsVision(_ bundle:String) -> Bool {
        let name = bundle.lowercased()
        return ["com.image-line.flstudio","com.image-line.flstudio20","com.image-line.flstudio21",
                "com.image-line.flstudio24","com.image-line.flstudio25","com.apple.dt.xcode","com.microsoft.vscode",
                "com.microsoft.vscodeinsiders","com.todesktop.230313mzl4w4u92","com.sublimetext.4",
                "com.apple.logic10","com.apple.garageband10","com.apple.imovieapp","com.lemon.lvoverseas",
                "com.apple.finalcut","com.adobe.photoshop","com.adobe.illustrator",
                "com.adobe.premierepro","com.blackmagic-design.davinciresolve","com.figma.desktop"].contains(name)
            || EditorApp.premiere.matches(bundle:bundle) || name.hasPrefix("com.jetbrains.")
    }

    nonisolated private static func label(_ raw:String) -> String? {
        guard raw.utf8.count <= 48 else { return nil }
        var key = raw.trimmingCharacters(in:.whitespaces)
        if key.hasSuffix("…") { key.removeLast() }
        if key.hasSuffix("...") { key.removeLast(3) }
        return PointTutor.vocabulary[key.lowercased()]
    }

    static func resourceApp(_ pid:pid_t,viewOnly:Bool = false) -> URL? {
        guard pid > 0, pid != getpid(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid,
              app.activationPolicy == .regular, let id = MacWorkspace.identity(app), allowed(id,viewOnly:viewOnly),
              let url = app.bundleURL, url.isFileURL,
              (try? url.resourceValues(forKeys:[.volumeIsLocalKey]).volumeIsLocal) == true else { return nil }
        return url
    }

    /// `viewOnly` is true only for a step that changes nothing and reads nothing (core/ScreenPrivacy.swift).
    static func allowed(_ identity:AppIdentity,viewOnly:Bool = false) -> Bool {
        ScreenPrivacy.permits(bundle:identity.bundle,viewOnly:viewOnly)
    }

    nonisolated private static func bounds(_ element:AXUIElement) -> CGRect? {
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard let p:AXValue = attribute(element,"AXPosition"), let s:AXValue = attribute(element,"AXSize"),
              AXValueGetValue(p,.cgPoint,&origin), AXValueGetValue(s,.cgSize,&size),
              origin.x.isFinite, origin.y.isFinite, (1...100_000).contains(size.width),
              (1...100_000).contains(size.height) else { return nil }
        return CGRect(origin:origin,size:size)
    }

    nonisolated private static func focused(_ pid:pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.025)
        guard let window:AXUIElement = attribute(app,"AXFocusedWindow") else { return nil }
        AXUIElementSetMessagingTimeout(window,0.025)
        guard attribute(window,"AXSubrole") as String? == "AXStandardWindow",
              attribute(window,"AXModal") as Bool? != true else { return nil }
        guard let focus:AXUIElement = attribute(app,"AXFocusedUIElement") else { return nil }
        let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(45)),timeout:0.012)
        guard (try? safeFocus(tree,focus)) == true else { return nil }
        var sheets: CFTypeRef?
        switch AXUIElementCopyAttributeValue(window,"AXSheets" as CFString,&sheets) {
        case .success: guard (sheets as? [AXUIElement])?.isEmpty == true else { return nil }
        case .attributeUnsupported,.noValue: break
        default: return nil
        }
        return window
    }

    nonisolated private static func safeFocus(_ tree:BrowserManual.LiveTree, _ focus:AXUIElement) throws -> Bool {
        guard try tree.owned(focus), let role = try tree.text(focus,"AXRole") else { return false }
        return try !secure(role) && !secure(tree.text(focus,"AXSubrole"))
    }

    nonisolated private static func secure(_ name:String?) -> Bool {
        name == "AXSecureTextField" || name == "AXSecureTextArea"
    }

    private static func currentWindow(_ owner:AppIdentity) -> LearningWindow? {
        guard allowed(owner), !IsSecureEventInputEnabled(), AXIsProcessTrusted(),
              let screen = NSScreen.screens.first,
              let window = focused(owner.pid), let frame = bounds(window),
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String:Any]],
              let first = rows.first(where: {
                  ($0[kCGWindowOwnerPID as String] as? pid_t) == owner.pid &&
                  ($0[kCGWindowLayer as String] as? Int) == 0 &&
                  ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0
              }),
              let id = first[kCGWindowNumber as String] as? CGWindowID,
              let rect = first[kCGWindowBounds as String] as? NSDictionary,
              let actual = CGRect(dictionaryRepresentation:rect), actual.integral == frame.integral,
              MacWorkspace().active == owner else { return nil }
        return LearningWindow(id:id,frame:frame,top:screen.frame.maxY,owner:owner)
    }

    static func isCurrent(_ snapshot:LearningSnapshot) -> Bool {
        guard (NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1) == snapshot.pid else { return false }
        guard let window = snapshot.window else { return snapshot.labels.isEmpty && snapshot.targets.isEmpty }
        guard let owner = MacWorkspace().active, owner.pid == snapshot.pid else { return false }
        if snapshot.usedVision && (!UserDefaults.standard.bool(forKey:visionKey) || !CGPreflightScreenCaptureAccess()) { return false }
        if let point = snapshot.pointedAt { return owner == window.owner && topmost(window,at:point) }
        return owner == window.owner && currentWindow(owner) == window
    }

    // Only compare these opaque AX identities. Do not retain field values or pixels.
    fileprivate struct Anchor: @unchecked Sendable, Equatable {
        let root:AXUIElement
        let focus:AXUIElement
        let node:AXUIElement
        let role:String
        let frame:CGRect
    }

    private struct Controls:Sendable {
        var entries = LessonTargets<Anchor>()
        var allowPixels = true
        var complete = true
        mutating func incomplete() {
            complete = false
            allowPixels = false
        }
    }

    nonisolated private static func inspect(_ window:LearningWindow, strip:CGRect) async -> Controls? {
        guard let root = focused(window.owner.pid), bounds(root) == window.frame else { return nil }
        let limit = ProcessInfo.processInfo.systemUptime + 0.55
        let tree = BrowserManual.LiveTree(pid:window.owner.pid,deadline:.now.advanced(by:.milliseconds(550)),timeout:0.018)
        // The shared private-window gate before any button or tab label is read: tab titles are page titles.
        guard let pair = try? tree.focused(), pair.window == root, BrowserManual.mayRead(tree,window:root),
              (try? safeFocus(tree,pair.focus)) == true else { return nil }
        var nodes = [root], index = 0
        var result = Controls()
        while index < nodes.count {
            guard !Task.isCancelled else { return nil }
            guard ProcessInfo.processInfo.systemUptime < limit else { result.incomplete(); break }
            let node = nodes[index]
            index += 1
            AXUIElementSetMessagingTimeout(node,0.018)
            guard let role:String = attribute(node,"AXRole") else { result.incomplete(); continue }
            if ["AXSheet","AXDialog","AXSystemDialog"].contains(role) || secure(role) { return nil }
            if ["AXTextArea","AXTextField","AXComboBox","AXWebArea","AXDocument","AXSearchField"].contains(role) {
                if secure(attribute(node,"AXSubrole")) { return nil }
                if bounds(node)?.intersects(strip) != false { result.allowPixels = false }
                continue
            }
            if ["AXButton","AXRadioButton","AXCheckBox","AXPopUpButton","AXMenuButton","AXSlider",
                "AXDisclosureTriangle","AXTab"].contains(role) {
                do {
                    guard let frame = try tree.frame(node) else { result.incomplete(); continue }
                    guard window.frame.intersects(frame) else { continue }
                    guard window.frame.contains(frame), try tree.owned(node),
                          try tree.related(node,"AXWindow") == root else { result.incomplete(); continue }
                    // Unsupported labels are normal. A timed-out read could conceal a duplicate.
                    let names = try Set(["AXTitle","AXDescription"].compactMap { key in
                        try tree.text(node,key).flatMap(label)
                    })
                    guard names.count <= 1 else { result.incomplete(); continue }
                    guard let name = names.first else { continue }
                    let anchor = Anchor(root:root,focus:pair.focus,node:node,role:role,frame:frame)
                    let rect = CGRect(x:frame.minX,y:window.top-frame.maxY,width:frame.width,height:frame.height)
                    result.entries.add(name,point:CGPoint(x:rect.midX,y:rect.midY),node:anchor,frame:rect)
                } catch { result.incomplete() }
                continue
            }
            guard ["AXWindow","AXGroup","AXToolbar","AXSplitGroup","AXTabGroup","AXRadioGroup",
                   "AXScrollArea","AXLayoutArea","AXUnknown"].contains(role) else { continue }
            var count = 0
            switch AXUIElementGetAttributeValueCount(node,"AXChildren" as CFString,&count) {
            case .success: break
            case .attributeUnsupported,.noValue: continue
            default: result.incomplete(); continue
            }
            if count == 0 { continue }
            guard count <= 450-nodes.count else { result.incomplete(); continue }
            var values:CFArray?
            guard AXUIElementCopyAttributeValues(node,"AXChildren" as CFString,0,count,&values) == .success,
                  let children = values as? [AXUIElement], children.count == count else {
                result.incomplete()
                continue
            }
            nodes += children
        }
        guard let final = try? tree.focused(), final.window == root, final.focus == pair.focus,
              (try? safeFocus(tree,final.focus)) == true else { return nil }
        return result
    }

    nonisolated private static func recognise(_ image:CGImage, strip:CGRect, top:CGFloat) async -> Controls {
        var result = Controls()
        guard !Task.isCancelled else { return result }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        do { try VNImageRequestHandler(cgImage:image,orientation:.up).perform([request]) }
        catch { return result }
        for observation in (request.results ?? []).prefix(100) {
            guard !Task.isCancelled, let candidate = observation.topCandidates(1).first,
                  candidate.confidence >= 0.75, let name = label(candidate.string) else { continue }
            let box = observation.boundingBox
            let point = CGPoint(x:strip.minX + box.midX * strip.width,
                                y:top - strip.maxY + box.midY * strip.height)
            result.entries.add(name,point:point)
        }
        return result
    }

    // AX handles are kept only for identity checks. No text or field values are retained.
    private struct CaptureProof: Equatable, @unchecked Sendable {
        let root:AXUIElement
        let focus:AXUIElement
        let node:AXUIElement
        let frame:CGRect
    }

    nonisolated private static func toolbarProof(_ window:LearningWindow, checking crop:CGRect? = nil) async throws -> CaptureProof? {
        let tree = BrowserManual.LiveTree(pid:window.owner.pid,deadline:.now.advanced(by:.milliseconds(400)),timeout:0.012)
        let pair = try tree.focused()
        let root = pair.window
        guard try tree.owned(root), try tree.frame(root) == window.frame, try safeFocus(tree,pair.focus),
              try tree.text(root,"AXSubrole") == "AXStandardWindow", try tree.sheetFree(root),
              try !tree.flag(root,"AXModal"), try !tree.flag(root,"AXMinimized") else { return nil }
        let bars = try tree.children(root,limit:96).filter { try tree.text($0,"AXRole") == "AXToolbar" }
        guard bars.count == 1, let bar = bars.first, try tree.owned(bar), try tree.parent(bar) == root,
              try tree.related(bar,"AXWindow") == root, try tree.containerEnabled(bar),
              try !tree.flag(bar,"AXHidden"), try !tree.flag(bar,"AXBusy"), try !tree.flag(bar,"AXModal"),
              let frame = try tree.frame(bar), window.frame.contains(frame) else { return nil }
        if let crop {
            guard frame.contains(crop), try safeToolbar(bar,crop:crop,tree:tree,
                  deadline:ProcessInfo.processInfo.systemUptime + 0.3) else { return nil }
        }
        let end = try tree.focused()
        guard end.window == root, end.focus == pair.focus, try safeFocus(tree,end.focus),
              try tree.frame(bar) == frame, try tree.frame(root) == window.frame else { return nil }
        return CaptureProof(root:root,focus:pair.focus,node:bar,frame:frame)
    }

    private static func uniqueDisplay(_ frames:[CGRect], for region:CGRect) -> Int? {
        let matches = frames.indices.filter { !frames[$0].intersection(region).isEmpty }
        guard matches.count == 1, let index = matches.first, frames[index].contains(region) else { return nil }
        return index
    }

    // A desktop-independent window can ignore sourceRect. Always use an explicit
    // display filter containing just the authorised window and no child windows.
    @available(macOS 14.2, *)
    private static func capture(_ window:LearningWindow, strip:CGRect, pointer:(CGPoint,Hit)? = nil) async throws -> (CGImage,CGRect)? {
        func permitted() -> Bool {
            !Task.isCancelled && UserDefaults.standard.bool(forKey:visionKey) &&
            supportsVision(window.owner.bundle) && CGPreflightScreenCaptureAccess() && currentWindow(window.owner) == window
        }
        guard permitted(), let proof = try await toolbarProof(window), permitted() else { return nil }
        let region = proof.frame.intersection(strip)
        guard !region.isNull, !region.isEmpty else { return nil }
        let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        // Never one of Proxa's own windows: the update panel shows untrusted release notes and must not
        // reach OCR. The panel is also sharingType none, so no capture includes it.
        guard permitted(), window.owner.pid != getpid(), let match = content.windows.first(where:{
            $0.windowID == window.id && $0.owningApplication?.processID == window.owner.pid &&
            $0.frame == window.frame && $0.windowLayer == 0 && $0.isOnScreen
        }) else { return nil }
        let candidates = content.displays
        let index:Int
        if let (point,original) = pointer {
            guard original.toolbar == proof.frame, region.contains(point) else { return nil }
            let indices = candidates.indices.filter { candidates[$0].frame.contains(point) }
            guard indices.count == 1, let only = indices.first else { return nil }
            index = only
        } else {
            guard let only = uniqueDisplay(candidates.map(\.frame),for:region) else { return nil }
            index = only
        }
        let display = candidates[index]
        let filter = SCContentFilter(display:display,including:[match])
        filter.includeMenuBar = false
        let scale = CGFloat(filter.pointPixelScale)
        let requested:CGRect
        if let (point,_) = pointer {
            guard let clipped = cursorCrop(point,toolbar:region,window:window.frame,display:display.frame,scale:scale) else { return nil }
            requested = clipped
        } else { requested = region }
        guard let crop = CaptureRegion.make(region:requested,window:window.frame,display:display.frame,scale:scale),
              uniqueDisplay(candidates.map(\.frame),for:crop.global) == index else { return nil }
        func valid() async throws -> Bool {
            guard permitted() else { return false }
            if let (point,original) = pointer {
                guard crop.global.contains(point), unobscured(window,at:point),
                      await hit(point,in:window) == original else { return false }
            }
            guard try await toolbarProof(window,checking:crop.global) == proof, permitted(),
                  CGDisplayIsActive(display.displayID) != 0, CGDisplayBounds(display.displayID) == display.frame,
                  let screen = NSScreen.screens.first(where:{
                      ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display.displayID
                  }), screen.backingScaleFactor == scale else { return false }
            let appKitCrop = CGRect(x:crop.global.minX,y:window.top-crop.global.maxY,
                                    width:crop.global.width,height:crop.global.height)
            return screen.visibleFrame.contains(appKitCrop) && !Task.isCancelled
        }
        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.includeChildWindows = false
        config.sourceRect = crop.source
        config.width = crop.width
        config.height = crop.height
        guard try await valid() else { return nil }
        let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        guard image.width == crop.width, image.height == crop.height, try await valid() else { return nil }
        return (image,crop.global)
    }

    @available(macOS 14.2, *)
    private static func readToolbar(_ window:LearningWindow, strip:CGRect) async throws -> Controls? {
        guard let (image,region) = try await capture(window,strip:strip) else { return nil }
        return await recognise(image,strip:region,top:window.top)
    }

    static func sameLessonWindow(_ before:LearningSnapshot,_ after:LearningSnapshot) -> Bool {
        before.window != nil && before.window == after.window && before.displays == after.displays &&
            isCurrent(before) && isCurrent(after)
    }

    static func read(allowVision:Bool = true) async -> LearningSnapshot {
        let active = NSWorkspace.shared.frontmostApplication
        let name = String((active?.localizedName ?? "Current app").prefix(64))
        let pid = active?.processIdentifier ?? -1
        func empty(_ status:String) -> LearningSnapshot {
            LearningSnapshot(app:name,labels:[],status:status,pid:pid,targets:[:])
        }
        guard let active, active.activationPolicy == .regular, pid != getpid(),
              let owner = MacWorkspace.identity(active), allowed(owner), !IsSecureEventInputEnabled() else {
            return empty("Screen details are private here.")
        }
        guard AXIsProcessTrusted() else { return empty("Accessibility is off. Using the app name only.") }
        guard !Task.isCancelled, let window = currentWindow(owner) else {
            return empty("Choose a standard window for screen guidance.")
        }
        let strip = CGRect(x:window.frame.minX,y:window.frame.minY,
                           width:min(window.frame.width,2400),height:min(window.frame.height*0.20,96))
        let displays = ScreenBinding.currentDisplays()
        guard var controls = await inspect(window,strip:strip),
              !Task.isCancelled, currentWindow(owner) == window else { return empty("Screen changed or private.") }
        var usedVision = false
        var status = controls.entries.labels.isEmpty ? "No recognised controls. Using the app name." : "Accessible controls"
        if #available(macOS 14.2, *), allowVision, UserDefaults.standard.bool(forKey:visionKey),
           supportsVision(owner.bundle), controls.allowPixels, strip.height >= 18 {
            if CGPreflightScreenCaptureAccess() {
                do {
                    if let optical = try await readToolbar(window,strip:strip) {
                        guard !Task.isCancelled, UserDefaults.standard.bool(forKey:visionKey),
                              CGPreflightScreenCaptureAccess(), currentWindow(owner) == window else {
                            return empty("Screen changed or private.")
                        }
                        if !optical.entries.labels.isEmpty {
                            controls.entries.mergeOptical(optical.entries)
                            usedVision = true
                            status = "Controls and local toolbar reading"
                        }
                    }
                } catch { status = "Toolbar reading unavailable. Using accessible controls only." }
            } else { status = "Screen access is off. Using accessible controls only." }
        }
        guard !Task.isCancelled, currentWindow(owner) == window else { return empty("Screen changed or private.") }
        guard displays == ScreenBinding.currentDisplays(), ScreenBinding.valid(displays) else {
            return empty("Display changed. Ask again when you’re ready.")
        }
        let targets = controls.complete ? controls.entries.targets.filter { item in
            displays.contains { $0.visible.contains(item.value) }
        } : [:]
        var result = LearningSnapshot(app:name,labels:controls.entries.labels,status:status,pid:pid,targets:targets)
        result.displays = displays
        result.anchors = controls.entries.nodes.filter { targets[$0.key] != nil }
        result.window = window
        result.usedVision = usedVision
        return result
    }

    // Pointer positions enter and leave in AppKit coordinates. AX, window metadata
    // and ScreenCaptureKit use global top-left coordinates in logical points.
    /// Cheap metadata check between fresh Accessibility hit tests.
    static func pointWindowCurrent(_ snapshot:LearningSnapshot,at point:CGPoint) -> Bool {
        guard let window = snapshot.window, let location = snapshot.pointedAt,
              location == CGPoint(x:point.x,y:window.top-point.y),
              window.owner.pid == snapshot.pid, !IsSecureEventInputEnabled(), AXIsProcessTrusted(),
              NSScreen.screens.first?.frame.maxY == window.top,
              NSScreen.screens.contains(where:{ $0.visibleFrame.contains(point) }),
              MacWorkspace().active == window.owner else { return false }
        if snapshot.usedVision && (!UserDefaults.standard.bool(forKey:visionKey) || !CGPreflightScreenCaptureAccess()) {
            return false
        }
        return unobscured(window,at:location)
    }

    private static func topmost(_ window: LearningWindow, at point: CGPoint) -> Bool {
        currentWindow(window.owner) == window && unobscured(window,at:point)
    }

    private static func unobscured(_ window: LearningWindow, at point: CGPoint) -> Bool {
        guard window.frame.contains(point),
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String:Any]] else { return false }
        for row in rows {
            guard (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            guard let data = row[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation:data) else { return false }
            guard let pid = row[kCGWindowOwnerPID as String] as? pid_t,
                  let id = row[kCGWindowNumber as String] as? CGWindowID else { return false }
            if pid == window.owner.pid, row[kCGWindowLayer as String] as? Int == 0, id != window.id { return false }
            guard frame.contains(point) else { continue }
            if pid == getpid(), NSApp.window(withWindowNumber:Int(id))?.ignoresMouseEvents == true { continue }
            return pid == window.owner.pid && id == window.id && frame.integral == window.frame.integral &&
                   row[kCGWindowLayer as String] as? Int == 0
        }
        return false
    }

    fileprivate struct Hit: @unchecked Sendable, Equatable {
        // Immutable AX identity for comparison across asynchronous reads.
        var role:String?
        var identity: AXUIElement?
        var name: String?
        var control: CGRect?
        var toolbar: CGRect?
    }

    nonisolated private static func hit(_ point: CGPoint, in window: LearningWindow) async -> Hit? {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.40
        let pid = window.owner.pid
        let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(400)),timeout:0.018)
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.018)
        var found: AXUIElement?
        guard let root = focused(pid), bounds(root) == window.frame,
              AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&found) == .success,
              var node = found else { return nil }
        var result = Hit()
        var control: AXUIElement?
        for _ in 0..<14 {
            guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            AXUIElementSetMessagingTimeout(node,0.018)
            var owner: pid_t = 0
            guard AXUIElementGetPid(node,&owner) == .success, owner == pid else { return nil }
            if CFEqual(node,root) {
                // Read only control names after proving a safe ancestry to this exact window.
                if let control {
                    let labels = Set(["AXTitle","AXDescription"].compactMap { key -> String? in
                        guard let text: String = attribute(control,key) else { return nil }
                        return label(text)
                    })
                    guard labels.count <= 1 else { return nil }
                    result.name = labels.first
                }
                return result
            }
            guard let role:String = attribute(node,"AXRole"),
                  (try? tree.containerEnabled(node)) == true,
                  (try? safeFocus(tree,node)) == true,
                  (try? tree.flag(node,"AXHidden")) == false,
                  (try? tree.flag(node,"AXEditable")) == false else { return nil }
            switch role {
            case "AXButton","AXRadioButton","AXCheckBox","AXPopUpButton","AXMenuButton","AXSlider","AXDisclosureTriangle","AXTab":
                guard control == nil, let frame = bounds(node), frame.contains(point), window.frame.contains(frame),
                      let attached:AXUIElement = attribute(node,"AXWindow"), CFEqual(attached,root) else { return nil }
                result.role = role
                result.identity = node
                result.control = frame
                control = node
            case "AXToolbar":
                guard let frame = bounds(node), frame.contains(point), window.frame.contains(frame) else { return nil }
                result.toolbar = frame
            case "AXStaticText","AXImage","AXGroup","AXSplitGroup","AXTabGroup","AXRadioGroup","AXScrollArea","AXLayoutArea":
                break
            default: return nil
            }
            guard let parent:AXUIElement = attribute(node,"AXParent") else { return nil }
            node = parent
        }
        return nil
    }

    // Inspect only the toolbar subtree. A failed read, unknown overlapping
    // element, editable field or partial child list rules out a pixel sample.
    nonisolated private static func safeToolbar(_ toolbar:AXUIElement, crop:CGRect, tree:BrowserManual.LiveTree, deadline:TimeInterval) throws -> Bool {
        var nodes = [toolbar], index = 0
        while index < nodes.count {
            guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline else { return false }
            let node = nodes[index]
            index += 1
            AXUIElementSetMessagingTimeout(node,0.015)
            var owner:pid_t = 0
            guard AXUIElementGetPid(node,&owner) == .success, owner == tree.pid, let frame = bounds(node) else { return false }
            guard frame.intersects(crop) else { continue }
            guard let role:String = attribute(node,"AXRole"),
                  ["AXToolbar","AXGroup","AXRadioGroup","AXTabGroup","AXButton","AXRadioButton","AXCheckBox",
                   "AXPopUpButton","AXMenuButton","AXSlider","AXDisclosureTriangle","AXTab","AXImage",
                   "AXStaticText","AXSeparator"].contains(role),
                  try !secure(tree.text(node,"AXSubrole")),
                  try !tree.flag(node,"AXHidden"), try !tree.flag(node,"AXEditable") else { return false }
            var count = 0
            switch AXUIElementGetAttributeValueCount(node,"AXChildren" as CFString,&count) {
            case .success: break
            case .attributeUnsupported,.noValue:
                guard !["AXToolbar","AXGroup","AXRadioGroup","AXTabGroup"].contains(role) else { return false }
                continue
            default: return false
            }
            if count == 0 { continue }
            var result:CFArray?
            guard count > 0, count <= 96-nodes.count,
                  AXUIElementCopyAttributeValues(node,"AXChildren" as CFString,0,count,&result) == .success,
                  let children = result as? [AXUIElement], children.count == count else { return false }
            nodes += children
        }
        return ProcessInfo.processInfo.systemUptime < deadline
    }

    nonisolated private static func cursorCrop(_ point:CGPoint, toolbar:CGRect, window:CGRect,
                                                display:CGRect, scale:CGFloat) -> CGRect? {
        guard scale.isFinite, (1...4).contains(scale), point.x.isFinite, point.y.isFinite else { return nil }
        let strip = CGRect(x:window.minX,y:window.minY,width:window.width,height:min(96,window.height*0.2))
        let region = strip.intersection(toolbar).intersection(display)
        guard region.contains(point) else { return nil }
        // Round inward so no source pixels beyond the safe area are sampled.
        let radius = 256 / scale
        let x = ceil(max(region.minX,point.x-radius)), y = ceil(max(region.minY,point.y-radius))
        let crop = CGRect(x:x,y:y,width:floor(min(region.maxX,point.x+radius))-x,
                          height:floor(min(region.maxY,point.y+radius))-y)
        guard crop.width >= 8, crop.height >= 8, crop.contains(point), region.contains(crop),
              crop.width*scale <= 512, crop.height*scale <= 512 else { return nil }
        return crop
    }

    nonisolated private static func textFrame(_ box:CGRect, crop:CGRect) -> CGRect? {
        guard box.width > 0, box.height > 0, CGRect(x:0,y:0,width:1,height:1).contains(box) else { return nil }
        return CGRect(x:crop.minX+box.minX*crop.width, y:crop.minY+(1-box.maxY)*crop.height,
                      width:box.width*crop.width,height:box.height*crop.height)
    }

    nonisolated private static func soleBox(_ boxes:[CGRect], crop:CGRect, point:CGPoint) -> (Int,CGRect)? {
        var match: (Int,CGRect)?
        for (index,box) in boxes.enumerated() {
            guard let frame = textFrame(box,crop:crop) else { return nil }
            guard frame.contains(point) else { continue }
            guard match == nil else { return nil }
            match = (index,frame)
        }
        return match
    }

    nonisolated private static func opticalHit(_ image:CGImage, crop:CGRect, point:CGPoint) async -> Hit? {
        guard !Task.isCancelled else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage:image,orientation:.up).perform([request]) }
        catch { return nil }
        guard !Task.isCancelled, let boxes = request.results, boxes.count <= 100 else { return nil }
        guard let (index,frame) = soleBox(boxes.map(\.boundingBox),crop:crop,point:point),
              let text = boxes[index].topCandidates(1).first, text.confidence >= 0.8,
              let name = label(text.string) else { return nil }
        return Hit(name:name,control:frame)
    }

    @available(macOS 14.2, *)
    private static func readPoint(_ point:CGPoint, window:LearningWindow, hit original:Hit) async throws -> Hit? {
        guard let toolbar = original.toolbar else { return nil }
        let region = original.control.map { toolbar.intersection($0) } ?? toolbar
        guard let (image,crop) = try await capture(window,strip:region,pointer:(point,original)) else { return nil }
        return await opticalHit(image,crop:crop,point:point)
    }

    static func frontWindowID(_ pid:pid_t) -> CGWindowID? {
        frontWindowSnapshot(pid)?.id
    }

    // Read ID and bounds together so they cannot come from different windows.
    static func frontWindowSnapshot(_ pid:pid_t) -> ScreenBinding.Window? {
        guard pid != getpid(), !IsSecureEventInputEnabled() else { return nil }
        return ScreenBinding.frontWindow(pid)
    }

    static func pointed(at point:CGPoint,pid:pid_t,windowID:CGWindowID,allowVision:Bool) async -> (snapshot:LearningSnapshot,label:String,frame:CGRect)? {
        guard !Task.isCancelled, pid > 0, pid != getpid(),
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid,
              app.activationPolicy == .regular, let owner = MacWorkspace.identity(app),
              let window = currentWindow(owner), window.id == windowID,
              NSScreen.screens.contains(where:{ $0.visibleFrame.contains(point) }) else { return nil }
        let location = CGPoint(x:point.x,y:window.top-point.y)
        guard topmost(window,at:location), let original = await hit(location,in:window) else { return nil }
        var target = original
        let optical = target.name == nil
        if optical {
            guard allowVision, #available(macOS 14.2, *),
                  let found = try? await readPoint(location,window:window,hit:original) else { return nil }
            target = found
        }
        guard let name = target.name, let rect = target.control, rect.contains(location),
              await hit(location,in:window) == original, !Task.isCancelled else { return nil }
        let frame = CGRect(x:rect.minX,y:window.top-rect.maxY,width:rect.width,height:rect.height)
        guard frame.contains(point), NSScreen.screens.contains(where:{ $0.visibleFrame.contains(frame) }) else { return nil }
        var snapshot = LearningSnapshot(app:String((app.localizedName ?? "Current app").prefix(64)),labels:[name],
                                        status:optical ? "Local toolbar reading" : "Accessible control",pid:pid,
                                        targets:[name:CGPoint(x:frame.midX,y:frame.midY)])
        snapshot.window = window
        snapshot.usedVision = optical
        snapshot.originalHit = original
        snapshot.pointedAt = location
        guard isCurrent(snapshot) else { return nil }
        return (snapshot,name,frame)
    }

    /// No capture during tracking. OCR can inform a lesson but cannot
    /// establish a stable native control identity by itself.
    static func lessonPoint(_ name:String, in snapshot:LearningSnapshot) async -> CGPoint? {
        guard let anchor = snapshot.anchors[name], let point = snapshot.targets[name],
              let window = snapshot.window else { return nil }
        let location = CGPoint(x:point.x,y:window.top-point.y)
        func current() -> Bool {
            guard !Task.isCancelled, AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  MacWorkspace().active == window.owner, allowed(window.owner),
                  snapshot.displays == ScreenBinding.currentDisplays(),
                  !snapshot.usedVision || (UserDefaults.standard.bool(forKey:visionKey) && CGPreflightScreenCaptureAccess()),
                  let visible = PointerOcclusion.current().target(location,pid:snapshot.pid)
            else { return false }
            return visible.id == window.id && visible.bounds.integral == window.frame.integral
        }
        guard current(), await verify(anchor,name:name,point:location,window:window), current() else { return nil }
        return point
    }

    nonisolated private static func verify(_ anchor:Anchor,name:String,point:CGPoint,window:LearningWindow) async -> Bool {
        let tree = BrowserManual.LiveTree(pid:window.owner.pid,deadline:.now.advanced(by:.milliseconds(180)),timeout:0.012)
        func sameFocus() -> Bool {
            guard let pair = try? tree.focused(), pair.window == anchor.root, pair.focus == anchor.focus,
                  (try? safeFocus(tree,pair.focus)) == true else { return false }
            return true
        }
        guard sameFocus(), let fresh = await hit(point,in:window), fresh.identity == anchor.node,
              fresh.name == name, fresh.control == anchor.frame, fresh.role == anchor.role,
              (try? tree.flag(anchor.node,"AXEnabled")) == true,
              (try? tree.flag(anchor.node,"AXBusy")) == false,
              sameFocus(), !Task.isCancelled else { return false }
        return true
    }

    static func accessibleButton(_ snapshot:LearningSnapshot) -> AXUIElement? {
        guard !snapshot.usedVision, snapshot.originalHit?.name != nil else { return nil }
        return snapshot.originalHit?.identity
    }

    static func samePointTarget(_ a:LearningSnapshot,_ b:LearningSnapshot) -> Bool {
        a.window == b.window && a.pointedAt == b.pointedAt && a.originalHit != nil &&
            a.originalHit == b.originalHit && a.usedVision == b.usedVision
    }

    /// Recheck the underlying AX identity without ever repeating an OCR capture.
    static func stillPointing(_ snapshot:LearningSnapshot) async -> Bool {
        guard let window = snapshot.window, let point = snapshot.pointedAt,
              let original = snapshot.originalHit, isCurrent(snapshot),
              await hit(point,in:window) == original, !Task.isCancelled else { return false }
        return isCurrent(snapshot)
    }

    static func guideFrame(origin:AppIdentity,id:CGWindowID,bounds:CGRect,rect:CGRect) -> CGRect? {
        guard let top = NSScreen.screens.first?.frame.maxY, bounds.contains(rect),
              unobscured(LearningWindow(id:id,frame:bounds,top:top,owner:origin),
                         at:CGPoint(x:rect.midX,y:rect.midY)) else { return nil }
        let frame = CGRect(x:rect.minX,y:top-rect.maxY,width:rect.width,height:rect.height)
        return NSScreen.screens.contains(where:{ $0.visibleFrame.contains(frame) }) ? frame : nil
    }

    // Immutable AX handles are compared only. All traversal runs on the worker.
    struct ToolbarProof: @unchecked Sendable, Equatable {
        let match:BrowserManual.ToolbarMatch<AXUIElement>
        let frame:CGRect
    }

    // Exclude browsers (including private windows) without inspecting window titles.
    nonisolated private static func supportsNamedToolbar(_ bundle:String) -> Bool {
        supportsVision(bundle) || ["com.apple.finder","com.apple.preview","com.apple.textedit",
            "com.apple.keynote","com.apple.iwork.keynote","com.apple.iwork.pages","com.apple.iwork.numbers"]
            .contains(bundle.lowercased())
    }

    static func spokenToolbar(_ label:String,origin:AppIdentity,id:CGWindowID) async -> ToolbarProof? {
        guard supportsNamedToolbar(origin.bundle), !Task.isCancelled, let window = currentWindow(origin), window.id == id else { return nil }
        let worker = Task.detached(priority:.userInitiated) { () throws -> ToolbarProof? in
            let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(400)),timeout:0.012)
            guard let match = try BrowserManual.toolbarMatch(tree,requested:label),
                  match.windowFrame == window.frame,
                  let attached = try tree.attribute(match.node,"AXWindow"),
                  CFEqual(attached,match.window) else { return nil }
            let app = AXUIElementCreateApplication(origin.pid)
            try tree.prepare(app)
            let r = match.frame
            var element:AXUIElement?
            guard AXUIElementCopyElementAtPosition(app,Float(r.midX),Float(r.midY),&element) == .success,
                  let element, try tree.owned(element) else { return nil }
            if element != match.node {
                guard try tree.parent(element) == match.node,
                      try ["AXImage","AXStaticText"].contains(tree.text(element,"AXRole")) else { return nil }
            }
            guard try tree.frame(match.node) == r, try tree.flag(match.node,"AXEnabled"),
                  try !tree.flag(match.node,"AXHidden") else { return nil }
            return ToolbarProof(match:match,frame:CGRect(x:r.minX,y:window.top-r.maxY,width:r.width,height:r.height))
        }
        let proof = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        guard let proof, !Task.isCancelled, currentWindow(origin) == window,
              guideFrame(origin:origin,id:id,bounds:window.frame,rect:proof.match.frame) == proof.frame else { return nil }
        return proof
    }

    static func check() {
        precondition(label("Piano roll") == "Piano roll" && label("PLAY") == "Play")
        precondition(label("New File…") == "New file" && label("View Channel Rack") == "View channel rack")
        precondition(label("My project.flp") == nil && label("Send code 1234") == nil)
        precondition(label("Play\nStop") == nil && label("someone@example.org") == nil)
        precondition(supportsVision("com.image-line.FLStudio") && !supportsVision("com.apple.Safari"))
        precondition(supportsNamedToolbar("com.apple.Preview") && supportsNamedToolbar("com.apple.dt.Xcode"))
        precondition(!supportsNamedToolbar("com.google.Chrome") && !supportsNamedToolbar("com.apple.Notes"))
        var controls = LessonTargets<Anchor>()
        controls.add("Play",point:.zero)
        controls.add("Play",point:CGPoint(x:120,y:0))
        precondition(controls.labels == ["Play"] && controls.targets["Play"] == nil)
        let privateApp = AppIdentity(pid:1,path:"/Example",bundle:"com.apple.Passwords",launched:.distantPast)
        precondition(!allowed(privateApp))
        let display = CGRect(x:-1440,y:-100,width:1440,height:900)
        let window = CGRect(x:-1500,y:-80,width:1440,height:740)
        let bar = CGRect(x:-1500,y:-55,width:1440,height:48)
        let point = CGPoint(x:-840,y:-40)
        precondition(secure("AXSecureTextField") && secure("AXSecureTextArea") && !secure("AXButton"))
        let neighbour = CGRect(x:0,y:0,width:1920,height:1080)
        precondition(uniqueDisplay([display,neighbour],for:bar) == nil)
        precondition(uniqueDisplay([display,neighbour],for:bar.intersection(display)) == 0)
        precondition(uniqueDisplay([display,display],for:bar.intersection(display)) == nil)
        precondition(uniqueDisplay([display,neighbour],for:CGRect(x:-16,y:32,width:16,height:24)) == 0)
        precondition(uniqueDisplay([display,neighbour],for:CGRect(x:-16,y:32,width:32,height:24)) == nil)
        precondition(uniqueDisplay([],for:bar) == nil)
        let crop = cursorCrop(point,toolbar:bar,window:window,display:display,scale:2)
        precondition(crop == CGRect(x:-968,y:-55,width:256,height:48))
        precondition(cursorCrop(point,toolbar:bar,window:window,display:display,scale:1)?.width == 512)
        precondition(cursorCrop(CGPoint(x:-1438,y:-40),toolbar:bar,window:window,display:display,scale:2)?.minX == -1440)
        precondition(cursorCrop(CGPoint(x:-840,y:120),toolbar:window,window:window,display:display,scale:2) == nil)
        precondition(cursorCrop(point,toolbar:bar,window:window,display:display,scale:0) == nil)
        let box = CGRect(x:0.25,y:0.5,width:0.5,height:0.25)
        guard let crop else { preconditionFailure("Expected a valid toolbar crop") }
        precondition(soleBox([box],crop:crop,point:point)?.1 == CGRect(x:-904,y:-43,width:128,height:12))
        precondition(soleBox([box,box],crop:crop,point:point) == nil)
        precondition(soleBox([box],crop:crop,point:CGPoint(x:-840,y:-20)) == nil)
        precondition(soleBox([box.offsetBy(dx:-0.3,dy:0)],crop:crop,point:point) == nil)
    }
}
