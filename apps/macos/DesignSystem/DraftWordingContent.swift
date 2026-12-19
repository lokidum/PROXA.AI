import SwiftUI

@MainActor struct DraftWordingContent:View {
    let original:String
    let choices:[String]
    let select:(Int) -> Void
    let keep:() -> Void
    let close:() -> Void
    var strong = false
    var still = false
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
                    Text("In your draft").font(.callout).foregroundStyle(palette.textSecondary)
                    Text(verbatim:original).font(.body.weight(.semibold))
                        .fixedSize(horizontal:false,vertical:true).padding(.bottom,8)
                    Text("Replace with").font(.callout).foregroundStyle(palette.textSecondary)
                    ForEach(choices.indices,id:\.self) { index in
                        Button { select(index) } label: {
                            HStack(spacing:12) {
                                Text(verbatim:choices[index]).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal:false,vertical:true)
                                Spacer(minLength:4)
                                Image(systemName:"arrow.uturn.left").foregroundStyle(palette.accent).accessibilityHidden(true)
                            }.padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:44).contentShape(.rect)
                        }.buttonStyle(PanelActionStyle(.secondary, highContrast:strong, still:still)).accessibilityHint("Replace the last draft phrase")
                    }
                }.padding(4).frame(maxWidth:.infinity,alignment:.leading)
            }
            Button(action:keep) {
                Text("Keep current wording").frame(maxWidth:.infinity,minHeight:44).contentShape(.rect)
            }.buttonStyle(PanelActionStyle(.primary, highContrast:strong, still:still)).keyboardShortcut(.defaultAction)
        }.padding(20).foregroundStyle(palette.textPrimary)
    }
}

#if DEBUG
struct DraftWordingPreviews:PreviewProvider {
    static var previews:some View {
        Group {
            sample().preferredColorScheme(.light)
            sample().preferredColorScheme(.dark)
            sample(strong:true)
            sample().background(Ink.mist)
            sample(still:true)
            sample().dynamicTypeSize(.accessibility5)
        }
    }

    private static func sample(strong:Bool = false, still:Bool = false) -> some View {
        DraftWordingContent(original:"Meet at the gate.",choices:["Meet at the gates.","Meet at the lake."],
                            select:{ _ in },keep:{},close:{},strong:strong,still:still)
            .frame(width:420,height:392)
    }
}
#endif
