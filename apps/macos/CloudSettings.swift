import AppKit
import Combine
import SwiftUI

@MainActor final class CloudSettingsModel: ObservableObject {
    @Published var never = UserDefaults.standard.bool(forKey: CloudKeys.never)
    @Published var keySaved = false
    @Published var model = CloudModels.defaultID
    @Published var usage = CloudUsage.shared.line
    @Published var note = ""
    @Published var pasted = ""
    @Published var draftID = ""
    private let store: any CloudKeyStore = KeychainCloudKey()

    func refresh() {
        never = UserDefaults.standard.bool(forKey: CloudKeys.never)
        keySaved = store.exists
        model = DefaultsCloudSwitches().model
        usage = CloudUsage.shared.line
    }

    func setNever(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: CloudKeys.never)
        never = on
    }

    /// The key goes straight to the Keychain. The caller clears its field either way.
    func save(_ pasted: String) {
        do {
            try store.save(pasted)
            note = "The key is saved in the Keychain."
        } catch CloudKeyFailure.invalid {
            note = "That does not look like a key, so nothing was saved."
        } catch {
            note = "The Keychain could not save it."
        }
        keySaved = store.exists
    }

    func removeKey() {
        do { try store.remove(); note = "The key is removed." } catch { note = "The Keychain could not remove it." }
        keySaved = store.exists
    }

    func saveModel(_ id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CloudModels.valid(trimmed) else { note = "That is not a valid model id."; return }
        UserDefaults.standard.set(trimmed, forKey: CloudKeys.model)
        model = trimmed
        note = "Saved. The next request uses \(trimmed)."
    }
}

/// The cloud planner's Settings: the switch itself is in the table above, this adds the never switch,
/// the key (write only), the model id and this session's usage.
@MainActor struct CloudSettings: View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    @StateObject private var model = CloudSettingsModel()
    private let tick = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Cloud planner (optional)").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Off unless “Ask Claude (cloud)” above is on. Even then Proxa asks Claude only when no local planner is ready or you say “use Claude for this”, and only after you click Send on a card that shows what will leave this Mac, each time. It is never used for dictation, meetings or guide mode.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Never use the cloud", isOn: Binding(get: { model.never }, set: { model.setNever($0) }))
                .accessibilityHint("When on, Proxa never contacts the cloud, whatever else is switched on.")
            if model.keySaved {
                HStack {
                    Text("A key is saved").font(.callout.weight(.semibold))
                    Button("Remove") { model.removeKey() }
                        .accessibilityHint("Deletes the saved key from the Keychain.")
                }
            } else {
                Text("No key is saved. Paste an Anthropic API key to use this. It goes straight to the Keychain and is never shown again.")
                    .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    SecureField("Paste an API key", text: $model.pasted).frame(maxWidth: 320)
                        .accessibilityLabel("API key")
                    Button("Save key") { let value = model.pasted; model.pasted = ""; model.save(value) }
                        .disabled(model.pasted.isEmpty)
                }
            }
            HStack {
                TextField("Model id", text: $model.draftID).frame(maxWidth: 260)
                    .accessibilityLabel("Cloud model id")
                Button("Save model") { model.saveModel(model.draftID) }
                    .disabled(model.draftID.isEmpty || model.draftID == model.model)
            }
            Text("Model in use: \(model.model). Requests go to \(CloudEndpoint.host) only.")
                .font(.callout).foregroundStyle(palette.textSecondary)
            Text(model.usage).font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            if !model.note.isEmpty { Text(model.note).font(.callout).foregroundStyle(palette.textSecondary) }
        }
        .onAppear { model.refresh(); model.draftID = model.model }
        .onReceive(tick) { _ in model.usage = CloudUsage.shared.line }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refresh() }
    }
}
