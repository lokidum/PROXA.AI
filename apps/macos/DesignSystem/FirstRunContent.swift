import SwiftUI

/// What the first run page and its two practices draw. Plain values, so the views can be tested without the app.
/// The app builds these from `FirstRun` in core. Nothing here decides anything.
struct FirstRunActionData: Identifiable, Equatable {
    let id: String
    let title: String
    let hint: String
    /// The keyboard equivalent as words, for example "Return" or "Command [".
    let key: String
    let primary: Bool
}

struct FirstRunPracticeData: Equatable {
    enum Kind: Equatable { case name, stop }
    enum Slot: String, Equatable { case waiting, heard, missed }

    var kind: Kind
    /// Name practice: one slot per try. Stop practice: one per Stop needed.
    var slots: [Slot]
    /// Stop practice: the demo is counting.
    var running = false
    var count = 0
    var feedback: String
    var tips: [String] = []
    /// A sentence about how long the last Stop took, or empty.
    var timing = ""
}

struct FirstRunPageData: Equatable {
    var progress: String
    var title: String
    var lines: [String]
    /// The state in words ("Microphone and speech are off"), or empty.
    var status: String
    /// The latest thing said back to the person, as text, so sound is never the only signal.
    var message: String
    var actions: [FirstRunActionData]
    var practice: FirstRunPracticeData?
}

/// A key written as words to a shortcut. Return and the Command combinations only. Option Space and Option Escape
/// belong to the app's global keys and are never claimed here.
enum FirstRunKeys {
    static func shortcut(_ key: String, primary: Bool) -> KeyboardShortcut? {
        if primary { return .defaultAction }
        let parts = key.split(separator: " ").map(String.init)
        guard parts.count == 2, parts[0] == "Command" else { return nil }
        if parts[1] == "Return" { return KeyboardShortcut(.return, modifiers: .command) }
        guard parts[1].count == 1, let character = parts[1].lowercased().first else { return nil }
        return KeyboardShortcut(KeyEquivalent(character), modifiers: .command)
    }
}

/// Buttons with text that stays at 7 to 1 or better: dark ink on light, or light on dark, never white on the accent.
struct FirstRunButtonStyle: ButtonStyle {
    static let minHeight: CGFloat = 44
    let primary: Bool
    var still = false
    /// A one switch scan is on this control.
    var scanned = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        let palette = SurfaceTokens(scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let fill = primary ? palette.textPrimary : Color.clear
        let text = primary ? palette.surface : palette.textPrimary
        configuration.label
            .font(.headline)
            .foregroundStyle(text)
            .frame(maxWidth: .infinity, minHeight: Self.minHeight)
            .contentShape(shape)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(palette.textPrimary, lineWidth: scanned ? 5 : (primary ? 0 : 2)))
            .overlay {
                if focused { shape.strokeBorder(palette.textPrimary, lineWidth: 3).padding(-4).allowsHitTesting(false) }
            }
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed && !still ? 0.98 : 1)
    }
}

