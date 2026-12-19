import SwiftUI

private typealias LocalState<Value> = SwiftUI.State<Value>

struct ModeChoice: View {
    let title: String
    let detail: String
    let icon: String
    let selected: Bool
    let compact: Bool
    var highContrast = false
    var reduceMotion = false
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: icon)
                        .font(.title3.weight(.medium))
                    Spacer()
                    if selected { Image(systemName: "checkmark.circle.fill").font(.title3) }
                }
                .frame(minHeight: 24)
                .foregroundStyle(selected ? palette.accent : palette.textSecondary)
                .accessibilityHidden(true)
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if !compact {
                    Text(detail)
                        .font(.body)
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: compact ? 76 : 108, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(ModeChoiceStyle(selected: selected, highContrast: highContrast, reduceMotion: reduceMotion))
        .accessibilityLabel(title)
        .accessibilityHint(detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(detail)
    }
}

private struct ModeChoiceStyle: ButtonStyle {
    let selected: Bool
    let highContrast: Bool
    let reduceMotion: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    @LocalState private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let palette = SurfaceTokens(scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let lift = enabled && hovered && !configuration.isPressed
        let reduced = reduceMotion || systemReduced
        let strong = highContrast || contrast == .increased
        let edge = strong ? palette.textPrimary : selected ? palette.accent : palette.separator
        configuration.label
            .background {
                shape.fill(palette.surfaceRaised)
                shape.fill(palette.accent.opacity((selected ? 0.08 : 0) + (lift ? 0.04 : 0)))
                shape.strokeBorder(edge, lineWidth: strong ? 2 : selected ? 1.5 : 1)
            }
            .overlay {
                if focused {
                    shape.strokeBorder(palette.textPrimary, lineWidth: 2)
                        .padding(-4)
                        .allowsHitTesting(false)
                }
            }
            .shadow(color: Ink.base.opacity(lift ? 0.08 : 0.04), radius: 2, y: 1)
            .shadow(color: Ink.base.opacity(lift ? 0.06 : 0.02), radius: 8, y: 4)
            .opacity(enabled ? 1 : 0.55)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(SurfaceTokens.press(reduced: reduced), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: lift)
            .onHover { hovered = $0 }
    }
}

#if DEBUG
struct ModeChoicePreviews: PreviewProvider {
    static var previews: some View {
        Group {
            pair().preferredColorScheme(.light).previewDisplayName("Light")
            pair().preferredColorScheme(.dark).previewDisplayName("Dark")
            pair(high: true).previewDisplayName("Increased contrast")
            pair().background(Ink.mist).previewDisplayName("Solid surfaces")
            pair(still: true).previewDisplayName("Reduce Motion")
            pair().dynamicTypeSize(.accessibility5).previewDisplayName("Largest text")
        }
    }

    private static func pair(high: Bool = false, still: Bool = false) -> some View {
        HStack(spacing: 12) {
            ModeChoice(title: "Self-drive", detail: "Give commands and I’ll act.",
                       icon: "location.north.fill", selected: true, compact: false,
                       highContrast: high, reduceMotion: still) {}
            ModeChoice(title: "Assisted drive", detail: "Choose a goal and I’ll help.",
                       icon: "point.topleft.down.to.point.bottomright.curvepath", selected: false, compact: false,
                       highContrast: high, reduceMotion: still) {}
        }.frame(width: 416).padding(16)
    }
}
#endif
