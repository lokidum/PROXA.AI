import Foundation

/// Snapshot at speech onset. AppKit describes the displays and pointer in
/// points from the bottom left. Window Server bounds count down from the top.
struct ScreenBinding: Equatable, Sendable {
    struct Display: Equatable, Sendable {
        let id: UInt32
        let frame: CGRect
        let visible: CGRect
        let scale: CGFloat
        let rotation: Double
    }

    struct Window: Equatable, Sendable {
        let id: UInt32
        let bounds: CGRect
    }

    let window: Window
    let displays: [Display]
    let pointer: CGPoint
    let visible: Bool

    private static func usable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && rect.origin.x.isFinite && rect.origin.y.isFinite &&
        rect.size.width > 0 && rect.size.height > 0 &&
        rect.maxX.isFinite && rect.maxY.isFinite && rect.maxX > rect.minX && rect.maxY > rect.minY
    }

    static func valid(_ displays: [Display]) -> Bool {
        guard let primary = displays.first, primary.frame.origin == .zero else { return false }
        var ids = Set<UInt32>()
        for (index,display) in displays.enumerated() {
            guard display.id != 0, ids.insert(display.id).inserted,
                  usable(display.frame), usable(display.visible), display.frame.contains(display.visible),
                  display.scale.isFinite, display.scale > 0,
                  [0,90,180,270].contains(display.rotation),
                  (primary.frame.maxY - display.frame.maxY).isFinite,
                  (primary.frame.maxY - display.frame.minY).isFinite else { return false }
            // Mirrored or overlapping outputs cannot uniquely ground a point.
            for previous in displays.prefix(index) where !previous.frame.intersection(display.frame).isEmpty {
                return false
            }
        }
        return true
    }

    init?(window: Window, displays: [Display], pointer: CGPoint, visible: Bool) {
        guard window.id != 0, Self.usable(window.bounds), Self.valid(displays),
              pointer.x.isFinite, pointer.y.isFinite, let primary = displays.first else { return nil }
        // Use the full frame, including menu bar and Dock, for fullscreen windows.
        // Both coordinate spaces use points. Retina scale is only an identity check.
        let top = primary.frame.maxY
        guard displays.contains(where: { display in
            let frame = display.frame
            let bounds = CGRect(x:frame.minX,y:top - frame.maxY,width:frame.width,height:frame.height)
            return !window.bounds.intersection(bounds).isEmpty
        }) else { return nil }
        self.window = window
        self.displays = displays
        self.pointer = pointer
        self.visible = visible
    }

    func matches(window: Window?, displays: [Display]) -> Bool {
        guard let window, Self.usable(window.bounds), Self.valid(displays) else { return false }
        return self.window == window && self.displays == displays
    }

    /// Both points are in Quartz coordinates. Inset only a sufficiently
    /// large window so a tiny window cannot produce a reflected target.
    var clickLocation:CGPoint? {
        guard visible, let primary = displays.first else { return nil }
        let location = CGPoint(x:pointer.x,y:primary.frame.maxY-pointer.y)
        return window.bounds.contains(location) ? location : nil
    }

    var scrollLocation:CGPoint {
        let rect = window.bounds
        if rect.width > 40, rect.height > 120, let tip = clickLocation,
           rect.insetBy(dx:20,dy:60).contains(tip) { return tip }
        return CGPoint(x:rect.midX,y:rect.midY)
    }

    func matchesPointer(_ point: CGPoint, visible: Bool) -> Bool {
        guard self.visible == visible else { return false }
        // Hidden-pointer scrolling uses the window centre. Clicks require a visible pointer.
        return !visible || (pointer == point && displays.contains { $0.frame.contains(point) })
    }
}
