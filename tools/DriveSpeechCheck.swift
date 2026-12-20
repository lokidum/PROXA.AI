import Foundation
import AVFoundation
import Accelerate

// Exercise the real Drive endpoint and recogniser without constructing an action executor.
@main @MainActor struct DriveSpeechCheck {
    enum Sample:String, CaseIterable {
        case clickThat = "Proxa click that", clickIt = "Proxa click it"
        case volumeGoal = "Where do I make the sound louder"
        case cropGoal = "Show me where to crop"
        case rotateGoal = "Which button lets me turn the picture sideways"
        case toolbar = "Proxa where is colour balance"
        case insideNotes = "Proxa open Notes and search for coastal walks"
        case currentFind = "Proxa find shopping list"
        case nextApp = "Proxa try Notes"
        case notesSearch = "Proxa open Notes then search Google for coastal walks"
        case previewCanva = "Proxa open Preview then open Canva poster templates"
        case chrome = "Open Chrome", tab = "New tab", canva = "Search for Canva"
        case explicitChrome = "Search for dogs with Chrome"
        case currentChrome = "Search for dogs"
        case tabSearch = "Open a new tab and search for dogs"

        case show = "Show results", choose = "Open result two", dismiss = "Dismiss results"
        case shortGallery = "Show templates", shortHide = "Hide templates"
        case gallery = "Show Canva templates", template = "Open template two", hideTemplates = "Dismiss templates"
        case customise = "Proxa customise this template"
        case canvaText = "Proxa show Canva text"
        case heading = "Proxa add a heading"
        case textBox = "Proxa add a text box"
        case reviseCanva = "Proxa change Canva text from coastal walks to ocean views"
        case downloadPNG = "Proxa download Canva as PNG"
        case downloadPDF = "Proxa download Canva as PDF standard"
        case undoShort = "Proxa undo Canva"
        case undoCanva = "Proxa undo Canva edit"
        case dictatedHeading = "Proxa add a heading saying coastal walks"
        case dictatedTextBox = "Proxa add a text box saying open on Sunday"
        case instagram = "Open Canva Instagram post templates"
        case templateTitle = "Proxa open template about coastal walks"
        case coastal = "Proxa open result about coastal walks"
        case piano = "Proxa open the result about piano lessons"
        case follow = "Open the link"
        case combined = "Open Chrome and open a new tab and search for Canva then open the link"
        case posters = "Search for Canva poster templates"
        case left = "Move left", right = "Move right", down = "Scroll down"
        case play = "Proxa play preview"
        case pause = "Proxa pause preview"
        case toggle = "Proxa toggle playback"
        case nextFrame = "Proxa next frame"
        case previousFrame = "Proxa previous frame"
        case nextEdit = "Proxa next cut"
        case previousEdit = "Proxa previous cut"
        case markIn = "Proxa go to mark in", markOut = "Proxa go to mark out"
        case shortIn = "Proxa go to In point"
        case shortOut = "Proxa go to Out point"
        case goToIn = "Proxa go to the in point"
        case goToOut = "Proxa go to the out point"
        case showWordings = "Proxa show wordings"
        case useFirst = "Proxa use wording one"
        case useSecond = "Proxa use wording two"
        case useThird = "Proxa use wording three"
        case keepWording = "Proxa keep wording"
        case alternatives = "Proxa show alternatives"
        case addDraft = "Proxa add to draft blue jeans"
        case wakeStop = "Proxa stop", stop = "Stop"

        static let chromeSearchSamples: [Sample] = [.explicitChrome, .currentChrome, .tabSearch]

