import AppKit
import SwiftUI

/// What the model check found. Set only by an explicit "Check" click.
enum LocalModelCheck: Equatable {
    case notChecked
    case checking
    case unreachable
    case reachable([LocalModel])
}

@MainActor final class ExperimentalModel: ObservableObject {
    @Published private(set) var stored: [String: Bool] = [:]
    @Published var pending: String?
    @Published var check = LocalModelCheck.notChecked
    @Published var appleAvailable: Bool?
    @Published var selected = OllamaPlanner().model
    @Published var note = ""
    private var running = false

    func refresh() {
        var next: [String: Bool] = [:]
        for key in ExperimentalFlags.keys { next[key] = UserDefaults.standard.bool(forKey: key) }
        stored = next
        selected = OllamaPlanner().model
    }

    func isOn(_ key: String) -> Bool { ExperimentalFlags.effective(key, stored: { stored[$0] ?? false }) }
    func reason(_ key: String) -> String? { ExperimentalFlags.disabledReason(key, stored: { stored[$0] ?? false }) }

    /// Off applies at once. On applies at once too unless it lets Proxa act, which waits for the sheet.
    func request(_ key: String, on: Bool) {
        if on, ExperimentalFlags.needsConfirmation(key) { pending = key; return }
        ExperimentalFlags.set(key, on)
        refresh()
    }

    func confirm() {
        if let key = pending { ExperimentalFlags.set(key, true) }
        pending = nil
        refresh()
    }

    func turnAllOff() {
        ExperimentalFlags.turnAllOff()
        pending = nil
        refresh()
    }

    /// One request to 127.0.0.1:11434, only when called. Never runs in the background.
    func runCheck(onChange: @escaping () -> Void) {
        guard !running else { return }
        running = true
        check = .checking
        note = ""
        Task {
            let data = try? await LoopbackHTTP.fetch(OllamaPlanner.tags, timeout: 2, limit: OllamaPlanner.limit)
            let apple = await FoundationPlanner().available()
            appleAvailable = apple
            if let data {
                check = .reachable(LocalModels.parse(data, isValidName: OllamaPlanner.validName))
            } else {
                check = .unreachable
            }
            running = false
            onChange()
        }
    }

    func pick(_ name: String, onChange: () -> Void) {
        guard OllamaPlanner.validName(name), case .reachable(let list) = check, list.contains(where: { $0.name == name }) else { return }
        UserDefaults.standard.set(name, forKey: OllamaPlanner.defaultsKey)
        selected = OllamaPlanner().model
        note = "Saved. The next request uses \(selected)."
        onChange()
    }

    func useDefault(onChange: () -> Void) {
        UserDefaults.standard.removeObject(forKey: OllamaPlanner.defaultsKey)
        selected = OllamaPlanner().model
        note = "Back to the default, \(selected)."
        onChange()
    }

    /// The planner Proxa would use now, from what the last check saw.
    var inUse: String {
        if appleAvailable == true { return "the Apple on-device model" }
        guard case .reachable(let list) = check else { return "not checked yet" }
        return list.contains { $0.name == selected } ? "Ollama \(selected)" : "none available"
    }
}

