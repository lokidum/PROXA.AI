import SwiftUI

/// The alternate action can apply original text. Only a genuine cancellation
/// may take initial focus. Neither decision has a default Return shortcut.
struct ApprovalActions: View {
    let alternate: String
    let confirm: String
    let isCancellation: Bool
    var alternateHint = ""
    var confirmHint = ""
    var highContrast = false
    var still = false
    let onAlternate: () -> Void
    let onConfirm: () -> Void

    @FocusState private var cancelFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onAlternate) { label(alternate) }
                .buttonStyle(PanelActionStyle(.secondary, highContrast: highContrast, still: still))
                .focused($cancelFocused)
                .accessibilityHint(alternateHint)
            Button(action: onConfirm) { label(confirm) }
                .buttonStyle(PanelActionStyle(.primary, highContrast: highContrast, still: still))
                .accessibilityHint(confirmHint)
        }
        .fixedSize(horizontal: false, vertical: true)
        .defaultFocus($cancelFocused, isCancellation)
        .onAppear { cancelFocused = isCancellation }
    }

    private func label(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.title3.weight(.semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
    }
}

#if DEBUG
struct ApprovalActionsPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            sample().preferredColorScheme(.light)
            sample().preferredColorScheme(.dark)
            sample(high: true).previewDisplayName("Increased contrast")
            sample().background(Ink.mist).previewDisplayName("Solid background")
            sample(still: true).previewDisplayName("Reduce Motion")
            sample().dynamicTypeSize(.accessibility5)
            sample().disabled(true)
        }
    }

    private static func sample(high: Bool = false, still: Bool = false) -> some View {
        ApprovalActions(alternate: "Cancel remaining", confirm: "Switch", isCancellation: true,
                        highContrast: high, still: still, onAlternate: {}, onConfirm: {})
            .frame(width: 340).padding(12)
    }
}
#endif
