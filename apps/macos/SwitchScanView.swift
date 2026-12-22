import SwiftUI

@MainActor struct SwitchScanView: View {
    let owner: App
    let id: UUID
    let scan: SwitchScan

    @Environment(\.colorSchemeContrast) private var contrast
    private let accent = Color(red: 0, green: 0.32, blue: 0.73)

    var body: some View {
        if scan.numbersID != nil { numbersBody } else { panelsBody }
    }

    /// A scan over the numbers showing on another app's window. Only the number and the bundled notes' own words
    /// (`SwitchScan.announcement`) are shown, never text from the screen. Choosing asks for that number, behind its card.
    private var numbersBody: some View {
        VStack(spacing: 12) {
            HStack(spacing: 9) {
                WaveMark().frame(width: 35, height: 22)
                Text("Number scan").font(.title2.bold())
                Spacer(minLength: 0)
                pick(.exit) {
                    Label("Exit", systemImage: "xmark").font(.headline)
                        .frame(width: 72, height: 44)
                }.accessibilityLabel("Exit switch scan")
            }
            if case .control(let number) = scan.target {
                pick(.control(number)) {
                    HStack(spacing: 12) {
                        Text(String(number)).font(.title3.bold()).foregroundStyle(.white).monospacedDigit()
                            .frame(minWidth: 28, minHeight: 28).padding(.horizontal, 4)
                            .background(accent.gradient, in: Capsule())
                        Text(scan.announcement(forNumber: number)).font(.title3.weight(.medium))
                            .lineLimit(2).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 13).frame(minHeight: 56)
                }.accessibilityLabel(scan.announcement(forNumber: number))
            } else {
                pick(.exit) {
                    Text("Exit").font(.title3.weight(.medium)).frame(maxWidth: .infinity, minHeight: 56)
                }.accessibilityLabel("Exit switch scan")
            }
            VStack(spacing: 3) {
                Text(guidance).font(.headline)
                Text("A card asks before anything is pressed.").font(.callout)
            }.multilineTextAlignment(.center).frame(minHeight: 46)
        }
        .padding(.horizontal, 19)
        .frame(width: 340, height: 300)
        .buttonStyle(.plain)
        .glass(26)
    }

    private var panelsBody: some View {
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                WaveMark().frame(width: 35, height: 22)
                Text(scan.paused ? "Scan paused" : "Switch scan").font(.title2.bold())
                Spacer(minLength: 0)
                pick(.exit) {
                    Label("Exit", systemImage: "xmark").font(.headline)
                        .frame(width: 72, height: 44)
                }.accessibilityLabel("Exit switch scan")
            }

            ForEach(NumberChoice.allCases, id: \.rawValue) { choice in
                pick(.panel(choice)) {
                    HStack(spacing: 12) {
                        Text(String(choice.rawValue)).font(.title3.bold()).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(accent.gradient, in: Circle())
                        Text(choice.title).font(.title3.weight(.medium))
                        Spacer()
                        Image(systemName: choice.symbol).foregroundStyle(accent).accessibilityHidden(true)
                    }.padding(.horizontal, 13).frame(height: 47)
                }
                .keyboardShortcut(KeyEquivalent(Character(String(choice.rawValue))), modifiers: [])
                .accessibilityLabel("Choose \(choice.rawValue), \(choice.title)")
            }

            HStack(spacing: 18) {
                pick(.speed) {
                    Label("Speed · \(scan.speed) s", systemImage: "timer")
                        .monospacedDigit().frame(maxWidth: .infinity, minHeight: 46)
                }
                .accessibilityLabel("Change scan speed")
                .accessibilityValue(scan.speed == 1 ? "1 second" : "\(scan.speed) seconds")
                pick(.pause) {
                    Label(scan.paused ? "Resume" : "Pause", systemImage: scan.paused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity, minHeight: 46)
                }.accessibilityLabel(scan.paused ? "Resume scanning" : "Pause scanning")
            }.font(.headline)

            VStack(spacing: 3) {
                Text(guidance).font(.headline)
                Text("Press 1 to 5 to open a panel.").font(.callout)
            }.multilineTextAlignment(.center).frame(minHeight: 46)
        }
        .padding(.horizontal, 19)
        .frame(width: 340, height: 462)
        .buttonStyle(.plain)
        .glass(26)
    }

    private var guidance: String {
        if scan.paused { return "Press Space to resume scanning." }
        switch scan.target {
        case .app: return "Press Space to review the app."
        case .window(let choice): return "Press Space to review \(choice.title)."
        case .panel(let choice): return "Press Space to open \(choice.title)."
        case .control(let number): return "Press Space to ask for number \(number)."
        case .speed: return "Press Space to change speed."
        case .pause: return "Press Space to pause scanning."
        case .exit: return "Press Space to exit scanning."
        case .row: return "Press Space to choose."
        }
    }

    private func pick<Content: View>(_ target: SwitchTarget, @ViewBuilder content: () -> Content) -> some View {
        let selected = scan.paused ? target == .pause : scan.target == target
        let shape = RoundedRectangle(cornerRadius: 14)
        return Button { owner.pickSwitch(target, id: id) } label: {
            content()
                .background(.white.opacity(selected || contrast == .increased ? 1 : 0.63), in: shape)
                .overlay {
                    if selected {
                        shape.strokeBorder(accent, lineWidth: 3)
                    } else if contrast == .increased {
                        shape.strokeBorder(.primary, lineWidth: 1)
                    }
                }
                .overlay(alignment: .leading) {
                    if selected {
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.caption.bold()).foregroundStyle(accent)
                            .offset(x: -12).accessibilityHidden(true)
                    }
                }
                .contentShape(.rect)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
