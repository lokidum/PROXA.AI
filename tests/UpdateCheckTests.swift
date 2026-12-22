import Foundation

private let base = "https://github.com/lokidum/PROXA.AI/releases/download/"

private func asset(_ name: String, size: Int = 1000, url: String? = nil) -> String {
    let link = url ?? base + "v1.2.0/" + name
    return "{\"name\":\"\(name)\",\"size\":\(size),\"browser_download_url\":\"\(link)\"}"
}

/// Every release carries the signed manifest and its signature beside the DMG, unless `signed` is false.
private func release(_ tag: String, assets: [String], pre: Bool = false, draft: Bool = false, body: String = "Notes",
                     signed: Bool = true) -> String {
    var all = assets
    if signed {
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let core = version.split(separator: "+").first.map(String.init) ?? version
        all.append(asset("Proxa-\(core).manifest.json"))
        all.append(asset("Proxa-\(core).manifest.json.sig"))
    }
    let list = all.joined(separator: ",")
    let flags = "\"prerelease\":\(pre),\"draft\":\(draft)"
    return "{\"tag_name\":\"\(tag)\",\(flags),\"body\":\"\(body)\",\"assets\":[\(list)],\"extra\":{\"x\":[1,2]}}"
}

private func parse(_ json: String, beta: Bool = false) -> UpdateRelease.Outcome {
    UpdateRelease.parse(Data(json.utf8), beta: beta)
}

private func offered(_ outcome: UpdateRelease.Outcome) -> UpdateOffer? {
    if case .offer(let offer) = outcome { return offer }
    return nil
}

private let signed: UpdateRunning = {
    var r = UpdateRunning(bundleID: "co.nunik.proxa.local", version: "1.1.0", build: "40", teamID: "ABCDE12345", adHoc: false)
    r.key = Data(repeating: 9, count: 32)
    r.expectedTeam = "ABCDE12345"
    r.selfValid = true
    return r
}()

func checkUpdates() {
    checkUpdateVersions()
    checkUpdateParsing()
    checkUpdateHostileJSON()
    checkUpdateFuzz()
    checkUpdateVerdict()
    checkUpdateRequirement()
    checkUpdateMachine()
    checkUpdateSchedule()
    checkUpdateLocation()
    checkUpdateMessages()
    checkUpdateManifest()
    checkUpdateSupport()
    checkUpdateInstallBlock()
    checkUpdateDisk()
    checkUpdateStageMark()
    checkUpdateHandoff()
}

/// Every order of one wait and up to three outcomes (Stop, success, failure, Stop twice) resumes the waiting
/// task exactly once, with the first outcome. Each event is one call under the caller's lock, so these orders
/// are every interleaving the delegate and the cancel handler can produce.
private func checkUpdateHandoff() {
    enum Event: Equatable { case wait, finish(String) }
    func play(_ events: [Event]) -> [String] {
        var gate = UpdateHandoff<String>()
        var resumes: [String] = []
        for event in events {
            switch event {
            case .wait:
                if case .resume(let ready) = gate.wait() { resumes.append(ready) }
            case .finish(let value):
                if gate.finish(value) { resumes.append(value) }
            }
        }
        return resumes
    }
    func orders(_ items: [Event]) -> [[Event]] {
        guard items.count > 1 else { return [items] }
        var all: [[Event]] = []
        for i in items.indices {
            var rest = items
            let first = rest.remove(at: i)
            for tail in orders(rest) { all.append([first] + tail) }
        }
        return all
    }
    let cases: [[Event]] = [
        [.wait, .finish("cancel")],
        [.wait, .finish("cancel"), .finish("cancel")],
        [.wait, .finish("ok"), .finish("cancel")],
        [.wait, .finish("cancel"), .finish("failed")],
        [.wait, .finish("ok"), .finish("failed"), .finish("cancel")]
    ]
    var played = 0
    for base in cases {
        for order in orders(base) {
            let resumes = play(order)
            let first = order.first { $0 != .wait }
            var expected = ""
            if case .finish(let value)? = first { expected = value }
            check(resumes == [expected], "handoff: one resume with the first outcome for \(order)")
            played += 1
        }
    }
    check(played > 30, "handoff: every order played")
    // The cases named in the review, spelled out.
    func name(_ step: UpdateHandoff<String>.Step) -> String {
        switch step {
        case .keep: return "keep"
        case .resume(let value): return "resume " + value
        case .duplicate: return "duplicate"
        }
    }
    var stopFirst = UpdateHandoff<String>()
    check(!stopFirst.finish("cancel"), "handoff: Stop before the wait keeps the outcome")
    check(name(stopFirst.wait()) == "resume cancel", "handoff: the late wait is resumed at once with the Stop")
    var stopAfter = UpdateHandoff<String>()
    check(name(stopAfter.wait()) == "keep" && stopAfter.finish("cancel"), "handoff: Stop after the wait resumes it")
    check(!stopAfter.finish("cancel"), "handoff: a second Stop does nothing")
    var doneFirst = UpdateHandoff<String>()
    check(!doneFirst.finish("ok") && !doneFirst.finish("cancel"), "handoff: finish before the wait, then Stop")
    check(name(doneFirst.wait()) == "resume ok", "handoff: one resume with the first outcome only")
    check(name(doneFirst.wait()) == "duplicate", "handoff: a second wait after the resume is refused")
    var never = UpdateHandoff<String>()
    check(name(never.wait()) == "keep" && !never.resumed, "handoff: no outcome, first wait kept")
    // A second wait is never read as keep, so it cannot replace the first continuation; the first one is
    // still the one the outcome resumes.
    check(name(never.wait()) == "duplicate", "handoff: second wait refused, not kept")
    check(never.finish("ok") && !never.finish("cancel"), "handoff: the first wait still gets the outcome once")
    check(name(never.wait()) == "duplicate", "handoff: a third wait is refused too")
    // Model of the caller: the kept continuation and every refused one each resume exactly once.
    for waits in 1...3 {
        for finishAt in 0...waits {
            var gate = UpdateHandoff<String>()
            var kept = 0
            var resumed = 0
            var cancelled = 0
            for i in 0...waits {
                if i == finishAt, gate.finish("ok") { resumed += kept; kept = 0 }
                guard i < waits else { continue }
                switch gate.wait() {
                case .keep: kept += 1
                case .resume: resumed += 1
                case .duplicate: cancelled += 1
                }
            }
            check(kept == 0 && resumed == 1 && cancelled == waits - 1, "handoff: \(waits) waits, outcome at \(finishAt)")
        }
    }
}

/// "Install and lose the draft" covers one draft and one update, and ends at the first wait.
private func checkUpdateDraftConsent() {
    let given = UpdateDraftConsent(draft: 41, update: "v1.2.0")
    check(UpdateDraftConsent.valid(given, draft: 41, update: "v1.2.0"), "consent: same draft, same update")
    check(!UpdateDraftConsent.valid(given, draft: 42, update: "v1.2.0"), "consent: any edit voids it")
    check(!UpdateDraftConsent.valid(given, draft: 41, update: "v1.3.0"), "consent: another update voids it")
    check(!UpdateDraftConsent.valid(given, draft: 41, update: nil), "consent: no update, no consent")
    check(!UpdateDraftConsent.valid(nil, draft: 41, update: "v1.2.0"), "consent: a new launch holds none")
    check(UpdateDraftConsent.after(.progressed, given) == given, "consent: kept while the install moves on")
    for event in [UpdateDraftConsent.Event.waited, .notStarted, .putBack, .ended] {
        check(UpdateDraftConsent.after(event, given) == nil, "consent: cleared by \(event)")
    }
    // In the install context: valid consent clears only the draft block, and only for that draft.
    var c = UpdateSchedule.Context(automatic: true, lastCheck: nil, now: Date(timeIntervalSince1970: 2_000_000_000))
    c.draft = true
    c.draftLossConfirmed = UpdateDraftConsent.valid(given, draft: 41, update: "v1.2.0")
    check(UpdateSchedule.installAllowed(c), "consent: the draft it covers may be lost")
    c.draftLossConfirmed = UpdateDraftConsent.valid(given, draft: 43, update: "v1.2.0")
    check(UpdateSchedule.installBlock(c) == .draft, "consent: text added since asks again")
}

