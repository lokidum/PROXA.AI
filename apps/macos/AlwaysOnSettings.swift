import AppKit
import SwiftUI

@MainActor final class AlwaysOnModel: ObservableObject {
    let login = LoginItem()
    @Published var loginState = LoginItemState.off
    @Published var loginNote = ""
    @Published var memoryNote = ""
    @Published var confirmForget = false
}

/// Settings rows for "Open Proxa at login" and what Proxa remembers. Nothing here runs until the person
/// uses it, and reading the login status changes nothing.
@MainActor struct AlwaysOnSettings: View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    @StateObject private var model = AlwaysOnModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Always on").font(.headline).accessibilityAddTraits(.isHeader)
            Toggle("Open Proxa at login", isOn: Binding(get: { model.loginState.switchIsOn }, set: { change($0) }))
                .disabled(!model.loginState.canChange)
            Text(model.loginNote.isEmpty ? model.loginState.detail : model.loginNote)
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("What Proxa remembers").font(.subheadline.weight(.semibold))
            Text(memorySummary).font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Export…", action: export)
                Button("Forget everything") { model.confirmForget = true }
            }
            if !model.memoryNote.isEmpty { Text(model.memoryNote).font(.callout).foregroundStyle(palette.textSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toggleStyle(.switch)
        .padding(16)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
        .onAppear { model.loginState = model.login.state }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.loginState = model.login.state }
        .confirmationDialog("Forget everything Proxa remembers?", isPresented: $model.confirmForget) {
            Button("Forget everything", role: .destructive, action: forget)
            Button("Cancel", role: .cancel) {}
        } message: { Text("Saved spellings, snippets, routines and preferences are deleted and the key is removed. This cannot be undone.") }
    }

    private var memorySummary: String {
        guard let store = Memory.shared else { return "Memory is off in this launch." }
        switch store.status {
        case .unavailable: return "Memory is unavailable because the Keychain cannot be used. Nothing is saved."
        case .unreadable: return "Saved memory cannot be read. Forget everything to start again."
        case .newer: return "Saved memory was written by a newer Proxa and is left alone."
        case .available:
            let m = store.load()
            return "\(m.vocabulary.count) spellings, \(m.snippets.count) snippets, \(m.routines.count) routines, \(m.corrections.count) app corrections, \(m.preferences.count) preferences. Stored encrypted on this Mac. Drafts, dictation and transcripts are never stored."
        }
    }

    private func change(_ enabled: Bool) {
        do { model.loginState = try model.login.set(enabled); model.loginNote = "" }
        catch { model.loginState = model.login.state; model.loginNote = "macOS did not change the login item. Try again or use System Settings." }
    }

    private func export() {
        guard let store = Memory.shared, let data = try? store.exportJSON() else { model.memoryNote = "Nothing could be exported."; return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Proxa memory.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.memoryNote = (try? data.write(to: url, options: .atomic)) == nil ? "The file could not be saved." : "Exported."
    }

    private func forget() {
        guard let store = Memory.shared else { return }
        model.memoryNote = (try? store.forgetAll()) == nil ? "Some memory could not be removed." : "Everything was forgotten."
    }
}
