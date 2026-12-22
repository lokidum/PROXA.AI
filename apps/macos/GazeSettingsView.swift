import AppKit
import Combine
import SwiftUI

@MainActor final class CornerCheckModel: ObservableObject {
    @Published var checking = false
    @Published var progress = GazeCorners.Progress()
    @Published var keyNote = ""
}

/// "Head and eye pointer". It explains the two ways to move the pointer without a mouse, offers a button that
/// OPENS the macOS pane (it never changes it), and sets the two dwell numbers. The corner check only reads where
/// the pointer is while it is open and running. It uses no camera and asks for nothing.
@MainActor struct GazeSettingsView: View {
    let owner: App
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    @AppStorage(GazeSettings.dwellSecondsKey) private var dwellSeconds = GazeSettings.defaultDwell
    @AppStorage(GazeSettings.toleranceKey) private var tolerance = GazeSettings.defaultTolerance
    @StateObject private var check = CornerCheckModel()
    @AppStorage(GazeSettings.dwellKey) private var dwellFlag = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Head and eye pointer").font(.headline).accessibilityAddTraits(.isHeader)
            Text("macOS can move the pointer with your head. In System Settings, open Accessibility, then Pointer Control, then Alternative Control Methods, and turn on Head Pointer. An eye tracker such as a Tobii works through its own software and moves the same pointer.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Text("Proxa does not use a camera and does not read your eyes. It only reads where the pointer is. Say “Proxa, what’s this” while the pointer rests on a control to hear about it. Proxa does not click for you unless you turn on Dwell to click in Experimental. With that on, “Proxa, click that” presses the plain navigation button the pointer rests on, and anything else asks for a click on a review card.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Button("Open Accessibility pointer settings") { Self.openPane() }
                .accessibilityHint("Opens System Settings. Proxa does not change anything there.")
            Divider()
            Text("Dwell to click").font(.subheadline.weight(.semibold))
            Text(owner.gaze.state).font(.callout).foregroundStyle(palette.textSecondary)
            Text("Turn it on in Experimental. It starts resting. Say “Proxa, resume dwell” or use the menu bar item to start it. Say “Proxa, rest dwell” or press the pause key to stop. Do not use macOS Dwell Control at the same time.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            Stepper("Dwell time · \(String(format: "%.1f", GazeSettings.dwell(dwellSeconds))) s",
                    value: $dwellSeconds, in: GazeSettings.dwellRange, step: 0.1)
                .onChange(of: dwellSeconds) { _, _ in owner.gaze.refresh() }
            Stepper("Target tolerance · \(Int(GazeSettings.tolerance(tolerance))) pt",
                    value: $tolerance, in: GazeSettings.toleranceRange, step: 2)
            Text("Tolerance is how far outside a control the pointer may rest and still mean it. A tie between two controls means no target.")
                .font(.caption).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            keyRows
            Divider()
            Text("Corner check").font(.subheadline.weight(.semibold))
            Text("This needs no calibration. Look at each corner of the screen in turn. It only reports whether your pointer reaches them.")
                .font(.callout).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(GazeCorners.Corner.allCases, id: \.self) { corner in
                    let done = check.progress.reached.contains(corner)
                    Label(corner.rawValue, systemImage: done ? "checkmark.circle.fill" : "circle")
                        .font(.caption).labelStyle(.titleAndIcon)
                        .accessibilityValue(done ? "Reached" : "Not reached")
                }
            }
            Text(check.checking ? check.progress.summary : "Not running.").font(.callout).foregroundStyle(palette.textSecondary)
                .accessibilityLabel(check.checking ? check.progress.summary : "Corner check is not running")
            Button(check.checking ? "Stop corner check" : "Start corner check") {
                check.checking.toggle()
                check.progress = GazeCorners.Progress()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(palette.surfaceRaised, in: .rect(cornerRadius: 16, style: .continuous))
        // The 10 Hz poll exists only while dwell is on or the corner check runs. With both off nothing ticks.
        .background {
            if dwellFlag || check.checking {
                GazeSettingsPoller {
                    let note = owner.gaze.keyProblem ?? ""
                    if note != check.keyNote { check.keyNote = note }
                    guard check.checking, let screen = NSScreen.screens.first?.frame else { return }
                    check.progress.feed(NSEvent.mouseLocation, in: screen)
                    if check.progress.complete { check.checking = false; owner.report(check.progress.summary) }
                }
            }
        }
        .onDisappear { check.checking = false }
    }

    @AppStorage(GazeSettings.confirmKeyKey) private var confirmText = GazeKeys.confirmDefault.text
    @AppStorage(GazeSettings.pauseKeyKey) private var pauseText = GazeKeys.pauseDefault.text

    /// The two keys, each a pair of modifiers and one key. Control with Option is not offered, because that pair
    /// is VoiceOver's own modifier and would collide with it.
    @ViewBuilder private var keyRows: some View {
        let confirm = GazeKeys.confirm(stored: confirmText)
        let pause = GazeKeys.pause(stored: pauseText, confirm: confirm)
        Text("Keys").font(.subheadline.weight(.semibold))
        Text("The confirm key exists only while a control is ready. The pause key exists only while dwell is running. Neither uses Control with Option, which VoiceOver uses.")
            .font(.caption).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        keyPicker("Confirm key", combo: confirm) { confirmText = $0.text }
        keyPicker("Pause key", combo: pause) { pauseText = $0.text }
        if GazeKeys.conflict(confirm: confirmText, pause: pauseText) {
            Text("The confirm key and the pause key were the same, so the pause key is \(pause.spoken).")
                .font(.caption).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        if !check.keyNote.isEmpty {
            Text(check.keyNote).font(.caption).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func keyPicker(_ title: String, combo: GazeKeys.Combo, set: @escaping (GazeKeys.Combo) -> Void) -> some View {
        HStack {
            Picker(title + " modifiers", selection: Binding(get: { combo.modifiers.map { $0.rawValue }.joined(separator: "+") },
                                                           set: { value in
                if let next = GazeKeys.parse(value + "+" + combo.key) { set(next) }
            })) {
                ForEach(GazeKeys.modifierChoices, id: \.self) { mods in
                    let text = mods.map { $0.rawValue }.joined(separator: "+")
                    Text(mods.map { $0.rawValue.capitalized }.joined(separator: " ")).tag(text)
                }
            }
            Picker(title + " key", selection: Binding(get: { combo.key }, set: { value in
                if let next = GazeKeys.parse(combo.modifiers.map { $0.rawValue }.joined(separator: "+") + "+" + value) { set(next) }
            })) {
                ForEach(GazeKeys.keyChoices, id: \.self) { Text($0.capitalized).tag($0) }
            }
        }
        .accessibilityLabel(title + ", " + combo.spoken)
    }

    /// Opens the Accessibility pane and nothing else. It never writes a setting.
    static func openPane() {
        let urls = ["x-apple.systempreferences:com.apple.Accessibility-Settings.extension",
                    "x-apple.systempreferences:com.apple.preference.universalaccess"]
        for text in urls {
            if let url = URL(string: text), NSWorkspace.shared.open(url) { return }
        }
    }
}

/// A ten times a second tick that lives only while it is in the view tree.
@MainActor private struct GazeSettingsPoller: View {
    let tick: () -> Void
    private let poll = Timer.publish(every: 0.1, tolerance: TimerPolicy.tolerance(forInterval: 0.1), on: .main, in: .common).autoconnect()

    var body: some View {
        Color.clear.frame(width: 0, height: 0).onReceive(poll) { _ in tick() }
    }
}