/// The staging marker: the only changes the engine writes, what quitting may commit and what the sweep does.
private func checkUpdateStageMark() {
    let all = UpdateStageMark.allCases
    let allowed: Set<String> = ["staged>swapping", "swapping>swapped"]
    // Back to staged only while undoing a swap: after a cancelled quit or failed relaunch ("swapped"), or
    // when the "swapped" marker itself could not be written ("swapping").
    let undoing: Set<String> = ["staged>swapping", "swapping>swapped", "swapped>staged", "swapping>staged"]
    for from in all {
        for to in all {
            let key = from.rawValue + ">" + to.rawValue
            check(UpdateStageMark.allowed(from: from, to: to) == allowed.contains(key), "marker change \(key)")
            check(UpdateStageMark.allowed(from: from, to: to, undo: true) == undoing.contains(key), "undo marker change \(key)")
        }
    }
    check(UpdateStageMark.mayCommit("swapped"), "commit only once swapped")
    for text in ["staged", "swapping", "Swapped", "swapped ", "", "download"] {
        check(!UpdateStageMark.mayCommit(text), "no commit on marker \(text)")
    }
    check(!UpdateStageMark.mayCommit(nil), "no commit without a marker")
    check(UpdateStageMark.sweep("staged") == .remove, "sweep removes a staged folder")
    check(UpdateStageMark.sweep("discard") == .remove, "sweep only removes a folder queued for deletion")
    check(UpdateStageMark.sweep("") == .remove, "sweep removes a folder whose marker is empty or unreadable")
    check(!UpdateStageMark.mayCommit("discard"), "no commit on a discarded folder")
    for from in all { check(!UpdateStageMark.allowed(from: from, to: .discard, undo: true), "discard is never a marker change \(from)") }
    check(UpdateStageMark.sweep("swapping") == .settle && UpdateStageMark.sweep("swapped") == .settle, "sweep settles a swap")
    for text in [nil, "download", "SWAPPED", "swapped\nstaged"] as [String?] {
        check(UpdateStageMark.sweep(text) == .leave, "sweep leaves \(text ?? "no marker")")
    }
    // A quit at each point of the install: only after "swapped" may the previous version become the rollback copy.
    var mark = UpdateStageMark.staged
    var commitAt: [UpdateStageMark] = []
    for next in [UpdateStageMark.swapping, .swapped] {
        check(UpdateStageMark.allowed(from: mark, to: next), "install path: \(mark) to \(next)")
        mark = next
        if UpdateStageMark.mayCommit(mark.rawValue) { commitAt.append(mark) }
    }
    check(commitAt == [.swapped], "install path: commit only at the end")
}

/// A full or read-only disk is never reported as a network failure, and a network error never as a disk one.
private func checkUpdateDisk() {
    func posix(_ code: Int32) -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
    func url(_ code: URLError.Code, under: NSError? = nil) -> Error {
        var info: [String: Any] = [:]
        if let under { info[NSUnderlyingErrorKey] = under }
        return URLError(code, userInfo: info)
    }
    func cocoa(_ code: CocoaError.Code, under: NSError? = nil) -> NSError {
        var info: [String: Any] = [:]
        if let under { info[NSUnderlyingErrorKey] = under }
        return NSError(domain: NSCocoaErrorDomain, code: code.rawValue, userInfo: info)
    }
    let table: [(Error, UpdateFailure?, String)] = [
        (posix(ENOSPC), .diskFull, "ENOSPC"),
        (posix(EDQUOT), .diskFull, "EDQUOT"),
        (posix(EROFS), .diskWrite, "EROFS"),
        (posix(EACCES), .diskWrite, "EACCES"),
        (UpdateDiskError.Write(underlying: posix(ENOSPC)), .diskFull, "move, ENOSPC"),
        (UpdateDiskError.Write(underlying: posix(EDQUOT)), .diskFull, "move, EDQUOT"),
        (UpdateDiskError.Write(underlying: posix(EROFS)), .diskWrite, "move, EROFS"),
        (UpdateDiskError.Write(underlying: posix(EACCES)), .diskWrite, "move, EACCES"),
        (UpdateDiskError.Write(underlying: cocoa(.fileWriteOutOfSpace)), .diskFull, "move, Cocoa out of space"),
        (UpdateDiskError.Write(underlying: cocoa(.fileWriteUnknown, under: posix(ENOSPC))), .diskFull, "move, ENOSPC underneath"),
        (UpdateDiskError.Write(underlying: cocoa(.fileNoSuchFile)), .diskWrite, "move, any other reason"),
        (cocoa(.fileWriteVolumeReadOnly), .diskWrite, "Cocoa read-only volume"),
        (cocoa(.fileWriteNoPermission, under: posix(EACCES)), .diskWrite, "Cocoa no permission"),
        (url(.cannotWriteToFile, under: posix(ENOSPC)), .diskFull, "URLSession write, ENOSPC"),
        (url(.cannotCreateFile, under: posix(EDQUOT)), .diskFull, "URLSession create, EDQUOT"),
        (url(.cannotMoveFile, under: posix(EROFS)), .diskWrite, "URLSession move, EROFS"),
        (url(.cannotWriteToFile), .diskWrite, "URLSession write, no reason"),
        (url(.notConnectedToInternet), nil, "offline stays network"),
        (url(.timedOut), nil, "timeout stays network"),
        (url(.networkConnectionLost, under: posix(EACCES)), nil, "refused socket with EACCES stays network"),
        (url(.cannotConnectToHost, under: posix(EPERM)), nil, "blocked connect with EPERM stays network"),
        (url(.cannotFindHost, under: posix(ENOSPC)), nil, "a network code is never a disk"),
        (NSError(domain: "kCFErrorDomainCFNetwork", code: 2), nil, "CFNetwork error stays network"),
        (CancellationError(), nil, "cancel stays as it is"),
        (posix(ECONNRESET), nil, "connection reset stays network")
    ]
    for (error, expected, name) in table {
        check(UpdateDiskError.failure(error) == expected, "disk mapping: \(name)")
    }
    check(UpdateFailure.diskFull.message.hasPrefix("There is not enough free space to download the update."), "disk full: own line")
    check(UpdateFailure.diskWrite.message.hasPrefix("Proxa could not write the update to disk."), "disk write: own line")
    check(!UpdateFailure.diskFull.message.contains("GitHub") && !UpdateFailure.diskWrite.message.contains("GitHub"),
          "disk lines never blame the network")
}

