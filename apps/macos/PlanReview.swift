import SwiftUI

@MainActor struct PlanReview: View {
    let owner: App
    let request: Island.Request
    let review: PlanReviewState

    private final class Editor: ObservableObject {
        @Published var index: Int?
        @Published var text = ""
    }
    @StateObject private var edit = Editor()
    @FocusState private var textFocused: Bool
    @FocusState private var cancelFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    private let blue = Color(red: 0, green: 0.32, blue: 0.73)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                WaveMark().frame(width: 39, height: 24)
                Text("Review draft plan").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text("\(review.plan.steps.count - review.skipped.count) of \(review.plan.steps.count) steps")
                    .font(.callout.weight(.medium)).monospacedDigit()
            }

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(review.plan.steps.indices, id: \.self) { index in
                        row(index)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)

            if let editing = edit.index {
                editor(editing)
            } else {
                Label("Text to add to your draft", systemImage: "doc.text")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                addition
            }

            Label("3 minute limit including pauses and edits", systemImage: "clock")
                .font(.callout)
            HStack(spacing: 14) {
                Button { owner.cancelPlan(request.id) } label: {
                    Text("Cancel").frame(maxWidth: .infinity, minHeight: 44)
                        .background(.white.opacity(0.65), in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(blue))
                        .contentShape(.rect)
                }.focused($cancelFocused)
                Button { owner.approve(request.id) } label: {
                    Text("Run plan").foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(blue.gradient, in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                }
                .disabled(review.preview == nil || edit.index != nil)
                .opacity(review.preview == nil || edit.index != nil ? 0.5 : 1)
            }.buttonStyle(.plain).font(.title3.weight(.semibold))
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glass(26)
        .defaultFocus($cancelFocused, true)
        .onAppear { cancelFocused = true }
    }

    private func row(_ index: Int) -> some View {
        let text = review.plan.steps[index]
        let skipped = review.skipped.contains(index)
        let action = skipped ? "Restore" : "Skip"
        return HStack(spacing: 10) {
            Text(String(index + 1)).font(.headline.monospacedDigit()).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(blue.gradient, in: Circle())
                .accessibilityLabel("Step \(index + 1)")
            Group {
                if text == "\n" {
                    Label("New line", systemImage: "return")
                } else {
                    Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.body).strikethrough(skipped)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            if text != "\n" && !skipped {
                Button {
                    edit.text = text
                    edit.index = index
                    textFocused = true
                } label: {
                    Image(systemName:"pencil").foregroundStyle(blue).frame(width:44,height:44).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityLabel("Edit step \(index + 1)")
            }
            Button { owner.togglePlanStep(index, id: request.id) } label: {
                Text(action).font(.headline).foregroundStyle(blue)
                    .frame(minWidth: 65, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(action) step \(index + 1)")
            .accessibilityValue(skipped ? "Skipped" : "Included")
        }
        .disabled(edit.index != nil)
        .padding(.leading, 11).padding(.trailing, 5)
        .background(.white.opacity(skipped ? 0.38 : 0.72), in: .rect(cornerRadius: 13))
        .accessibilityElement(children: .contain)
    }

    private func editor(_ index:Int) -> some View {
        let valid = review.plan.editing(index,text:edit.text) != nil
        return VStack(alignment:.leading,spacing:8) {
            Text("Edit step \(index+1)").font(.headline)
            TextField("Step text",text:$edit.text,axis:.vertical)
                .lineLimit(1...3).textFieldStyle(.plain).focused($textFocused)
                .padding(10).frame(maxWidth:.infinity,minHeight:54,alignment:.leading)
                .background(.white.opacity(0.86),in:.rect(cornerRadius:12))
            HStack {
                Text(valid ? "Text only" : "Use one short line of text.").font(.callout)
                Spacer()
                Button("Back") { edit.index = nil; edit.text = "" }.frame(minWidth:52,minHeight:44)
                Button("Apply edit") {
                    owner.editPlanStep(index,text:edit.text,id:request.id)
                    edit.index = nil
                    edit.text = ""
                }.disabled(!valid).frame(minWidth:80,minHeight:44)
            }.foregroundStyle(blue)
        }.frame(height:150)
    }

    private var issue: String {
        let kept = review.plan.steps.indices.filter { !review.skipped.contains($0) }
        guard let first = kept.first, let last = kept.last else { return "Restore a text step to run this plan." }
        if review.plan.steps[first] == "\n" || review.plan.steps[last] == "\n" {
            return "Start and end with text. Skip the extra line break or restore a text step."
        }
        return "These steps won’t fit in your draft. Skip a step or shorten the draft."
    }

    private var addition: some View {
        ScrollView {
            Group {
                if let preview = review.preview {
                    Text(verbatim: preview).font(.body.monospaced()).lineSpacing(3)
                } else {
                    Label(issue, systemImage: "exclamationmark.circle")
                        .font(.body.weight(.medium))
                }
            }
            .textSelection(.disabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(13)
        }
        .frame(height: 121)
        .background(.white.opacity(0.82), in: .rect(cornerRadius: 14))
        .clipShape(.rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(contrast == .increased ? Color.primary : blue.opacity(0.35))
                .allowsHitTesting(false)
        }
    }
}
