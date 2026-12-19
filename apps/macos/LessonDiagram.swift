import SwiftUI

/// A local illustration of the exercise, never a claim about the user's window.
struct LessonDiagram:View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    let diagram:LearningSession.Diagram
    var slot:Int? = nil
    @Environment(\.accessibilityReduceMotion) private var reduced
    private func marker(_ index:Int) -> some View {
        RoundedRectangle(cornerRadius:5)
            .strokeBorder(palette.textPrimary,lineWidth:2)
            .opacity(!reduced && slot == index ? 1 : 0)
            .allowsHitTesting(false)
    }

    var body:some View {
        visual
            .font(.system(size:13,weight:.medium))
            .foregroundStyle(palette.textPrimary)
            .frame(maxWidth:.infinity,minHeight:52)
            .padding(10)
            .background(palette.surface,in:.rect(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(palette.separator))
            .accessibilityElement(children:.ignore)
            .accessibilityLabel("Example diagram")
            .accessibilityValue(diagram.description)
    }

    @ViewBuilder private var visual:some View {
        switch diagram {
        case .pulse,.taps,.claps:
            HStack(spacing:8) {
                ForEach(0..<4,id:\.self) { i in
                    let tap = i.isMultiple(of:2)
                    VStack(spacing:3) {
                        Text(String(i+1)).font(.headline.monospacedDigit())
                        Text(diagram == .pulse ? "Count" : tap ? "Tap" : diagram == .claps ? "Clap" : "Rest")
                    }
                    .frame(maxWidth:.infinity,minHeight:49)
                    .background(tap || diagram == .pulse ? palette.success.opacity(palette.dark ? 0.20 : 0.55) : palette.surfaceRaised,in:.rect(cornerRadius:9))
                    .overlay(marker(i))
                }
            }
        case .rack,.kick,.snare:
            VStack(spacing:7) {
                row("Kick",hits:diagram == .rack ? [] : [0,4,8,12])
                row("Snare",hits:diagram == .snare ? [4,12] : [])
            }
        case .firstNote,.higherNote,.returnNote,.pianoRoll:
            HStack(spacing:8) {
                VStack { Text("High"); Spacer(); Text("Low") }
                VStack(spacing:6) {
                    ForEach(0..<3,id:\.self) { row in
                        HStack(spacing:6) {
                            ForEach(0..<3,id:\.self) { column in
                                let note = column == 1 ? 0 : 2
                                let count = diagram == .firstNote ? 1 : diagram == .higherNote ? 2 : 3
                                Capsule().fill(column < count && row == note ? palette.accent : palette.separator)
                                    .frame(height:10)
                                    .overlay { if row == note && column < count { marker(column) } }
                            }
                        }
                    }
                }
                Image(systemName:"arrow.right")
            }.frame(height:52)
        case .clip:
            HStack(spacing:12) {
                Label("Original",systemImage:"film")
                Image(systemName:"arrow.right")
                Label("Copy",systemImage:"doc.on.doc").foregroundStyle(palette.accent)
            }
        case .timeline,.trim:
            HStack(spacing:4) {
                HStack { Image(systemName:"film"); Text("Clip"); Spacer(); Image(systemName:diagram == .trim ? "arrow.left" : "arrow.right") }
                    .padding(10).background(palette.success.opacity(palette.dark ? 0.20 : 0.55),in:.rect(cornerRadius:8))
                if diagram == .trim {
                    Image(systemName:"scissors").frame(width:58,height:36)
                        .overlay(RoundedRectangle(cornerRadius:8).stroke(palette.textPrimary,style:StrokeStyle(dash:[3,3])))
                }
            }
        case .file,.editor,.output:
            VStack(alignment:.leading,spacing:5) {
                Label(diagram == .file ? "Practice file" : "Editor",systemImage:"doc.text")
                if diagram != .file { Text("print(\u{22}Hello\u{22})").monospaced().foregroundStyle(palette.accent) }
                if diagram == .output { Label("Hello",systemImage:"arrow.turn.down.right").monospaced() }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }

    private func row(_ name:String,hits:Set<Int>) -> some View {
        HStack(spacing:6) {
            Text(name).frame(width:44,alignment:.leading)
            ForEach(0..<4,id:\.self) { beat in
                HStack(spacing:2) {
                    ForEach(0..<4,id:\.self) { offset in
                        let active = hits.contains(beat*4+offset)
                        RoundedRectangle(cornerRadius:3).fill(active ? palette.accent : palette.surfaceRaised)
                            .overlay(RoundedRectangle(cornerRadius:3).strokeBorder(palette.textSecondary,lineWidth:0.7))
                            .frame(height:19)
                            .overlay(marker(beat*4+offset))
                    }
                }
            }
        }
    }
}

/// Model output is rendered as inert labels. It never supplies view code or actions.
struct ConceptDiagram:View {
    @Environment(\.colorScheme) private var scheme
    private var palette: SurfaceTokens { SurfaceTokens(scheme: scheme) }
    let stages:[String]
    var body:some View {
        HStack(alignment:.center,spacing:5) {
            ForEach(stages.indices,id:\.self) { index in
                if index > 0 {
                    Image(systemName:"arrow.right").font(.caption.bold()).foregroundStyle(palette.accent)
                }
                VStack(spacing:6) {
                    Text(String(index+1)).font(.caption.bold()).foregroundStyle(.white)
                        .frame(width:22,height:22).background(Ink.accent,in:Circle())
                    Text(verbatim:stages[index]).foregroundStyle(palette.textPrimary).font(.system(size:14,weight:.medium))
                        .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                }.padding(.vertical,10).padding(.horizontal,4)
                    .frame(maxWidth:.infinity,minHeight:88)
                    .background(palette.surface,in:.rect(cornerRadius:12))
            }
        }.accessibilityElement(children:.ignore)
            .accessibilityLabel("Example diagram")
            .accessibilityValue(stages.joined(separator:", then "))
    }
}