        func matches(_ text:String) -> Bool {
            let command = Drive.addressed(text) ?? text
            switch self {
            case .clickThat, .clickIt: return HighlightRequest.parse(text) == .click
            case .volumeGoal, .cropGoal, .rotateGoal:
                guard let expected = ScreenGoal.parse(rawValue,raw:rawValue),
                      let heard = ScreenGoal.parse(command,raw:text), expected == heard else { return false }
                if Command.normal(command) != Command.normal(rawValue) { print("Goal preserved, wording varied") }
                return true
            case .toolbar: return Drive.addressed(text) != nil && SpokenLabel.request(command) == "colour balance"
            case .insideNotes: return ContextSearch.parse(text.lowercased()) == .named("Notes","coastal walks")
            case .currentFind: return ContextSearch.parse(text.lowercased()) == .current("shopping list")
            case .nextApp: return Drive.addressed(text) != nil && ContextSearch.followUp(text) == "Notes"
            case .notesSearch:
                guard case .request("Notes",.search(let query)) = DrivePair.parse(text) else { return false }
                return query.lowercased() == "coastal walks"
            case .previewCanva: return DrivePair.parse(text) == .request("Preview",.canva(.posters))
            case .chrome: return ActionPolicy.navigation(command) == .launch("Chrome")
            case .tab: return ActionPolicy.navigation(command) == .browser(.newTab)
            case .canva: return ActionPolicy.navigation(command) == .browser(.searchCanva(.home,follow:false))
            case .explicitChrome, .currentChrome:
                guard case .search(let query) = ContextSearch.chromeSearch(text,currentChrome:self == .currentChrome) else { return false }
                return query.lowercased() == "dogs"
            case .tabSearch:
                guard case .browser(.search(let query)) = ActionPolicy.navigation(command) else { return false }
                return query.lowercased() == "dogs"
            case .gallery, .shortGallery: return ResultCommand.parse(command) == .showTemplates
            case .template: return ResultCommand.parse(command) == .template(2)
            case .hideTemplates, .shortHide: return ResultCommand.parse(command) == .dismissTemplates
            case .customise: return CanvaControl.parse(text) == .customise
            case .canvaText: return CanvaControl.parse(text) == .text
            case .heading: return CanvaControl.parse(text) == .heading
            case .textBox: return CanvaControl.parse(text) == .textBox
            case .reviseCanva:
                guard case .change(let before, var after) = CanvaRevision.parse(text) else { return false }
                if let last = after.last, ".!?".contains(last) { after.removeLast() }
                return before.lowercased() == "coastal walks" && after.lowercased() == "ocean views"
            case .downloadPNG: return CanvaExport.parse(text) == .png
            case .downloadPDF: return CanvaExport.parse(text) == .pdf
            case .undoCanva, .undoShort: return CanvaRevision.parse(text) == .undo
            case .dictatedHeading, .dictatedTextBox:
                guard case .insert(let control, var wording) = CanvaDictation.parse(text) else { return false }
                if let last = wording.last, ".!?".contains(last) { wording.removeLast() }
                return control == (self == .dictatedHeading ? .heading : .textBox) &&
                    wording.lowercased() == (self == .dictatedHeading ? "coastal walks" : "open on sunday")
            case .instagram: return ActionPolicy.navigation(command) == .browser(.canva(.instagram))
            case .templateTitle:
                return Drive.validWake(text) && ResultCommand.parse(command) == .templateAbout(["coastal","walks"])
            case .show: return ResultCommand.parse(command) == .show
            case .choose: return ResultCommand.parse(command) == .open(2)
            case .dismiss: return ResultCommand.parse(command) == .dismiss
            case .coastal, .piano:
                guard Drive.addressed(text) != nil, Drive.validWake(text),
                      case .about(let phrase) = ResultCommand.parse(command) else { return false }
                let titles = ["Piano lessons for beginners","Coastal walks in Sydney","Piano music"]
                return phrase == (self == .coastal ? ["coastal","walks"] : ["piano","lessons"]) &&
                    ResultCommand.titleMatches(phrase,titles:titles) == [self == .coastal ? 1 : 0]
            case .follow: return ActionPolicy.navigation(command) == .followCanva
            case .combined: return ActionPolicy.navigation(command) == .browser(.searchCanva(.home,follow:true))
            case .posters: return ActionPolicy.navigation(command) == .browser(.searchCanva(.posters,follow:false))
            case .left: return PointerCommand.parse(command) == .move(-80,0)
            case .right: return PointerCommand.parse(command) == .move(80,0)
            case .down: return DirectControl.parse(command) == .scroll(down:true)
            case .play: return EditorTransport.parse(text) == .play
            case .pause: return EditorTransport.parse(text) == .pause
            case .toggle: return EditorTransport.parse(text) == .toggle
            case .nextFrame: return EditorTransport.parse(text) == .nextFrame
            case .previousFrame: return EditorTransport.parse(text) == .previousFrame
            case .nextEdit: return EditorTransport.parse(text) == .nextEdit
            case .previousEdit: return EditorTransport.parse(text) == .previousEdit
            case .shortIn, .markIn, .goToIn: return EditorTransport.parse(text) == .goToIn
            case .shortOut, .markOut, .goToOut: return EditorTransport.parse(text) == .goToOut
            case .showWordings: return WordingCommand.parse(text) == .show
            case .useFirst: return WordingCommand.parse(text) == .use(1)
            case .useSecond: return WordingCommand.parse(text) == .use(2)
            case .useThird: return WordingCommand.parse(text) == .use(3)
            case .keepWording: return WordingCommand.parse(text) == .keep
            case .alternatives: return WordingCommand.parse(text) == .show
            case .addDraft: return Drive.addressed(text).flatMap(DriveDraftEdit.parse) == .add("blue jeans")
            case .wakeStop:
                return GuidedCheck.StopEvidence(text) == .wake
            case .stop: return GuidedCheck.StopEvidence(text) == .bare
            }
        }
    }

