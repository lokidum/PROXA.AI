import SwiftUI

@MainActor struct SearchReview: View {
    let owner: App
    let request: Island.Request
    let snapshot: SearchSnapshot
    let index: Int

    @FocusState private var cancelFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    private let blue = Color(red: 0, green: 0.32, blue: 0.73)

    var body: some View {
        let match = snapshot.matches[index]
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 11) {
                WaveMark().frame(width: 39, height: 24).accessibilityHidden(true)
                Text("Find in TextEdit").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Label("Line \(match.line)", systemImage: "text.alignleft")
                    .font(.callout.weight(.medium)).monospacedDigit()
            }
            HStack {
                Text("Match \(index + 1) of \(snapshot.matches.count)").font(.headline).monospacedDigit()
                Spacer()
                if snapshot.matches.count == 20 {
                    Text("Up to 20 shown").font(.callout)
                }
            }
            ScrollView {
                Text(context(match))
                    .font(.title3).lineSpacing(4).multilineTextAlignment(.leading)
                    .textSelection(.disabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .accessibilityLabel(Text(verbatim: "Match, \(match.text). Context, \(match.before)\(match.text)\(match.after)"))
            }
            .id(index)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.85), in: .rect(cornerRadius: 14))
            .clipShape(.rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(contrast == .increased ? Color.primary : blue.opacity(0.3))
                    .allowsHitTesting(false)
            }
            HStack(spacing: 14) {
                navigation(-1, title: "Previous", symbol: "chevron.left")
                navigation(1, title: "Next", symbol: "chevron.right")
            }
            Label("23 seconds including speech. Select leaves the text unchanged.", systemImage: "clock")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Button { owner.cancelSearch(request.id) } label: {
                    Text("Cancel").frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white.opacity(0.65), in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(blue))
                        .contentShape(.rect)
                }.focused($cancelFocused)
                Button { owner.approve(request.id) } label: {
                    Text("Select").foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(blue.gradient, in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                }.accessibilityHint("Select this match in the focused TextEdit document.")
            }.font(.title3.weight(.semibold))
        }
        .buttonStyle(.plain)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glass(26)
        .defaultFocus($cancelFocused, true)
        .onAppear { cancelFocused = true }
    }

    private func context(_ match: SearchPreview) -> AttributedString {
        // Plain strings keep document markup and URLs inert.
        var highlight = AttributedString(match.text)
        highlight.foregroundColor = .white
        highlight.backgroundColor = blue
        highlight.font = Font.title3.bold()
        return AttributedString(match.before) + highlight + AttributedString(match.after)
    }

    private func navigation(_ offset: Int, title: String, symbol: String) -> some View {
        let available = snapshot.matches.indices.contains(index + offset)
        return Button { owner.moveSearch(offset, id: request.id) } label: {
            HStack(spacing: 8) {
                if offset < 0 { Image(systemName: symbol) }
                Text(verbatim: title)
                if offset > 0 { Image(systemName: symbol) }
            }
            .font(.headline).foregroundStyle(available ? blue : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.white.opacity(available ? 0.76 : 0.35), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .accessibilityLabel(Text(verbatim: title + " match"))
        .disabled(!available)
    }
}
