import AppKit
import SwiftUI

/// The overlay has no event handlers. Input is owned by the command controller.
@MainActor final class ProxaPointer {
    private let cursor = PointerPanel()
    private let grid = PointerPanel()
    private let hint = PointerPanel()
    private let target = PointerPanel()
    private let lessonRing = PointerPanel()
    private var ringWatch: Task<Void, Never>?
    private var ringExpiry: Task<Void, Never>?
    private var ringID: UUID?
    private var exclusions: [CGRect] = []
    private var pinned = false
    private var card: CoachHint?
    var coaching: Bool { hint.isVisible }
    /// True while a coach card, a target, the grid or a pointer flight is showing. Read by plain Escape
    /// (apps/macos/EscapeState.swift); Stop hides all of it.
    var busy: Bool { coaching || target.isVisible || grid.isVisible || motion != nil }
    private let glyph = PointerGlyph(frame: NSRect(x: 0, y: 0, width: 56, height: 56))
    private var motion: Task<Void, Never>?
    private var motionOwner:UUID?
    var settledTip:CGPoint? { cursor.isVisible && cursor.ignoresMouseEvents && motion == nil ? location : nil }

    /// Only stop the flight begun by this cue. A newer pointer command owns its own motion.
    func withdrawFlight(_ owner:UUID) -> CGPoint? {
        guard motionOwner == owner, motion != nil else { return nil }
        motion?.cancel()
        motion = nil
        motionOwner = nil
        return location
    }
    private var location: CGPoint?

    init() {
        cursor.setContentSize(glyph.frame.size)
        cursor.contentView = glyph
        cursor.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        grid.contentView = PointerGrid()
        target.contentView = NSHostingView(rootView: Circle()
            .strokeBorder(Ink.accent, lineWidth: 2.5)
            .background(Circle().strokeBorder(.white, lineWidth: 5))
            .frame(width: 34, height: 34))
        target.setContentSize(CGSize(width: 34, height: 34))
        lessonRing.contentView = NSHostingView(rootView: LessonRing())
        lessonRing.setContentSize(CGSize(width: 48, height: 48))
        lessonRing.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        hint.hasShadow = true
    }