/// Unsaved work stops an install, never a check, and the panel says why in fixed words.
private func checkUpdateInstallBlock() {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    // Every combination of the four running activities, memory work, the three kinds of unsaved work and the
    // confirmed loss of the draft: 512 rows, each against a plain reference.
    for bits in 0..<512 {
        var c = UpdateSchedule.Context(automatic: true, lastCheck: nil, now: now)
        c.meeting = bits & 1 != 0
        c.capture = bits & 2 != 0
        c.agent = bits & 4 != 0
        c.export = bits & 8 != 0
        c.meetingReview = bits & 16 != 0
        c.recovered = bits & 32 != 0
        c.draft = bits & 64 != 0
        c.draftLossConfirmed = bits & 128 != 0
        c.memoryWork = bits & 256 != 0
        let busy = bits & 15 != 0
        var expected: UpdateInstallBlock?
        if busy {
            expected = .activity
        } else if c.memoryWork {
            expected = .memoryWork
        } else if c.meetingReview {
            expected = .meetingReview
        } else if c.recovered {
            expected = .recovered
        } else if c.draft && !c.draftLossConfirmed {
            expected = .draft
        }
        let block = UpdateSchedule.installBlock(c)
        check(block == expected, "install block \(bits)")
        check(UpdateSchedule.installAllowed(c) == (expected == nil), "install allowed \(bits)")
        let offered = !busy && !c.memoryWork && !c.meetingReview && !c.recovered && c.draft
        check(UpdateSchedule.offersInstallAnyway(c) == offered, "install anyway offered \(bits)")
        // A confirmed loss of the draft changes nothing unless the draft was the only thing in the way.
        var plain = c
        plain.draftLossConfirmed = false
        let before = UpdateSchedule.installBlock(plain)
        if before != .draft { check(block == before, "confirmation clears only the draft \(bits)") }
        if busy || c.memoryWork || c.meetingReview || c.recovered { check(!UpdateSchedule.installAllowed(c), "never overridden \(bits)") }
        // Memory work holds the install whatever else is confirmed, and never stops a check (below).
        if c.memoryWork && !busy { check(block == .memoryWork, "memory work holds the install whatever is confirmed \(bits)") }
        // Unsaved work and the confirmation never stop a check.
        check(UpdateSchedule.manualAllowed(c) == !busy, "check unaffected \(bits)")
    }
    for block in UpdateInstallBlock.allCases {
        let text = block.message
        check(!text.isEmpty && !text.contains("?") && !text.contains("\""), "install block: fixed text \(block)")
        check(!text.contains("\u{2013}") && !text.contains("\u{2014}"), "install block: no dashes \(block)")
        check(block.overridable == (block == .draft), "install block: only the draft is overridable \(block)")
    }
    let review = UpdateInstallBlock.meetingReview.message
    check(review.contains("Clear captions") && review.contains("Closing it with Stop also stops this update")
          && !review.contains("will install after"), "install block: meeting review words are true")
    checkUpdateDraftConsent()
    let draft = UpdateInstallBlock.draft.message
    check(draft.contains("Undo") && draft.contains("Install anyway") && !draft.contains("save"),
          "install block: draft names controls that exist")
    check(draft.contains("By voice, say Proxa, clear the draft.") && draft.contains(DraftClear.phrase),
          "install block: the draft line names the spoken clear")
    check(UpdateInstallBlock.memoryWork.message == UpdateQuit.savingLine && !UpdateInstallBlock.memoryWork.overridable,
          "install block: memory work has its own fixed line and is never overridden")
    check(UpdateQuit.savingLine.hasPrefix("Proxa is finishing a save."), "install block: memory work line")
    checkUpdateQuit()
    checkUpdateQuitGate()
}

private func checkUpdateVersions() {
    let v110 = UpdateVersion("1.10.0")!
    let v19 = UpdateVersion("1.9.0")!
    check(v19 < v110, "1.10 is newer than 1.9")
    check(!(v110 < v19), "numeric order, not text order")
    check(UpdateVersion("1.10") == nil, "two parts is not a version")
    check(UpdateVersion("1.2.3.4") == nil, "four parts is not a version")
    for bad in ["01.2.3", "1.02.3", "1.2.03", "-1.2.3", "1.2.3 ", " 1.2.3", "1..3", "1.2.x", "١.٢.٣", "1.2.3-", "1.2.3+", "1.2.3+abc", "1.2.3-be$ta", "9999999999.0.0", "V1.2.3", ""] {
        check(UpdateVersion(bad, allowPrefix: true) == nil, "reject version \(bad)")
    }
    check(UpdateVersion("v1.2.3") == nil, "prefix only where allowed")
    check(UpdateVersion("v1.2.3", allowPrefix: true)?.core == "1.2.3", "tag prefix")
    let beta = UpdateVersion("2.0.0-beta.2")!
    let beta11 = UpdateVersion("2.0.0-beta.11")!
    let final = UpdateVersion("2.0.0")!
    check(beta < beta11, "numeric prerelease identifiers")
    check(beta11 < final, "release outranks prerelease")
    check(UpdateVersion("2.0.0-alpha")! < beta, "alpha before beta")
    check(UpdateVersion("2.0.0-1")! < UpdateVersion("2.0.0-a")!, "numeric before text")
    check(UpdateVersion("2.0.0-a")! < UpdateVersion("2.0.0-a.1")!, "shorter prerelease first")
    let b40 = UpdateVersion("1.1.0+40")!
    let b41 = UpdateVersion("1.1.0+41")!
    check(b40 < b41, "same version, higher build")
    check(!(b41 < b40), "lower build is not newer")
    check(b41.core == "1.1.0", "asset name drops the build")
    check(signed.parsed == b40, "running version with build")
    var junk = signed
    junk.build = "40a"
    check(junk.parsed == nil, "build must be digits")
    let same = offered(parse(release("v1.1.0", assets: [asset("Proxa-1.1.0.dmg")])))!
    check(!UpdateRelease.newer(same, than: signed), "same version is not newer")
    let built = offered(parse(release("v1.1.0+41", assets: [asset("Proxa-1.1.0.dmg")])))!
    check(UpdateRelease.newer(built, than: signed), "same version with a higher build is newer")
    let lower = offered(parse(release("v1.1.0+39", assets: [asset("Proxa-1.1.0.dmg")])))!
    check(!UpdateRelease.newer(lower, than: signed), "lower build is not newer")
    let older = offered(parse(release("v1.0.9", assets: [asset("Proxa-1.0.9.dmg")])))!
    check(!UpdateRelease.newer(older, than: signed), "downgrade is not offered")
    let newer = offered(parse(release("v1.10.0", assets: [asset("Proxa-1.10.0.dmg")])))!
    check(UpdateRelease.newer(newer, than: signed), "1.10.0 is newer than 1.1.0")
    let preOld = offered(parse(release("v1.1.0-rc.1", assets: [asset("Proxa-1.1.0-rc.1.dmg")]), beta: true))!
    check(!UpdateRelease.newer(preOld, than: signed), "prerelease of the running version is older")
    var runningBeta = signed
    runningBeta.version = "0.121.0-beta.1"
    check(runningBeta.parsed?.prerelease == ["beta", "1"], "running beta keeps its prerelease")
    let release121 = offered(parse(release("v0.121.0", assets: [asset("Proxa-0.121.0.dmg")])))!
    check(UpdateRelease.newer(release121, than: runningBeta), "0.121.0-beta.1 is older than 0.121.0")
    let beta2 = offered(parse(release("v0.121.0-beta.2", assets: [asset("Proxa-0.121.0-beta.2.dmg")]), beta: true))!
    check(UpdateRelease.newer(beta2, than: runningBeta), "beta.2 is newer than beta.1")
    let beta1 = offered(parse(release("v0.121.0-beta.1", assets: [asset("Proxa-0.121.0-beta.1.dmg")]), beta: true))!
    check(!UpdateRelease.newer(beta1, than: runningBeta), "the same beta is not newer")
    runningBeta.version = "0.121.0-beta.1+5"
    check(runningBeta.parsed == nil, "a build inside the short version is refused")
}

