import AppKit

/// The overlay has no event handlers. Input is owned by the command controller.
@MainActor final class ProxaPointer {
    private let cursor = PointerPanel()
    private let grid = PointerPanel()
    private let glyph = PointerGlyph(frame: NSRect(x: 0, y: 0, width: 106, height: 70))
    private var motion: Task<Void, Never>?
    private var location: CGPoint?

    init() {
        cursor.setContentSize(glyph.frame.size)
        cursor.contentView = glyph
        cursor.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        grid.contentView = PointerGrid()
    }

    func show(at point: CGPoint, animated: Bool = true) {
        motion?.cancel()
        guard point.x.isFinite, point.y.isFinite else { hide(); return }
        guard animated, let start = location, cursor.isVisible,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              hypot(point.x - start.x, point.y - start.y) > 8 else {
            place(point)
            return
        }
        motion = Task { @MainActor [weak self] in
            let began = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let t = min(1, (ProcessInfo.processInfo.systemUptime - began) / 0.16)
                let progress = 1 - pow(1 - t, 3)
                self?.place(CGPoint(x: start.x + (point.x - start.x) * progress,
                                    y: start.y + (point.y - start.y) * progress))
                if t >= 1 { return }
                do { try await Task.sleep(for: .milliseconds(12)) } catch { return }
            }
        }
    }

    private func place(_ point: CGPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else {
            cursor.orderOut(nil)
            return
        }
        location = point
        let size = glyph.frame.size
        glyph.left = point.x + size.width > screen.frame.maxX
        glyph.above = point.y - size.height < screen.frame.minY
        let origin = CGPoint(x: point.x - (glyph.left ? size.width - 8 : 8),
                             y: point.y - (glyph.above ? 8 : size.height - 8))
        cursor.setFrame(CGRect(origin: origin, size: size), display: true)
        if !cursor.isVisible { cursor.orderFrontRegardless() }
    }

    func hide() {
        motion?.cancel()
        motion = nil
        location = nil
        cursor.orderOut(nil)
        hideGrid()
    }

    func showGrid(in area: CGRect) {
        guard !area.isEmpty, !area.isInfinite, !area.isNull,
              area.origin.x.isFinite, area.origin.y.isFinite else { hideGrid(); return }
        grid.setFrame(area, display: true)
        grid.contentView?.needsDisplay = true
        grid.orderFrontRegardless()
    }

    func hideGrid() { grid.orderOut(nil) }
}

private final class PointerPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        setAccessibilityElement(false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Do not let the menu bar shift the tip away from the commanded point.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private let pointerBlue = NSColor(srgbRed: 0.01, green: 0.34, blue: 0.86, alpha: 1)

private func drawPointerLabel(_ text: String, centre: CGPoint, width: CGFloat) {
    let rect = CGRect(x: centre.x - width / 2, y: centre.y - 13, width: width, height: 26)
    let badge = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
    pointerBlue.setFill()
    badge.fill()
    NSColor.white.setStroke()
    badge.lineWidth = 1.4
    badge.stroke()
    let label = NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.white
    ])
    let size = label.size()
    label.draw(at: CGPoint(x: centre.x - size.width / 2, y: centre.y - size.height / 2))
}

private final class PointerGlyph: NSView {
    override var isFlipped: Bool { true }
    var left = false { didSet { if left != oldValue { needsDisplay = true } } }
    var above = false { didSet { if above != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        func position(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: left ? bounds.width - x : x, y: above ? bounds.height - y : y)
        }
        let arrow = NSBezierPath()
        arrow.move(to: position(8, 8))
        arrow.line(to: position(36, 28))
        arrow.line(to: position(22, 29))
        arrow.line(to: position(14, 41))
        arrow.close()
        arrow.lineJoinStyle = .round
        arrow.lineWidth = 2.3
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 5
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
        shadow.set()
        NSColor.white.setStroke()
        arrow.stroke()
        NSGraphicsContext.restoreGraphicsState()
        pointerBlue.setFill()
        arrow.fill()
        drawPointerLabel("Proxa", centre: position(62, 47), width: 62)
    }
}

private final class PointerGrid: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width / 3, h = bounds.height / 3
        let lines = NSBezierPath()
        for index in 0...3 {
            let n = CGFloat(index)
            lines.move(to: CGPoint(x: w * n, y: 0))
            lines.line(to: CGPoint(x: w * n, y: bounds.height))
            lines.move(to: CGPoint(x: 0, y: h * n))
            lines.line(to: CGPoint(x: bounds.width, y: h * n))
        }
        NSColor.white.withAlphaComponent(0.85).setStroke()
        lines.lineWidth = 3
        lines.stroke()
        pointerBlue.setStroke()
        lines.lineWidth = 1
        lines.stroke()
        for index in 0..<9 {
            let centre = CGPoint(x: CGFloat(index % 3) * w + min(24, w / 2),
                                 y: CGFloat(index / 3) * h + min(24, h / 2))
            drawPointerLabel(String(index + 1), centre: centre, width: 28)
        }
    }
}
