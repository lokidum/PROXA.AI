import AppKit
import MetricKit
import SwiftUI

/// Opt-in, content-free crash and hang reports, kept on this Mac only and never uploaded.
///
/// MetricKit (`MXMetricManager`, `MXDiagnosticPayload`) is available from macOS 12, below the macOS 14
/// floor in `build.sh`, so no availability guard is needed. The subscriber is added only while the plain
/// setting `proxa.diagnostics.enabled` is on. With it off nothing is registered and no folder exists.
/// Only crash and hang diagnostics are read, each is scrubbed by `DiagnosticsReports.scrub`, and at
/// most `DiagnosticsReports.cap` files are kept. Nothing here logs or sends anything.
final class DiagnosticsCollector: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = DiagnosticsCollector()
    private let queue = DispatchQueue(label: "co.nunik.proxa.diagnostics", qos: .utility)
    private var registered = false

    /// The reports folder. Pure path arithmetic: it does not create anything.
    static var folder: URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent("co.nunik.proxa.local", isDirectory: true)
            .appendingPathComponent(DiagnosticsReports.folderName, isDirectory: true)
    }

    static var enabled: Bool { UserDefaults.standard.bool(forKey: DiagnosticsReports.defaultsKey) }

    /// Called once at launch. Does nothing unless the setting is on.
    func startIfEnabled() { if Self.enabled { start() } }

    func start() {
        queue.sync {
            guard !registered else { return }
            registered = true
            MXMetricManager.shared.add(self)
        }
    }

    func stop() {
        queue.sync {
            guard registered else { return }
            registered = false
            MXMetricManager.shared.remove(self)
        }
    }

    /// Only the diagnostic callback is implemented, so metric payloads are never received or kept.
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        queue.async { [weak self] in
            guard let self, self.registered, Self.enabled else { return }
            for payload in payloads {
                self.save(.crash, diagnostics: payload.crashDiagnostics ?? [])
                self.save(.hang, diagnostics: payload.hangDiagnostics ?? [])
            }
        }
    }

    private func save(_ kind: DiagnosticsReports.Kind, diagnostics: [MXDiagnostic]) {
        var scrubbed: [[String: Any]] = []
        for item in diagnostics {
            guard let object = try? JSONSerialization.jsonObject(with: item.jsonRepresentation()) as? [String: Any] else { continue }
            scrubbed.append(DiagnosticsReports.scrub(object))
        }
        guard !scrubbed.isEmpty, let folder = Self.folder else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        let wrapper: [String: Any] = ["kind": kind.rawValue, "savedAt": stamp, "reports": scrubbed]
        guard let data = try? JSONSerialization.data(withJSONObject: wrapper, options: [.sortedKeys]),
              DiagnosticsReports.fits(byteCount: data.count) else { return }
        let files = FileManager.default
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let existing = (try? files.contentsOfDirectory(atPath: folder.path)) ?? []
            let name = DiagnosticsReports.freshName(kind: kind, stamp: stamp, existing: existing)
            let target = folder.appendingPathComponent(name)
            try data.write(to: target, options: .atomic)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
            let after = (try? files.contentsOfDirectory(atPath: folder.path)) ?? []
            for old in DiagnosticsReports.excess(names: after) { try? files.removeItem(at: folder.appendingPathComponent(old)) }
        } catch {
            return
        }
    }

    /// Reports of ours in the folder. Read only: it never creates the folder.
    static func savedCount() -> Int {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return 0 }
        return DiagnosticsReports.ours(names: names).count
    }

    /// Deletes only files this feature wrote, then the folder if that left it empty.
    @discardableResult static func deleteReports() -> Bool {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return true }
        var clean = true
        for name in DiagnosticsReports.ours(names: names) {
            do { try FileManager.default.removeItem(at: folder.appendingPathComponent(name)) } catch { clean = false }
        }
        if let rest = try? FileManager.default.contentsOfDirectory(atPath: folder.path), rest.isEmpty {
            try? FileManager.default.removeItem(at: folder)
        }
        return clean
    }
}

@MainActor final class DiagnosticsModel: ObservableObject {
    @Published var enabled = DiagnosticsCollector.enabled
    @Published var count = 0
    @Published var confirmDelete = false
    @Published var note = ""

    func refresh() {
        enabled = DiagnosticsCollector.enabled
        count = DiagnosticsCollector.savedCount()
    }

    func set(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: DiagnosticsReports.defaultsKey)
        if on { DiagnosticsCollector.shared.start() } else { DiagnosticsCollector.shared.stop() }
        note = ""
        refresh()
    }

    func delete() {
        note = DiagnosticsCollector.deleteReports() ? "Reports deleted." : "Some reports could not be deleted."
        refresh()
    }

    func reveal() {
        guard let folder = DiagnosticsCollector.folder, count > 0 else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
}

/// The Diagnostics row in Settings. A plain switch, not an experimental flag.
@MainActor struct DiagnosticsSettings: View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    @StateObject private var model = DiagnosticsModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Diagnostics").font(.headline).accessibilityAddTraits(.isHeader)
            Toggle("Save crash and hang reports", isOn: Binding(get: { model.enabled }, set: { model.set($0) }))
                .accessibilityValue(model.enabled ? "On" : "Off")
                .accessibilityHint("Off by default. Reports stay on this Mac.")
            Text("Saves crash and hang reports on this Mac only. Nothing is sent.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Text(model.count == 0 ? "No reports saved." : "\(model.count) saved. The newest ten are kept.")
                .font(.callout).foregroundStyle(palette.textSecondary)
            HStack {
                Button("Show in Finder") { model.reveal() }.disabled(model.count == 0)
                Button("Delete reports") { model.confirmDelete = true }.disabled(model.count == 0)
            }
            if !model.note.isEmpty { Text(model.note).font(.callout).foregroundStyle(palette.textSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toggleStyle(.switch)
        .padding(16)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refresh() }
        .confirmationDialog("Delete the saved crash and hang reports?", isPresented: $model.confirmDelete) {
            Button("Delete reports", role: .destructive) { model.delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only the reports Proxa saved are deleted. This cannot be undone.")
        }
    }
}