private func checkUpdateParsing() {
    let good = release("v1.2.0", assets: [asset("Proxa-1.2.0.dmg", size: 5000), asset("notes.txt")])
    let offer = offered(parse(good))
    check(offer?.version.core == "1.2.0", "picks the release")
    check(offer?.size == 5000, "declared size")
    check(offer?.assetName == "Proxa-1.2.0.dmg", "exact asset")
    check(offer?.url.host == "github.com", "asset host")
    check(offer?.notes == "Notes", "plain notes")
    let pre = release("v1.3.0-beta.1", assets: [asset("Proxa-1.3.0-beta.1.dmg")], pre: true)
    check(parse(pre) == .none, "prerelease ignored without beta")
    check(offered(parse(pre, beta: true))?.version.core == "1.3.0-beta.1", "prerelease with beta")
    let sneaky = release("v1.3.0-beta.1", assets: [asset("Proxa-1.3.0-beta.1.dmg")], pre: false)
    check(parse(sneaky) == .none, "prerelease tag without the flag is still a prerelease")
    let draft = release("v9.0.0", assets: [asset("Proxa-9.0.0.dmg")], draft: true)
    check(parse(draft) == .none, "draft ignored")
    check(parse(draft, beta: true) == .none, "draft ignored even with beta")
    let list = "[" + [draft, pre, good].joined(separator: ",") + "]"
    check(offered(parse(list))?.version.core == "1.2.0", "list without beta")
    check(offered(parse(list, beta: true))?.version.core == "1.3.0-beta.1", "list with beta")
    check(parse("[]") == .none, "no releases")
    let long = String(repeating: "a", count: 9000)
    let noted = offered(parse(release("v1.2.0", assets: [asset("Proxa-1.2.0.dmg")], body: long)))
    check(noted!.notes.count <= UpdateSource.notesLimit + 2, "notes capped")
    let bidi = UpdateRelease.plainNotes("Fix\u{202E}gnp.exe\u{200B} and\u{0007} [link](https://evil.example)")
    check(!bidi.unicodeScalars.contains("\u{202E}") && !bidi.unicodeScalars.contains("\u{200B}"), "format characters removed")
    check(!bidi.unicodeScalars.contains("\u{0007}"), "control characters removed")
    check(bidi.contains("[link](https://evil.example)"), "links stay as plain text")
    check(UpdateRelease.plainNotes("a\n\n\n\n\nb") == "a\n\nb", "blank runs collapse")
}

private func checkUpdateHostileJSON() {
    let name = "Proxa-1.2.0.dmg"
    let cases: [(String, UpdateFailure)] = [
        (release("v1.2.0", assets: [asset(name, url: "http://github.com/lokidum/PROXA.AI/releases/download/v1.2.0/" + name)]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: "https://evil.example/lokidum/PROXA.AI/releases/download/v1.2.0/" + name)]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: "https://github.com.evil.example/lokidum/PROXA.AI/releases/download/v1/" + name)]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: "https://objects.githubusercontent.com/x/" + name)]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: "https://github.com/someone/PROXA.AI/releases/download/v1.2.0/" + name)]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: "https://github.com/lokidum/PROXA.AI/releases/download/v1.2.0/other.dmg")]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: base + "v1.2.0/" + name + "?x=1")]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: base + "../../x/" + name)]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: base + "v1%2F..%2F/" + name)]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: "https://user:pw@github.com/lokidum/PROXA.AI/releases/download/v1.2.0/" + name)]), .badHost),
        (release("v1.2.0", assets: [asset(name, url: "https://github.com:8443/lokidum/PROXA.AI/releases/download/v1.2.0/" + name)]), .badHost),
        (release("v1.2.0", assets: [asset(name), asset(name)]), .twoAssets),
        (release("v1.2.0", assets: []), .noAsset),
        (release("v1.2.0", assets: [asset("proxa-1.2.0.dmg")]), .noAsset),
        (release("v1.2.0", assets: [asset("../Proxa-1.2.0.dmg")]), .noAsset),
        (release("v1.2.0", assets: [asset("Proxa-1.2.0.dmg.app")]), .noAsset),
        (release("v1.2.0", assets: [asset("Proxa-1.2.0.dmg ")]), .noAsset),
        (release("v1.2.0", assets: [asset("Proxa-1.2.0.pkg")]), .noAsset),
        (release("v1.2.0", assets: [asset(name)], signed: false), .noManifest),
        (release("v1.2.0", assets: [asset(name), asset("Proxa-1.2.0.manifest.json")], signed: false), .noManifest),
        (release("v1.2.0", assets: [asset(name), asset("Proxa-1.2.0.manifest.json")]), .twoAssets),
        (release("v1.2.0", assets: [asset(name, size: 400 * 1024 * 1024)]), .tooLarge),
        (release("v1.2.0", assets: [asset(name, size: 0)]), .tooLarge),
        (release("v1.2.0", assets: [asset(name, size: -5)]), .tooLarge),
        (release("v1.2", assets: [asset("Proxa-1.2.dmg")]), .badVersion),
        (release("latest", assets: [asset(name)]), .badVersion),
        ("{\"tag_name\":12}", .response),
        ("{\"tag_name\":\"v1.2.0\",\"assets\":[{\"name\":\"\(name)\",\"size\":\"big\",\"browser_download_url\":\"x\"}]}", .response),
        ("{\"tag_name\":\"v1.2.0\",\"assets\":[{\"name\":\"\(name)\",\"size\":1e30,\"browser_download_url\":\"x\"}]}", .response),
        ("not json", .response),
        ("", .response),
        ("null", .response)
    ]
    for (json, reason) in cases {
        check(parse(json) == .refused(reason), "hostile release refused: \(reason)")
    }
    let offSig = asset("Proxa-1.2.0.manifest.json.sig", url: "https://evil.example/x/Proxa-1.2.0.manifest.json.sig")
    let offList = [asset(name), asset("Proxa-1.2.0.manifest.json"), offSig]
    check(parse(release("v1.2.0", assets: offList, signed: false)) == .refused(.badHost), "signature asset off GitHub")
    let many = (0..<70).map { asset("x\($0).dmg") }
    check(parse(release("v1.2.0", assets: many + [asset(name)])) == .refused(.response), "too many assets")
    let huge = Data(repeating: 32, count: UpdateSource.jsonLimit + 1)
    check(UpdateRelease.parse(huge, beta: false) == .refused(.response), "answer over the size cap")
    let deep = String(repeating: "[", count: 5000) + String(repeating: "]", count: 5000)
    check(parse(deep) == .refused(.response), "deep nesting")
    check(!UpdateHosts.downloadAllowed(URL(string: "https://evil.example/x")), "redirect off the list")
    check(!UpdateHosts.downloadAllowed(URL(string: "http://objects.githubusercontent.com/x")), "redirect to http")
    check(UpdateHosts.downloadAllowed(URL(string: "https://objects.githubusercontent.com/x?sig=1")), "storage redirect")
    check(UpdateHosts.downloadAllowed(URL(string: "https://release-assets.githubusercontent.com/x?sig=1")), "release asset storage redirect")
    check(!UpdateHosts.downloadAllowed(URL(string: "https://assets.githubusercontent.com.evil.example/x")), "look-alike storage host")
    check(UpdateHosts.downloadAllowed(URL(string: "https://GitHub.com/x")), "host case")
    check(UpdateHosts.apiAllowed(UpdateSource.latest), "fixed request")
    check(!UpdateHosts.apiAllowed(URL(string: "https://api.github.com/x?y=1")), "no query on the request")
    check(!UpdateHosts.apiAllowed(URL(string: "https://github.com/x")), "api host only")
    check(!UpdateHosts.apiAllowed(nil), "missing url")
}

