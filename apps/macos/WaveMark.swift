import AppKit
import SwiftUI

/// The same contour is drawn at menu bar, floating panel and app icon sizes.
struct WaveRibbons: Shape {
    func path(in rect: CGRect) -> Path {
        var ribbons = Path()
        let scale = min(rect.width / 138, rect.height / 80)
        let origin = CGPoint(x: rect.midX - 69 * scale, y: rect.midY - 40 * scale)
        for row in 0..<3 {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: origin.x + (x + CGFloat(2 - row) * 13) * scale,
                        y: origin.y + (y + CGFloat(row) * 27) * scale)
            }
            ribbons.move(to: point(0, 23))
            ribbons.addCurve(to: point(56, 5), control1: point(14, -2), control2: point(35, -4))
            ribbons.addCurve(to: point(112, 4), control1: point(77, 14), control2: point(94, 20))
            ribbons.addCurve(to: point(56, 22), control1: point(98, 29), control2: point(77, 30))
            ribbons.addCurve(to: point(0, 23), control1: point(35, 13), control2: point(18, 9))
            ribbons.closeSubpath()
        }
        return ribbons
    }
}

struct WaveMark: View {
    var body: some View {
        WaveRibbons()
            .fill(LinearGradient(colors: [Color(red: 0, green: 0.65, blue: 1),
                                          Color(red: 0, green: 0.4, blue: 0.95)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .accessibilityHidden(true)
    }

    static func menuImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 24, height: 16), flipped: true) { rect in
            guard let graphics = NSGraphicsContext.current?.cgContext else { return false }
            graphics.addPath(WaveRibbons().path(in: rect).cgPath)
            graphics.setFillColor(NSColor.black.cgColor)
            graphics.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Proxa"
        return image
    }
}
