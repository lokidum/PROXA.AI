import SwiftUI

@MainActor struct ResultCard: View {
    let list:DriveResults
    let recording:Bool
    let requiresWake:Bool
    var hint:String? = nil
    let choose:(Int,UUID) -> Void
    @Environment(\.colorScheme) private var scheme

    var body:some View {
        let palette = SurfaceTokens(scheme:scheme)
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Visible results").font(.title3.weight(.semibold))
                Spacer()
                Label(recording ? "Listening" : "Checking",systemImage:recording ? "mic.fill" : "ellipsis")
                    .font(.callout).foregroundStyle(palette.textSecondary)
            }
            ScrollView {
                VStack(spacing:8) {
                    ForEach(list.page.rows.indices,id:\.self) { index in
                        let row = list.page.rows[index]
                        let host = row.url.host ?? ""
                        Button { choose(index,list.id) } label: {
                            HStack(spacing:12) {
                                Text(String(index+1)).font(.headline.monospacedDigit())
                                    .frame(width:28,height:28).foregroundStyle(palette.selectedIcon)
                                    .background(palette.selectedFill,in:Circle())
                                VStack(alignment:.leading,spacing:3) {
                                    Text(verbatim:row.title).lineLimit(1).font(.body.weight(.semibold))
                                    Text(verbatim:host).font(.callout).foregroundStyle(palette.textSecondary)
                                        .fixedSize(horizontal:false,vertical:true)
                                }
                                Spacer(minLength:0)
                                Image(systemName:"arrow.up.right").foregroundStyle(palette.accent)
                            }
                            .padding(.horizontal,12).padding(.vertical,8)
                            .frame(maxWidth:.infinity,minHeight:52,alignment:.leading)
                            .background(palette.surfaceRaised,in:.rect(cornerRadius:12,style:.continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Result \(index+1), \(host)")
                        .disabled(!recording)
                    }
                }
            }
            Text(hint ?? (requiresWake ? "Say “Proxa, open result one”" : "Say “Open result one”"))
                .accessibilityLabel(hint ?? "Start with Proxa, then ask to open a numbered result")
                .font(.body).foregroundStyle(palette.textSecondary)
        }
        .foregroundStyle(palette.textPrimary)
        .padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
        .glass(24,adaptive:true)
    }
}