private func checkUpdateFuzz() {
    var seed: UInt64 = 0x5EED
    func next() -> UInt64 {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return seed >> 33
    }
    let good = Array(release("v1.2.0", assets: [asset("Proxa-1.2.0.dmg")]).utf8)
    var survived = 0
    for _ in 0..<1500 {
        var bytes = good
        let edits = Int(next() % 6) + 1
        for _ in 0..<edits {
            let at = Int(next() % UInt64(bytes.count))
            let kind = next() % 3
            if kind == 0 { bytes[at] = UInt8(next() % 256) }
            else if kind == 1 { bytes.remove(at: at) }
            else { bytes.insert(UInt8(next() % 256), at: at) }
        }
        let outcome = UpdateRelease.parse(Data(bytes), beta: next() % 2 == 0)
        if let offer = offered(outcome) {
            check(UpdateHosts.downloadAllowed(offer.url), "fuzzed offer still on an allowed host")
            check(offer.assetName == "Proxa-\(offer.version.core).dmg", "fuzzed offer keeps the exact name")
            check(offer.size > 0 && offer.size <= UpdateSource.assetLimit, "fuzzed offer size")
        }
        survived += 1
    }
    for _ in 0..<300 {
        let count = Int(next() % 400)
        var bytes: [UInt8] = []
        for _ in 0..<count { bytes.append(UInt8(next() % 256)) }
        _ = UpdateRelease.parse(Data(bytes), beta: true)
        survived += 1
    }
    check(survived == 1800, "fuzz ran without a crash")
}

private func checkUpdateVerdict() {
    let offer = offered(parse(release("v1.2.0", assets: [asset("Proxa-1.2.0.dmg", size: 5000)])))!
    let good = UpdateFacts.genuine(for: offer, running: signed)
    check(UpdateVerdict.refusal(good, offer: offer, running: signed) == nil, "genuine update accepted")
    var flips: [(UpdateFacts, UpdateRefusal)] = []
    var f = good
    f.declared = 4000; f.downloaded = 4000; flips.append((f, .declaredMismatch))
    f = good; f.downloaded = 5001; flips.append((f, .sizeOverDeclared))
    f = good; f.downloaded = 4999; flips.append((f, .sizeUnderDeclared))
    f = good; f.hashMatches = false; flips.append((f, .hashMismatch))
    f = good; f.imageSigned = false; flips.append((f, .imageSignature))
    f = good; f.bundleID = "co.nunik.proxa.evil"; flips.append((f, .wrongIdentifier))
    f = good; f.bundleID = nil; flips.append((f, .wrongIdentifier))
    f = good; f.signingID = "other"; flips.append((f, .wrongSigningIdentifier))
    f = good; f.version = "1.3.0"; flips.append((f, .versionMismatch))
    f = good; f.version = nil; flips.append((f, .versionMismatch))
    f = good; f.build = "abc"; flips.append((f, .notNewer))
    f = good; f.manifestBuild = "998"; flips.append((f, .buildMismatch))
    f = good; f.manifestBuild = nil; flips.append((f, .buildMismatch))
    f = good; f.signatureValid = false; flips.append((f, .badSignature))
    f = good; f.teamID = "ZZZZZ99999"; flips.append((f, .wrongTeam))
    f = good; f.teamID = nil; flips.append((f, .wrongTeam))
    f = good; f.notarised = false; flips.append((f, .notNotarised))
    f = good; f.stapled = false; flips.append((f, .noTicket))
    f = good; f.gatekeeper = false; flips.append((f, .gatekeeper))
    f = good; f.hardenedRuntime = false; flips.append((f, .noHardenedRuntime))
    for (facts, expected) in flips {
        check(UpdateVerdict.refusal(facts, offer: offer, running: signed) == expected, "one fact flipped refuses: \(expected)")
    }
    var big = offer
    big.size = UpdateSource.assetLimit + 1
    var bf = UpdateFacts.genuine(for: big, running: signed)
    check(UpdateVerdict.refusal(bf, offer: big, running: signed) == .sizeOverCap, "over the hard cap")
    bf.downloaded = 0; bf.declared = 0; big.size = 0
    check(UpdateVerdict.refusal(bf, offer: big, running: signed) == .sizeOverCap, "empty download")
    let same = offered(parse(release("v1.1.0", assets: [asset("Proxa-1.1.0.dmg", size: 5000)])))!
    var sf = UpdateFacts.genuine(for: same, running: signed)
    sf.build = "40"
    check(UpdateVerdict.refusal(sf, offer: same, running: signed) == .notNewer, "same version, same build")
    sf.build = "39"
    check(UpdateVerdict.refusal(sf, offer: same, running: signed) == .notNewer, "same version, lower build")
    sf.build = "41"; sf.manifestBuild = "41"
    check(UpdateVerdict.refusal(sf, offer: same, running: signed) == nil, "same version, higher build")
    let old = offered(parse(release("v1.0.9", assets: [asset("Proxa-1.0.9.dmg", size: 5000)])))!
    let of = UpdateFacts.genuine(for: old, running: signed)
    check(UpdateVerdict.refusal(of, offer: old, running: signed) == .notNewer, "downgrade refused")
    var adhoc = signed
    adhoc.adHoc = true
    check(!adhoc.supported, "ad hoc build unsupported")
    check(UpdateVerdict.refusal(good, offer: offer, running: adhoc) == .unsupportedBuild, "ad hoc never installs")
    var noTeam = signed
    noTeam.teamID = nil
    check(UpdateVerdict.refusal(good, offer: offer, running: noTeam) == .unsupportedBuild, "no team never installs")
    var oddTeam = signed
    oddTeam.teamID = "abc\" or true"
    check(!oddTeam.supported, "malformed team unsupported")
}

private func checkUpdateRequirement() {
    let text = UpdateRequirement.text(team: "ABCDE12345", identifier: "co.nunik.proxa.local")
    check(text?.hasPrefix("anchor apple generic and identifier \"co.nunik.proxa.local\"") == true, "requirement anchor and identifier")
    check(text?.hasSuffix("certificate leaf[subject.OU] = \"ABCDE12345\"") == true, "requirement team")
    for team in ["ABCDE1234", "ABCDE123456", "abcde12345", "ABCDE\"1234", "ABCDE 1234", "ABCDÉ12345"] {
        check(UpdateRequirement.text(team: team, identifier: "co.nunik.proxa.local") == nil, "refuse team \(team)")
    }
    check(UpdateRequirement.text(team: "ABCDE12345", identifier: "x\" or anchor apple") == nil, "refuse identifier injection")
    let image = UpdateRequirement.imageText(team: "ABCDE12345") ?? ""
    check(image.contains("certificate leaf[field.1.2.840.113635.100.6.1.13] exists"), "image requirement needs a Developer ID leaf")
    check(image.contains("certificate 1[field.1.2.840.113635.100.6.2.6] exists"), "image requirement needs the Developer ID intermediate")
    check(image.hasSuffix("certificate leaf[subject.OU] = \"ABCDE12345\""), "image requirement team")
    check(UpdateRequirement.imageText(team: "bad") == nil, "image requirement refuses a bad team")
}

