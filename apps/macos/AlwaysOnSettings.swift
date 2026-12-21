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
            return .init(text: "\(m.vocabulary.count) saved spellings, \(m.snippets.count) snippets, \(m.routines.count) routines, \(m.corrections.count) app corrections and \(m.preferences.count) preferences, in one encrypted file on this Mac. Routines keep control names but never the text of rows, links or items. Drafts and dictation are never stored. \(meetingsLine(store))",
                         keyLocation: store.keyLocation, canForget: true)
        }
    }
}

extension MemorySummary {
    /// Meeting transcripts are stored only when the person chooses Save, in a second encrypted file. This never asks
    /// the Keychain unless a saved meetings file exists.
    static func meetingsLine(_ store: MemoryStore) -> String {
        let base = "Meeting transcripts are saved only when you choose Save in the record, in a separate encrypted file. Audio is never kept."
        guard store.hasSavedMeetings else { return base + " No meetings are saved." }
        switch store.meetingStatus {
        case .available:
            let count = store.loadMeetings().meetings.count
            return base + (count == 1 ? " 1 meeting is saved." : " \(count) meetings are saved.")
        case .newer: return base + " Saved meetings use a newer format and are left alone."
        case .unreadable: return base + " Saved meetings cannot be read with this key."
        case .unavailable: return base + " Saved meetings are locked because the key is unavailable."
        }
    }
}

@MainActor final class AlwaysOnModel: ObservableObject {
    let login = LoginItem()
    @Published var loginState = LoginItemState.off
    @Published var loginNote = ""
    @Published var memory = MemorySummary()
    @Published var memoryNote = ""
    @Published var firstRunNote = ""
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
    /// Shows the same card as "Proxa, forget everything", with its two options. Returns false if it could not.
    var onForget: () -> Bool = { false }
    /// The one plain line about saved spellings (the move not finished, or the store unavailable), or empty.
    var spellingNotice = ""
    /// Walks the first run pages again. Returns false when Proxa is busy.
    var onStartAgain: () -> Bool = { false }
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    @StateObject private var model = AlwaysOnModel()
    @AppStorage(MeetingKeep.storageKey) private var keepMeetings = MeetingKeep.standard.rawValue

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
            Picker(MeetingKeep.settingTitle, selection: $keepMeetings) {
                ForEach(MeetingKeep.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
            }
            .accessibilityHint("Saved meetings older than this are deleted when Proxa opens and once a day.")
            Text("Applies only to meetings you choose to save. Changing it to a shorter time deletes older saved meetings at the next check.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Text("Saved spellings (the Dictionary) are in the same encrypted memory file. The activity history is kept separately and is not changed by anything here.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            if !spellingNotice.isEmpty {
                Text(spellingNotice).font(.callout).foregroundStyle(palette.textPrimary).fixedSize(horizontal: false, vertical: true)
            }
            Text("An export is plain text and not encrypted, and it includes your saved spellings. Save it somewhere private.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Export…", action: export)
                if model.memory.canForget { Button("Forget everything") { forgetFromCard() } }
            }
            if !model.memoryNote.isEmpty { Text(model.memoryNote).font(.callout).foregroundStyle(palette.textSecondary) }
            Divider()
            Text("First run").font(.subheadline.weight(.semibold))
            Text("Walk through the first run pages again. Nothing is changed until you use a page, and the microphone stays off.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Button("Start the first run again") {
                model.firstRunNote = onStartAgain() ? "" : "Finish what is on screen first, then try again."
            }
            .accessibilityHint("Opens the first run again from the welcome page. Nothing changes until you use a page.")
            if !model.firstRunNote.isEmpty { Text(model.firstRunNote).font(.callout).foregroundStyle(palette.textSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toggleStyle(.switch)
        .padding(16)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
        .onAppear { model.refreshLogin(); model.refreshMemory() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshLogin() }
        .onReceive(NotificationCenter.default.publisher(for: .proxaMemoryForgotten)) { _ in
            model.memoryNote = ""
            model.refreshMemory()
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

    private func forgetFromCard() {
        model.memoryNote = onForget() ? "Check the card in Proxa's panel to choose what to forget." : "Finish what is on screen first, then try again."
    }
}
