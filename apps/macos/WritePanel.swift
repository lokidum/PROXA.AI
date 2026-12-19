import SwiftUI

/// A local working copy. Only the final button adds text to the temporary draft.
@MainActor struct WritePanel: View {
    let owner: App
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        @Bindable var model = owner.model
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                WaveMark().frame(width: 36, height: 22).accessibilityHidden(true)
                Text(model.writingKind.isEmpty ? "Review your draft" : model.writingKind)
                    .font(.system(size: 23, weight: .semibold)).tracking(-0.5)
                    .lineLimit(2).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Label("Local template", systemImage: "lock.fill")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.soft)
                    .fixedSize()
            }
            HStack(spacing: 6) {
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
                .font(.system(size: 14)).foregroundStyle(Ink.soft)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Text("Email signature").font(.system(size: 14, weight: .medium))
                TextField("Optional", text: $model.signature)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                    .accessibilityLabel("Optional email signature")
                    .accessibilityHint(model.meetingDraft ? "Choose Follow-up email to apply the signature." : "Choose Email to apply the signature.")
            }
            Text(model.meetingDraft ? "Choose Follow-up email to apply your signature." : "Choose Email to apply your signature.")
                .font(.system(size: 13)).foregroundStyle(Ink.soft)
            HStack {
                Text("Edit text").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(model.writing.count) characters")
                    .font(.system(size: 13)).monospacedDigit().foregroundStyle(Ink.soft)
            }
            TextEditor(text: $model.writing)
                .font(.system(size: 17))
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(.white.opacity(0.9), in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(border))
                .accessibilityLabel("Draft text")
            Text(model.writingError.isEmpty ? "Kept in Proxa until you quit. Nothing is sent." : model.writingError)
                .font(.system(size: 14)).foregroundStyle(Ink.soft)
            HStack(spacing: 10) {
                Button(action: owner.stop) {
                    Text("Cancel")
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(.white.opacity(0.78), in: .rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(border))
                }
                Button(action: owner.keepWriting) {
                    Label("Add to draft", systemImage: "plus")
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Ink.primary, in: .rect(cornerRadius: 14))
                }
                .disabled(model.writing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.font(.system(size: 16, weight: .semibold))
        }
        .buttonStyle(.plain)
        .padding(20)
        .frame(width: 460, height: 530)
        .glass(29)
    }

    private var border: Color {
        contrast == .increased ? Ink.base : Ink.accent.opacity(0.32)
    }

    private func format(_ name: String, action: @escaping () -> Void) -> some View {
        let selected = owner.model.writingKind.localizedCaseInsensitiveContains(name)
        return Button(action: action) {
            Text(name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(selected ? Color.white : Ink.base)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(selected ? Ink.accent : Color.white.opacity(0.78), in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(border))
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Rebuilds the text from your original words.")
    }
}
