import SwiftUI

@MainActor final class LoginOfferModel: ObservableObject {
    @Published var state: LoginItemState
    @Published var note = ""
    private let login: LoginItem

    init(login: LoginItem = LoginItem()) {
        self.login = login
        state = login.state
    }

    /// Only the button calls this. Nothing is registered before it, and skipping never gets here.
    func enable() {
        do { state = try login.set(true); note = LoginOffer.note(after: state) }
        catch { state = login.state; note = LoginOffer.note(after: state) }
    }
}

/// The optional "Open Proxa at login" step in first-run setup. It explains the choice and has one button that
/// uses the existing login item path. It shows nothing once the item is on or waiting for approval.
@MainActor struct LoginOfferRow: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var model = LoginOfferModel()

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        if LoginOffer.shows(model.state) || !model.note.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(LoginOffer.title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(LoginOffer.detail).foregroundStyle(palette.textSecondary)
                if LoginOffer.shows(model.state) {
                    Button(action: model.enable) {
                        Text(LoginOffer.button).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(PanelActionStyle(.quiet))
                    .accessibilityHint("Asks macOS to open Proxa when you log in. You can turn it off in Settings.")
                    Text(LoginOffer.skipNote).font(.callout).foregroundStyle(palette.textSecondary)
                }
                if !model.note.isEmpty { Text(model.note).font(.callout.weight(.semibold)) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain)
        }
    }
}
