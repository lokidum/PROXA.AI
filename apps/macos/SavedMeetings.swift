import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

extension Notification.Name {
    /// Posted after a meeting was saved or removed, so the list and the Settings summary read the store again.
    static let proxaSavedMeetingsChanged = Notification.Name("proxa.meetings.changed")
}

/// What the Saved meetings list shows. Every read and write runs off the main thread through `MeetingVault`,
/// which uses the encrypted memory store. Nothing here writes a plain file except an Export the person chooses,
/// and there is no log call and no network use.
@MainActor @Observable final class SavedMeetingsModel {
    private(set) var rows: [SavedMeetingRow] = []
    private(set) var status = ""
    private(set) var loading = false
    var query = "" { didSet { if query != oldValue { applyQuery() } } }
    var renaming: UUID?
    var renameText = ""
    var pendingDelete: MeetingDeletePlan?
    @ObservationIgnored private var archive = MeetingArchive()
    /// Only the newest read is applied, so a slow first read cannot show a meeting that was deleted since.
    @ObservationIgnored private var reads = LatestOnly()
    @ObservationIgnored var store: () -> MemoryStore? = { Memory.shared }
    @ObservationIgnored private var keep: MeetingKeep { MeetingKeep.stored(UserDefaults.standard.string(forKey: MeetingKeep.storageKey)) }

    var isEmpty: Bool { archive.isEmpty }
    var count: Int { archive.meetings.count }

    /// Read the list. The Keychain is only asked when a saved meetings file exists.
    func refresh() {
        guard let memory = store() else { status = "Saved meetings are off in this launch."; rows = []; return }
        loading = true
        let token = reads.next()
        Task { [weak self] in
            // On the memory queue, behind the launch step that finishes an unfinished deletion and any save or removal
            // asked for earlier, so the list never shows a store from before them.
            let found = await MemoryWork.shared.value(always: true) { () -> (MeetingArchive, String) in
                guard memory.hasSavedMeetings else { return (MeetingArchive(), "") }
                switch memory.meetingStatus {
                case .available: return (memory.loadMeetings(), "")
                case .newer: return (MeetingArchive(), MeetingSaveRefusal.newerFormat.message)
                case .unreadable: return (MeetingArchive(), "Saved meetings could not be read. Nothing was changed.")
                case .unavailable: return (MeetingArchive(), "Saved meetings are locked because the encryption key is unavailable.")
                }
            }
            guard let self, self.reads.isLatest(token), let result = found else { return }
            self.archive = result.0
            self.status = memory.pendingUnreadable ? MeetingSaveWording.pendingUnreadable : result.1
            self.loading = false
            self.applyQuery()
        }
    }

    private func applyQuery() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = archive.rows(keep: keep)
        if trimmed.isEmpty { rows = all } else {
            let found = Set(archive.search(trimmed).map(\.id))
            rows = all.filter { found.contains($0.id) }
        }
        if rows.isEmpty, !archive.isEmpty, !trimmed.isEmpty { status = "No saved meeting matches. Search reads titles, decisions, actions and open questions only." }
        else if status.hasPrefix("No saved meeting matches") { status = "" }
    }

    func meeting(_ id: UUID) -> SavedMeeting? { archive.meeting(id) }

    /// The list closed. Drop every decrypted transcript held for it, and any half-finished rename or delete.
    /// The next open reads the store again.
    func clear() {
        reads.invalidate()
        loading = false
        archive = MeetingArchive()
        rows = []
        renaming = nil
        renameText = ""
        pendingDelete = nil
        query = ""
        status = ""
    }
    func say(_ text: String) { status = text }

    func beginRename(_ row: SavedMeetingRow) { renaming = row.id; renameText = row.title }

    func commitRename() {
        guard let id = renaming, let memory = store() else { return }
        let title = renameText
        renaming = nil
        Task { [weak self] in
            let done = await MemoryWork.shared.value(always: true) { MeetingVault(memory: memory).rename(id, to: title) }
            self?.status = done == nil ? "" : (done == true ? "Renamed." : "Not renamed. Use 1 to 120 characters.")
            self?.refresh()
        }
    }

    func askDelete(_ id: UUID) { pendingDelete = MeetingDeletion.plan(.one(id), in: archive) }
    func askDeleteAll() { pendingDelete = MeetingDeletion.plan(.all, in: archive) }
    func keepAll() { pendingDelete = nil }

    /// `click` runs at once, at the click and before the removal is queued: a save still running writes a copy the
    /// person has just asked to delete, and it is removed when it lands. `done` runs when the removal succeeded.
    /// Delete all removes everything in the store under its lock, not only the ids the dialog listed.
    func confirmDelete(click: @MainActor (_ all: Bool) -> Void, then done: @escaping @MainActor ([UUID], _ all: Bool) -> Void) {
        guard let plan = pendingDelete, let memory = store() else { return }
        pendingDelete = nil
        let ids = plan.ids
        let all = plan.isAll
        let requested = Date()
        // The plan is read before it is cleared above, so the hook is told whether this is Delete all.
        click(all)
        status = "Working. Deleting from this Mac."
        // On the memory queue, behind any save asked for earlier, and never dropped by a Forget or a Stop.
        MemoryWork.shared.run(always: true, { () -> Bool in
            let vault = MeetingVault(memory: memory)
            return all ? vault.removeAllRecorded(requestedAt: requested) : vault.removeRecorded(ids, requestedAt: requested)
        }) { [weak self] result in
            let ok = result ?? false
            self?.status = ok ? "Deleted from this Mac." : "Could not delete. Nothing else was changed."
            if ok { done(ids, all) }
            NotificationCenter.default.post(name: .proxaSavedMeetingsChanged, object: nil)
            self?.refresh()
        }
    }

    /// Export one saved meeting. The person picks the place. The file is plain text and not encrypted.
    func export(_ id: UUID) {
        guard let saved = archive.meeting(id), let record = saved.record() else { status = "Nothing to export."; return }
        let text = MeetingExport.markdown(record, informed: saved.informed, title: saved.title)
        guard let data = text.data(using: .utf8) else { status = "Nothing to export."; return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Proxa meeting.md"
        if let markdown = UTType(filenameExtension: "md") { panel.allowedContentTypes = [markdown] }
        panel.message = "This file is plain text and is not encrypted. Save it somewhere private."
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { status = "Export cancelled. Nothing was written."; return }
        status = (try? MemoryStore.writeExport(data, to: url)) == nil
            ? "The file could not be saved."
            : "Exported. The file is plain text and is not encrypted."
    }
}

