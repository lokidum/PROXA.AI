import SwiftUI

/// Both appearance preferences use five percentage point increments.
struct AppearanceScale {
    let maximum: Int
    init(maximum: Int) {
        precondition(maximum > 0 && maximum <= 100 && maximum.isMultiple(of: 5))
        self.maximum = maximum
    }
    var limit: Double { Double(maximum) / 100 }
    func snapped(_ input: Double) -> Double {
        guard input.isFinite else { return 0 }
        return (min(max(0, input), limit) * 20).rounded() / 20
    }
    func value(at x: CGFloat, width: CGFloat, reversed: Bool) -> Double {
        let progress = (x - 10) / max(1, width - 20)
        return snapped((reversed ? 1 - progress : progress) * limit)
    }
}

struct AppearanceSlider: View {
    let title: String
    @Binding var value: Double
    let scale: AppearanceScale
    var highContrast = false
    var still = false
    var previewFocus = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var direction
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @GestureState private var dragging = false
    @FocusState private var focused: Bool

    private var current: Double { scale.snapped(value) }
    private var percentage: String { current.formatted(.percent.precision(.fractionLength(0))) }
    private var reversed: Bool { direction == .rightToLeft }

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        HStack(spacing: 8) {
            Text(title).font(.body).frame(width: 100, alignment: .leading)
            GeometryReader { proxy in
                let width = proxy.size.width
                let track = max(0, width - 20)
                let fraction = current / scale.limit
                let thumb = 10 + track * (reversed ? 1 - fraction : fraction)
                ZStack {
                    Capsule().fill(contrast == .increased || highContrast ? palette.textSecondary : palette.sliderTrack)
                        .frame(width: track, height: 4)
                    Capsule().fill(palette.accent).frame(width: track * fraction, height: 4)
                        .position(x: reversed ? width - 10 - track * fraction / 2 : 10 + track * fraction / 2, y: 22)
                    Circle().fill(palette.surfaceRaised)
                        .overlay(Circle().strokeBorder(palette.accent, lineWidth: 2))
                        .frame(width: 20, height: 20)
                        .shadow(color: Ink.base.opacity(0.14), radius: 2, y: 1)
                        .scaleEffect(dragging && !reduced && !still ? 1.10 : 1)
                        .position(x: thumb, y: 22)
                }
                .frame(width: width, height: 44)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, state, _ in state = enabled }
                    .onChanged { event in
                        guard enabled else { return }
                        focused = true
                        set(scale.value(at: event.location.x, width: width, reversed: reversed))
                    })
            }
            .frame(minWidth: 80, minHeight: 44, maxHeight: 44)
            .overlay {
                if (focused || previewFocus) && enabled {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(palette.textPrimary, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .focusable(enabled)
            .focusEffectDisabled()
            .focused($focused)
            .onMoveCommand { move in
                switch move {
                case .left: set(current + (reversed ? 0.05 : -0.05))
                case .right: set(current + (reversed ? -0.05 : 0.05))
                case .up: set(current + 0.05)
                case .down: set(current - 0.05)
                default: break
                }
            }
            Text(percentage).monospacedDigit()
                .foregroundStyle(dragging ? palette.surface : palette.textPrimary)
                .frame(width: 52, height: 28)
                .background(dragging ? palette.textPrimary : .clear, in: Capsule())
        }
        .foregroundStyle(enabled ? palette.textPrimary : palette.textSecondary)
        .animation(SurfaceTokens.press(reduced: reduced || still), value: dragging)
        .accessibilityRepresentation { accessibleSlider }
    }

    var accessibleSlider: some View {
        Slider(value: Binding(get: { current }, set: set), in: 0...scale.limit, step: 0.05) { Text(title) }
            .accessibilityValue(percentage)
            .disabled(!enabled)
    }

    private func set(_ input: Double) {
        guard enabled else { return }
        let next = scale.snapped(input)
        if next != value { value = next }
    }
}

#if DEBUG
struct AppearanceSliderPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            sample.preferredColorScheme(.light)
            sample.preferredColorScheme(.dark)
            sample.disabled(true)
            AppearanceSlider(title: "Idle fade", value: .constant(0.15), scale: .init(maximum: 65),
                             highContrast: true, previewFocus: true).previewDisplayName("Contrast and focus")
            sample.background(Ink.mist).previewDisplayName("Solid surface")
            AppearanceSlider(title: "Transparency", value: .constant(0.55), scale: .init(maximum: 100),
                             still: true).previewDisplayName("Reduce Motion")
            sample.dynamicTypeSize(.accessibility5)
        }
    }
    private static var sample: some View {
        AppearanceSlider(title: "Transparency", value: .constant(0.55), scale: .init(maximum: 100))
            .frame(width: 320).padding(16)
    }
}
#endif