    func coach(title: String, step: String, detail: String, avoiding: [CGRect]) {
        guard !grid.isVisible, cursor.isVisible, let location,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(location) }) else {
            hideCoach()
            return
        }
        let defaults = UserDefaults.standard
        pinned = defaults.bool(forKey: "proxa.coach.fixed")
        exclusions = avoiding
        let size = defaults.double(forKey: "proxa.coach.size")
        let next = CoachHint(title: title, step: step, detail: detail,
                             size: size == 0 ? 16 : min(22, max(14, size)))
        if card != next {
            let host = NSHostingView(rootView: next)
            hint.contentView = host
            hint.setContentSize(host.fittingSize)
            card = next
        }
        positionHint(at: location, screen: screen)
    }

    private func positionHint(at point: CGPoint, screen: NSScreen) {
        guard card != nil else { return }
        guard let frame = CoachPlacement.frame(at: point, size: hint.frame.size, in: screen.visibleFrame,
                                               fixed: pinned, avoiding: exclusions + [cursor.frame]) else {
            hint.orderOut(nil)
            target.orderOut(nil)
            return
        }
        if hint.frame != frame { hint.setFrame(frame, display: false) }
        target.setFrameOrigin(CGPoint(x: point.x - 17, y: point.y - 17))
        if !target.isVisible { target.orderFrontRegardless() }
        if !hint.isVisible { hint.orderFrontRegardless() }
    }

    /// The caller verifies a single control in the focused window. The ring
    /// has its own lifetime so a routine coach refresh cannot dismiss it.
    @discardableResult func circleLesson(at point: CGPoint,
        validate: (@MainActor () async -> Bool)? = nil) -> Bool {
        hideLessonRing()
        guard point.x.isFinite, point.y.isFinite, (validate != nil || cursor.isVisible), !grid.isVisible,
              NSScreen.screens.contains(where: { $0.visibleFrame.contains(point) }) else { return false }
        let id = UUID()
        ringID = id
        let size = lessonRing.frame.size
        lessonRing.setFrameOrigin(CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
        lessonRing.orderFrontRegardless()
        // Validation never delays expiry or an explicit Stop. A late result
        // from an earlier ring cannot retire the next one.
        if let validate {
            ringWatch = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for:.milliseconds(160)) } catch { return }
                    guard self?.ringID == id else { return }
                    let valid = await validate()
                    guard !Task.isCancelled, self?.ringID == id else { return }
                    if !valid { self?.expireLessonRing(id); return }
                }
            }
        }
        ringExpiry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            self?.expireLessonRing(id)
        }
        return true
    }

    private func expireLessonRing(_ id: UUID) {
        guard ringID == id else { return }
        hideLessonRing()
    }

    func hideLessonRing() {
        ringID = nil
        ringWatch?.cancel()
        ringWatch = nil
        ringExpiry?.cancel()
        ringExpiry = nil
        if lessonRing.isVisible { lessonRing.orderOut(nil) }
    }

    /// Exercise real nonactivating windows with synthetic, delayed AX results.
    func checkTrackedRing(in area:CGRect) async {
        let prior = NSApp.keyWindow
        let point = CGPoint(x:area.midX,y:area.midY)
        let saved = location
        var checks = 0
        precondition(circleLesson(at:point) {
            checks += 1
            return checks == 1
        })
        for _ in 0..<50 where lessonRing.isVisible { try? await Task.sleep(for:.milliseconds(20)) }
        precondition(checks == 2 && !lessonRing.isVisible && ringWatch == nil && ringExpiry == nil)
        var reply:CheckedContinuation<Bool,Never>?
        precondition(circleLesson(at:point) {
            await withCheckedContinuation { reply = $0 }
        })
        for _ in 0..<40 where reply == nil { try? await Task.sleep(for:.milliseconds(20)) }
        guard let reply else { preconditionFailure("The pending validation never started") }
        precondition(circleLesson(at:point) { true })
        let replacement = ringID
        reply.resume(returning:false)
        try? await Task.sleep(for:.milliseconds(220))
        precondition(lessonRing.isVisible && ringID == replacement && ringWatch != nil)
        precondition(!lessonRing.canBecomeKey && lessonRing.ignoresMouseEvents && NSApp.keyWindow === prior)
        hide()
        precondition(!lessonRing.isVisible && ringID == nil && ringWatch == nil && ringExpiry == nil)
        precondition(saved == location && !cursor.isVisible)
        let parked = CGPoint(x:area.midX,y:area.maxY-36)
        show(at:parked,animated:false)
        let firstCue = UUID()
        show(at:point,owner:firstCue)
        if motion != nil {
            precondition(withdrawFlight(UUID()) == nil && motion != nil)
            precondition(withdrawFlight(firstCue) == parked && motion == nil)
        }
        try? await Task.sleep(for:.milliseconds(330))
        precondition(motion == nil && location == (NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ||
            UserDefaults.standard.bool(forKey:"proxa.coach.reduce") ? point : parked))
        show(at:parked,animated:false)
        show(at:CGPoint(x:area.minX+48,y:area.midY))
        try? await Task.sleep(for:.milliseconds(60))
        show(at:point)
        for _ in 0..<60 where location != point { try? await Task.sleep(for:.milliseconds(15)) }
        precondition(location == point && cursor.isVisible && cursor.ignoresMouseEvents && NSApp.keyWindow === prior)
        show(at:parked)
        interruptMotion(at:point)
        try? await Task.sleep(for:.milliseconds(340))
        precondition(location == point && motion == nil)
        hide()
        print("On-screen pointer reached the replacement target and stopped without stealing focus")
        print("Lesson ring withdrew on stale evidence, ignored a late reply and cleared on dismissal without moving the pointer")
    }

    func checkOverlay(in area:CGRect) {
        let prior = NSApp.keyWindow
        let point = CGPoint(x:area.midX,y:area.midY)
        show(at:point,animated:false)
        coach(title:"Search in Chrome",step:"Step 1 of 3",detail:"Review the search.",avoiding:[])
        precondition(hint.ignoresMouseEvents && !hint.canBecomeKey && !target.canBecomeKey)
        if area.width >= 900 && area.height >= 600 { precondition(coaching && area.contains(hint.frame)) }
        circleLesson(at:point)
        precondition(lessonRing.isVisible && lessonRing.ignoresMouseEvents && !lessonRing.canBecomeKey && !lessonRing.canBecomeMain)
        precondition(abs(lessonRing.frame.midX-point.x) <= 1 && abs(lessonRing.frame.midY-point.y) <= 1)
        circleLesson(at:point,validate:{ false })
        precondition(ringWatch != nil)
        let first = ringID!
        circleLesson(at:point)
        precondition(ringWatch == nil)
        expireLessonRing(first)
        precondition(lessonRing.isVisible && ringID != first && ringExpiry != nil)
        expireLessonRing(ringID!)
        precondition(!lessonRing.isVisible && ringID == nil && ringExpiry == nil)
        precondition(NSApp.keyWindow === prior)
        show(at:CGPoint(x:area.minX+8,y:area.maxY-8))
        interruptMotion(at:point)
        precondition(location == point && motion == nil)
        circleLesson(at:point)
        showGrid(in:area)
        precondition(!coaching && !lessonRing.isVisible)
        hideGrid()
        circleLesson(at:point)
        hide()
        circleLesson(at:point)
        precondition(!lessonRing.isVisible && ringExpiry == nil)
    }

    func hideCoach() {
        card = nil
        hint.orderOut(nil)
        target.orderOut(nil)
    }

    func interruptMotion(at point: CGPoint) {
        hideLessonRing()
        motion?.cancel()
        motion = nil
        if location != nil { show(at: point, animated: false) }
    }

    func show(at point: CGPoint, animated: Bool = true, owner:UUID? = nil) {
        hideLessonRing()
        motion?.cancel()
        motion = nil
        motionOwner = nil
        guard point.x.isFinite, point.y.isFinite else { hide(); return }
        guard animated, let start = location, cursor.isVisible,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              !UserDefaults.standard.bool(forKey: "proxa.coach.reduce"),
              hypot(point.x - start.x, point.y - start.y) > 8 else {
            place(point)
            return
        }
        // Adapted from Clicky OverlayWindow.animateBezierFlightArc (MIT).
        // AppKit's Y axis points up. Only lift within a shared visible display.
        let distance = hypot(point.x-start.x,point.y-start.y)
        let area = NSScreen.screens.first { $0.visibleFrame.contains(start) && $0.visibleFrame.contains(point) }?.visibleFrame
        let clearance = max(0,(area?.maxY ?? max(start.y,point.y)) - max(start.y,point.y) - 8)
        let lift = min(distance * 0.2,80,clearance)
        let duration = min(0.30,max(0.15,distance / 3200))
        motionOwner = owner
        motion = Task { @MainActor [weak self] in
            let began = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let t = min(1, (ProcessInfo.processInfo.systemUptime - began) / duration)
                if t >= 1 { self?.place(point); self?.motion = nil; self?.motionOwner = nil; return }
                let progress = t * t * (3 - 2 * t)
                let arc = 2 * progress * (1-progress) * lift
                self?.place(CGPoint(x: start.x + (point.x - start.x) * progress,
                                    y: start.y + (point.y - start.y) * progress + arc))
                do { try await Task.sleep(for: .milliseconds(12)) } catch { return }
            }
        }
    }

    private func place(_ point: CGPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else {
            hideLessonRing()
            cursor.orderOut(nil)
            hint.orderOut(nil)
            target.orderOut(nil)
            return
        }
        location = point
        let size = glyph.frame.size
        glyph.left = point.x + size.width > screen.frame.maxX
        glyph.above = point.y - size.height < screen.frame.minY
        let tip = glyph.tip
        let origin = CGPoint(x: point.x - tip.x, y: point.y - (size.height - tip.y))
        cursor.setFrame(CGRect(origin: origin, size: size), display: true)
        if !cursor.isVisible { cursor.orderFrontRegardless() }
        positionHint(at: point, screen: screen)
    }

    func hide() {
        hideLessonRing()
        hideCoach()
        motion?.cancel()
        motion = nil
        motionOwner = nil
        location = nil
        cursor.orderOut(nil)
        hideGrid()
    }

    func showGrid(in area: CGRect) {
        hideLessonRing()
        guard !area.isEmpty, !area.isInfinite, !area.isNull,
              area.origin.x.isFinite, area.origin.y.isFinite else { hideGrid(); return }
        hideCoach()
        grid.setFrame(area, display: true)
        grid.contentView?.needsDisplay = true
        grid.orderFrontRegardless()
    }

    func hideGrid() { grid.orderOut(nil) }
}