@MainActor extension App {
    /// The retention pass: at launch, and again when a day has passed. Does nothing, and never asks the Keychain,
    /// when no meeting was ever saved. Not run in a diagnostic launch. The archive applies the clock guard (see
    /// `MeetingArchive.applyExpiry`). A deferred removal leaves the check due, so the hourly timer runs the second
    /// pass, which the archive allows only after an hour of steady time.
    func expireSavedMeetings(force: Bool = false) {
        guard let memory = Memory.shared, memory.hasSavedMeetings else { return }
        let defaults = UserDefaults.standard
        let clock = ExpiryClock.current()
        let last = defaults.object(forKey: "proxa.meeting.lastExpiryCheck") as? Date
        guard force || MeetingKeep.checkDue(last: last, now: clock.wall) else { return }
        let keep = MeetingKeep.stored(defaults.string(forKey: MeetingKeep.storageKey))
        Task { [weak self] in
            let report = await MemoryWork.shared.value(always: true) { MeetingVault(memory: memory).purge(clock: clock, keep: keep) } ?? nil
            if let report, !report.deferred { defaults.set(clock.wall, forKey: "proxa.meeting.lastExpiryCheck") }
            if let report, !report.removed.isEmpty || report.restamped > 0 { self?.savedMeetings.refresh() }
        }
    }

    /// Show the saved list in the review panel. Nothing is read from audio, the screen or the network.
    func openSavedMeetings() {
        guard !model.meetingLive else { return }
        if island.page != .writing {
            guard island.phase == .idle || island.phase == .completed, !island.exclusive, !voice.active else { return }
            stop()
            model.meetingDraft = false
            model.writing = ""
            model.writingSource = ""
            model.writingKind = ""
            present(.idle, page: .writing)
            panel.makeKeyAndOrderFront(nil)
        }
        model.viewingMeetingRecord = false
        model.viewingMeetingSource = false
        model.viewingSavedMeetings = true
        savedMeetings.refresh()
    }

    func closeSavedMeetings() {
        model.viewingSavedMeetings = false
        savedMeetings.clear()
        if !model.meetingDraft { stop() }
    }

    /// Open one saved meeting as the review: record, notes and email with the edits that were saved.
    func openSavedMeeting(_ id: UUID) {
        armMeetingAlerts()
        guard let saved = savedMeetings.meeting(id), meetingRecords.load(saved) else {
            savedMeetings.say("That meeting could not be opened. Nothing was changed.")
            return
        }
        meetingEdits = MeetingEdits()
        meetingEdits.restore(saved.edits)
        model.meetingDraft = true
        model.writingSource = meetingRecords.source ?? ""
        writingRevision = model.revision
        model.viewingSavedMeetings = false
        savedMeetings.clear()
        reformat(.meeting)
        present(.idle, page: .writing)
        model.viewingMeetingSource = false
        model.viewingMeetingRecord = true
    }
}

