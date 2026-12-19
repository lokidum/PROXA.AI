#if compiler(>=6.2)
import AVFoundation
import AppKit
import CoreAudio

/// A private, inclusive process tap. Never fall back to a global output tap.
@available(macOS 26, *)
@MainActor final class MeetingAudio {
    enum Failure: Error { case unavailable }
    private var tap:AudioObjectID = 0
    private var device:AudioObjectID = 0
    private var callback:AudioDeviceIOProcID?
    private let queue = DispatchQueue(label:"co.nunik.proxa.meeting.call",qos:.userInitiated)
    private var selected:NSRunningApplication?
    private var analyser:LocalTranscriber?
    private var sink:AudioSink?
    private var lastAudio:TimeInterval = 0
    private var heardSound = false
    var healthy:Bool {
        selected?.isTerminated == false && ProcessInfo.processInfo.systemUptime - lastAudio < 5
    }

    private static func object(for app:NSRunningApplication) throws -> AudioObjectID {
        guard !app.isTerminated, app != .current, app.activationPolicy == .regular,
              app.bundleIdentifier != nil else { throw Failure.unavailable }
        var address = AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var pid = app.processIdentifier
        var object:AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&address,
            UInt32(MemoryLayout<pid_t>.size),&pid,&size,&object) == noErr, object != 0, !app.isTerminated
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
        let process = try Self.object(for:app)
        let description = CATapDescription(monoMixdownOfProcesses:[process])
        description.name = "Proxa meeting audio"
        description.isPrivate = true
        description.isExclusive = false
        description.isProcessRestoreEnabled = false
        guard AudioHardwareCreateProcessTap(description,&tap) == noErr, tap != 0 else { throw Failure.unavailable }
        var address = AudioObjectPropertyAddress(mSelector:kAudioTapPropertyFormat,
            mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tap,&address,0,nil,&size,&format) == noErr,
              format.mSampleRate > 0, format.mChannelsPerFrame == 1,
              let pcm = AVAudioFormat(streamDescription:&format) else { throw Failure.unavailable }
        let properties:[String:Any] = [
            kAudioAggregateDeviceNameKey:"Proxa meeting",
            kAudioAggregateDeviceUIDKey:UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey:true,
            kAudioAggregateDeviceTapAutoStartKey:true,
            kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:description.uuid.uuidString]]
        ]
        guard AudioHardwareCreateAggregateDevice(properties as CFDictionary,&device) == noErr,
              device != 0, try Self.object(for:app) == process else { throw Failure.unavailable }
        selected = app
        let speech = LocalTranscriber(locale:locale) { text,_,failed in
            if failed { ended("Call transcription stopped. Review the last captions.") }
            else { caption(text) }
        }
        analyser = speech
        let input = AudioSink(consume:{ speech.append($0) }) { [weak self] rms,_ in
            Task { @MainActor in
                guard let self, self.selected != nil else { return }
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
              let callback, AudioDeviceStart(device,callback) == noErr else { throw Failure.unavailable }
    }

    func stop() {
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
        selected = nil
        heardSound = false
    }
}

#endif
