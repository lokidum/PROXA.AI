import SwiftUI

enum ProxaFinish: String, CaseIterable {
    case liquid = "Liquid"
    case frosted = "Frosted"
    case contrast = "Contrast"

    static let key = "proxa.appearance.finish"
    static let transparencyKey = "proxa.appearance.transparency"
    static let fadeKey = "proxa.appearance.fade"
    static let defaultTransparency = 0.55
    static let defaultFade = 0.15
}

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
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    @AppStorage(ProxaFinish.transparencyKey) private var transparency = ProxaFinish.defaultTransparency
    @AppStorage(ProxaFinish.fadeKey) private var fade = ProxaFinish.defaultFade
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let forced = reduceTransparency || contrast == .increased
        VStack(spacing: 12) {
            HStack {
                Label("Appearance", systemImage: "circle.lefthalf.filled").font(.headline)
                Spacer()
                Button("Reset") {
                    finish = .liquid
                    transparency = ProxaFinish.defaultTransparency
                    fade = ProxaFinish.defaultFade
                }
                .buttonStyle(.plain).foregroundStyle(Ink.accent)
                .accessibilityLabel("Reset appearance")
            }
            Picker("Surface", selection: $finish) {
                ForEach(ProxaFinish.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)
            if forced || finish == .contrast {
                Text(finish == .contrast ? "Contrast keeps surfaces solid and the logo fully visible." :
                     "Your Mac’s accessibility settings keep surfaces solid and the logo fully visible.")
                    .foregroundStyle(Ink.soft).frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                adjustment("Transparency", $transparency, range: 0...1)
                adjustment("Idle fade", $fade, range: 0...0.65)
            }
        }
        .padding(14)
        .background(.white.opacity(0.48), in: .rect(cornerRadius: 17))
    }

    private func adjustment(_ title: String, _ value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 12) {
            Text(title).frame(width: 102, alignment: .leading)
            Slider(value: value, in: range, step: 0.05) { Text(title) }
                .labelsHidden().accessibilityValue(value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().frame(width: 44, alignment: .trailing)
        }
    }
}
