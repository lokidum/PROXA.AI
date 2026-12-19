import SwiftUI

/// Only the outer floating panel uses glass. Reading surfaces stay solid.
struct PanelSurface: View {
    let radius: CGFloat
    let liquid: Bool
    let highContrast: Bool
    let opaque: Bool
    let transparency: Double
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if opaque || highContrast {
                shape.fill(palette.surface)
            } else {
                material(shape)
                shape.fill(palette.surface.opacity(palette.railOpacity(transparency)))
                shape.fill(LinearGradient(colors: [palette.accent.opacity(0.06), .clear, .clear],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.25), .white.opacity(0.05)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            shape.strokeBorder(highContrast ? palette.textPrimary : palette.separator,
                               lineWidth: highContrast ? 2 : 1)
        }.allowsHitTesting(false)
    }

    @ViewBuilder private func material(_ shape: RoundedRectangle) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *), liquid {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.thinMaterial)
        }
        #else
        shape.fill(.thinMaterial)
        #endif
    }
}

#if DEBUG
struct PanelSurfacePreviews: PreviewProvider {
    static var previews: some View {
        Group {
            sample().preferredColorScheme(.light).previewDisplayName("Light")
            sample().preferredColorScheme(.dark).previewDisplayName("Dark")
            sample(high: true).previewDisplayName("Increased contrast")
            sample(opaque: true).previewDisplayName("Reduce Transparency")
            sample().previewDisplayName("Reduce Motion, static")
            sample().dynamicTypeSize(.accessibility5).previewDisplayName("Largest text")
        }
    }

    private static func sample(high: Bool = false, opaque: Bool = false) -> some View {
        Text("What would you like to learn?").font(.title2).padding(24)
            .background(PanelSurface(radius: 24, liquid: true, highContrast: high,
                                     opaque: opaque, transparency: 0.55))
    }
}
#endif
