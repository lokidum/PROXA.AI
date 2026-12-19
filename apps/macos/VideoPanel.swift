import SwiftUI
import AVKit

@MainActor struct VideoPanel: View {
    let owner: App
    private var video: VideoSession { owner.video }
    private var locked: Bool { video.busy || video.capture != nil }
    var body: some View {
        @Bindable var edit = owner.video
        VStack(alignment:.leading,spacing:10) {
            HStack {
                ProxaWordmark(size:25)
                Spacer()
                if video.source != nil {
                    Button("Change clip") { video.choose(owner) }.foregroundStyle(Ink.accent).disabled(locked)
                    Button { owner.listenForCaption() } label: {
                        Image(systemName:video.capture == nil ? "mic.fill" : "checkmark")
                            .font(.system(size:17,weight:.medium)).foregroundStyle(.white)
                            .frame(width:40,height:40).background(Ink.accent,in:Circle())
                    }.disabled(video.busy || owner.model.finishing)
                        .accessibilityLabel(!owner.model.ready ? "Enable voice" : video.capture == nil ? "Speak a video edit" : "Finish speaking")
                }
                Button(action:owner.stop) { Image(systemName:"xmark").font(.title3).frame(width:42,height:44) }
                    .accessibilityLabel("Close and stop video editing")
            }
            if video.source == nil {
                Text("Edit a video").font(.system(size:25,weight:.semibold)).tracking(-0.6)
            }
            preview
            if video.source != nil {
                timeline
                Picker("Video tools",selection:$edit.section) {
                    ForEach(VideoSession.Section.allCases,id:\.self) { section in
                        Text(section.rawValue).tag(section)
                    }
                }.labelsHidden().pickerStyle(.segmented).controlSize(.large).disabled(locked)
                    .frame(maxWidth:.infinity,alignment:.leading)
                Group {
                    switch video.section {
                    case .captions: captionControls
                    case .trim: trimControls
                    case .music: musicControls
                    }
                }.frame(maxWidth:.infinity,minHeight:141,alignment:.topLeading).disabled(locked)
            } else {
                Text("Captions, trimming and music").font(.title3.weight(.semibold))
                Text("Choose a clip, then tell Proxa what to change. Review your edit before saving a new MP4.").foregroundStyle(Ink.soft)
            }
            Spacer(minLength:0)
            if video.exporting { ProgressView(value:video.progress).accessibilityLabel("Saving video") }
            Text(video.guidance).font(.system(size:14)).foregroundStyle(Ink.soft).lineLimit(3).fixedSize(horizontal:false,vertical:true)
            if video.source != nil {
                HStack(spacing:10) {
                    Button {
                        if video.player != nil { video.endPlayback() }
                        else if video.canSave { video.play() }
                        else { video.preview() }
                    } label: {
                        Label(video.player != nil ? "End playback" : video.canSave ? "Play edit" : "Preview",
                              systemImage:video.player != nil ? "stop.fill" : video.canSave ? "play.fill" : "eye")
                            .frame(maxWidth:.infinity,minHeight:46).background(.white.opacity(0.8),in:.rect(cornerRadius:14))
                    }.disabled(locked || !video.hasEdit)
                    if let saved = video.saved {
                        Button { NSWorkspace.shared.activateFileViewerSelecting([saved]) } label: { primary("Show in Finder") }
                    } else {
                        Button { video.save(owner) } label: { primary("Save copy…") }
                            .disabled(!video.canSave).opacity(video.canSave ? 1 : 0.52)
                    }
                }.font(.system(size:16,weight:.semibold))
            }
        }.padding(20).buttonStyle(.plain).foregroundStyle(Ink.base).frame(width:460,height:644).glass(29)
    }
    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius:18).fill(Ink.base)
            if let player = video.player {
                ClipPlayback(player:player).accessibilityLabel("Edited video playback")
            } else if let picture = video.image {
                Image(nsImage:picture).resizable().scaledToFit()
                    .accessibilityLabel("Original video at " + String(format:"%.2f",video.position) + " seconds")
            } else if video.busy {
                ProgressView().controlSize(.regular).colorScheme(.dark)
            } else if video.source == nil {
                Button { video.choose(owner) } label: {
                    VStack(spacing:12) {
                        Image(systemName:"film.stack").font(.system(size:35,weight:.light))
                        Text("Choose video").font(.headline)
                        Text("MOV or MP4 · On this Mac").font(.subheadline).opacity(0.8)
                    }.foregroundStyle(.white).frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(.rect)
                }
            } else {
                VStack(spacing:8) {
                    Image(systemName:"film").font(.largeTitle)
                    Text(video.source?.lastPathComponent ?? "").lineLimit(1).truncationMode(.middle)
                    Text(String(format:"%.2f seconds",video.duration)).font(.subheadline)
                }.foregroundStyle(.white).padding()
            }
        }.frame(height:video.source == nil ? 255 : 174).clipShape(.rect(cornerRadius:18))
    }
    private var timeline: some View {
        VStack(spacing:5) {
            HStack {
                Text("Original video time").foregroundStyle(Ink.soft)
                Spacer()
                if let edit = video.edit {
                    Text(String(format:"%.2f s export",edit.end - edit.start)).monospacedDigit()
                }
            }.font(.system(size:13,weight:.medium))
            GeometryReader { geo in
                let unit = geo.size.width / max(0.001,video.duration)
                ZStack(alignment:.leading) {
                    Capsule().fill(Ink.base.opacity(0.1))
                    if let edit = video.edit {
                        Capsule().fill(Ink.accent.opacity(0.22)).frame(width:unit * (edit.end - edit.start)).offset(x:unit * edit.start)
                    }
                    ForEach(Array(video.captions.enumerated()),id:\.offset) { _, item in
                        Capsule().fill(item == video.cue ? Ink.primary : Ink.accent.opacity(0.68))
                            .frame(width:max(2,unit * (item.end - item.start))).offset(x:unit * item.start)
                    }
                }
            }.frame(height:9).accessibilityHidden(true)
        }
    }
    private var captionControls: some View {
        @Bindable var edit = owner.video
        return VStack(spacing:7) {
            HStack(spacing:6) {
                Menu {
                    ForEach(Array(video.captions.enumerated()),id:\.offset) { index,item in
                        Button("\(index+1). " + item.text) { video.select(item) }
                    }
                } label: {
                    HStack(spacing:5) { Text(captionIndex).lineLimit(1); Image(systemName:"chevron.down").font(.caption) }.frame(maxWidth:.infinity,alignment:.leading)
                }.disabled(video.captions.isEmpty || (!video.line.isEmpty && video.cue == nil))
                if video.canSave, let item = video.cue, let edit = video.edit {
                    icon("backward.frame","Before caption") {
                        video.preview(at:max(edit.start,item.start - 0.1))
                    }.disabled(item.start - edit.start < 0.05)
                    icon("captions.bubble","Show caption") { video.preview(at:(item.start + item.end)/2) }
                    icon("forward.frame","After caption") {
                        video.preview(at:min(edit.end - 0.05,item.end + 0.1))
                    }.disabled(edit.end - item.end < 0.1)
                }
                icon("plus","New caption") { video.addCaption() }
                    .disabled(video.cue == nil || video.edit == nil || video.captions.count >= VideoEdit.limit)
                icon("trash","Remove selected caption") { video.removeCaption() }.disabled(video.line.isEmpty)
            }
            TextField("Caption text",text:$edit.line).textFieldStyle(.plain).font(.system(size:16))
                .accessibilityLabel("Caption text, up to 80 characters")
                .padding(.horizontal,12).frame(height:42).background(.white.opacity(0.8),in:.rect(cornerRadius:12))
            HStack {
                time("Start (s)",$edit.start)
                time("End (s)",$edit.end)
            }
        }
    }
    private var captionIndex: String {
        if let cue = video.cue, let index = video.captions.firstIndex(of:cue) {
            return "Caption \(index+1) of \(video.captions.count)"
        }
        return video.captions.isEmpty ? "First caption" : "New caption"
    }
    private var trimControls: some View {
        @Bindable var edit = owner.video
        return VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Keep this section").font(.headline)
                Spacer()
                Button("Reset trim") { video.resetRange() }.foregroundStyle(Ink.accent)
            }
            HStack { time("From (s)",$edit.trimIn); time("To (s)",$edit.trimOut) }
            Text("Caption times stay on the original clock. Try “Trim from one to five seconds”.").font(.subheadline).foregroundStyle(Ink.soft)
        }.padding(.top,6)
    }
    private var musicControls: some View {
        @Bindable var edit = owner.video
        return VStack(alignment:.leading,spacing:10) {
            HStack {
                Button { video.choose(owner,musicOnly:true) } label: {
                    Label(video.music?.lastPathComponent ?? "Choose music",systemImage:"music.note")
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(Ink.accent)
                }
                Spacer()
                if video.music != nil { icon("xmark","Remove music") { video.removeMusic() } }
            }.frame(height:40)
            HStack {
                Text("Music")
                Slider(value:$edit.gain,in:0...1,step:0.01).accessibilityLabel("Music volume")
                Text(video.gain,format:.percent.precision(.fractionLength(0))).monospacedDigit()
            }.disabled(video.music == nil)
            Text(video.music == nil ? "Choose a local WAV, MP3 or M4A file. Original sound stays on." :
                 String(format:"%.2f s track · Plays once from the cut. Original sound stays on.",video.musicLength))
                .font(.subheadline).foregroundStyle(Ink.soft)
        }
    }
    private func icon(_ name:String,_ title:String,action:@escaping () -> Void) -> some View {
        Button(action:action) {
            Image(systemName:name).frame(width:40,height:40).background(.white.opacity(0.7),in:.rect(cornerRadius:11))
        }.accessibilityLabel(title).help(title)
    }
    private func time(_ label:String,_ value:Binding<String>) -> some View {
        HStack {
            Text(label).foregroundStyle(Ink.soft)
            TextField(label,text:value).textFieldStyle(.plain).multilineTextAlignment(.trailing)
                .monospacedDigit().accessibilityLabel(label)
        }.padding(.horizontal,12).frame(height:42).background(.white.opacity(0.7),in:.rect(cornerRadius:12))
    }
    private func primary(_ title:String) -> some View {
        Text(title).frame(maxWidth:.infinity,minHeight:46).foregroundStyle(.white)
            .background(Ink.primary,in:.rect(cornerRadius:14))
    }
}

/// Keep the native player controls attached to the session-owned playback item.
private struct ClipPlayback: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = false
        view.allowsPictureInPicturePlayback = false
        view.player = player
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player = nil
    }
}
