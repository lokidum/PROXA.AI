import SwiftUI

/// A temporary location cue. This window never takes focus or sends mouse events.
@MainActor final class InsertionMarker {
    private let window = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private var generation = UUID()
    init() {
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.ignoresMouseEvents = true
        window.setAccessibilityElement(false)
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
    }
    func hide() {
        generation = UUID()
        window.orderOut(nil)
    }
    func show(_ bounds:CGRect, pid:pid_t) {
        hide()
        guard let primary = NSScreen.screens.first, bounds.width > 0, bounds.width <= 640,
              bounds.height > 0, bounds.height <= 65 else { return }
        let rect = NSRect(x:bounds.minX-6,y:primary.frame.maxY-bounds.maxY-67,width:bounds.width+116,height:bounds.height+73)
        guard NSScreen.screens.contains(where:{ $0.visibleFrame.contains(rect) }) else { return }
        let id = generation
        let host = NSHostingView(rootView:InsertionCue(size:bounds.size))
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(rect,display:true)
        window.orderFrontRegardless()
        Task { [weak self] in
            for _ in 0..<12 {
                try? await Task.sleep(for:.milliseconds(100))
                guard self?.generation == id else { return }
                if NSWorkspace.shared.frontmostApplication?.processIdentifier != pid { break }
            }
            if self?.generation == id { self?.hide() }
        }
    }
}

struct InsertionCue:View {
    let size:CGSize
    var body:some View {
        ZStack(alignment:.topLeading) {
            RoundedRectangle(cornerRadius:7).strokeBorder(.white,lineWidth:3.5)
                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(.blue,lineWidth:2))
                .frame(width:size.width+10,height:size.height+10).offset(x:1,y:1)
            Text("Proxa").font(.system(size:14,weight:.semibold)).foregroundStyle(.white)
                .padding(.horizontal,11).padding(.vertical,4)
                .background(Color(red:0,green:0.32,blue:0.85).gradient,in:.rect(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).stroke(.white))
                .offset(x:size.width+23,y:size.height+27)
            Image(systemName:"cursorarrow").font(.system(size:30,weight:.bold))
                .foregroundStyle(Color(red:0,green:0.38,blue:0.96))
                .background { Image(systemName:"cursorarrow").font(.system(size:33,weight:.black)).foregroundStyle(.white) }
                .offset(x:size.width+4,y:size.height+4)
        }.shadow(color:.blue.opacity(0.28),radius:4,y:3).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