private func checkUpdateMachine() {
    let offer = offered(parse(release("v1.2.0", assets: [asset("Proxa-1.2.0.dmg")])))!
    let m = UpdateMachine.self
    check(m.next(.idle, .check, supported: true) == .checking, "check")
    check(m.next(.checking, .found(offer), supported: true) == .available(offer), "found")
    check(m.next(.checking, .none, supported: true) == .upToDate, "up to date")
    check(m.next(.checking, .found(offer), supported: false) == .unsupportedBuild(offer.version), "unsupported sees the version")
    check(m.next(.checking, .none, supported: false) == .unsupportedBuild(nil), "unsupported, nothing new")
    check(m.next(.available(offer), .install, supported: true) == .downloading(0), "install click downloads")
    check(m.next(.available(offer), .install, supported: false) == .unsupportedBuild(offer.version), "unsupported cannot install")
    check(m.next(.idle, .install, supported: true) == nil, "no install without an offer")
    check(m.next(.upToDate, .install, supported: true) == nil, "no install when up to date")
    check(m.next(.checking, .install, supported: true) == nil, "no install while checking")
    check(m.next(.downloading(0.2), .progress(0.6), supported: true) == .downloading(0.6), "progress")
    check(m.next(.downloading(0.2), .progress(7), supported: true) == .downloading(1), "progress capped")
    check(m.next(.downloading(0.2), .progress(.nan), supported: true) == nil, "progress not a number")
    check(m.next(.downloading(1), .downloaded, supported: true) == .verifying, "verify")
    check(m.next(.verifying, .verified, supported: true) == .readyToInstall, "ready")
    check(m.next(.readyToInstall, .swap, supported: true) == .installing, "installing")
    check(m.next(.downloading(0.5), .swap, supported: true) == nil, "no swap before verification")
    check(m.next(.verifying, .swap, supported: true) == nil, "no swap while verifying")
    check(m.next(.downloading(0.5), .verified, supported: true) == nil, "no verified before download")
    for state in [UpdateState.checking, .downloading(0.3), .verifying, .readyToInstall] {
        check(m.next(state, .cancel, supported: true) == .idle, "Stop cancels")
        check(m.next(state, .fail(.network), supported: true) == .failed(.network), "failure")
        check(m.next(state, .check, supported: true) == nil, "no second check while busy")
    }
    check(m.next(.installing, .cancel, supported: true) == nil, "swap not interruptible")
    check(m.next(.installing, .back, supported: true) == .readyToInstall, "undone swap waits again")
    check(m.next(.readyToInstall, .back, supported: true) == nil, "nothing to undo before the swap")
    check(m.next(.installing, .fail(.network), supported: true) == .failed(.install), "install failure")
    check(m.next(.installing, .fail(.damaged), supported: true) == .failed(.damaged), "not put back stays distinct")
    check(m.next(.available(offer), .skip, supported: true) == .idle, "skip")
    check(m.next(.available(offer), .later, supported: true) == .idle, "later")
    check(m.next(.failed(.network), .check, supported: true) == .checking, "retry")
    check(m.next(.idle, .found(offer), supported: true) == nil, "stray result ignored")
    check(UpdateMachine.offerable(offer, skipped: "1.2.0", automatic: true) == false, "skipped version not offered automatically")
    check(UpdateMachine.offerable(offer, skipped: "1.2.0", automatic: false), "manual check still shows it")
    check(UpdateMachine.offerable(offer, skipped: "1.1.0", automatic: true), "other skipped version")
}

private func checkUpdateSchedule() {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    var c = UpdateSchedule.Context(automatic: true, lastCheck: nil, now: now)
    check(UpdateSchedule.automaticAllowed(c), "first check")
    c.lastCheck = now.addingTimeInterval(-3600)
    check(!UpdateSchedule.automaticAllowed(c), "at most once a day")
    c.lastCheck = now.addingTimeInterval(-86_400)
    check(UpdateSchedule.automaticAllowed(c), "after a day")
    c.lastCheck = now.addingTimeInterval(3600)
    check(!UpdateSchedule.automaticAllowed(c), "clock slightly back")
    c.lastCheck = now.addingTimeInterval(200_000)
    check(UpdateSchedule.automaticAllowed(c), "clock far back")
    c.lastCheck = nil
    c.automatic = false
    check(!UpdateSchedule.automaticAllowed(c), "setting off")
    c.automatic = true
    c.meeting = true
    check(!UpdateSchedule.automaticAllowed(c) && !UpdateSchedule.manualAllowed(c), "never during a meeting")
    c.meeting = false
    c.capture = true
    check(!UpdateSchedule.automaticAllowed(c) && !UpdateSchedule.manualAllowed(c), "never during a capture")
    c.capture = false
    c.agent = true
    check(!UpdateSchedule.automaticAllowed(c) && !UpdateSchedule.manualAllowed(c), "never during the agent loop")
    c.agent = false
    c.export = true
    check(!UpdateSchedule.installAllowed(c) && !UpdateSchedule.manualAllowed(c), "never during a video export")
    c.export = false
    check(UpdateSchedule.installAllowed(c), "install allowed when nothing runs")
    c.expensive = true
    check(!UpdateSchedule.automaticAllowed(c), "not on a metered connection")
    check(UpdateSchedule.manualAllowed(c), "manual allowed on a metered connection")
    c.expensive = false
    c.constrained = true
    check(!UpdateSchedule.automaticAllowed(c), "not in low data mode")
    c.constrained = nil
    c.expensive = nil
    check(UpdateSchedule.automaticAllowed(c), "unknown connection allowed")
}

private func checkUpdateLocation() {
    check(UpdateLocation.replaceable(path: "/Applications/Proxa.app", parentWritable: true, bundleWritable: true), "applications")
    check(!UpdateLocation.replaceable(path: "/Applications/Proxa.app", parentWritable: false, bundleWritable: true), "read-only folder")
    check(!UpdateLocation.replaceable(path: "/Applications/Proxa.app", parentWritable: true, bundleWritable: false), "read-only bundle")
    let moved = "/private/var/folders/x/AppTranslocation/ABC/d/Proxa.app"
    check(!UpdateLocation.replaceable(path: moved, parentWritable: true, bundleWritable: true), "translocated")
    check(!UpdateLocation.replaceable(path: "/Volumes/Proxa/Proxa.app", parentWritable: true, bundleWritable: true), "disk image")
    check(!UpdateLocation.replaceable(path: "/usr/local/bin/proxa", parentWritable: true, bundleWritable: true), "not a bundle")
}

private func checkUpdateMessages() {
    for failure in UpdateFailure.allCases {
        let text = failure.message
        check(!text.isEmpty && !text.contains("http") && !text.contains("?"), "fixed failure text: \(failure)")
        check(!text.contains("\u{2013}") && !text.contains("\u{2014}"), "no dashes: \(failure)")
    }
    check(UpdateSource.latest.query == nil && UpdateSource.list.query == nil, "check request has no query")
    check(UpdateSource.downloadPage.host == "github.com", "fixed download page")
}

private let sigRaw = Data(repeating: 1, count: 64)
private let sigAsset = Data((sigRaw.base64EncodedString() + "\n").utf8)
private let future = "2099-01-01T00:00:00Z"
private let digest = String(repeating: "ab", count: 32)

private func manifestJSON(version: String = "1.2.0", build: String = "41", channel: String = "stable",
                          sha: String = digest, size: Int = 5000, minimum: String = "14.0",
                          expires: String = future, format: Int = 1, product: String? = nil) -> Data {
    let a = "\"format\":\(format),\"version\":\"\(version)\",\"build\":\"\(build)\",\"channel\":\"\(channel)\""
    let b = "\"sha256\":\"\(sha)\",\"size\":\(size),\"minimumMacOS\":\"\(minimum)\",\"expires\":\"\(expires)\""
    let c = product.map { ",\"product\":\"" + $0 + "\"" } ?? ""
    return Data(("{" + a + "," + b + c + "}").utf8)
}

