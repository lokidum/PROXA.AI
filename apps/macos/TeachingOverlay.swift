import AppKit
import SwiftUI
import QuartzCore

@MainActor final class TeachingOverlay {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
    private var expiry: Task<Void, Never>?

    init() {
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle, .transient]
        panel.isRestorable = false
        panel.sharingType = .none
        panel.setAccessibilityElement(false)
    }

    #if DEBUG
    var panelVisible:Bool { panel.isVisible }
    #endif
    var visible:Bool { panel.isVisible && expiry != nil }

    @discardableResult func show(target: CGRect, label: String, avoiding: [CGRect], duration:Duration = .seconds(3)) -> Bool {
        hide()
        guard label.utf8.count <= 100,
              let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(target) }) else { return false }
        let font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        let width = (label as NSString).size(withAttributes: [.font: font]).width
        guard let scene = TeachingScene(target: target, label: label, textWidth: width,
                                        visible: screen.visibleFrame, avoiding: avoiding) else { return false }
        mount(scene, present: true, duration:duration)
        return true
    }

    private func mount(_ scene: TeachingScene, present: Bool, duration:Duration = .seconds(3)) {
        let quiet = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ||
            UserDefaults.standard.bool(forKey: "proxa.coach.reduce")
        let host = NSHostingView(rootView: TeachingArtwork(scene: scene))
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(scene.frame, display: true)
        if !quiet {
            host.wantsLayer = true
            let reveal = CABasicAnimation(keyPath: "opacity")
            reveal.fromValue = 0
            reveal.toValue = 1
            reveal.duration = 0.18
            reveal.timingFunction = CAMediaTimingFunction(name: .easeOut)
            host.layer?.add(reveal, forKey: "reveal")
        }
        if present { panel.orderFrontRegardless() }
        expiry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: duration) } catch { return }
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        expiry?.cancel()
        expiry = nil
        panel.contentView?.layer?.removeAnimation(forKey: "reveal")
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func check() {
        precondition(panel.ignoresMouseEvents && !panel.canBecomeKey && !panel.canBecomeMain)
        precondition(panel.styleMask.contains(.nonactivatingPanel) && panel.sharingType == .none)
        let screen = CGRect(x: -1280, y: -200, width: 1280, height: 800)
        func scene(_ target: CGRect, _ label: String = "Trim", _ exclusions: [CGRect] = []) -> TeachingScene? {
            TeachingScene(target: target, label: label, textWidth: 34, visible: screen, avoiding: exclusions)
        }
        for x: CGFloat in [-1280, -680, -64] {
            for y: CGFloat in [-200, 110, 568] {
                let target = CGRect(x: x, y: y, width: 64, height: 32)
                guard let marker = scene(target) else { preconditionFailure("Missing edge annotation") }
                precondition(screen.contains(marker.frame) && !marker.box.intersects(marker.pill))
                precondition(scene(target, "Trim", [screen]) == nil)
            }
        }
        let centre = CGRect(x: -650, y: 120, width: 60, height: 30)
        precondition(scene(centre, "Trim\nClick") == nil && scene(centre, "Trim\u{202E}") == nil)
        precondition(scene(.null) == nil && scene(.infinite) == nil && scene(.zero) == nil)
        precondition(scene(centre, "Trim", [CGRect(x: -560, y: 90, width: 200, height: 100)]) != nil)
        guard let sample = scene(centre) else { preconditionFailure("Missing teaching scene") }
        mount(sample, present: false)
        precondition(!panel.isVisible && expiry != nil && panel.contentView != nil)
        let first = expiry
        hide()
        precondition(first?.isCancelled == true && !panel.isVisible && expiry == nil && panel.contentView == nil)
    }
}

private struct TeachingArtwork: View {
    let scene: TeachingScene
    private let blue = Color(red: 0.0, green: 0.36, blue: 0.91)

    var body: some View {
        let size = scene.frame.size
        let box = scene.box.applying(.init(scaleX: size.width, y: size.height))
        let pill = scene.pill.applying(.init(scaleX: size.width, y: size.height))
        let line = arrow(size)
        ZStack(alignment: .topLeading) {
            let border = RoundedRectangle(cornerRadius: min(12, box.height / 3), style: .continuous)
            border.fill(blue.opacity(0.07))
                .overlay(border.stroke(.white, lineWidth: 5))
                .overlay(border.stroke(blue, lineWidth: 2.5))
                .frame(width: box.width, height: box.height)
                .position(x: box.midX, y: box.midY)
            line.stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .overlay(line.stroke(blue, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)))
            Text(verbatim: scene.label)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1).foregroundStyle(.white)
                .frame(width: pill.width, height: pill.height)
                .background(LinearGradient(colors: [Color(red: 0.01, green: 0.42, blue: 0.95), blue],
                                           startPoint: .top, endPoint: .bottom), in: Capsule())
                .overlay(Capsule().strokeBorder(.white, lineWidth: 1.5))
                .shadow(color: blue.opacity(0.25), radius: 3, y: 2)
                .position(x: pill.midX, y: pill.midY)
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func arrow(_ size: CGSize) -> Path {
        let start = CGPoint(x: scene.tail.x * size.width, y: scene.tail.y * size.height)
        let tip = CGPoint(x: scene.tip.x * size.width, y: scene.tip.y * size.height)
        let angle = atan2(tip.y - start.y, tip.x - start.x)
        return Path { path in
            path.move(to: start)
            path.addLine(to: tip)
            for offset in [-0.62, 0.62] {
                path.move(to: tip)
                path.addLine(to: CGPoint(x: tip.x - 9 * cos(angle + offset), y: tip.y - 9 * sin(angle + offset)))
            }
        }
    }
}

struct TeachingOverlayPreview: View {
    var body: some View {
        ZStack {
            Color(red: 0.89, green: 0.94, blue: 0.99)
            Label("Trim", systemImage: "scissors").font(.headline).foregroundStyle(Color(red:0.04,green:0.15,blue:0.31))
                .frame(width: 100, height: 38).background(.white, in: .rect(cornerRadius: 9))
                .position(x: 120, y: 90)
            if let scene = TeachingScene(target: CGRect(x: 70, y: 71, width: 100, height: 38),
                                         label: "Trim", textWidth: 34,
                                         visible: CGRect(x: 0, y: 0, width: 400, height: 180), avoiding: []) {
                TeachingArtwork(scene: scene)
                    .position(x: scene.frame.midX, y: 180 - scene.frame.midY)
            }
        }.frame(width: 400, height: 180)
    }
}
