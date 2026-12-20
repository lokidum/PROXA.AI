import AppKit
import SwiftUI

/// What the memory section shows. Computed off the main actor, never inside a view body.
struct MemorySummary: Equatable {
    var text = "Checking what Proxa remembers."
    var keyLocation: String?
    var canForget = false

    static func compute() -> MemorySummary {
        guard let store = Memory.shared else { return .init(text: "Memory is off in this launch.") }
        switch store.status {
        case .unavailable(let reason):
            return .init(text: "Memory is unavailable. \(reason) Nothing is saved.")
        case .unreadable:
            return .init(text: "Saved memory cannot be read with this key.", canForget: true)
        case .newer(let version):
            return .init(text: "Saved memory uses format \(version), written by a newer Proxa. It is left alone. Update Proxa to read it.")
        case .available:
            let m = store.load()
            return .init(text: "\(m.snippets.count) snippets, \(m.routines.count) routines, \(m.corrections.count) app corrections and \(m.preferences.count) preferences, in one encrypted file on this Mac. Routines keep control names but never the text of rows, links or items. Drafts, dictation and transcripts are never stored.",
                         keyLocation: store.keyLocation, canForget: true)
        }
    }
}

@MainActor final class AlwaysOnModel: ObservableObject {
    let login = LoginItem()
    @Published var loginState = LoginItemState.off
    @Published var loginNote = ""
    @Published var memory = MemorySummary()
    @Published var memoryNote = ""
    @Published var confirmForget = false
    private var refreshing = false

    func refreshLogin() { loginState = login.state }

    /// Called on appear and after an explicit change only.
    func refreshMemory() {
        guard !refreshing else { return }
        refreshing = true
        Task.detached(priority: .utility) {
            let summary = MemorySummary.compute()
            await MainActor.run { self.memory = summary; self.refreshing = false }
        }
    }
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
            if model.loginState.offersSettingsButton {
                Button("Open Login Items settings") { model.login.openSettings() }
            }
            Divider()
            Text("What Proxa remembers").font(.subheadline.weight(.semibold))
            Text(model.memory.text).font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            if let place = model.memory.keyLocation {
                Text("Key held in the \(place).").font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Text("Saved spellings (Dictionary) and activity history are kept separately and are not changed by anything here.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Text("An export is plain text and not encrypted. Save it somewhere private.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Export…", action: export)
                if model.memory.canForget { Button("Forget everything") { model.confirmForget = true } }
            }
            if !model.memoryNote.isEmpty { Text(model.memoryNote).font(.callout).foregroundStyle(palette.textSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toggleStyle(.switch)
        .padding(16)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
        .onAppear { model.refreshLogin(); model.refreshMemory() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshLogin() }
        .confirmationDialog("Forget everything in Proxa's memory file?", isPresented: $model.confirmForget) {
            Button("Forget everything", role: .destructive, action: forget)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The encrypted memory file and its key are deleted: snippets, routines, app corrections and preferences. Saved spellings and activity history are not affected. This cannot be undone.")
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
        panel.message = "This export is not encrypted. Save it somewhere private."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.memoryNote = (try? MemoryStore.writeExport(data, to: url)) == nil ? "The file could not be saved." : "Exported."
    }

    private func forget() {
        guard let store = Memory.shared else { return }
        model.memoryNote = (try? store.forgetAll()) == nil ? "Some memory could not be removed." : "Everything in the memory file was forgotten."
        model.refreshMemory()
    }
}
