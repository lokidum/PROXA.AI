import SwiftUI

/// The two ticks on the "Forget everything" card. Ticked every time the card opens, so nothing carries over.
/// They decide only which extra things the click deletes; the choice of targets is `ForgetEverything.targets`.
@MainActor @Observable final class ForgetChoice {
    static let shared = ForgetChoice()
    var options = ForgetEverything.Options()
    func reset() { options = ForgetEverything.Options() }
}

/// Shown inside the forget card only. Both are plain checkboxes with their words as the label.
struct ForgetTicks: View {
    @Bindable var choice: ForgetChoice
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(ForgetEverything.spellingsLabel, isOn: $choice.options.spellings)
            Toggle(ForgetEverything.historyLabel, isOn: $choice.options.history)
        }
        .toggleStyle(.checkbox)
        .font(.body)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
