import SwiftUI

@MainActor struct VideoPanel: View {
    let owner: App
    private var video: VideoSession { owner.video }
    private var locked: Bool { video.busy || video.capture != nil }
    var body: some View {
        @Bindable var edit = owner.video
        VStack(alignment:.leading,spacing:12) {
            HStack {
                ProxaWordmark(size:26)
                Spacer()
                Button(action:owner.stop) { Image(systemName:"xmark").font(.title3).frame(width:44,height:44) }
                    .accessibilityLabel("Close and stop video editing")
            }
            HStack {
                Text("Video captions").font(.system(size:25,weight:.semibold)).tracking(-0.6)
                Spacer()
                if video.source != nil {
                    Button("Change clip") { video.choose(owner) }.foregroundStyle(Ink.accent).disabled(locked)
                }
            }
            ZStack {
                RoundedRectangle(cornerRadius:18).fill(Ink.base)
                if let picture = video.image {
                    Image(nsImage:picture).resizable().scaledToFit()
                        .accessibilityLabel("Video preview at " + String(format:"%.2f",video.position) + " seconds")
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
            }.frame(height:190).clipShape(.rect(cornerRadius:18))
            if video.source != nil {
                HStack(spacing:12) {
                    TextField("Caption",text:$edit.line).textFieldStyle(.plain).font(.system(size:17))
                        .accessibilityLabel("Caption text, up to 80 characters").disabled(locked)
                    Button { owner.listenForCaption() } label: {
                        Image(systemName:video.capture == nil ? "mic.fill" : "checkmark")
                            .font(.system(size:17,weight:.medium)).foregroundStyle(.white)
                            .frame(width:40,height:40).background(Ink.accent,in:Circle())
                    }.disabled(video.busy || owner.model.finishing)
                        .accessibilityLabel(!owner.model.ready ? "Enable voice" : video.capture == nil ? "Speak caption with times" : "Finish speaking")
                }.padding(.leading,14).padding(.trailing,5).frame(height:50).background(.white.opacity(0.8),in:.rect(cornerRadius:14))
                HStack(spacing:12) {
                    time("Start (s)",$edit.start)
                    time("End (s)",$edit.end)
                }.disabled(locked)
                if video.canSave, let cue = video.cue {
                    HStack {
                        frameButton("Before",max(0,cue.start - 0.2)).disabled(cue.start < 0.1)
                        frameButton("Caption",(cue.start + cue.end)/2)
                        frameButton("After",min(video.duration - 0.05,cue.end + 0.2)).disabled(cue.end > video.duration - 0.1)
                    }
                } else {
                    Text(owner.model.ready ? "Try “Caption hello from one to two seconds”" : "Select the microphone to enable voice.").font(.system(size:13)).foregroundStyle(Ink.soft)
                }
            } else {
                Text("Add a timed caption").font(.title3.weight(.semibold))
                Text("Choose a clip, then speak or type your caption. Review the frame before saving a new MP4.").font(.body).foregroundStyle(Ink.soft)
            }
            Spacer(minLength:0)
            if video.exporting { ProgressView(value:video.progress).accessibilityLabel("Saving video") }
            Text(!video.line.isEmpty && video.cue == nil && !locked ? "Use up to 80 characters and a range inside the clip." : video.notice)
                .font(.system(size:14)).foregroundStyle(Ink.soft).lineLimit(3).fixedSize(horizontal:false,vertical:true)
            if video.source != nil {
                HStack(spacing:10) {
                    Button { video.preview() } label: {
                        Text("Preview").frame(maxWidth:.infinity,minHeight:46).background(.white.opacity(0.8),in:.rect(cornerRadius:14))
                    }.disabled(locked || video.cue == nil)
                    if let saved = video.saved {
                        Button { NSWorkspace.shared.activateFileViewerSelecting([saved]) } label: { primary("Show in Finder") }
                    } else {
                        Button { video.save(owner) } label: { primary("Save copy…") }.disabled(!video.canSave)
                    }
                }.font(.system(size:16,weight:.semibold))
            }
        }.padding(22).buttonStyle(.plain).foregroundStyle(Ink.base).frame(width:460,height:608).glass(29)
    }
    private func time(_ label:String,_ value:Binding<String>) -> some View {
        HStack {
            Text(label).foregroundStyle(Ink.soft)
            TextField(label,text:value).textFieldStyle(.plain).multilineTextAlignment(.trailing)
                .monospacedDigit().accessibilityLabel(label)
        }.padding(.horizontal,12).frame(height:42).background(.white.opacity(0.7),in:.rect(cornerRadius:12))
    }
    private func frameButton(_ label:String,_ time:Double) -> some View {
        Button { video.preview(at:time) } label: {
            Text(label).font(.system(size:14,weight:.medium)).foregroundStyle(Ink.accent)
                .frame(maxWidth:.infinity,minHeight:38).background(.white.opacity(0.65),in:.rect(cornerRadius:11))
        }
    }
    private func primary(_ title:String) -> some View {
        Text(title).frame(maxWidth:.infinity,minHeight:46).foregroundStyle(.white)
            .background(Ink.primary,in:.rect(cornerRadius:14))
    }
}
