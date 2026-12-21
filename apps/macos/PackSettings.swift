import AppKit
import SwiftUI

@MainActor final class PackSettingsModel: ObservableObject {
    @Published var library = PackStore.library
    @Published var note = ""
    @Published var legacy: [String: Bool] = [:]

    func refresh() {
        library = PackStore.library
        var next: [String: Bool] = [:]
        for key in ExperimentalFlags.legacyKeys { next[key] = ExperimentalFlags.legacyOn(key) }
        legacy = next
    }
}

/// The "App knowledge" page: which packs are loaded, which of the person's files extend them, which files were
/// skipped and why, and the three buttons. A thin rendering: every rule is in core.
@MainActor struct PackSettings: View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    @StateObject private var model = PackSettingsModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("App knowledge").font(.headline).accessibilityAddTraits(.isHeader)
            Text(PackWording.intro)
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open the folder") { PackStore.openFolder() }
                    .accessibilityHint("Opens your own app notes folder in Finder. Files there are read when you reload.")
                Button("Reload") { Task { model.note = await PackStore.reload(); model.refresh() } }
                    .accessibilityHint("Reads the bundled notes and your own files again.")
            }
            if !model.note.isEmpty { Text(model.note).font(.callout.weight(.semibold)).foregroundStyle(palette.textSecondary) }
            ForEach(model.library.statuses, id: \.id) { status in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(status.name).font(.callout.weight(.semibold))
                        Text(status.summary).font(.callout).foregroundStyle(palette.textSecondary)
                        ForEach(status.notes, id: \.self) { Text($0).font(.callout).foregroundStyle(palette.textSecondary) }
                    }
                    Spacer()
                    if status.source != .user {
                        Button("Export template") { model.note = PackStore.exportTemplate(id: status.id).map { "Saved " + $0 + " in the templates folder" } ?? "I couldn’t save that template" }
                            .accessibilityLabel("Export " + status.name + " as a template")
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if !model.library.problems.isEmpty {
                Text("Skipped files").font(.callout.weight(.semibold)).accessibilityAddTraits(.isHeader)
                ForEach(model.library.problems, id: \.line) { problem in
                    Text(problem.line).font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if model.library.unreadUser > 0 {
                Text(PackWording.unread(model.library.unreadUser)).font(.callout).foregroundStyle(palette.textSecondary)
            }
            Text(PackWording.guide)
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("Older fixed flows").font(.callout.weight(.semibold)).accessibilityAddTraits(.isHeader)
            ForEach(ExperimentalFlags.legacy.filter { $0.shown }, id: \.key) { flow in
                let on = model.legacy[flow.key] ?? true
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(flow.title, isOn: Binding(get: { on }, set: { ExperimentalFlags.setLegacy(flow.key, $0); PackStore.applyLessonFlag(); model.refresh() }))
                        .accessibilityHint(flow.summary + " When off: " + flow.whenOff)
                    Text(flow.summary).font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                    Text("When off: " + flow.whenOff).font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toggleStyle(.switch)
        .padding(16)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refresh() }
    }
}