    // Only classify unmatched finals. Parser outcomes cannot prove a desktop action.
    enum Miss: String {
        case pairRejected = "app pair rejected by parser"
        case editorRejected = "editor command rejected by parser"
        case premiereRetry = "Premiere retry only"
        case otherPair = "conflicting app pair parsed"
        case otherEditor = "conflicting editor command parsed"
        case unverified = "expected intent unverified"
    }

    static func miss(_ sample:Sample, _ text:String) -> Miss {
        if case .request = DrivePair.parse(text) { return .otherPair }
        if EditorTransport.parse(text) != nil { return .otherEditor }
        if ActionPolicy.premiereRetry(text) { return .premiereRetry }
        switch sample {
        case .previewCanva, .notesSearch: return .pairRejected
        case .play, .pause, .toggle, .nextFrame, .previousFrame, .nextEdit, .previousEdit,
             .shortIn, .shortOut, .markIn, .markOut, .goToIn, .goToOut: return .editorRejected
        default: return .unverified
        }
    }

    static func checkMisses() {
        precondition(miss(.previewCanva,"Proxa preview then open Canva post templates") == .pairRejected)
        precondition(miss(.previewCanva,"Proxa open Preview then open Canva then stop") == .pairRejected)
        precondition(miss(.previewCanva,Sample.notesSearch.rawValue) == .otherPair)
        precondition(miss(.goToIn,"Proxa go to the employment") == .premiereRetry)
        precondition(miss(.goToIn,"go to the in point") == .editorRejected)
        precondition(miss(.goToIn,Sample.goToOut.rawValue) == .otherEditor)
        precondition(miss(.toolbar,"unrecognised") == .unverified)
    }

