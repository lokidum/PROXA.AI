#if compiler(>=6.2)
import AVFoundation
import AppKit
import CoreAudio

/// Separate entry points for one meeting app and explicitly requested Mac captions.
/// A selected app can never widen to a global tap, including on startup failure.
@available(macOS 26, *)
@MainActor final class MeetingAudio {
    enum Failure: Error { case unavailable }
    private var tap:AudioObjectID = 0
    private var device:AudioObjectID = 0
    private var callback:AudioDeviceIOProcID?
    private let queue = DispatchQueue(label:"co.nunik.proxa.meeting.call",qos:.userInitiated)
    private enum Scope {
        case meeting(NSRunningApplication)
        case mac
        var isMac: Bool { if case .mac = self { return true }; return false }
    }
    private var source: Scope?
    private var process: AudioObjectID = 0
    private var generation = UUID()
    private var analyser:LocalTranscriber?
    private var sink:AudioSink?
    private var lastAudio:TimeInterval = 0
    private var heardSound = false
    var healthy:Bool {
        guard let source, callback != nil, process != 0,
              ProcessInfo.processInfo.systemUptime - lastAudio < 5 else { return false }
        return (try? Self.object(for: source)) == process
    }

    private static func object(for source: Scope) throws -> AudioObjectID {
        let app: NSRunningApplication
        switch source {
        case .meeting(let selected):
            guard !selected.isTerminated, selected != .current, selected.activationPolicy == .regular,
                  selected.bundleIdentifier != nil else { throw Failure.unavailable }
            app = selected
        case .mac:
            app = .current
        }
        var address = AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var pid = app.processIdentifier
        guard pid > 0, (pid == getpid()) == source.isMac else { throw Failure.unavailable }
        var object:AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&address,
            UInt32(MemoryLayout<pid_t>.size),&pid,&size,&object) == noErr,
              size == MemoryLayout<AudioObjectID>.size, object != kAudioObjectUnknown, !app.isTerminated
        else { throw Failure.unavailable }
        return object
    }

    nonisolated private static func receiver(format:AVAudioFormat,sink:AudioSink) -> AudioDeviceIOBlock {
        { _,input,_,_,_ in
            guard input.pointee.mNumberBuffers == 1,
                  input.pointee.mBuffers.mNumberChannels == format.channelCount,
                  input.pointee.mBuffers.mDataByteSize > 0, input.pointee.mBuffers.mData != nil,
                  let buffer = AVAudioPCMBuffer(pcmFormat:format,bufferListNoCopy:input,deallocator:nil)
            else { return }
            sink.append(buffer)
        }
    }

    func start(_ app:NSRunningApplication,locale:Locale,firstSound:@escaping @MainActor ()->Void,
               caption:@escaping (String)->Void,
               ended:@escaping (String)->Void) throws {
        try start(scope: .meeting(app), locale: locale, firstSound: firstSound, caption: caption, ended: ended)
    }

    func startMac(locale: Locale, firstSound: @escaping @MainActor () -> Void,
                  caption: @escaping (String) -> Void, ended: @escaping (String) -> Void) throws {
        try start(scope: .mac, locale: locale, firstSound: firstSound, caption: caption, ended: ended)
    }

    private func start(scope: Scope, locale: Locale, firstSound: @escaping @MainActor () -> Void,
                       caption: @escaping (String) -> Void, ended: @escaping (String) -> Void) throws {
        guard source == nil, device == 0, tap == 0, callback == nil else { throw Failure.unavailable }
        var started = false
        defer { if !started { stop() } }
        let token = generation
        // No empty exclusion list. A missing or changed process object closes this capture.
        let process = try Self.object(for: scope)
        let mac = scope.isMac
        let description = mac
            ? CATapDescription(monoGlobalTapButExcludeProcesses: [process])
            : CATapDescription(monoMixdownOfProcesses: [process])
        description.name = mac ? "Proxa Mac captions" : "Proxa meeting audio"
        description.isPrivate = true
        description.isExclusive = mac
        description.isProcessRestoreEnabled = false
        guard description.processes == [process], description.isExclusive == mac else { throw Failure.unavailable }
        guard AudioHardwareCreateProcessTap(description,&tap) == noErr, tap != 0 else { throw Failure.unavailable }
        var address = AudioObjectPropertyAddress(mSelector:kAudioTapPropertyFormat,
            mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tap,&address,0,nil,&size,&format) == noErr,
              format.mSampleRate > 0, format.mChannelsPerFrame == 1,
              let pcm = AVAudioFormat(streamDescription:&format) else { throw Failure.unavailable }
        let properties:[String:Any] = [
            kAudioAggregateDeviceNameKey:description.name,
            kAudioAggregateDeviceUIDKey:UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey:true,
            kAudioAggregateDeviceTapAutoStartKey:true,
            kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:description.uuid.uuidString]]
        ]
        guard AudioHardwareCreateAggregateDevice(properties as CFDictionary,&device) == noErr,
              device != 0, try Self.object(for:scope) == process else { throw Failure.unavailable }
        self.source = scope
        self.process = process
        let speech = LocalTranscriber(locale:locale,mode:mac ? .macCaptions : .meetingCall) { [weak self] text,_,failed in
            guard let self, self.generation == token else { return }
            if failed {
                self.stop()
                ended(mac ? "Mac transcription stopped." : "Call transcription stopped. Review the last captions.")
            } else { caption(text) }
        }
        analyser = speech
        let input = AudioSink(consume:{ speech.append($0) }) { [weak self] rms,_ in
            Task { @MainActor in
                guard let self, self.generation == token, self.source != nil else { return }
                // Silent buffers keep the stream healthy but cannot prove the app is audible.
                self.lastAudio = ProcessInfo.processInfo.systemUptime
                if !self.heardSound && MeetingAssistant.hasSignal(rms) {
                    self.heardSound = true
                    firstSound()
                }
            }
        }
        sink = input
        lastAudio = ProcessInfo.processInfo.systemUptime
        guard AudioDeviceCreateIOProcIDWithBlock(&callback,device,queue,Self.receiver(format:pcm,sink:input)) == noErr,
              let callback, AudioDeviceStart(device,callback) == noErr,
              try Self.object(for:scope) == process else { throw Failure.unavailable }
        started = true
    }

    isolated deinit { stop() }

    func stop() {
        generation = UUID()
        source = nil
        process = 0
        lastAudio = 0
        sink?.end()
        analyser?.cancel()
        analyser = nil
        sink = nil
        if let callback {
            AudioDeviceStop(device,callback)
            AudioDeviceDestroyIOProcID(device,callback)
            self.callback = nil
        }
        if device != 0 { AudioHardwareDestroyAggregateDevice(device); device = 0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
        heardSound = false
    }
}

#endif
