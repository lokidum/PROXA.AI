import SwiftUI

@MainActor struct DraftWordingContent:View {
    let original:String
    let choices:[String]
    let select:(Int) -> Void
    let keep:() -> Void
    let close:() -> Void
    var strong = false
    var still = false
    var voiceHint:String? = nil
    var canChoose = true
    var keepShortcut:KeyboardShortcut? { voiceHint == nil ? .defaultAction : nil }
    @Environment(\.colorScheme) private var scheme

    var body:some View {
        let palette = SurfaceTokens(scheme:scheme)
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:8) {
                WaveMark().frame(width:28,height:24).accessibilityHidden(true)
                Text("Review wording").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action:close) {
                    Image(systemName:"xmark").frame(width:44,height:44).contentShape(.rect)
                }.buttonStyle(PanelActionStyle(.quiet, highContrast:strong, still:still)).accessibilityLabel("Close and stop")
            }
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    if let voiceHint {
                        Text(verbatim:voiceHint).font(.callout.weight(.semibold))
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    Text("In your draft").font(.callout).foregroundStyle(palette.textSecondary)
                    Text(verbatim:original).font(.body.weight(.semibold))
                        .fixedSize(horizontal:false,vertical:true).padding(.bottom,8)
                    Text("Replace with").font(.callout).foregroundStyle(palette.textSecondary)
                    ForEach(choices.indices,id:\.self) { index in
                        Button { select(index) } label: {
                            HStack(spacing:12) {
                                Text(verbatim:String(index + 1))
                                    .font(.callout.weight(.semibold)).monospacedDigit()
                                    .frame(minWidth:24,minHeight:24)
                                    .background(palette.textPrimary.opacity(0.08),in:Circle())
                                Text(verbatim:choices[index]).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal:false,vertical:true)
                                Spacer(minLength:4)
                                Image(systemName:"arrow.uturn.left").foregroundStyle(palette.accent).accessibilityHidden(true)
                            }.padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:44).contentShape(.rect)
                        }.buttonStyle(PanelActionStyle(.secondary, highContrast:strong, still:still))
                            .accessibilityLabel(Text(verbatim:"Wording \(index + 1), \(choices[index])"))
                            .accessibilityHint("Replace the last draft phrase")
                            .disabled(!canChoose)
                    }
                }.padding(4).frame(maxWidth:.infinity,alignment:.leading)
            }
            Button(action:keep) {
                Text("Keep current wording").frame(maxWidth:.infinity,minHeight:44).contentShape(.rect)
            }.buttonStyle(PanelActionStyle(.primary, highContrast:strong, still:still)).keyboardShortcut(keepShortcut).disabled(!canChoose)
        }.padding(20).foregroundStyle(palette.textPrimary)
    }
}

#if DEBUG
struct DraftWordingPreviews:PreviewProvider {
    static var previews:some View {
        Group {
            sample().preferredColorScheme(.light)
            sample().preferredColorScheme(.dark)
            sample(voiceHint:"Listening. Say Proxa, then use wording and the number, or keep wording.")
            sample(strong:true)
            sample().background(Ink.mist)
            sample(still:true)
            sample().dynamicTypeSize(.accessibility5)
        }
    }

    private static func sample(strong:Bool = false, still:Bool = false, voiceHint:String? = nil) -> some View {
        DraftWordingContent(original:"Meet at the gate.",choices:["Meet at the gates.","Meet at the lake."],
                            select:{ _ in },keep:{},close:{},strong:strong,still:still,voiceHint:voiceHint)
            .frame(width:420,height:voiceHint == nil ? 392 : 420)
    }
}
#endif
