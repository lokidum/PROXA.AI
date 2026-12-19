import AppKit
import UniformTypeIdentifiers

struct ImageReviewState {
    let session = UUID()
    let scan: ImageScan
    let source: ImageSelection
    let deadline: TimeInterval
    var selected: Set<Int>
    var proposal: ImageText?
    var confirming = false

    init(scan: ImageScan, draft: Draft, revision: UUID) throws {
        self.scan = scan
        source = try ImageSelection(lines:scan.lines.map(\.text),revision:revision)
        deadline = ProcessInfo.processInfo.systemUptime + 180
        selected = Set(source.lines.indices)
        proposal = source.proposal(selected,draft:draft)
    }
}

@MainActor final class ImageImport {
    let reader = ImageReader()
    let revision: UUID
    var picker: NSOpenPanel?
    var deadline: TimeInterval = 0

    init(revision: UUID) { self.revision = revision }

    func cancel() {
        reader.cancel()
        picker?.cancel(nil)
        picker = nil
    }
}

@MainActor extension App {
    func cancelImage() {
        let pending = island.imageImport
        island.imageImport = nil
        pending?.cancel()
    }

    func makeImagePicker() -> NSOpenPanel {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.png,.jpeg]
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.resolvesAliases = false
        picker.canDownloadUbiquitousContents = false
        picker.canResolveUbiquitousConflicts = false
        picker.prompt = "Read text"
        picker.message = "Choose a PNG or JPEG to read on this Mac. Review the text before adding it to your draft."
        return picker
    }

    @objc func chooseImage() {
        guard island.page != .meeting, island.page != .writing else { return }
        guard !model.practice, !model.guided, !model.active, !model.checking, !model.recovered,
              island.phase == .idle || island.phase == .completed,
              island.imageImport == nil, island.numbersID == nil, panel.attachedSheet == nil else { return }
        ticket = UUID()
        desktop.cancel()
        voice.cancel()
        resetIsland()
        showDraft()
        let job = ImageImport(revision:model.revision)
        island.imageImport = job
        let picker = makeImagePicker()
        job.picker = picker
        picker.beginSheetModal(for:panel) { [weak self,weak job] response in
            guard let self, let job, self.island.imageImport === job else { return }
            let selected = response == .OK ? job.picker?.url : nil
            job.picker = nil
            guard let url = selected else {
                self.cancelImage()
                self.report("Image selection cancelled")
                return
            }
            self.readImage(url,job:job)
        }
    }

    func readImage(_ url:URL,job:ImageImport) {
        guard island.imageImport === job else { return }
        job.deadline = ProcessInfo.processInfo.systemUptime + 90
        model.heard = ""
        model.plan = "Review before adding to draft"
        report("Reading image on this Mac")
        present(.thinking)
        DispatchQueue.main.asyncAfter(deadline:.now()+90) { [weak self,weak job] in
            guard let self, let job, self.island.imageImport === job else { return }
            self.imageError("Reading took too long. Try a smaller image.")
        }
        imageQueue.async { [weak self,weak job,reader = job.reader] in
            let result = Result { try reader.scan(url) }
            DispatchQueue.main.async { [weak self,weak job] in
                guard let self, let job else { return }
                self.finishImage(result,job:job)
            }
        }
    }

    func finishImage(_ result:Result<ImageScan,Error>,job:ImageImport) {
        guard island.imageImport === job else { return }
        guard island.phase == .thinking, !model.active, !model.guided, !model.practice,
              model.revision == job.revision, ProcessInfo.processInfo.systemUptime < job.deadline else {
            imageError("Image review expired or the draft changed. Try again.")
            return
        }
        do {
            let review = try ImageReviewState(scan:result.get(),draft:draft,revision:job.revision)
            island.imageImport = nil
            presentImage(review)
        } catch ImageReadError.empty, ImageText.Failure.empty {
            imageError("No text found. Try a clearer image.")
        } catch ImageReadError.tooLarge {
            imageError("Image too large. Try a smaller PNG or JPEG.")
        } catch ImageText.Failure.full {
            imageError("The text won’t fit in this draft. Try a smaller crop.")
        } catch ImageText.Failure.unsafe {
            imageError("Some characters cannot be shown reliably. Try another image.")
        } catch {
            imageError("Couldn’t read the image. Choose a local PNG or JPEG.")
        }
    }

    private func presentImage(_ review:ImageReviewState) {
        ask(.init(action:.image(review),title:review.confirming ? "Review image text" : "Choose image lines",
                  detail:review.proposal?.text ?? "",symbol:"text.viewfinder",confirm:"Add to draft"))
    }

    private func currentImage(_ id:UUID) -> ImageReviewState? {
        guard island.phase == .approval, let request = island.request, request.id == id,
              case .image(let review) = request.action else { return nil }
        guard !model.practice, !model.guided, !model.active, model.revision == review.source.revision,
              ProcessInfo.processInfo.systemUptime < island.deadline else {
            island.request = nil
            imageError("Image review expired or the draft changed. Try again.")
            return nil
        }
        return review
    }

    func selectImageLines(_ selected:Set<Int>,id:UUID) {
        guard var review = currentImage(id), !review.confirming,
              selected.allSatisfy(review.source.lines.indices.contains), selected != review.selected else { return }
        review.selected = selected
        review.proposal = review.source.proposal(selected,draft:draft)
        presentImage(review)
    }

    func reviewImageSelection(_ id:UUID) {
        guard var review = currentImage(id), !review.confirming, review.proposal != nil else { return }
        review.confirming = true
        presentImage(review)
    }

    func editImageSelection(_ id:UUID) {
        guard var review = currentImage(id), review.confirming else { return }
        review.confirming = false
        presentImage(review)
    }

    func imageError(_ message:String) {
        cancelImage()
        island.phase = .idle
        showDraft()
        report(message)
    }

    func discardImage(_ id:UUID) {
        guard let request = island.request, request.id == id, case .image = request.action else { return }
        island.request = nil
        imageError("Image text discarded")
    }

    func addImage(_ proposal:ImageText) {
        do {
            draft = try proposal.applying(to:draft,revision:model.revision)
            model.drawer = .draft
            note(.added,reversible:true)
            report("Image text added to draft")
            finish("Text added",undo:.undoDraft)
        } catch {
            imageError("Draft changed. Choose the image again.")
        }
    }
}