/// Stands in for the pinned key: accepts exactly this signature over exactly the domain-prefixed bytes.
/// Real Ed25519 with a wrong key and an altered byte is in tools/UpdaterCheck.swift.
private func accept(_ data: Data, offer: UpdateOffer, running: UpdateRunning = signed, beta: Bool = false,
                    now: Date = Date(timeIntervalSince1970: 2_000_000_000), system: [Int] = [15, 0, 0],
                    signature: Data = sigAsset, signedFor: Data? = nil) -> UpdateManifest.Outcome {
    let rules = UpdateManifest.Check(running: running, offer: offer, beta: beta, now: now, system: system)
    let expected = UpdateManifest.message(signedFor ?? data)
    return UpdateManifest.accept(data, signature: signature, verify: { m, s in
        m == expected && s == sigRaw
    }, rules)
}

private func refused(_ outcome: UpdateManifest.Outcome) -> UpdateRefusal? {
    if case .refused(let r) = outcome { return r }
    return nil
}

private func checkUpdateManifest() {
    let offer = offered(parse(release("v1.2.0", assets: [asset("Proxa-1.2.0.dmg", size: 5000)])))!
    check(offer.manifestURL.lastPathComponent == "Proxa-1.2.0.manifest.json", "manifest asset found")
    check(offer.signatureURL.lastPathComponent == "Proxa-1.2.0.manifest.json.sig", "signature asset found")
    let good = manifestJSON()
    guard case .accepted(let m) = accept(good, offer: offer) else { check(false, "genuine manifest accepted"); return }
    check(m.build == "41" && m.size == 5000 && m.channel == .stable, "manifest fields")
    check(m.matches(sha256: digest, size: 5000), "download matches the manifest")
    check(!m.matches(sha256: String(repeating: "cd", count: 32), size: 5000), "wrong hash refused")
    check(!m.matches(sha256: digest, size: 4999), "wrong size refused")
    var altered = good
    altered[10] ^= 1
    check(refused(accept(altered, offer: offer, signedFor: good)) == .manifestSignature, "verify sees the exact bytes")
    check(refused(accept(good, offer: offer, signature: Data("short".utf8))) == .manifestSignature, "malformed signature")
    check(refused(accept(good, offer: offer, signature: Data(repeating: 65, count: 300))) == .manifestTooLarge, "oversize signature")
    let big = Data(repeating: 32, count: UpdateManifest.byteLimit + 1)
    check(refused(accept(big, offer: offer)) == .manifestTooLarge, "oversize manifest")
    let after = Date(timeIntervalSince1970: 4_200_000_000)
    check(refused(accept(good, offer: offer, now: after)) == .expired, "expired manifest")
    check(refused(accept(manifestJSON(expires: "2001-01-01T00:00:00Z"), offer: offer)) == .expired, "long expired manifest")
    let betaOffer = offered(parse(release("v1.2.0-beta.1", assets: [asset("Proxa-1.2.0-beta.1.dmg", size: 5000)]), beta: true))!
    let betaManifest = manifestJSON(version: "1.2.0-beta.1", channel: "beta")
    check(refused(accept(betaManifest, offer: betaOffer)) == .wrongChannel, "beta manifest refused on a stable build")
    if case .accepted = accept(betaManifest, offer: betaOffer, beta: true) { check(true, "beta after opting in") } else { check(false, "beta after opting in") }
    var sealedBeta = signed
    sealedBeta.channel = .beta
    if case .accepted = accept(betaManifest, offer: betaOffer, running: sealedBeta) { check(true, "beta on a beta build") } else { check(false, "beta on a beta build") }
    check(refused(accept(manifestJSON(channel: "beta"), offer: offer, beta: true)) == .manifestUnreadable, "stable version cannot claim beta")
    check(refused(accept(manifestJSON(version: "1.2.0-beta.1"), offer: betaOffer, beta: true)) == .manifestUnreadable, "beta version cannot claim stable")
    check(refused(accept(manifestJSON(version: "1.0.0", build: "30"), offer: offer)) == .manifestVersion, "replay of an older manifest")
    check(refused(accept(manifestJSON(version: "1.3.0"), offer: offer)) == .manifestVersion, "manifest for another version than the tag")
    let tagged = offered(parse(release("v1.1.0+41", assets: [asset("Proxa-1.1.0.dmg", size: 5000)])))!
    check(refused(accept(manifestJSON(version: "1.1.0", build: "42"), offer: tagged)) == .manifestVersion, "build other than the tag's")
    let untagged = offered(parse(release("v1.1.0", assets: [asset("Proxa-1.1.0.dmg", size: 5000)])))!
    check(refused(accept(manifestJSON(version: "1.1.0", build: "40"), offer: untagged)) == .notNewer, "same build is not newer")
    check(refused(accept(manifestJSON(version: "1.1.0", build: "39"), offer: untagged)) == .notNewer, "lower build is not newer")
    check(refused(accept(manifestJSON(size: 4000), offer: offer)) == .declaredMismatch, "size other than the release's")
    check(refused(accept(manifestJSON(size: 400 * 1024 * 1024), offer: offer)) == .manifestUnreadable, "size over the cap")
    check(refused(accept(good, offer: offer, system: [13, 6, 1])) == .systemTooOld, "needs a newer macOS")
    if case .accepted = accept(good, offer: offer, system: [14, 0, 0]) { check(true, "minimum macOS itself") } else { check(false, "minimum macOS itself") }
    var noKey = signed
    noKey.key = nil
    check(refused(accept(good, offer: offer, running: noKey)) == .unsupportedBuild, "no pinned key, no install")
    let broken: [Data] = [manifestJSON(format: 2), manifestJSON(sha: "AB" + String(repeating: "ab", count: 31)),
                          manifestJSON(sha: "ab"), manifestJSON(build: "04"), manifestJSON(build: "x"),
                          manifestJSON(version: "1.2.0+41"), manifestJSON(channel: "nightly"), manifestJSON(minimum: "14.x"),
                          manifestJSON(expires: "2099-01-01"), manifestJSON(size: 0), Data("[]".utf8), Data("{".utf8)]
    for data in broken {
        check(refused(accept(data, offer: offer)) == .manifestUnreadable, "malformed manifest refused")
    }
    let mine = manifestJSON(product: "co.nunik.proxa.local")
    if case .accepted(let p) = accept(mine, offer: offer) { check(p.product == "co.nunik.proxa.local", "product kept") } else { check(false, "own product accepted") }
    check(refused(accept(manifestJSON(product: "co.nunik.other"), offer: offer)) == .wrongProduct, "another product refused")
    check(refused(accept(manifestJSON(product: "bad id"), offer: offer)) == .manifestUnreadable, "malformed product refused")
    check(UpdateKey.parse(Data(repeating: 3, count: 32).base64EncodedString()) != nil, "key format")
    check(UpdateKey.parse(Data(repeating: 3, count: 31).base64EncodedString()) == nil, "short key")
    check(UpdateKey.parse(nil) == nil && UpdateKey.parse("") == nil, "missing key")
    check(UpdateChannel.sealed(nil) == .stable && UpdateChannel.sealed("beta") == .beta && UpdateChannel.sealed("x") == .stable, "sealed channel")
}

