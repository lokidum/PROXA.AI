import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One volatile reference per lesson. No bookmarks, saved paths, app context or persistent history.
@MainActor @Observable final class LessonLibrary {
    private(set) var name = ""
    private(set) var guideSource:String?
    private(set) var loading = false
    private(set) var answering = false
    private(set) var answer = ""
    private(set) var quote = ""
    private(set) var location = ""
    private(set) var truncated = false
    var attached:Bool { !name.isEmpty }
    var busy:Bool { loading || picker != nil }
    @ObservationIgnored private var reference:LessonReference?
    @ObservationIgnored private var candidates:[LessonReference.Passage] = []
    @ObservationIgnored private var index = 0
    @ObservationIgnored private let request = TutorRequest()
    @ObservationIgnored private var revision = UUID()
    private var picker:NSOpenPanel?
    private var noMatches = false
    private(set) var browsing = false
    var spokenText:String { browsing ? quote : answer }
    @ObservationIgnored private var reader:Task<LessonReference,Error>?
    @ObservationIgnored private var deadline:Task<Void,Never>?

    static func wantsFile(_ text:String) -> Bool {
        ["attach a document","choose a document","learn from a file","learn from a document","use a document"].contains(Command.normal(text))
    }
    func clear() {
        revision = UUID()
        request.cancel()
        deadline?.cancel()
        deadline = nil
        reader?.cancel()
        reader = nil
        let old = picker
        picker = nil
        old?.cancel(nil)
        reference = nil
        guideSource = nil
        candidates = []
        noMatches = false
        browsing = false
        index = 0
        loading = false
        answering = false
        truncated = false
        name = ""
        answer = ""
        quote = ""
        location = ""
    }
    func choose(_ owner:App) {
        guard !owner.model.continuous, !owner.voice.active, !owner.model.guided, !owner.model.practice,
              owner.model.mode == .learn, owner.island.page == .drive, owner.island.phase == .idle,
              owner.panel.attachedSheet == nil, !busy else { return }
        owner.tutor.prepareForPicker()
        let token = revision
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .plainText, UTType(filenameExtension:"md") ?? .plainText]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.canDownloadUbiquitousContents = false
        panel.canResolveUbiquitousConflicts = false
        panel.prompt = "Use for lesson"
        panel.message = "Choose a local PDF, TXT or Markdown file. Stop clears the lesson. Answers stay on this Mac."
        picker = panel
        panel.beginSheetModal(for:owner.panel) { [weak self, weak owner] response in
            guard let self, let owner, self.revision == token else { return }
            let url = response == .OK ? self.picker?.url : nil
            self.picker = nil
            guard let url, owner.model.mode == .learn, owner.island.page == .drive else { return }
            owner.tutor.clear()
            self.load(url)
        }
    }
    private func load(_ url:URL) {
        let token = revision
        loading = true
        let job = Task.detached(priority:.userInitiated) { try LessonFile.read(url) }
        reader = job
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for:.seconds(10)) } catch { return }
            guard let self, self.revision == token, self.loading else { return }
            self.clear()
            self.answer = "Reading took too long. Try a smaller document."
        }
        Task { @MainActor [weak self] in
            let result = await job.result
            guard let self, self.revision == token else { return }
            self.reader = nil
            self.deadline?.cancel()
            self.deadline = nil
            self.loading = false
            switch result {
            case .success(let reference): self.attach(reference,name:url.lastPathComponent)
            case .failure(let error): self.answer = (error as? LocalizedError)?.errorDescription ?? "Couldn’t read this file."
            }
        }
    }
    func attach(_ document:LessonReference,name:String,source:String? = nil) {
        clear()
        reference = document
        guideSource = source
        self.name = String(name.prefix(100))
        truncated = document.truncated
        answer = "What would you like to know about this document?"
    }

    func ask(_ text:String) {
        guard let reference else { return }
        request.cancel()
        answering = false
        browsing = false
        location = ""
        quote = ""
        let phrase = Command.normal(text)
        let follow = ["simpler","make it simpler","explain that","what does that mean","tell me more","explain this"].contains(phrase)
        if ["next","next passage","back","previous passage","show source","show the source"].contains(phrase) {
            guard !noMatches else { answer = ReferenceTutor.missing; return }
            if candidates.isEmpty {
                candidates = reference.passages
                index = 0
            } else if ["back","previous passage"].contains(phrase) {
                index = max(0,index-1)
            } else if phrase.hasPrefix("next") {
                index = min(candidates.count-1,index+1)
            }
            guard candidates.indices.contains(index) else { answer = ReferenceTutor.missing; return }
            browsing = true
            answer = "Source passage \(index+1) of \(candidates.count)"
            quote = candidates[index].text
            location = candidates[index].location
            return
        }
        let pool:[LessonReference.Passage]
        if follow && candidates.indices.contains(index) {
            pool = [candidates[index]]
        } else {
            candidates = reference.matches(text)
            index = 0
            pool = candidates
        }
        noMatches = pool.isEmpty
        guard !pool.isEmpty else { answer = ReferenceTutor.missing; return }
        let question = follow ? "Explain this passage simply, in your own words." : text
        answer = "Checking the document…"
        answering = true
        let token = revision
        request.start(operation:{ await ReferenceTutor.answer(question,passages:pool) },deliver:{ [weak self] result in
            guard let self, self.revision == token, self.attached else { return }
            self.answering = false
            switch result {
            case .referenced(let answer,let selected,let quote) where pool.indices.contains(selected):
                if !follow { self.index = selected }
                self.answer = answer
                self.location = pool[selected].location
                self.quote = quote
            case .unavailable(let reason): self.answer = reason
            case .timedOut: self.answer = "That took too long. Say “Show source” to see the closest match."
            default: self.answer = ReferenceTutor.missing
            }
        })
    }
}
