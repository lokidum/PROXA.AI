#if DEBUG
import SwiftUI

private typealias DashboardState<Value> = SwiftUI.State<Value>

/// Standalone design preview. No app model, device input or command dispatch.
struct ProxaStateDashboardView: View {
    var inspectState: ((ProxaState,Bool) -> Void)? = nil
    @DashboardState private var current = ProxaState.idle
    @DashboardState private var sequence: UUID? = nil
    @DashboardState private var still = false
    @DashboardState private var audio = 0.66
    @DashboardState private var diameter = 174.0
    @DashboardState private var orbit = CGSize.zero
    @GestureState private var movement = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduced

    private func angle(_ value: CGFloat) -> Double { min(0.6,max(-0.6,value/150)) }

    private var hero: some View {
        VStack(spacing:8) {
            ProxaMarkView(state:current,level:audio,forceStill:still || reduced,
                          yaw:angle(orbit.width+movement.width),
                          pitch:angle(orbit.height+movement.height))
                .frame(width:diameter,height:diameter)
                .frame(maxWidth:.infinity,minHeight:210)
                .contentShape(Rectangle())
                .gesture(DragGesture().updating($movement) { value, offset, _ in
                    offset = value.translation
                }.onEnded { value in
                    orbit.width = angle(orbit.width+value.translation.width)*150
                    orbit.height = angle(orbit.height+value.translation.height)*150
                })
                .accessibilityHint("Drag to tilt the mark")
            Text(current.label).font(.title2.weight(.semibold))
            Text("Drag to tilt").foregroundStyle(Ink.haze)
        }
    }

    private var adjustments: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Simulated audio")
                Spacer()
                Text(audio, format:.percent.precision(.fractionLength(0))).monospacedDigit()
            }
            Slider(value:$audio,in:0...1).accessibilityLabel("Simulated audio")
                .accessibilityValue(Text(audio, format:.percent.precision(.fractionLength(0))))
                .onChange(of:audio) { _,_ in sequence = nil; current = .listening }
            HStack {
                Text("Mark size")
                Spacer()
                Text("\(Int(diameter)) pt").monospacedDigit()
            }
            Slider(value:$diameter,in:52...210,step:1).accessibilityLabel("Mark size")
                .accessibilityValue("\(Int(diameter)) points")
            Toggle("Reduce Motion",isOn:reduced ? .constant(true) : $still)
                .toggleStyle(.switch).disabled(reduced)
            Button("Reset view") { orbit = .zero; diameter = 174 }
                .controlSize(.large)
        }
        .frame(width:260)
        .padding(24)
    }

    private func tile(_ state: ProxaState) -> some View {
        let selected = current == state
        return Button {
            sequence = nil
            current = state
        } label: {
            HStack(spacing:10) {
                ProxaMarkView(state:state,level:audio,forceStill:true,yaw:0,pitch:0)
                    .frame(width:52,height:52).accessibilityHidden(true)
                Text(state.label).font(.body.weight(.medium)).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                if selected { Image(systemName:"checkmark").foregroundStyle(Ink.seaGlass) }
            }
            .padding(8)
            .background(Ink.haze.opacity(selected ? 0.14 : 0.045),in:.rect(cornerRadius:16))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius:16,style:.continuous)
                        .strokeBorder(Ink.seaGlass,lineWidth:1.5)
                }
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Array("1234567890-=")[ProxaState.allCases.firstIndex(of:state)!]),modifiers:.command)
        .accessibilityLabel(state.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        ScrollView {
            VStack(spacing:20) {
                HStack {
                    Text("Proxa").font(.largeTitle.weight(.semibold))
                    Text("Activity preview").font(.title3).foregroundStyle(Ink.haze)
                    Spacer()
                    Button {
                        sequence = sequence == nil ? UUID() : nil
                    } label: {
                        Label(sequence == nil ? "Play sequence" : "Stop sequence",
                              systemImage:sequence == nil ? "play.fill" : "stop.fill")
                            .padding(.horizontal,8).frame(minHeight:34)
                    }.buttonStyle(.borderedProminent)
                    .keyboardShortcut("p",modifiers:.command)
                }
                Divider()
                HStack(spacing:20) {
                    hero
                    adjustments
                }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:184),spacing:12)],spacing:12) {
                    ForEach(ProxaState.allCases) { state in tile(state) }
                }
            }.padding(28)
        }
        .background(Ink.base)
        .foregroundStyle(Ink.mist)
        .tint(Ink.accent)
        .environment(\.colorScheme,.dark)
        .onChange(of:current,initial:true) { _,state in inspectState?(state,sequence != nil) }
        .onChange(of:sequence) { _,run in inspectState?(current,run != nil) }
        .task(id:sequence) {
            guard let run = sequence else { return }
            for state in ProxaState.allCases {
                guard !Task.isCancelled, sequence == run else { return }
                current = state
                do { try await Task.sleep(for:.seconds(2)) } catch { return }
            }
            if sequence == run { sequence = nil }
        }
    }
}

struct KineticDashboardPreview: PreviewProvider {
    static var previews: some View {
        ProxaStateDashboardView().frame(width:920,height:704)
    }
}
#endif
