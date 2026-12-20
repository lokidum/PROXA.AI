import AppKit
import Carbon

@MainActor struct HighlightedButton {
    let origin:AppIdentity
    let window:CGWindowID
    let binding:BrowserManual.ButtonBinding<AXUIElement>
    let frame:CGRect

    static func capture(_ node:AXUIElement,name:String,origin:AppIdentity,window:CGWindowID,frame:CGRect) -> Self? {
        guard !IsSecureEventInputEnabled(), AXIsProcessTrusted(), !DirectControl.isProtected(origin.bundle),
              MacWorkspace().active == origin else { return nil }
        let tree = BrowserManual.LiveTree(pid:origin.pid,deadline:.now.advanced(by:.milliseconds(45)),timeout:0.005)
        guard let binding = try? BrowserManual.bindButton(tree,node:node,name:name),
              LearningScreen.guideFrame(origin:origin,id:window,bounds:binding.bounds,rect:binding.frame) == frame else { return nil }
        // Only promise a follow-up when the pointer driver can hit this exact control.
        let app = AXUIElementCreateApplication(origin.pid)
        var hit:AXUIElement?
        guard (try? tree.prepare(app)) != nil,
              AXUIElementCopyElementAtPosition(app,Float(binding.frame.midX),Float(binding.frame.midY),&hit) == .success,
              hit == node, ContinuousClock.now < tree.deadline else { return nil }
        return Self(origin:origin,window:window,binding:binding,frame:frame)
    }

    func current(_ hit:AXUIElement) -> Bool {
        hit == binding.node &&
            Self.capture(hit,name:binding.name,origin:origin,window:window,frame:frame)?.binding == binding
    }
}
