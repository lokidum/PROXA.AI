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
    static let base = Color.proxaInk
    static let accent = Color(.sRGB, red: 62/255, green: 95/255, blue: 201/255)
    static let blue = Color.proxaBlue
    static let mist = Color(.sRGB, red: 245/255, green: 247/255, blue: 251/255)
    static let haze = Color(.sRGB, red: 155/255, green: 184/255, blue: 245/255)
    static let seaGlass = Color.proxaSeaGlass
    static let honey = Color(.sRGB, red: 230/255, green: 164/255, blue: 71/255)
    static let darkHoney = Color.proxaDarkHoney
    static let rose = Color.proxaInk
    static let soft = Color(.sRGB, red: 74/255, green: 85/255, blue: 104/255)
    static let primary = accent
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
                    shape.fill(LinearGradient(colors: [.white, Ink.mist, Ink.mist],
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