/// The Experimental section and the local model picker. A thin rendering of `ExperimentalFlags` and
/// `LocalModels`: the keys, text and rules live in core.
@MainActor struct ExperimentalSettings: View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    @StateObject private var model = ExperimentalModel()
    /// Called after the chosen model changes, so the loops pick it up for their next request.
    let onModelChanged: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Experimental: off unless you turn it on").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Each switch says what it does and its main risk. They are all off until you turn them on, and Stop always works.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            ForEach(ExperimentalFlags.all, id: \.key) { flag in flagRow(flag) }
            Button("Turn all experimental features off") { model.turnAllOff() }
                .accessibilityLabel("Turn all experimental features off")
                .accessibilityHint("Switches every experimental feature in this section off.")
                .help("Switches every experimental feature in this section off")
                .disabled(!ExperimentalFlags.keys.contains { model.stored[$0] ?? false })
            Divider()
            modelPicker
            Divider()
            CloudSettings()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toggleStyle(.switch)
        .padding(16)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refresh() }
        .sheet(isPresented: Binding(get: { model.pending != nil }, set: { if !$0 { model.pending = nil } })) { confirmation }
    }

    private func flagRow(_ flag: ExperimentalFlag) -> some View {
        let reason = model.reason(flag.key)
        let on = model.isOn(flag.key)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle(flag.title, isOn: Binding(get: { on }, set: { model.request(flag.key, on: $0) }))
                    .disabled(reason != nil)
                    .accessibilityLabel(flag.title)
                    .accessibilityValue(on ? "On" : "Off")
                    .accessibilityHint(hint(flag, reason: reason))
                    .help(hint(flag, reason: reason))
                Spacer()
                Text(on ? "On" : "Off").font(.callout.weight(.semibold)).foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
            Text(flag.summary).font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Text("Risk: " + flag.risk).font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            if let reason { Text(reason).font(.callout.weight(.semibold)).foregroundStyle(palette.textSecondary) }
            if flag.key == EmailCompose.key, on { EmailContactsRow() }
            if flag.key == WakeListener.key, on {
                Text("Status: " + WakeListener.status).font(.callout.weight(.semibold)).foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                WakeLowPowerRow()
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func hint(_ flag: ExperimentalFlag, reason: String?) -> String {
        var text = flag.summary + " Risk: " + flag.risk
        if let reason { text += " Unavailable. " + reason }
        return text
    }

    @ViewBuilder private var confirmation: some View {
        let key = model.pending ?? ""
        VStack(alignment: .leading, spacing: 12) {
            Text(ExperimentalFlags.confirmationTitle(key)).font(.headline).accessibilityAddTraits(.isHeader)
            Text(ExperimentalFlags.confirmationBody(key)).fixedSize(horizontal: false, vertical: true)
            Text("Cancel is the default: Return cancels. Escape cancels too when Proxa is not busy. While Proxa is working, Escape is Stop: it stops that work and closes Settings.").font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Turn on") { model.confirm() }
                    .accessibilityHint("Turns this feature on. You can turn it off again here.")
                Button("Cancel") { model.pending = nil }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityHint("Leaves this feature off.")
            }
        }
        .padding(20).frame(width: 360)
        // Plain Escape reaches the sheet only while nothing is running (core/EscapeRoute.swift). It then cancels.
        .onExitCommand { model.pending = nil }
    }

    // MARK: Local model

    @ViewBuilder private var modelPicker: some View {
        Text("Local model").font(.headline).accessibilityAddTraits(.isHeader)
        Text("Proxa tries the Apple on-device model first, then a local Ollama model. The local planners send nothing off this Mac: they only talk to 127.0.0.1 on port 11434. The optional cloud planner below is separate and off.")
            .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        Text("Planner in use: \(model.inUse). Ollama model chosen: \(model.selected).")
            .font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
        Button("Check for local Ollama") { model.runCheck(onChange: onModelChanged) }
            .disabled(model.check == .checking)
            .accessibilityHint("Makes one request to Ollama on this Mac and lists the models installed there.")
            .help("Makes one request to Ollama on this Mac. Nothing runs until you press this.")
        switch model.check {
        case .notChecked:
            Text("Not checked. Nothing contacts Ollama until you press Check.").font(.callout).foregroundStyle(palette.textSecondary)
        case .checking:
            Text("Checking.").font(.callout).foregroundStyle(palette.textSecondary)
        case .unreachable:
            Text("Ollama is not reachable on this Mac. Start Ollama, then check again.").font(.callout).foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        case .reachable(let list):
            reachable(list)
        }
        if !model.note.isEmpty { Text(model.note).font(.callout).foregroundStyle(palette.textSecondary) }
    }

    @ViewBuilder private func reachable(_ list: [LocalModel]) -> some View {
        Text("Ollama is reachable. \(list.count) local model\(list.count == 1 ? "" : "s") installed. Cloud and remote models are never listed.")
            .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        if list.isEmpty {
            Text("No usable local model is installed.").font(.callout).foregroundStyle(palette.textSecondary)
        } else {
            Picker("Ollama model", selection: Binding(get: { model.selected }, set: { model.pick($0, onChange: onModelChanged) })) {
                if !list.contains(where: { $0.name == model.selected }) { Text("\(model.selected) (not installed)").tag(model.selected) }
                ForEach(list, id: \.name) { item in Text("\(item.name), \(item.sizeText)").tag(item.name) }
            }
            .accessibilityHint("Chooses which local model plans requests after the Apple on-device model.")
            .help("Chooses which local model plans requests after the Apple on-device model")
            if let chosen = list.first(where: { $0.name == model.selected }) {
                let status = LocalModels.status(chosen)
                Text((status.warns ? "Warning: " : "") + status.message)
                    .font(.callout.weight(status.warns ? .semibold : .regular)).foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Button("Use the default model (\(OllamaPlanner.fallback))") { model.useDefault(onChange: onModelChanged) }
            .help("Removes your choice so Proxa uses \(OllamaPlanner.fallback)")
    }
}


/// "Pause Always listen in Low Power Mode", off by default. Without it, listening never stops for Low Power Mode.
@MainActor final class WakeLowPowerModel: ObservableObject {
    @Published var on = UserDefaults.standard.bool(forKey: WakeListenerNotice.pauseKey) {
        didSet { UserDefaults.standard.set(on, forKey: WakeListenerNotice.pauseKey) }
    }
}

struct WakeLowPowerRow: View {
    @StateObject private var model = WakeLowPowerModel()

    var body: some View {
        Toggle(WakeListenerNotice.pauseTitle, isOn: $model.on)
            .accessibilityHint("Off by default. When on, Proxa stops listening while Low Power Mode is on, says so, and listens again when it ends.")
    }
}
