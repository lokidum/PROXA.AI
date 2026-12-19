#if DEBUG
import SwiftUI

struct MarkPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            sample().preferredColorScheme(.light).previewDisplayName("Light")
            sample().preferredColorScheme(.dark).previewDisplayName("Dark")
            sample(high:true).previewDisplayName("Increased contrast")
            sample().background(MarkPalette.ink).preferredColorScheme(.dark).previewDisplayName("Solid surface")
            sample(still:true).previewDisplayName("Reduce Motion")
            sample().dynamicTypeSize(.accessibility5).previewDisplayName("Largest text")
        }
    }

    static func sample(still:Bool = false, high:Bool = false) -> some View {
        VStack(alignment:.leading,spacing:8) {
            ForEach(ProxaState.allCases) { state in
                HStack(spacing:12) {
                    MarkFrame(state:state,seconds:0.75,level:0.75,still:still,high:high)
                        .frame(width:46,height:46)
                    Text(state.label).font(.body).fixedSize(horizontal:false,vertical:true)
                }
            }
        }.padding(16)
    }
}
#endif

#if DEBUG
struct RailPreviews: PreviewProvider {
    static var previews: some View {
        HStack(spacing:16) {
            ForEach([ColorScheme.light, .dark],id:\.self) { scheme in
                ForEach([false,true],id:\.self) { solid in
                    RailSurface(liquid:true,opaque:solid)
                        .frame(width:70,height:356)
                        .environment(\.colorScheme,scheme)
                }
            }
        }.padding(24)
    }
}
#endif
