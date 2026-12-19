import SwiftUI

@MainActor struct AppRouteReview: View {
    let owner: App
    let request: Island.Request
    let route: AppRoute
    let step: Int

    @FocusState private var cancelFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    private let blue = Color(red: 0, green: 0.32, blue: 0.73)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                WaveMark().frame(width: 36, height: 22)
                Text("Switch apps").font(.headline)
                Spacer()
                Text("Step \(step + 1) of \(route.names.count)")
                    .font(.callout.weight(.medium)).monospacedDigit()
            }
            Text("Switch to \(route.names[step])?")
                .font(.title.bold()).accessibilityAddTraits(.isHeader)
            VStack(spacing: 6) {
                ForEach(route.names.indices, id: \.self) { index in
                    row(index)
                }
            }
            Text(step == route.names.count - 1 ? "This is the last switch." : "You’ll confirm each switch separately.")
                .font(.callout)
            HStack(spacing: 12) {
                Button(action: cancel) {
                    Text("Cancel remaining")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white.opacity(0.72), in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(blue))
                        .contentShape(.rect)
                }
                .focused($cancelFocused)
                .accessibilityHint("Stop here and leave the current app in front.")
                Button(action: confirm) {
                    Text("Switch").foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(blue.gradient, in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                }
                .accessibilityHint("Bring \(route.names[step]) to the front.")
            }
            .buttonStyle(.plain).font(.title3.weight(.semibold))
        }
        .padding(.horizontal, 22)
        .frame(width: 380, height: CGFloat(220 + route.names.count * 46))
        .glass(26)
        .defaultFocus($cancelFocused, true)
        .onChange(of: request.id, initial: true) { cancelFocused = true }
    }

    private func row(_ index: Int) -> some View {
        let current = index == step
        let status = index < step ? "Verified" : current ? "Current" : "Upcoming"
        let symbol = index < step ? "checkmark.circle.fill" : current ? "arrow.right.circle.fill" : "circle"
        return HStack(spacing: 10) {
            Text(verbatim: String(index + 1)).font(.headline.monospacedDigit())
                .frame(width: 24, height: 24)
                .foregroundStyle(current ? Color.white : blue)
                .background(current ? blue : blue.opacity(0.09), in: .circle)
            Text(verbatim: route.names[index]).font(.headline)
            Spacer()
            Label(status, systemImage: symbol).font(.callout.weight(.medium))
                .foregroundStyle(current ? blue : Color.primary)
        }
        .padding(.horizontal, 12).frame(height: 40)
        .background(.white.opacity(current || contrast == .increased ? 1 : 0.64), in: .rect(cornerRadius: 12))
        .overlay {
            if current || contrast == .increased {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(current ? blue : Color.primary, lineWidth: current ? 2 : 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(index + 1), \(route.names[index]), \(status)")
        .accessibilityAddTraits(current ? .isSelected : [])
    }

    private func cancel() {
        guard owner.island.phase == .approval, owner.island.request?.id == request.id else { return }
        owner.stop()
    }

    private func confirm() {
        guard owner.island.phase == .approval, owner.island.request?.id == request.id else { return }
        owner.approve(request.id)
    }
}
