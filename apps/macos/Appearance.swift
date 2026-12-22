import SwiftUI

private struct Frost: ViewModifier {
    let radius: CGFloat
    var adaptive = false
    @Environment(\.colorScheme) private var scheme
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    @AppStorage(ProxaFinish.transparencyKey) private var transparency = ProxaFinish.defaultTransparency
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: radius >= 35 ? .circular : .continuous)
        let high = contrast == .increased || finish == .contrast
        let opaque = high || reduceTransparency
        let palette = SurfaceTokens(scheme: adaptive ? scheme : .light)
        content
            .foregroundStyle(palette.textPrimary)
            .background {
                if adaptive {
                    PanelSurface(radius: radius, liquid: finish == .liquid, highContrast: high,
                                 opaque: opaque, transparency: transparency)
                } else if opaque {
                    shape.fill(Color.white)
                } else {
                    material(shape)
                    // Bound the clear end of the slider so dark desktops cannot swallow the type.
                    shape.fill(LinearGradient(colors: [.white, Ink.mist, Ink.mist],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                        .opacity(0.96 - min(1, max(0, transparency)) * 0.52)
                }
            }
            .clipShape(shape)
            .overlay {
                if !adaptive {
                    shape.strokeBorder(high ? Ink.base : .white.opacity(0.92), lineWidth: high ? 1.5 : 1)
                        .allowsHitTesting(false)
                }
            }
            .environment(\.colorScheme, palette.scheme)
    }

    @ViewBuilder private func material(_ shape: RoundedRectangle) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *), finish == .liquid {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(finish == .liquid ? Material.ultraThin : .regular)
        }
        #else
        shape.fill(finish == .liquid ? Material.ultraThin : .regular)
        #endif
    }
}

extension View {
    func glass(_ radius: CGFloat, adaptive: Bool = false) -> some View { modifier(Frost(radius: radius, adaptive: adaptive)) }
}

struct AppearanceSettings: View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    @AppStorage(ProxaFinish.transparencyKey) private var transparency = ProxaFinish.defaultTransparency
    @AppStorage(ProxaFinish.fadeKey) private var fade = ProxaFinish.defaultFade
    /// "Larger number badges" (core/NumberOverlay.swift). Stored on this Mac only. Reset appearance leaves it alone.
    @AppStorage(NumberOverlay.BadgeSize.key) private var badgeSize = NumberOverlay.BadgeSize.standard
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let forced = reduceTransparency || contrast == .increased
        VStack(spacing: 4) {
            HStack {
                Label("Appearance", systemImage: "circle.lefthalf.filled").font(.headline)
                Spacer()
                Button("Reset") {
                    finish = .liquid
                    transparency = ProxaFinish.defaultTransparency
                    fade = ProxaFinish.defaultFade
                }
                .buttonStyle(PanelActionStyle(.quiet))
                .accessibilityLabel("Reset appearance")
            }
            Picker("Surface", selection: $finish) {
                ForEach(ProxaFinish.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large).padding(.bottom, 8)
            if forced || finish == .contrast {
                Text(finish == .contrast ? "Contrast keeps surfaces solid and the logo fully visible." :
                     "Your Mac’s accessibility settings keep surfaces solid and the logo fully visible.")
                    .foregroundStyle(palette.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                AppearanceSlider(title: "Transparency", value: $transparency, scale: .init(maximum: 100))
                AppearanceSlider(title: "Idle fade", value: $fade, scale: .init(maximum: 65))
            }
            Picker("Larger number badges", selection: $badgeSize) {
                ForEach(NumberOverlay.BadgeSize.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).controlSize(.large).padding(.top, 8)
            .accessibilityHint("Makes the numbers from “show numbers” bigger. Takes effect the next time numbers show.")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
    }
}
