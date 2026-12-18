import Cocoa
import Speech
import AVFoundation
import Carbon

final class Voice {
    private let engine = AVAudioEngine()
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var token = UUID()
    private var recogniser: SFSpeechRecognizer?
    private var tapped = false
    private var released = false
    var active: Bool { request != nil }
    var report: (String)->Void = {_ in}
    var caption: (String)->Void = {_ in}
    var execute: (String)->Void = {_ in}
    func enable() {
        AVCaptureDevice.requestAccess(for:.audio) { allowed in
            DispatchQueue.main.async {
                guard allowed else { self.report("Microphone access required"); return }
                SFSpeechRecognizer.requestAuthorization { status in
                    DispatchQueue.main.async { self.report(status == .authorized ? "Try holding ⌥ Space" : "Speech access required") }
                }
            }
        }
    }
    func begin() {
        guard !active else { return }
        guard AVCaptureDevice.authorizationStatus(for:.audio) == .authorized,
              SFSpeechRecognizer.authorizationStatus() == .authorized else { report("Choose Enable voice first"); return }
        guard let speech = ["en-AU","en-US"].compactMap({ SFSpeechRecognizer(locale:Locale(identifier:$0)) }).first(where: { $0.supportsOnDeviceRecognition && $0.isAvailable }) else { report("Offline English unavailable · type instead"); return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus:0)
        guard format.sampleRate > 0, format.channelCount > 0 else { report("No microphone"); return }
        let id = UUID()
        token = id
        released = false
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.contextualStrings = ["TextEdit", "Proxa stop", "scroll down"]
        request = req
        recogniser = speech
        task = speech.recognitionTask(with:req) { result,error in
            DispatchQueue.main.async {
                guard id == self.token else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    self.caption(text)
                    if Command.parse(text) == .stop { self.execute("stop"); return }
                    if result.isFinal {
                        let ready = self.released
                        self.cancel()
                        if ready { self.execute(text) } else { self.report("Ended early · try again") }
                        return
                    }
                }
                if error != nil { self.cancel(); self.report("No local result · try typing") }
            }
        }
        input.installTap(onBus:0,bufferSize:1024,format:format) { buffer,_ in req.append(buffer) }
        tapped = true
        do { try engine.start(); report("Listening · \(speech.locale.identifier)") }
        catch { cancel(); report("Microphone unavailable"); return }
        DispatchQueue.main.asyncAfter(deadline:.now()+20) {
            if id == self.token { self.cancel(); self.report("Timed out · cancelled") }
        }
    }
    func release() {
        guard active, !released else { return }
        released = true
        closeAudio()
        report("Waiting for local transcript")
        DispatchQueue.main.asyncAfter(deadline:.now()+3) { [token] in
            if token == self.token { self.cancel(); self.report("No final transcript · cancelled") }
        }
    }
    private func closeAudio() {
        if tapped { engine.stop(); engine.inputNode.removeTap(onBus:0); tapped = false; request?.endAudio() }
    }
    func cancel() {
        token = UUID()
        closeAudio()
        task?.cancel()
        task = nil
        request = nil
        recogniser = nil
    }
}

private var hotKeyAction: ((UInt32,Bool)->Void)?
func installKeys(_ action: @escaping (UInt32,Bool)->Void) -> [UInt32] {
    hotKeyAction = action
    var events = [kEventHotKeyPressed,kEventHotKeyReleased].map { EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32($0)) }
    guard InstallEventHandler(GetApplicationEventTarget(), { _,event,_ in
        var key = EventHotKeyID()
        guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key) == noErr else { return OSStatus(eventNotHandledErr) }
        hotKeyAction?(key.id,GetEventKind(event) == kEventHotKeyPressed)
        return noErr
    },2,&events,nil,nil) == noErr else { return [1,2] }
    var failed = [UInt32]()
    for (id,key) in [(1,kVK_Space),(2,kVK_Escape)] {
        var ref: EventHotKeyRef?
        if RegisterEventHotKey(UInt32(key),UInt32(optionKey),EventHotKeyID(signature:0x50525841,id:UInt32(id)),GetApplicationEventTarget(),0,&ref) != noErr { failed.append(UInt32(id)) }
    }
    return failed
}