    static func main() async throws {
        checkMisses()
        #if compiler(>=6.2)
        if #available(macOS 26, *), let locale = await LocalTranscriber.installedLocale() {
            print("Australian Karen samples. Local recognition",locale.identifier)
            guard !LocalTranscriber.Mode.command.prefersDictation,
                  !LocalTranscriber.Mode.meetingMic.prefersDictation,
                  !LocalTranscriber.Mode.meetingCall.prefersDictation,
                  LocalTranscriber.Mode.drive.prefersDictation,
                  LocalTranscriber.Mode.practice.prefersDictation,
                  LocalTranscriber.Mode.macCaptions.prefersDictation else { exit(1) }
            let timedOut = await LocalTranscriber.optionalLocales(timeout:.milliseconds(20)) {
                try? await Task.sleep(for:.seconds(2))
                return [locale]
            }
            let installed = await LocalTranscriber.optionalLocales { [locale] }
            guard timedOut.isEmpty, installed == [locale] else { exit(1) }
            print("Optional model availability and timeout passed")
            print(LocalTranscriber.supportsDictation(locale) ? "Local dictation" : "Local speech fallback")
            let early = WakeCompletion()
            early.finish(clear:true)
            let allowed = await early.permitsCommand()
            guard allowed else { exit(1) }
            for cancel in [true,false] {
                let late = WakeCompletion()
                let primary = Task { await late.permitsCommand() }
                await Task.yield()
                if cancel { primary.cancel() } else { late.finish(clear:false) }
                late.finish(clear:true)
                guard await primary.value == false else { exit(1) }
            }
            print("Wake monitor completion, veto and cancellation passed")
            let chromeOnly = CommandLine.arguments.dropFirst().elementsEqual(["--chrome-search-only"])
            let goalsOnly = CommandLine.arguments.dropFirst().elementsEqual(["--control-goals-only"])
            let samples = goalsOnly ? [Sample.volumeGoal,.cropGoal,.rotateGoal] :
                (chromeOnly ? Sample.chromeSearchSamples : Sample.allCases)
            var passed = 0
            for sample in samples {
                let result = try await check(sample,locale:locale,highlight:sample == .clickIt || sample == .clickThat)
                print(sample.rawValue,result)
                if result == "passed" { passed += 1 }
            }
            print(passed,"of",samples.count,"passed")
            if chromeOnly || goalsOnly {
                guard passed == samples.count else { exit(1) }
                return
            }
            let afterSilence = try await check(.wakeStop,locale:locale,filename:"quiet-lead")
            print("Wake interruption after 12 seconds of silence", afterSilence)
            let delayed = try await check(.gallery,locale:locale,filename:"gallery-lead")
            print("Gallery after six seconds of silence",delayed)
            var blocked = 0
            for nearMiss in ["Proxa open Preview then open Canva post templates","Proxa preview then open Canva post templates"] {
                let outcome = try await check(.previewCanva,locale:locale,filename:nearMiss)
                if outcome == Miss.pairRejected.rawValue { blocked += 1 }
            }
            print("Preview near misses rejected",blocked,"of 2")
            for phrase in ["Proxa skip it","Proxa don't click it","Proxa","Proxa click"] {
                let outcome = try await check(.clickIt,locale:locale,filename:phrase,highlight:true)
                guard outcome == Miss.unverified.rawValue else {
                    print("Unexpected highlight near miss",phrase,outcome)
                    exit(1)
                }
                print("No highlight dispatch",phrase)
            }
            let lateCue = try await check(.clickIt,locale:locale,highlight:true,late:true)
            print("Highlight after listening began",lateCue)
            guard lateCue == "passed" else { exit(1) }
            for stop in [Sample.stop,.wakeStop] {
                let outcome = try await check(stop,locale:locale,highlight:true)
                print("Highlight interruption",stop.rawValue,outcome)
                guard outcome == "passed" else { exit(1) }
            }
            if blocked != 2 || passed != Sample.allCases.count || delayed != "passed" || afterSilence != "passed" { exit(1) }
            return
        }
        #endif
        print("Requires macOS 26 and installed English speech.")
        exit(2)
    }

    #if compiler(>=6.2)
    @available(macOS 26, *)
    static func check(_ sample:Sample,locale:Locale,filename:String? = nil,highlight:Bool = false,late:Bool = false) async throws -> String {
        let file = try AVAudioFile(forReading:URL(fileURLWithPath:(filename ?? sample.rawValue) + ".wav"))
        guard let pcm = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:1024) else { return "invalid format" }
        var session = VoiceSession()
        var result:String?
        let id = session.start(handsFree:true,now:ProcessInfo.processInfo.systemUptime,drive:true)
        let transcriber = LocalTranscriber(locale:locale,mode:.drive,highlight:highlight && !late) { text,final,failed in
            guard result == nil else { return }
            let effect = session.receive(text,final:final,failed:failed,id:id,now:ProcessInfo.processInfo.systemUptime)
            switch effect {
            case .stop:
                if sample != .stop && sample != .wakeStop { result = "unexpected cancellation" }
                else if sample.matches(text) { result = "passed" }
                else if GuidedCheck.StopEvidence(text) == .driveVariant { result = "cancelled, Drive variant only" }
                else if sample == .wakeStop && Command.normal(text) == "stop" { result = "cancelled, wake word missing" }
                else { result = "cancelled, phrase unconfirmed" }
            case .run(let query):
                if highlight, sample == .clickIt, filename != nil, HighlightRequest.parse(query,duringHighlight:true) == .invalid {
                    result = Miss.unverified.rawValue
                } else if highlight, sample == .clickIt, filename != nil,
                   HighlightRequest.parse(query) == .click || DirectControl.parse(Drive.addressed(query) ?? query) != nil ||
                   PointerCommand.parse(Drive.addressed(query) ?? query) != nil ||
                   ActionPolicy.navigation(Drive.addressed(query) ?? query) != nil ||
                   ResultCommand.parse(Drive.addressed(query) ?? query) != nil {
                    result = "unexpected pointer intent"
                } else if final && sample != .stop && sample != .wakeStop && sample.matches(query) {
                    result = "passed"
                } else if sample == .chrome && ChromeSuggestion.recognise(query) == .openChrome {
                    result = "Chrome suggestion only, direct action rejected"
                } else if sample == .chrome && ActionPolicy.navigation(query) == nil {
                    result = "no direct navigation match"
                } else { result = final ? miss(sample,query).rawValue : "non-final command" }
            case .review: result = "review required"
            case .failed: result = "recognition failed"
            case .none: break
            default: result = "unexpected session transition"
            }
        }
        defer { transcriber.cancel() }
        if late {
            try await Task.sleep(for:.milliseconds(350))
            transcriber.setHighlight(true)
            try await Task.sleep(for:.milliseconds(150))
        }
        while file.framePosition < file.length && result == nil {
            try file.read(into:pcm,frameCount:1024)
            guard pcm.frameLength > 0, let samples = pcm.floatChannelData?[0] else { return "missing audio" }
            var rms:Float = 0
            vDSP_rmsqv(samples,vDSP_Stride(pcm.stride),&rms,vDSP_Length(pcm.frameLength))
            let duration = Double(pcm.frameLength)/file.processingFormat.sampleRate
            transcriber.append(pcm)
            let effect = session.audio(Double(rms),duration:duration,id:id,now:ProcessInfo.processInfo.systemUptime)
            if effect == .finishInput {
                transcriber.finish()
                let deadline = ContinuousClock.now + .seconds(VoiceSession.finalLimit)
                while result == nil && ContinuousClock.now < deadline { try await Task.sleep(for:.milliseconds(25)) }
                return result ?? "final timed out"
            }
            try await Task.sleep(for:.seconds(duration))
        }
        return result ?? "no automatic endpoint"
    }
    #endif
}