@MainActor struct SavedMeetingsView: View {
    let owner: App
    @Environment(\.colorScheme) private var scheme
    @AppStorage(MeetingKeep.storageKey) private var keepRaw = MeetingKeep.standard.rawValue
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }

    var body: some View {
        @Bindable var list = owner.savedMeetings
        VStack(alignment: .leading, spacing: 8) {
            Text("Encrypted on this Mac. Kept for \(MeetingKeep.stored(keepRaw).title.lowercased()). Audio is never kept and nothing is sent anywhere.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            TextField("Search titles and summaries", text: $list.query)
                .textFieldStyle(.roundedBorder).controlSize(.large)
                .accessibilityLabel("Search saved meetings")
                .accessibilityHint("Searches titles, decisions, actions, owners, deadlines and open questions. Not the transcript.")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if list.rows.isEmpty {
                        Text(list.loading ? "Reading saved meetings…" : list.isEmpty ? "No saved meetings. Nothing is saved unless you choose Save in the record." : "No matches.")
                            .font(.callout).foregroundStyle(palette.textSecondary)
                    }
                    ForEach(list.rows, id: \.id) { row in rowView(row, list) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .accessibilityLabel("Saved meetings")
            .background(palette.surfaceRaised, in: .rect(cornerRadius: 12))
            .frame(maxHeight: .infinity)
            if let plan = list.pendingDelete {
                Text(plan.message).font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button { list.keepAll() } label: { Text("Keep").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
                        .buttonStyle(PanelActionStyle(.secondary)).keyboardShortcut(.defaultAction)
                    Button {
                        owner.armMeetingAlerts()
                        list.confirmDelete(click: { all in
                            // Delete all also covers a save still running, which is removed when it lands.
                            if all { owner.meetingRecords.deleteAllClicked() }
                        }, then: { ids, all in
                            if let open = owner.meetingRecords.savedID, ids.contains(open) { owner.meetingRecords.discard(deleted: true) }
                        })
                    } label: { Text(plan.confirm).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
                        .buttonStyle(PanelActionStyle(.destructive))
                }.font(.system(size: 15, weight: .semibold))
            } else if !list.status.isEmpty {
                Text(list.status).font(.callout).fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Saved meetings status. " + list.status)
            }
            HStack(spacing: 8) {
                Button { owner.closeSavedMeetings() } label: {
                    Text("Close").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }.buttonStyle(PanelActionStyle(.secondary))
                Button { list.askDeleteAll() } label: {
                    Text("Delete all").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(PanelActionStyle(.destructive))
                .disabled(list.isEmpty)
                .accessibilityHint("Asks you to confirm before every saved meeting is deleted.")
            }.font(.system(size: 15, weight: .semibold))
        }
        .onReceive(NotificationCenter.default.publisher(for: .proxaSavedMeetingsChanged)) { _ in list.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .proxaMemoryForgotten)) { _ in list.refresh() }
    }

    @ViewBuilder private func rowView(_ row: SavedMeetingRow, _ list: SavedMeetingsModel) -> some View {
        @Bindable var list = list
        VStack(alignment: .leading, spacing: 4) {
            if list.renaming == row.id {
                TextField("Title", text: $list.renameText).textFieldStyle(.roundedBorder).controlSize(.large)
                    .accessibilityLabel("New title")
                    .onSubmit { list.commitRename() }
                HStack(spacing: 8) {
                    Button("Save title") { list.commitRename() }.buttonStyle(PanelActionStyle(.primary))
                    Button("Cancel") { list.renaming = nil }.buttonStyle(PanelActionStyle(.secondary))
                }
            } else {
                Text(verbatim: row.title).font(.headline)
                Text(verbatim: detail(row)).font(.callout).foregroundStyle(palette.textSecondary)
                HStack(spacing: 6) {
                    action("Open", row) { owner.openSavedMeeting(row.id) }
                    action("Rename", row) { list.beginRename(row) }
                    action("Export", row) { list.export(row.id) }
                    action("Delete", row) { list.askDelete(row.id) }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func action(_ title: String, _ row: SavedMeetingRow, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Text(title).frame(maxWidth: .infinity, minHeight: 36).contentShape(.rect) }
            .buttonStyle(PanelActionStyle(title == "Delete" ? .destructive : .secondary))
            .accessibilityLabel(title + " " + row.title)
    }

    private func detail(_ row: SavedMeetingRow) -> String {
        let when = row.start.formatted(date: .abbreviated, time: .shortened)
        let counts = "\(row.decisions) decisions, \(row.actions) actions"
        return when + ". " + counts + ". " + MeetingKeep.expiryNote(row.expiry, now: Date())
    }
}
