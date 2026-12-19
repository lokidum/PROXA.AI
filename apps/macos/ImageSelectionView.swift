import SwiftUI

@MainActor struct ImageSelectionView: View {
    let owner: App
    let request: Island.Request
    let review: ImageReviewState

    @FocusState private var discardFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    private let blue = Color(red: 0, green: 0.32, blue: 0.73)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                WaveMark().frame(width: 39, height: 24).accessibilityHidden(true)
                Text("Choose image text").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Label("On device", systemImage: "lock.fill").font(.callout)
            }
            preview
            HStack(spacing: 6) {
                Text("\(review.selected.count) of \(review.scan.lines.count) selected")
                    .font(.headline.monospacedDigit())
                Spacer()
                Button {
                    owner.selectImageLines(Set(review.scan.lines.indices), id: request.id)
                } label: {
                    Text("All").frame(minWidth: 48, minHeight: 44).contentShape(.rect)
                }.accessibilityLabel("Select all lines")
                Button {
                    owner.selectImageLines([], id: request.id)
                } label: {
                    Text("None").frame(minWidth: 54, minHeight: 44).contentShape(.rect)
                }.accessibilityLabel("Deselect all lines")
            }.font(.headline).foregroundStyle(blue)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(review.scan.lines.indices, id: \.self) { index in
                        row(index)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Label(guidance, systemImage: review.proposal == nil ? "exclamationmark.circle" : "clock")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Button { owner.discardImage(request.id) } label: {
                    Text("Discard").frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white.opacity(0.7), in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(blue))
                        .contentShape(.rect)
                }.focused($discardFocused)
                Button { owner.reviewImageSelection(request.id) } label: {
                    Text("Review text").foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(blue.gradient, in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                }
                .disabled(review.proposal == nil)
                .opacity(review.proposal == nil ? 0.5 : 1)
            }.font(.title3.weight(.semibold))
        }
        .buttonStyle(.plain)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glass(26)
        .defaultFocus($discardFocused, true)
        .onAppear { discardFocused = true }
    }

    private var guidance: String {
        if review.selected.isEmpty { return "Select at least one line to review." }
        if review.proposal == nil { return "Select fewer lines or make room in your draft." }
        return "You have 3 minutes to select and review the text."
    }

    private func row(_ index: Int) -> some View {
        let selected = review.selected.contains(index)
        let text = review.scan.lines[index].text
        let shape = RoundedRectangle(cornerRadius: 12)
        return Button {
            owner.selectImageLines(review.selected.symmetricDifference([index]), id: request.id)
        } label: {
            HStack(spacing: 10) {
                Text(String(index + 1)).font(.callout.bold().monospacedDigit())
                    .foregroundStyle(blue).frame(minWidth: 26)
                Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(blue)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(.white.opacity(contrast == .increased ? 1 : selected ? 0.86 : 0.5), in: shape)
            .overlay(shape.strokeBorder(contrast == .increased ? Color.primary : blue.opacity(selected ? 0.4 : 0.12)))
            .contentShape(.rect)
        }
        .accessibilityLabel(Text(verbatim: "Line \(index + 1), \(text)"))
        .accessibilityValue(selected ? "Included" : "Excluded")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var preview: some View {
        let image = review.scan.image
        let source = CGSize(width: image.width, height: image.height)
        let border = contrast == .increased ? 2.5 : 1.5
        return Image(decorative: image, scale: 1)
            .resizable().scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                Canvas { context, size in
                    let regions = review.scan.lines.map { ImageGeometry.rect($0.box, image:source, canvas:size) }
                    var markers: [CGRect] = []
                    for index in regions.indices where review.selected.contains(index) {
                        guard let rect = regions[index] else { continue }
                        let outline = Path(roundedRect: rect.insetBy(dx: -1, dy: -1), cornerRadius: 3)
                        context.stroke(outline, with: .color(.white), lineWidth: border + 1)
                        context.stroke(outline, with: .color(blue), lineWidth: border)
                        // Omit a number if it would hide text or a nearby marker.
                        let width:CGFloat = index < 9 ? 16 : index < 99 ? 21 : 27
                        let marker = CGRect(x:rect.minX-width-4,y:rect.midY-8,width:width,height:16)
                        guard CGRect(origin:.zero,size:size).contains(marker),
                              !markers.contains(where:{ $0.intersects(marker) }),
                              !regions.contains(where:{ $0?.intersects(marker) == true }) else { continue }
                        markers.append(marker)
                        context.fill(Path(roundedRect:marker,cornerRadius:8),with:.color(blue))
                        context.draw(Text(String(index+1)).font(.system(size:10,weight:.bold)).foregroundColor(.white),
                                     at:CGPoint(x:marker.midX,y:marker.midY))
                    }
                }
                .allowsHitTesting(false)
            }
            .frame(height: 150)
            .background(.white.opacity(0.76))
            .clipShape(.rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(contrast == .increased ? Color.primary : blue.opacity(0.25)))
            .accessibilityHidden(true)
    }
}
