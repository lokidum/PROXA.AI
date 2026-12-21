import SwiftUI
import AppKit

/// Live Accessibility state for the first-run step. Read-only: `AXIsProcessTrusted` never prompts.
@MainActor final class AccessOfferModel: ObservableObject {
    @Published var trusted = AXIsProcessTrusted()
    func refresh() { trusted = AXIsProcessTrusted() }
}

/// The optional "Allow desktop control" step in first-run setup. It explains why, has one button that uses the
/// existing request path (`App.access`, which asks macOS and never grants anything itself), shows the live state
/// from `AXIsProcessTrusted`, and says plainly that skipping is fine.
@MainActor struct AccessOfferRow: View {
    let owner: App
    @Environment(\.colorScheme) private var scheme
    @StateObject private var model = AccessOfferModel()

    static let title = "Allow desktop control"
    static let detail = "Proxa needs Accessibility to see and press controls in other apps. You allow it in System Settings, and you can turn it off there at any time."
    static let skipNote = "Skipping is fine. Proxa can listen and write, but cannot act in other apps."

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        let trusted = model.trusted
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(Self.detail).foregroundStyle(palette.textSecondary)
            // Text and a symbol, never colour alone.
            Label(trusted ? "Desktop control is on" : "Desktop control is off",
                  systemImage: trusted ? "checkmark.circle.fill" : "xmark.circle")
                .font(.callout.weight(.semibold))
                .accessibilityLabel(trusted ? "Desktop control is on" : "Desktop control is off")
            if !trusted {
                Button {
                    owner.access()
                    model.refresh()
                } label: {
                    Text("Allow desktop control").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.quiet))
                .accessibilityLabel("Allow desktop control")
                .accessibilityHint("Asks macOS for Accessibility access. You choose in System Settings.")
            }
            Button {
                model.refresh()
                owner.report(model.trusted ? "Desktop control is on" : "Desktop control is still off")
            } label: {
                Text("Check again").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(PanelActionStyle(.quiet))
            .accessibilityLabel("Check again")
            .accessibilityHint("Looks at the Accessibility setting again. Nothing changes.")
            if !trusted { Text(Self.skipNote).font(.callout).foregroundStyle(palette.textSecondary) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }
}
