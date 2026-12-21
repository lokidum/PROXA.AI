import AppKit
import SwiftUI

/// What the ring shows. Set by the pointer flow, never read back as a decision.
@MainActor final class GazeRingModel: ObservableObject {
    @Published var fill = 0.0
    @Published var ready = false
    @Published var caption = ""
    @Published var spoken = ""
}

/// The ring on the control the pointer is resting on. It has no event handlers: it is click-through,
/// nonactivating and never key, so it can neither take a click nor answer a card.
@MainActor final class GazeRing {
    private let panel = GazeRingPanel()
    let model = GazeRingModel()
    private var lastSpoken = ""
    var visible: Bool { panel.isVisible }
    var window: NSWindow { panel }
    var clickThrough: Bool { panel.ignoresMouseEvents && !panel.canBecomeKey && !panel.canBecomeMain }

    init() {
        panel.contentView = NSHostingView(rootView: GazeRingView(model: model))
    }

    /// `frame` is the control's frame in AppKit screen coordinates. The ring is drawn just outside it, with a
    /// caption strip below.
    func show(around frame: CGRect, caption: String, fill: Double, ready: Bool, spoken: String) {
        guard frame.origin.x.isFinite, frame.origin.y.isFinite, frame.width.isFinite, frame.height.isFinite,
              frame.width > 0, frame.height > 0 else { hide(); return }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        model.fill = GazeRules.Ring.shown(fill, reduceMotion: reduce)
        model.ready = ready
        model.caption = caption
        model.spoken = spoken
        let pad = GazeRingView.pad
        let strip = GazeRingView.strip
        let outer = CGRect(x: frame.minX - pad, y: frame.minY - pad - strip, width: frame.width + pad * 2,
                           height: frame.height + pad * 2 + strip)
        if panel.frame != outer { panel.setFrame(outer, display: true) }
        model.objectWillChange.send()
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// For VoiceOver: one announcement for a change of state, not one for every tick.
    func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled, !text.isEmpty, text != lastSpoken else { return }
        lastSpoken = text
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    func hide() {
        lastSpoken = ""
        model.fill = 0
        model.ready = false
        if panel.isVisible { panel.orderOut(nil) }
    }

    /// Smoke check for the real window: it shows without taking focus or clicks, and goes away.
    func check(in area: CGRect) {
        let prior = NSApp.keyWindow
        let frame = CGRect(x: area.midX - 40, y: area.midY - 15, width: 80, height: 30)
        show(around: frame, caption: "Back 50 percent", fill: 0.5, ready: false, spoken: "Pressing Back, 50 percent")
        precondition(visible && clickThrough && NSApp.keyWindow === prior)
        precondition(abs(panel.frame.midX - frame.midX) <= 1)
        show(around: frame, caption: "Ready", fill: 1, ready: true, spoken: "Back is ready")
        precondition(model.ready && model.fill == 1)
        hide()
        precondition(!visible && model.fill == 0)
        show(around: CGRect(x: Double.nan, y: 0, width: 10, height: 10), caption: "", fill: 0, ready: false, spoken: "")
        precondition(!visible)
    }
}

private final class GazeRingPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        sharingType = .none
        hidesOnDeactivate = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        setAccessibilityElement(false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// The ring is black with a white halo, 21 to 1 either way, so it reads on any background. The countdown is a bar
/// that fills along the bottom of the ring, so it is a shape and a length, never only a colour. Ready is a double
/// dashed outline and a caption, so it differs from counting by shape and by words.
struct GazeRingView: View {
    static let pad = 8.0
    static let strip = 30.0
    @ObservedObject var model: GazeRingModel
    private let ink = Color(red: 0, green: 0, blue: 0)
    private let halo = Color.white

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 10).stroke(halo, lineWidth: 7)
                RoundedRectangle(cornerRadius: 10)
                    .stroke(ink, style: StrokeStyle(lineWidth: 3, dash: model.ready ? [7, 4] : []))
                if model.ready {
                    RoundedRectangle(cornerRadius: 6).stroke(ink, lineWidth: 2).padding(7)
                }
                GeometryReader { proxy in
                    let width = max(0, proxy.size.width - 16)
                    ZStack(alignment: .leading) {
                        Capsule().fill(halo).frame(width: width, height: 10)
                        Capsule().stroke(ink, lineWidth: 2).frame(width: width, height: 10)
                        Capsule().fill(ink).frame(width: width * model.fill, height: 6).padding(.leading, 2)
                    }
                    .position(x: proxy.size.width / 2, y: proxy.size.height - 9)
                }
                .opacity(model.fill > 0 ? 1 : 0)
            }
            Text(model.caption)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(ink)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(halo, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(ink, lineWidth: 1.5))
                .opacity(model.caption.isEmpty ? 0 : 1)
                .frame(height: Self.strip - 4)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.spoken)
    }
}