private func checkUpdateSupport() {
    check(signed.supported, "Developer ID build with key, team and valid self signature")
    let offer = offered(parse(release("v1.2.0", assets: [asset("Proxa-1.2.0.dmg", size: 5000)])))!
    let good = UpdateFacts.genuine(for: offer, running: signed)
    check(UpdateVerdict.keepable(good, running: signed), "a genuine copy is keepable at launch")
    var copy = good
    copy.signatureValid = false
    check(!UpdateVerdict.keepable(copy, running: signed), "an invalid signature is not keepable")
    copy = good
    copy.teamID = "ZZZZZ99999"
    check(!UpdateVerdict.keepable(copy, running: signed), "another team is not keepable")
    copy = good
    copy.stapled = false
    check(!UpdateVerdict.keepable(copy, running: signed), "no ticket is not keepable")
    copy = good
    copy.bundleID = "co.nunik.other"
    check(!UpdateVerdict.keepable(copy, running: signed), "another identifier is not keepable")
    copy = good
    copy.version = "x"
    check(!UpdateVerdict.keepable(copy, running: signed), "an unreadable version is not keepable")
    var adHoc = signed
    adHoc.adHoc = true
    check(!UpdateVerdict.keepable(good, running: adHoc), "an ad hoc build keeps nothing it cannot verify")
    var r = signed
    r.key = nil
    check(!r.supported, "no pinned key")
    r = signed
    r.selfValid = false
    check(!r.supported, "running signature not valid")
    r = signed
    r.expectedTeam = "ZZZZZ99999"
    check(!r.supported, "signed by a team other than the compiled one")
    r = signed
    r.expectedTeam = nil
    check(!r.supported, "no compiled team")
}

/// The updater's own quit and memory work: what a deferred quit is, and what the reply is once the bounded wait ends.
private func checkUpdateQuit() {
    for bits in 0..<4 {
        let draining = bits & 1 != 0
        let working = bits & 2 != 0
        check(UpdateQuit.deferred(draining: draining, memoryWorking: working) == (draining || working),
              "deferred quit \(bits)")
    }
    for bits in 0..<4 {
        let update = bits & 1 != 0
        let working = bits & 2 != 0
        let reply = UpdateQuit.reply(updateRelaunch: update, memoryWorking: working)
        let expected: UpdateQuit.Reply = update && working ? .putBack : .quit
        check(reply == expected, "quit reply \(bits)")
        // An ordinary quit is never held past its bounded wait, and an idle queue never stops an update.
        if !update { check(reply == .quit, "an ordinary quit always goes \(bits)") }
        if !working { check(reply == .quit, "idle memory work never stops a restart \(bits)") }
    }
    let lines = [UpdateQuit.putBackLine, UpdateQuit.savingLine]
    for line in lines { check(!line.contains("\u{2013}") && !line.contains("\u{2014}"), "update quit line: no dashes") }
    // The bounded wait is the ordinary quit's wait: the same decision, the same limit.
    check(TerminationHold.decide(working: true, waitedMilliseconds: TerminationHold.limitMilliseconds) == .giveUp,
          "the update quit uses the ordinary bounded wait")

    // Source pins: the app's quit, the updater and the install block read these decisions and nothing else.
    let session = (try? String(contentsOfFile: "apps/macos/VideoSession.swift", encoding: .utf8)) ?? ""
    check(session.contains("update.quitGate.enter(deferred: UpdateQuit.deferred(draining: !jobs.isEmpty, memoryWorking: MemoryWork.shared.working))"),
          "pin: the quit defers for memory work as well as exports")
    check(session.contains("await MemoryWork.shared.idle()")
          && session.contains("update.quitGate.finish(memoryWorking: MemoryWork.shared.working)"),
          "pin: the quit waits for memory work, then asks the pure decision")
    check(session.contains("update.quitAnswered(proceed)"), "pin: a put back reply reaches the updater")
    let controller = (try? String(contentsOfFile: "apps/macos/UpdateController.swift", encoding: .utf8)) ?? ""
    check(controller.contains("c.memoryWork = memoryWorking()"), "pin: the install context reads memory work")
    check(controller.contains("guard !quitGate.pending else { return }") && controller.contains("quitGate.arm()\n        NSApp.terminate(nil)"), "pin: a deferred quit is not mistaken for a cancelled one")
    check(!controller.contains("quitPending"), "pin: the old export-only deferral test is gone")
    let main = (try? String(contentsOfFile: "apps/macos/main.swift", encoding: .utf8)) ?? ""
    check(main.contains("UpdateController.shared.memoryWorking = { MemoryWork.shared.working }"), "pin: the app wires memory work to the updater")
    let work = (try? String(contentsOfFile: "apps/macos/MemoryWork.swift", encoding: .utf8)) ?? ""
    check(work.contains("@discardableResult func idle() async -> Bool"), "pin: the wait reports whether the queue is idle")
}

/// Call orderings of the quit gate: one wait, exactly one reply, and the updater's token consumed by the first call.
func checkUpdateQuitGate() {
    // Updater's quit, deferred, memory work outlasts the wait: the update is put back, one reply.
    var g = UpdateQuitGate()
    g.arm()
    check(g.enter(deferred: true) == .wait && g.pending, "gate: the updater's quit starts the one wait")
    g.disarm()
    check(g.finish(memoryWorking: true) == .putBack, "gate: the updater's quit is put back when work outlasts the wait")
    check(g.finish(memoryWorking: true) == nil && !g.pending, "gate: a second reply is never sent")
    // The same quit with the queue idle goes.
    g = UpdateQuitGate()
    g.arm()
    _ = g.enter(deferred: true)
    check(g.finish(memoryWorking: false) == .quit, "gate: idle quits")
    // A call while the reply is pending starts no second wait, and the person's quit then stands.
    g = UpdateQuitGate()
    g.arm()
    check(g.enter(deferred: true) == .wait, "gate: first call waits")
    check(g.enter(deferred: true) == .alreadyPending, "gate: second call starts nothing")
    check(g.enter(deferred: false) == .alreadyPending, "gate: a call after the work ended is still the pending one")
    check(g.finish(memoryWorking: true) == .quit, "gate: a person's quit joined the updater's, so it is never refused")
    check(g.finish(memoryWorking: true) == nil, "gate: exactly one reply")
    // The token is consumed by the first call, so a later call from the person is ordinary.
    g = UpdateQuitGate()
    g.arm()
    check(g.enter(deferred: false) == .terminateNow, "gate: nothing pending terminates now")
    check(g.enter(deferred: true) == .wait, "gate: a later call waits")
    check(g.finish(memoryWorking: true) == .quit, "gate: a later person's quit is never refused")
    // A person's quit with no token is ordinary.
    g = UpdateQuitGate()
    check(g.enter(deferred: true) == .wait && g.finish(memoryWorking: true) == .quit, "gate: no token, never refused")
    // An unconsumed token is dropped after the ask returns.
    g = UpdateQuitGate()
    g.arm()
    g.disarm()
    check(g.enter(deferred: true) == .wait && g.finish(memoryWorking: true) == .quit, "gate: a dropped token marks nothing")
    // Every ordering of up to five calls: never two replies, never a refusal without the token.
    for armed in [false, true] {
        for bits in 0..<32 {
            var gate = UpdateQuitGate()
            if armed { gate.arm() }
            var replies = 0
            var waits = 0
            var refused = false
            for step in 0..<5 {
                if bits >> step & 1 == 0 {
                    if gate.enter(deferred: true) == .wait { waits += 1 }
                } else if let reply = gate.finish(memoryWorking: true) {
                    replies += 1
                    if reply == .putBack { refused = true }
                }
            }
            check(replies <= waits && waits <= 5, "gate ordering \(armed) \(bits): one reply per wait")
            if !armed { check(!refused, "gate ordering \(armed) \(bits): never refused without the token") }
        }
    }
}
