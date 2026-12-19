import SwiftUI

enum ConsoleLayout {
    static func captionHeight(_ size: Double) -> CGFloat {
        guard size.isFinite else { return 124 }
        return 124 + 4 * (min(48, max(24, size)) - 24)
    }

    static func height(size: Double, guided: Bool, drawer: Bool, shortcutWarning: Bool) -> CGFloat {
        let extra = guided ? 0 : captionHeight(size) - 124
        return 374 + extra + (drawer ? 215 : 0) + (shortcutWarning ? 30 : 0)
    }
}

/// The selection line remains visible when colour differentiation is unavailable.
struct ConsoleTab: View {
    let title: String
    let icon: String
    let selected: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    var highContrast = false
    var still = false

    init(title: String, icon: String, selected: Bool, highContrast: Bool = false,
         still: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.selected = selected
        self.highContrast = highContrast
        self.still = still
        self.action = action
    }

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        let strong = highContrast || contrast == .increased || finish == .contrast
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).accessibilityHidden(true)
                Text(title).fixedSize(horizontal: false, vertical: true)
            }
            .font(.body.weight(selected ? .semibold : .medium))
            .foregroundStyle(selected && enabled ? palette.accent : palette.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.accent.opacity(strong ? 0 : 0.08))
                }
            }
            .overlay(alignment: .bottom) {
                if selected {
                    Capsule().fill(strong ? palette.textPrimary : palette.accent)
                        .frame(width: 24, height: 3).padding(.bottom, 4)
                        .accessibilityHidden(true).allowsHitTesting(false)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(PanelActionStyle(.quiet, highContrast: strong, still: still))
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#if DEBUG
struct ConsoleTabPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            row().preferredColorScheme(.light)
            row().preferredColorScheme(.dark)
            row(high: true).previewDisplayName("Increased contrast")
            row().background(Ink.mist).previewDisplayName("Solid background")
            row(still: true).previewDisplayName("Reduce Motion")
            row().dynamicTypeSize(.accessibility5)
            row().disabled(true)
        }
    }

    private static func row(high: Bool = false, still: Bool = false) -> some View {
        HStack(spacing: 0) {
            ConsoleTab(title: "Draft", icon: "doc.text", selected: false, highContrast: high, still: still) {}
            ConsoleTab(title: "Words", icon: "character.book.closed", selected: false, highContrast: high, still: still) {}
            ConsoleTab(title: "Commands", icon: "command", selected: true, highContrast: high, still: still) {}
            ConsoleTab(title: "Settings", icon: "slider.horizontal.3", selected: false, highContrast: high, still: still) {}
        }.frame(width: 420).padding(12)
    }
}
#endif
