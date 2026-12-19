import SwiftUI

private typealias ActionState<Value> = SwiftUI.State<Value>

enum MeetingLayout {
    static let readingKey = "proxa.meeting.readingSize"

    static func height(compact: Bool, readingSize: Int, reviewing: Bool) -> CGFloat {
        let base: CGFloat = compact ? 340 : 530
        guard reviewing else { return base }
        // Reserve another three lines for large captions and replies.
        let extra = (min(30, max(18, readingSize)) - 18) * 8
        return base + CGFloat(extra)
    }
}

struct PanelActionStyle: ButtonStyle {
    enum Kind: CaseIterable { case primary, secondary, quiet, destructive }
    let kind: Kind
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    @ActionState private var hovering = false

    private let highContrast: Bool
    private let still: Bool

    init(_ kind: Kind, highContrast: Bool = false, still: Bool = false) {
        self.kind = kind
        self.highContrast = highContrast
        self.still = still
    }

    func makeBody(configuration: Configuration) -> some View {
        let palette = SurfaceTokens(scheme: scheme)
        let raised = enabled && hovering && !configuration.isPressed
        let strong = contrast == .increased || highContrast || finish == .contrast
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let filled = kind == .primary && enabled
        let foreground = filled ? Color.white : !enabled ? palette.textSecondary :
            kind == .quiet ? palette.accent : kind == .destructive ? palette.stopText : palette.textPrimary
        let background = filled ? Ink.primary : kind == .quiet ? Color.clear :
            enabled ? palette.surfaceRaised : palette.surface
        configuration.label
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(foreground)
            .contentShape(shape)
            .background {
                shape.fill(background)
                shape.fill(palette.accent.opacity(raised ? 0.07 : 0))
                if strong || (!filled && kind != .quiet) {
                    shape.strokeBorder(strong ? palette.textPrimary : palette.separator,
                                       lineWidth: strong ? 2 : 1)
                }
            }
            .overlay {
                if focused {
                    shape.strokeBorder(palette.textPrimary, lineWidth: 2)
                        .padding(-4).allowsHitTesting(false)
                }
            }
            .shadow(color: Ink.base.opacity(raised ? 0.08 : 0), radius: 2, y: 1)
            .shadow(color: Ink.base.opacity(raised ? 0.05 : 0), radius: 8, y: 4)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .scaleEffect(configuration.isPressed && !reduced && !still ? 0.97 : 1)
            .animation(SurfaceTokens.press(reduced: reduced || still), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: raised)
            .onHover { hovering = $0 }
    }
}

struct WritingFormatChoice: View {
    var hint = "Rebuilds the text from your original words."
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if selected {
                    Image(systemName: "checkmark").font(.caption.bold()).accessibilityHidden(true)
                }
                Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(PanelActionStyle(selected ? .primary : .secondary))
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(hint)
    }
}

#if DEBUG
struct PanelActionPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            sample.preferredColorScheme(.light)
            sample.preferredColorScheme(.dark)
            states(high: true).previewDisplayName("Increased contrast")
            sample.background(Ink.mist).previewDisplayName("Solid buttons")
            states(still: true).previewDisplayName("Reduce Motion")
            sample.dynamicTypeSize(.accessibility5)
        }
    }

    private static var sample: some View { states() }

    private static func states(high: Bool = false, still: Bool = false) -> some View {
        VStack(spacing: 12) {
            WritingFormatChoice(title: "Meeting notes", selected: true) {}
            WritingFormatChoice(title: "Follow-up email", selected: false) {}
            Button("Start captions") {}.buttonStyle(PanelActionStyle(.primary)).disabled(true)
            Button("Stop") {}.buttonStyle(PanelActionStyle(.destructive, highContrast: high, still: still))
            Button("Compact") {}.buttonStyle(PanelActionStyle(.quiet))
        }.padding(16)
    }
}
#endif
