import SwiftUI

@MainActor struct ResultContent: View {
    struct Row {
        let title: String
        let host: String
    }

    let rows: [Row]
    let recording: Bool
    let requiresWake: Bool
    let hint: String?
    var templates = false
    let choose: (Int) -> Void
    @Environment(\.colorScheme) private var scheme

    private var instruction: String {
        let noun = templates ? "template" : "result"
        let numbered = requiresWake ? "Proxa, open \(noun) one" : "Open \(noun) one"
        return "Say “Proxa, open \(noun) about” plus two to eight consecutive title words, or “\(numbered)”."
    }

    private var spokenHint: String {
        let subject = templates ? " a template" : ""
        let guidance = requiresWake
            ? "Start with Proxa. Choose\(subject) by number or by two to eight consecutive title words."
            : "Choose\(subject) by number. For two to eight consecutive title words, start with Proxa."
        guard let hint, !hint.lowercased().contains("open result"), !hint.lowercased().contains("open template") else { return guidance }
        return hint
    }

    var body: some View {
        let palette = SurfaceTokens(scheme:scheme)
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(templates ? "Canva templates" : "Visible results").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Label(recording ? "Listening" : "Checking",systemImage:recording ? "mic.fill" : "ellipsis")
                    .font(.callout).foregroundStyle(palette.textSecondary)
            }
            ScrollView {
                VStack(spacing:8) {
                    ForEach(rows.indices,id:\.self) { index in
                        let row = rows[index]
                        Button { choose(index) } label: {
                            HStack(spacing:12) {
                                Text(verbatim:String(index+1)).font(.headline.monospacedDigit())
                                    .frame(minWidth:28,minHeight:28).foregroundStyle(palette.selectedIcon)
                                    .background(palette.selectedFill,in:Circle())
                                VStack(alignment:.leading,spacing:4) {
                                    Text(verbatim:row.title).font(.body.weight(.semibold))
                                    Text(verbatim:row.host).font(.callout).foregroundStyle(palette.textSecondary)
                                }
                                .multilineTextAlignment(.leading)
                                .lineLimit(nil).fixedSize(horizontal:false,vertical:true)
                                .frame(maxWidth:.infinity,alignment:.leading)
                                .accessibilityHidden(true)
                                Image(systemName:"arrow.up.right").foregroundStyle(palette.accent)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal,12).padding(.vertical,8)
                            .frame(maxWidth:.infinity,minHeight:52,alignment:.leading)
                        }
                        .buttonStyle(PanelActionStyle(.secondary))
                        // A web heading can itself contain a spoken command.
                        .accessibilityLabel(Text(verbatim:"\(templates ? "Template" : "Result") \(index+1), \(row.host)"))
                        .disabled(!recording)
                    }
                }.padding(4)
            }
            Text(verbatim:hint ?? instruction)
                .accessibilityLabel(Text(verbatim:spokenHint))
                .font(.body).foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal:false,vertical:true)
        }
        .foregroundStyle(palette.textPrimary)
        .padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

#if DEBUG
struct ResultContentPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            sample().preferredColorScheme(.light)
            sample().preferredColorScheme(.dark)
            sample().background(Ink.mist)
            sample().contrast(1.2)
            sample().dynamicTypeSize(.accessibility5)
            sample(recording:false)
        }
    }

    private static func sample(recording:Bool = true) -> some View {
        ResultContent(rows:[
            .init(title:"Coastal walks in Sydney",host:"nationalparks.nsw.gov.au"),
            .init(title:"Bondi to Coogee walk",host:"sydney.com"),
            .init(title:"Plan your trip to Bondi Beach by bus, train or ferry",host:"transportnsw.info")
        ],recording:recording,requiresWake:true,hint:nil,choose:{ _ in })
        .frame(width:410,height:366)
    }
}
#endif
