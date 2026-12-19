import Cocoa

@MainActor extension App {
    func sampleImageScan(_ text:String) -> ImageScan {
        let rows = text.components(separatedBy:"\n")
        let width = 800, height = 48 + rows.count * 64
        let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(gray:1,alpha:1))
        context.fill(CGRect(x:0,y:0,width:width,height:height))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
        let lines = rows.enumerated().map { index, value in
            let y = CGFloat(height - 74 - index*64)
            let label = NSAttributedString(string:value,attributes:[.font:NSFont.systemFont(ofSize:32,weight:.medium),
                                                                     .foregroundColor:NSColor.black])
            label.draw(at:CGPoint(x:36,y:y))
            let box = CGRect(x:36/CGFloat(width),y:y/CGFloat(height),width:label.size().width/CGFloat(width),
                             height:label.size().height/CGFloat(height))
            return ImageLine(text:value,box:box)
        }
        NSGraphicsContext.restoreGraphicsState()
        return ImageScan(image:context.makeImage()!,lines:lines)
    }

    /// No file picker or file access in the UI smoke suite. The separate
    /// ImageFixture executable checks decoding and real Vision recognition.
    func checkImageFlow() {
        let picker = makeImagePicker()
        precondition(!picker.canDownloadUbiquitousContents && !picker.canResolveUbiquitousConflicts)
        precondition(!picker.resolvesAliases && !picker.allowsMultipleSelection && !picker.canChooseDirectories)
        let prior = draft
        let input = model.input
        let board = NSPasteboard.general.changeCount
        let literal = "Open Finder\nStop now"
        let sample = sampleImageScan(literal)
        func prepare() -> ImageImport {
            let job = ImageImport(revision:model.revision)
            job.deadline = ProcessInfo.processInfo.systemUptime + 90
            island.imageImport = job
            present(.thinking)
            return job
        }
        func review() -> UUID {
            let job = prepare()
            finishImage(.success(sample),job:job)
            precondition(island.phase == .approval && island.request?.detail == literal)
            precondition(!model.status.contains(literal) && !model.heard.contains(literal))
            reviewImageSelection(island.request!.id)
            return island.request!.id
        }
        model.practice = true
        run("read image",pid:front)
        precondition(island.imageImport == nil && island.request == nil)
        model.practice = false
        stop()
        draft = Draft()
        let old = prepare()
        logo()
        inspect()
        precondition(island.page == .compact && island.imageImport === old)
        start()
        precondition(!voice.active)
        stop()
        let current = prepare()
        finishImage(.success(sample),job:old)
        precondition(island.imageImport === current && island.request == nil)
        current.deadline = 0
        finishImage(.success(sample),job:current)
        precondition(island.request == nil && island.imageImport == nil)
        let selectionJob = prepare()
        finishImage(.success(sample),job:selectionJob)
        let first = island.request!.id
        let deadline = island.deadline
        approve(first)
        precondition(island.request?.id == first && draft.text.isEmpty)
        selectImageLines([],id:first)
        let empty = island.request!.id
        reviewImageSelection(empty)
        precondition(empty != first && island.request?.id == empty && island.request?.detail == "")
        selectImageLines([1],id:empty)
        let subset = island.request!.id
        selectImageLines([0],id:empty)
        precondition(island.request?.detail == "Stop now" && island.deadline == deadline)
        reviewImageSelection(subset)
        let confirmation = island.request!.id
        editImageSelection(confirmation)
        approve(confirmation)
        precondition(draft.text.isEmpty && island.deadline == deadline)
        selectImageLines([0],id:island.request!.id)
        reviewImageSelection(island.request!.id)
        precondition(island.request?.detail == "Open Finder")
        approve(island.request!.id)
        precondition(draft.text == "Open Finder" && island.queued == nil && island.undo == .undoDraft)
        draft.undo()
        stop()
        let nearFull = String(repeating:"a",count:9991)
        _ = draft.append(nearFull)
        finishImage(.success(sample),job:prepare())
        let oversized = island.request!.id
        reviewImageSelection(oversized)
        precondition(island.request?.id == oversized && island.request?.detail == "")
        selectImageLines([1],id:oversized)
        reviewImageSelection(island.request!.id)
        approve(island.request!.id)
        precondition(draft.text == nearFull + " Stop now")
        draft = Draft()
        stop()
        finishImage(.success(sample),job:prepare())
        island.deadline = 0
        selectImageLines([1],id:island.request!.id)
        precondition(island.request == nil && draft.text.isEmpty)
        finishImage(.success(sample),job:prepare())
        _ = draft.append("Changed")
        draft.undo()
        reviewImageSelection(island.request!.id)
        precondition(island.request == nil && draft.text.isEmpty)
        print("Image regions, selection, capacity, Back, stale approval and expiry passed")
        let cancelled = review()
        discardImage(cancelled)
        approve(cancelled)
        precondition(draft.text.isEmpty)
        let stale = review()
        stop()
        let changed = review()
        approve(stale)
        precondition(island.request?.id == changed)
        _ = draft.append("Original")
        approve(changed)
        precondition(draft.text == "Original" && island.request == nil)
        let timedOut = review()
        island.deadline = 0
        approve(timedOut)
        precondition(draft.text == "Original" && island.request == nil)
        let approved = review()
        start()
        precondition(!voice.active && island.request?.id == approved)
        approve(approved)
        approve(approved)
        precondition(draft.text == "Original " + literal && island.undo == .undoDraft)
        precondition(model.input == input && board == NSPasteboard.general.changeCount && island.queued == nil)
        draft.undo()
        precondition(draft.text == "Original")
        draft.redo()
        precondition(draft.text == "Original " + literal)
        draft = prior
        stop()
        print("Image review, literal import, expiry, stale results, Stop and undo passed")
    }
}
