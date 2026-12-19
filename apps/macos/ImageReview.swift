import SwiftUI

@MainActor struct ImageReview: View {
    let owner: App
    let request: Island.Request
    @FocusState private var discardFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    private let blue = Color(red: 0, green: 0.32, blue: 0.73)

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 11) {
                WaveMark().frame(width: 39, height: 24)
                Text("Review image text").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            }
            Text("Check the spelling and numbers. This review expires after 3 minutes.")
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
            .accessibilityLabel("Recognised text")
            Label("Your temporary draft is cleared when Proxa quits.", systemImage: "doc.text")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Button { owner.discardImage(request.id) } label: {
                    Text("Discard").frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white.opacity(0.65), in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(blue))
                        .contentShape(.rect)
                }
                .focused($discardFocused)
                Button { owner.approve(request.id) } label: {
                    Text("Add to draft").foregroundStyle(.white)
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
