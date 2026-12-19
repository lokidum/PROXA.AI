import SwiftUI

/// A local working copy. Only the final button adds text to the temporary draft.
@MainActor struct WritePanel: View {
    let owner: App
    @Environment(\.colorSchemeContrast) private var contrast

    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }

    var body: some View {
        @Bindable var model = owner.model
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                WaveMark().frame(width: 36, height: 22).accessibilityHidden(true)
                Text(model.writingKind.isEmpty ? "Review your draft" : model.writingKind)
                    .font(.system(size: 23, weight: .semibold)).tracking(-0.5)
                    .lineLimit(2).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Label("Local template", systemImage: "lock.fill")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(palette.textPrimary)
                    .fixedSize()
            }
            HStack(spacing: 8) {
                if model.meetingDraft {
                    format("Meeting notes") { owner.reformat(.meeting) }
                    format("Follow-up email") { owner.reformat(.followUp) }
                } else {
                    format("Email") { owner.reformat(.email) }
                    format("Message") { owner.reformat(.message) }
                    format("Canva") { owner.reformat(.canva) }
                    format("Meeting") { owner.reformat(.meeting) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Writing format")
            Text("Choosing a format replaces your edits using your original words.")
                .font(.system(size: 14)).foregroundStyle(palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text("Email signature").font(.system(size: 14, weight: .medium))
                TextField("Optional", text: $model.signature)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                    .accessibilityLabel("Optional email signature")
                    .accessibilityHint(model.meetingDraft ? "Choose Follow-up email to apply the signature." : "Choose Email to apply the signature.")
            }
            Text(model.meetingDraft ? "Choose Follow-up email to apply your signature." : "Choose Email to apply your signature.")
                .font(.system(size: 13)).foregroundStyle(palette.textPrimary)
            HStack {
                Text("Edit text").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(model.writing.count) characters")
                    .font(.system(size: 13)).monospacedDigit().foregroundStyle(palette.textPrimary)
            }
            TextEditor(text: $model.writing)
                .font(.system(size: 17))
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(palette.surfaceRaised, in: .rect(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(border))
                .accessibilityLabel("Draft text")
            Text(model.writingError.isEmpty ? "Kept in Proxa until you quit. Nothing is sent." : model.writingError)
                .font(.system(size: 14)).foregroundStyle(palette.textPrimary)
            HStack(spacing: 8) {
                Button(action: owner.stop) {
                    Text("Cancel").frame(maxWidth: .infinity, minHeight: 48)
                }.buttonStyle(PanelActionStyle(.secondary))
                Button(action: owner.keepWriting) {
                    Label("Add to draft", systemImage: "plus")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(PanelActionStyle(.primary))
                .disabled(model.writing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.font(.system(size: 16, weight: .semibold))
        }
        .buttonStyle(.plain)
        .padding(20)
        .frame(width: 460, height: 530)
        .glass(24, adaptive: true)
    }

    private var border: Color {
        contrast == .increased ? palette.textPrimary : palette.separator
    }

    private func format(_ name: String, action: @escaping () -> Void) -> some View {
        let selected = owner.model.writingKind.localizedCaseInsensitiveContains(name)
        return WritingFormatChoice(title: name, selected: selected, action: action)
    }
}
