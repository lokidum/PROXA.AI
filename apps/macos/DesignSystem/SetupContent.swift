import SwiftUI

/// The surrounding panel provides scrolling and the persistent Stop button.
@MainActor struct SetupContent: View {
    let practise: () -> Void
    let skip: () -> Void
    var strong = false
    var still = false
    var probing = false
    /// An optional extra step shown above the buttons, such as the start at login offer. Nil changes nothing.
    var extra: AnyView? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                WaveMark().frame(width: 40, height: 40).accessibilityHidden(true)
                Text("Welcome to Proxa")
                    .font(.title.weight(.semibold)).tracking(-0.4)
                    .accessibilityAddTraits(.isHeader)
                Text("Use your voice to open apps, search the web and write on your Mac.")
                    .foregroundStyle(palette.textSecondary)
            }
            VStack(alignment: .leading, spacing: 16) {
                instruction("mic", title: "Your microphone is off",
                            detail: "Start the check when you’re ready. Your Mac processes your voice locally. Practice won’t control your apps.")
                instruction("xmark.circle", title: "Stop at any time",
                            detail: "Choose the X on the toolbar or press Option Escape. You can also practise saying “Proxa stop”.")
            }
            if let extra { extra }
            VStack(spacing: 8) {
                Button(action: practise) {
                    Text(probing ? "Checking local speech…" : "Practise voice and Stop").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.primary, highContrast: strong, still: still))
                .disabled(probing)
                .accessibilityHint(probing ? "Wait for the check to finish or skip for now." : "Opens the practice steps with the microphone off.")
                Button(action: skip) {
                    Text("Skip for now").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.quiet, highContrast: strong, still: still))
                .accessibilityHint("Opens Drive without starting the microphone.")
            }
        }
        .font(.body)
        .foregroundStyle(palette.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func instruction(_ symbol: String, title: String, detail: String) -> some View {
        let palette = SurfaceTokens(scheme: scheme)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.headline).frame(width: 20)
                .foregroundStyle(palette.accent).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(palette.textSecondary)
            }
        }.accessibilityElement(children: .combine)
    }
}

#if DEBUG
struct SetupContentPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            card().preferredColorScheme(.light)
            card().preferredColorScheme(.dark)
            card(probing: true).previewDisplayName("Checking speech")
            card(strong: true).previewDisplayName("Increased contrast")
            card().background(Ink.mist).previewDisplayName("Solid surface")
            card(still: true).previewDisplayName("Reduce Motion")
            card().dynamicTypeSize(.accessibility5)
        }
    }

    private static func card(strong: Bool = false, still: Bool = false, probing: Bool = false) -> some View {
        ScrollView {
            SetupContent(practise: {}, skip: {}, strong: strong, still: still, probing: probing)
                .frame(width: 320).padding(16)
        }.frame(width: 360, height: 480)
    }
}
#endif
