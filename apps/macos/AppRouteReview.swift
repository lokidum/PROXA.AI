import SwiftUI

@MainActor struct AppRouteReview: View {
    let owner: App
    let request: Island.Request
    let route: AppRoute
    let step: Int

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(ProxaFinish.key) private var finish = ProxaFinish.liquid
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        WaveMark().frame(width: 32, height: 20).accessibilityHidden(true)
                        Text("Switch apps").font(.headline)
                        Spacer()
                        Text("Step \(step + 1) of \(route.names.count)")
                            .font(.callout.weight(.medium)).monospacedDigit()
                            .foregroundStyle(palette.textSecondary)
                    }
                    Text("Switch to \(route.names[step])?")
                        .font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    VStack(spacing: 8) {
                        ForEach(route.names.indices, id: \.self) { index in
                            row(index)
                        }
                    }
                    Text(step == route.names.count - 1 ? "This is the last switch." : "You’ll confirm each switch separately.")
                        .font(.callout).foregroundStyle(palette.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            ApprovalActions(alternate: "Cancel remaining", confirm: "Switch", isCancellation: true,
                            alternateHint: "Stop here and leave the current app in front.",
                            confirmHint: "Bring \(route.names[step]) to the front.",
                            onAlternate: cancel, onConfirm: confirm)
        }
        .padding(16)
        .glass(24, adaptive: true)
    }

    private func row(_ index: Int) -> some View {
        let current = index == step
        let status = index < step ? "Verified" : current ? "Current" : "Upcoming"
        let symbol = index < step ? "checkmark.circle.fill" : current ? "arrow.right.circle.fill" : "circle"
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 8) {
            Text(verbatim: String(index + 1)).font(.headline.monospacedDigit())
                .frame(width: 24, height: 24)
                .foregroundStyle(current ? palette.selectedIcon : palette.accent)
                .background(current ? palette.selectedFill : palette.surface, in: .circle)
            Text(verbatim: route.names[index]).font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Label(status, systemImage: symbol).font(.callout.weight(.medium))
                .foregroundStyle(current ? palette.accent : palette.textPrimary)
                .layoutPriority(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(palette.surfaceRaised, in: shape)
        .overlay {
            if current || contrast == .increased || finish == .contrast {
                shape.strokeBorder(current ? palette.accent : palette.textPrimary, lineWidth: current ? 2 : 1)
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