/// One page of the first run. The surrounding panel provides the Stop button.
@MainActor struct FirstRunContent: View {
    let page: FirstRunPageData
    let press: (String) -> Void
    var still = false
    /// The id of the row a one switch scan is on, or nil when no scan is running.
    var scanning: String? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        VStack(alignment: .leading, spacing: 16) {
            Text(page.progress)
                .font(.callout.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .accessibilityLabel(page.progress)
            Text(page.title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(page.lines.enumerated()), id: \.offset) { _, line in
                    Text(line).foregroundStyle(palette.textPrimary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !page.status.isEmpty {
                Label(page.status, systemImage: "info.circle")
                    .font(.callout.weight(.semibold))
                    .accessibilityLabel(page.status)
            }
            if let practice = page.practice {
                FirstRunPracticeView(data: practice, still: still || reduceMotion)
            }
            if !page.message.isEmpty {
                Text(page.message)
                    .font(.callout)
                    .foregroundStyle(palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(page.message)
                    .accessibilityIdentifier("firstrun.message")
            }
            VStack(spacing: 8) {
                ForEach(page.actions) { action in
                    button(action)
                }
            }
        }
        .foregroundStyle(palette.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func button(_ action: FirstRunActionData) -> some View {
        let base = Button(action: { press(action.id) }) {
            HStack {
                // The scan row is marked with an arrow and a word as well as a heavier border.
                if scanning == action.id { Image(systemName: "arrow.right.circle.fill").accessibilityHidden(true) }
                Text(action.title)
                Spacer(minLength: 8)
                if scanning == action.id { Text("Scanning here").font(.caption.weight(.bold)) }
                else { Text(action.key).font(.caption).opacity(0.9) }
            }.padding(.horizontal, 12)
        }
        .buttonStyle(FirstRunButtonStyle(primary: action.primary, still: still || reduceMotion, scanned: scanning == action.id))
        .accessibilityLabel(action.title)
        .accessibilityHint(action.hint + " Keyboard: " + action.key + ".")
        .accessibilityValue(scanning == action.id ? "Scanning here" : "")
        if let shortcut = FirstRunKeys.shortcut(action.key, primary: action.primary) {
            base.keyboardShortcut(shortcut)
        } else {
            base
        }
    }
}

/// The two practice displays. State is always words plus a symbol and a shape, never colour alone, and nothing
/// moves when Reduce Motion is on.
@MainActor struct FirstRunPracticeView: View {
    let data: FirstRunPracticeData
    var still = false
    @Environment(\.colorScheme) private var scheme

    static func word(_ slot: FirstRunPracticeData.Slot, kind: FirstRunPracticeData.Kind) -> String {
        switch (slot, kind) {
        case (.waiting, _): return "Waiting"
        case (.heard, .name): return "Heard"
        case (.missed, .name): return "Not heard"
        case (.heard, .stop): return "Stopped"
        case (.missed, .stop): return "Did not count"
        }
    }

    static func symbol(_ slot: FirstRunPracticeData.Slot) -> String {
        switch slot {
        case .waiting: return "circle.dashed"
        case .heard: return "checkmark.circle.fill"
        case .missed: return "xmark.octagon"
        }
    }

    var body: some View {
        let palette = SurfaceTokens(scheme: scheme)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ForEach(Array(data.slots.enumerated()), id: \.offset) { index, slot in
                    VStack(spacing: 4) {
                        Image(systemName: Self.symbol(slot)).font(.title2).accessibilityHidden(true)
                        Text(Self.word(slot, kind: data.kind)).font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: FirstRunButtonStyle.minHeight)
                    .padding(6)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.textPrimary, lineWidth: slot == .waiting ? 1 : 2))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Try \(index + 1) of \(data.slots.count): \(Self.word(slot, kind: data.kind))")
                }
            }
            if data.kind == .stop {
                HStack(spacing: 8) {
                    Image(systemName: data.running ? "waveform" : "stop.circle").accessibilityHidden(true)
                    Text(data.running ? "Demo running. Count \(data.count)" : "Demo stopped. Count \(data.count)")
                        .font(.title3.monospacedDigit().weight(.semibold))
                }
                .animation(still ? nil : .easeOut(duration: 0.4), value: data.count)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(data.running ? "Demo running. Count \(data.count)" : "Demo stopped. Count \(data.count)")
            }
            Text(data.feedback)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(data.feedback)
            if !data.timing.isEmpty {
                Text(data.timing).font(.callout.weight(.semibold))
            }
            if !data.tips.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tips").font(.callout.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    ForEach(data.tips, id: \.self) { tip in Text("• " + tip) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(data.kind == .name ? "Name practice" : "Stop practice")
    }
}

#if DEBUG
struct FirstRunContentPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            card(name).preferredColorScheme(.light)
            card(name).preferredColorScheme(.dark)
            card(stop, still: true).previewDisplayName("Reduce Motion")
            card(name).dynamicTypeSize(.accessibility5)
        }
    }

    static let name = FirstRunPageData(
        progress: "Step 5 of 8", title: "Say the name", lines: ["Say Proxa once each time you start."],
        status: "Heard 1 of 3", message: "Not heard. Try a quieter room.",
        actions: [FirstRunActionData(id: "startPractice", title: "Try again", hint: "Opens the microphone for one try.", key: "Return", primary: true)],
        practice: FirstRunPracticeData(kind: .name, slots: [.heard, .missed, .waiting], feedback: "Not heard.", tips: NameTips.all))

    static let stop = FirstRunPageData(
        progress: "Step 6 of 8", title: "Practise Stop", lines: ["Stop always works."], status: "Stop worked 1 of 2", message: "",
        actions: [FirstRunActionData(id: "stop", title: "Stop", hint: "Stops the demo.", key: "Option Escape", primary: true)],
        practice: FirstRunPracticeData(kind: .stop, slots: [.heard, .waiting], running: true, count: 3, feedback: "The demo is counting."))

    private static func card(_ page: FirstRunPageData, still: Bool = false) -> some View {
        ScrollView { FirstRunContent(page: page, press: { _ in }, still: still).frame(width: 340).padding(16) }
            .frame(width: 380, height: 520)
    }
}

private enum NameTips { static let all = ["Try a quieter room.", "Move a little closer.", "Say it a little slower."] }
#endif
