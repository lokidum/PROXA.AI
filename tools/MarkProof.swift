import SwiftUI
import AppKit

/// Render the shipping Canvas at fixed timestamps without requesting device access.
@main @MainActor struct MarkProof {
    static func main() throws {
        _ = NSApplication.shared
        let directory = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        func image(_ view:some View) -> Data {
            let renderer = ImageRenderer(content:view)
            let rep = NSBitmapImageRep(cgImage:renderer.cgImage!)
            return rep.representation(using:.png,properties:[:])!
        }
        var stills = Set<Data>()
        for state in ProxaState.allCases {
            func frame(_ time:Double, _ still:Bool, _ level:Double) -> Data {
                image(MarkFrame(state:state,seconds:time,level:level,still:still).frame(width:46,height:46))
            }
            let still = frame(0,true,0)
            precondition(still == frame(0.38,true,1),state.rawValue)
            precondition(stills.insert(still).inserted,state.rawValue)
            precondition(frame(0.02,false,0.3) != frame(0.39,false,0.8),state.rawValue)
            if state == .listening { precondition(frame(0,false,0) != frame(0,false,1)) }
        }
        print("12 distinct 46 pt marks, motion, reduced motion and microphone response passed")
        let total = CommandLine.arguments.contains("--movie") ? 240 : 1
        for frame in 0..<total {
            try autoreleasepool {
                let t = total == 1 ? 0.74 : Double(frame)/60
                let view = VStack(spacing:24) {
                    HStack {
                        Text("Proxa").font(.system(size:32,weight:.semibold))
                        Spacer()
                        Text("Activity").font(.system(size:22,weight:.medium)).foregroundStyle(Color.proxaSeaGlass)
                    }.padding(.horizontal,36)
                    ForEach(0..<3,id:\.self) { row in
                        HStack(spacing:0) {
                            ForEach(0..<4,id:\.self) { col in
                                let state = ProxaState.allCases[row*4+col]
                                VStack(spacing:10) {
                                    MarkFrame(state:state,seconds:t,level:0.58+0.39*sin(7*t))
                                        .frame(width:126,height:126)
                                    Text(state.label).font(.system(size:19,weight:.medium))
                                }.frame(width:220)
                            }
                        }
                    }
                }
                .frame(width:960,height:680).foregroundStyle(.white)
                .background(Color.proxaInk)
                try image(view).write(to:directory.appendingPathComponent(String(format:"frame%03d.png",frame)))
            }
        }
    }
}