private struct LessonRing: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let width: CGFloat = contrast == .increased ? 4 : 3
        ZStack {
            Circle().stroke(.white, lineWidth: width + 3)
            Circle().stroke(contrast == .increased ? Ink.base : Ink.accent, lineWidth: width)
        }
        .frame(width: 39, height: 39)
        .frame(width: 48, height: 48)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct CoachHint: View, Equatable {
    let title: String
    let step: String
    let detail: String
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                WaveMark(state: .teaching).frame(width: 24, height: 24).accessibilityHidden(true)
                Text(title).font(.system(size: size, weight: .semibold))
                Spacer(minLength: 4)
                Text(step).font(.system(size: max(13, size - 3), weight: .medium))
                    .monospacedDigit().foregroundStyle(Ink.accent)
            }
            Text(detail).font(.system(size: size)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).frame(width: size > 18 ? 360 : 314, alignment: .leading)
        .glass(20).accessibilityElement(children: .combine)
    }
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

private let pointerBlue = NSColor(Color.proxaBlue)
private let gridBlue = NSColor(Ink.accent)

private func drawPointerLabel(_ text: String, centre: CGPoint, width: CGFloat) {
    let rect = CGRect(x: centre.x - width / 2, y: centre.y - 13, width: width, height: 26)
    let badge = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
    gridBlue.setFill()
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

    // The panel and the artwork use the same hotspot in flipped view coordinates.
    var tip: CGPoint {
        CGPoint(x: left ? bounds.width - 8 : 8, y: above ? bounds.height - 8 : 8)
    }

    private static let storm: CGPath = {
        // Use the designer’s grid so the end of the stem sits exactly at the origin.
        let mark = WaveRibbons().path(in: CGRect(x: 16.5, y: 11.5, width: 30.9, height: 48.9))
        let origin = CGAffineTransform(rotationAngle: 112 * .pi / 180)
            .translatedBy(x: -18.75, y: -60.4)
        var pointer = Path()
        pointer.addPath(mark, transform: origin)
        // A small arrowhead keeps the hotspot legible at normal desktop scale.
        pointer.move(to: .zero)
        pointer.addLine(to: CGPoint(x: 6, y: 13))
        pointer.addLine(to: CGPoint(x: 8, y: 8))
        pointer.addLine(to: CGPoint(x: 13, y: 6))
        pointer.closeSubpath()
        return pointer.cgPath
    }()

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: tip.x, y: tip.y)
        // Rotate instead of mirroring so the cyclone keeps its handedness at edges.
        let turns: CGFloat = above ? (left ? 2 : -1) : (left ? 1 : 0)
        context.rotate(by: turns * .pi / 2)
        context.setLineJoin(.round)
        context.setLineWidth(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 4 : 3)
        context.setStrokeColor(NSColor.white.cgColor)
        context.setShadow(offset: CGSize(width: 0, height: -1), blur: 3,
                          color: NSColor(Color.proxaInk).withAlphaComponent(0.36).cgColor)
        context.addPath(Self.storm)
        context.strokePath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.setFillColor(pointerBlue.cgColor)
        context.addPath(Self.storm)
        context.fillPath()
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
