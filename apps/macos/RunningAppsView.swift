import SwiftUI

@MainActor struct RunningAppsView: View {
    let owner: App
    let apps: RunningApps
    let scan: SwitchScan?

    @Environment(\.colorSchemeContrast) private var contrast
    private let accent = Color(red: 0, green: 0.32, blue: 0.73)

    var body: some View {
        let listHeight = CGFloat(min(5, apps.choices.count)) * 54
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                WaveMark().frame(width: 35, height: 22)
                Text("Running apps").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button {
                    if owner.validNumbers(apps.id) { owner.stop() }
                } label: {
                    Label("Exit", systemImage: "xmark")
                        .font(.headline).frame(width: 74, height: 44)
                        .contentShape(.rect)
                }
                .background(.white.opacity(0.7), in: .rect(cornerRadius: 14))
                .overlay { outline(scan?.target == .exit) }
                .accessibilityLabel("Exit app chooser")
                .accessibilityAddTraits(scan?.target == .exit ? .isSelected : [])
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(apps.choices.indices, id: \.self) { index in
                            if let name = apps.choices[index].name {
                                row(index, name: name).frame(height: 54).id(index)
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: scan?.target, initial: true) {
                    if case let .app(index) = scan?.target { proxy.scrollTo(index) }
                }
            }
            .frame(height: listHeight)

            VStack(spacing: 4) {
                Text(guidance).font(.headline)
                Text("You’ll confirm before switching.").font(.callout)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .padding(.horizontal, 19)
        .frame(width: 344, height: listHeight + 160)
        .buttonStyle(.plain)
        .glass(26)
    }

    private var guidance: String {
        if owner.model.status != "Choose a running app" { return owner.model.status }
        if scan?.target == .exit { return "Press Space to exit." }
        if case let .app(index) = scan?.target, apps.choices.indices.contains(index),
           let name = apps.choices[index].name { return "Press Space to review \(name)." }
        return apps.choices.count > 9 ? "Use keys 1 to 9 or choose a row." : "Select a row or say “choose one”."
    }

    private func row(_ index: Int, name: String) -> some View {
        let selected = scan?.target == .app(index)
        let number = index + 1
        let shortcut = number <= 9 ? KeyboardShortcut(KeyEquivalent(Character(String(number))), modifiers: []) : nil
        return Button { owner.chooseApp(index, id: apps.id) } label: {
            HStack(spacing: 12) {
                Text(verbatim: String(number)).font(.headline).monospacedDigit().foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(accent.gradient, in: .circle)
                Text(verbatim: name).font(.title3.weight(.medium))
                Spacer()
                Image(systemName: selected ? "arrow.right.circle.fill" : "chevron.right")
                    .foregroundStyle(accent).accessibilityHidden(true)
            }
            .padding(.horizontal, 13).frame(height: 46)
            .background(.white.opacity(selected || contrast == .increased ? 1 : 0.68), in: .rect(cornerRadius: 14))
            .overlay { outline(selected) }
            .contentShape(.rect)
        }
        .keyboardShortcut(shortcut)
        .accessibilityLabel("Choose \(number), \(name)")
        .accessibilityHint("Review before switching to \(name).")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func outline(_ selected: Bool) -> some View {
        if selected || contrast == .increased {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(selected ? accent : Color.primary, lineWidth: selected ? 3 : 1)
                .allowsHitTesting(false)
        }
    }
}
