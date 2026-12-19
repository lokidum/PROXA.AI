import SwiftUI

@MainActor struct TextReview: View {
    let owner: App
    let request: Island.Request
    @FocusState private var discardFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    private let blue = Color(red: 0, green: 0.32, blue: 0.73)

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 11) {
                WaveMark().frame(width: 39, height: 24)
                Text(request.isTransfer ? "Insert draft in TextEdit?" : "Review image text").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            }
            Text(request.isTransfer ? "Insert at the caret in the focused document. You have 23 seconds from the start of the command." : "Check the selected text. The 3 minute limit includes line selection.")
                .font(.body).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                // Nothing recognised in an image can become a link or control.
                Text(verbatim: request.detail)
                    .font(.title3).lineSpacing(4).multilineTextAlignment(.leading)
                    .textSelection(.disabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.78), in: .rect(cornerRadius: 14))
            .clipShape(.rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(contrast == .increased ? Color.primary : blue.opacity(0.3))
                    .allowsHitTesting(false)
            }
            .accessibilityLabel(request.isTransfer ? "Draft to insert" : "Recognised text")
            Label(request.isTransfer ? "Your draft stays in Proxa. The clipboard is unchanged." : "Your temporary draft is cleared when Proxa quits.", systemImage: "doc.text")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Button {
                    guard owner.island.request?.id == request.id else { return }
                    if request.isTransfer { owner.stop() }
                    else { owner.editImageSelection(request.id) }
                } label: {
                    Text(request.isTransfer ? "Cancel" : "Back to lines").frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white.opacity(0.65), in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(blue))
                        .contentShape(.rect)
                }
                .focused($discardFocused)
                Button { owner.approve(request.id) } label: {
                    Text(request.isTransfer ? "Insert" : "Add to draft").foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(blue.gradient, in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                }
            }.buttonStyle(.plain).font(.title3.weight(.semibold))
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glass(26)
        .defaultFocus($discardFocused, true)
        .onAppear { discardFocused = true }
    }
}
