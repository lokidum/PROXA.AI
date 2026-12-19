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

enum Ink {
    static let base = Color(red: 0.035, green: 0.095, blue: 0.19)
    static let accent = Color(red: 0.015, green: 0.285, blue: 0.695)
    static let blue = Color(red: 0, green: 0.54, blue: 1)
    static let rose = Color(red: 0.70, green: 0.055, blue: 0.17)
    static let soft = Color(red: 0.18, green: 0.27, blue: 0.40)
    static let primary = LinearGradient(colors: [Color(red: 0, green: 0.43, blue: 0.89), accent],
                                        startPoint: .top, endPoint: .bottom)
}

private struct Frost: ViewModifier {
    let radius: CGFloat
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    @AppStorage(ProxaFinish.transparencyKey) private var transparency = ProxaFinish.defaultTransparency
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: radius >= 35 ? .circular : .continuous)
        let high = contrast == .increased || finish == .contrast
        let opaque = high || reduceTransparency
        content
            .foregroundStyle(Ink.base)
            .background {
                if opaque {
                    shape.fill(Color.white)
                } else {
                    material(shape)
                    // Bound the clear end of the slider so dark desktops cannot swallow the type.
                    shape.fill(LinearGradient(colors: [.white, Color(red: 0.80, green: 0.91, blue: 1),
                                                        Color(red: 0.95, green: 0.975, blue: 1)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                        .opacity(0.96 - min(1, max(0, transparency)) * 0.52)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(high ? Ink.base : .white.opacity(0.92), lineWidth: high ? 1.5 : 1)
                    .allowsHitTesting(false)
            }
            .environment(\.colorScheme, .light)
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
    func glass(_ radius: CGFloat) -> some View { modifier(Frost(radius: radius)) }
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
                Text(finish == .contrast ? "Contrast keeps surfaces solid and the wave fully visible." :
                     "Your Mac’s accessibility settings keep surfaces solid and the wave fully visible.")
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
