import SwiftUI

/// The outline that marks a side. You is a capsule and Others is a square cornered box, so the two differ in
/// shape as well as in their words. Colour is never the only difference.
struct TurnShape: Shape {
    let channel: MeetingChannel
    func path(in rect: CGRect) -> Path {
        channel == .microphone ? Capsule(style: .continuous).path(in: rect)
                               : RoundedRectangle(cornerRadius: 4, style: .continuous).path(in: rect)
    }
}

/// One turn in the live captions and the review: a label with a symbol and a shape, then the words.
/// VoiceOver reads the label and a colon, then the words, as one element.
struct TurnRow: View {
    let turn: LabelledTurn
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let label = turn.label {
                Label(label, systemImage: turn.symbol)
                    .font(.system(size: max(13, size * 0.78), weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(palette.surface, in: TurnShape(channel: turn.channel))
                    .overlay { TurnShape(channel: turn.channel).stroke(palette.textPrimary, lineWidth: 1.5) }
                    .accessibilityHidden(true)
            }
            Text(verbatim: turn.text)
                .font(.system(size: size))
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if turn.overlapped {
                Text("The other side was also talking.")
                    .font(.system(size: max(12, size * 0.7))).foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(turn.spoken)
    }
}
