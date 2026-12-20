import AppKit
import Carbon

/// Transient local results only. The executor owns the review card and must
/// pass the same approved proposal back through its live cancellation gate.
@MainActor final class AgentFiles {
    private struct Result: Sendable, Equatable {
        let path:String
        let device:dev_t
        let inode:ino_t
        let seconds:Int
        let nanos:Int
        var name:String { (path as NSString).lastPathComponent }
    }

    private var results = [Result]()
    private var expiry = ContinuousClock.now
    private var session = UUID()
    private var query:NSMetadataQuery?
    private var expiryTask:Task<Void,Never>?
    private var live:[Result] { ContinuousClock.now < expiry ? results : [] }
    var names:[String] { live.map(\.name) }

    func clear() {
        session = UUID()
        query?.stop()
        query = nil
        expiryTask?.cancel()
        expiryTask = nil
        results.removeAll()
        expiry = .now
    }

    func path(for name:String) -> String? {
        let matches = live.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        return matches.count == 1 ? matches[0].path : nil
    }

    private func selected(_ step:AgentStep) -> Result? {
        let available = live
        if step.op == .revealInFinder { return available.count == 1 ? available[0] : nil }
        guard step.op == .openFile, let path = step.text,
              let match = available.first(where:{ $0.path.utf8.elementsEqual(path.utf8) }),
              self.path(for:match.name) != nil else { return nil }
        return match
    }

    /// Pin this pair to the review card, including for a pathless Finder reveal.
    func reviewResult(_ step:AgentStep) -> (UUID,String)? {
        guard let file = selected(step) else { return nil }
        return (session,file.path)
    }

    func resolved(_ step:AgentStep) -> Bool { reviewResult(step) != nil }

    private nonisolated static func viewer(_ path:String) -> String? {
        switch (path as NSString).pathExtension.lowercased() {
        case "txt","md": return "TextEdit"
        case "pdf","png","jpg","jpeg","heic","tiff": return "Preview"
        default: return nil
        }
    }

    private nonisolated static func allowed(_ path:String,home:String) -> Bool {
        guard path.utf8.count <= 1024, path.utf8.starts(with:(home+"/").utf8),
              viewer(path) != nil, !path.contains("\\"), !path.contains(":"),
              path.rangeOfCharacter(from:.controlCharacters.union(.newlines)) == nil,
              !path.unicodeScalars.contains(where:{ $0.properties.isDefaultIgnorableCodePoint }) else { return false }
        let parts = path.dropFirst(home.count+1).split(separator:"/",omittingEmptySubsequences:false)
        guard parts.count >= 2, ["Documents","Desktop","Downloads","Pictures"].contains(parts[0]) else { return false }
        return parts.allSatisfy { !$0.isEmpty && $0.first != "." && !$0.hasSuffix(" ") } &&
            parts.dropLast().allSatisfy { !$0.contains(".") }
    }

    /// O_EVTONLY pins the identity without reading document contents.
    private nonisolated static func inspect(_ path:String) -> Result? {
        guard allowed(path,home:NSHomeDirectory()) else { return nil }
        var info = stat(), volume = statfs()
        guard lstat(path,&info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        let fd = open(path,O_EVTONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1, info.st_uid == getuid(), info.st_mode & 0o111 == 0,
              info.st_flags & UInt32(SF_DATALESS) == 0, fstatfs(fd,&volume) == 0,
              volume.f_flags & UInt32(MNT_LOCAL) != 0,
              let metadata = try? URL(fileURLWithPath:path).resourceValues(forKeys:[
                .isAliasFileKey,.isUbiquitousItemKey,.isHiddenKey]),
              metadata.isAliasFile == false, metadata.isUbiquitousItem != true, metadata.isHidden == false
        else { return nil }
        return Result(path:path,device:info.st_dev,inode:info.st_ino,
                      seconds:info.st_ctimespec.tv_sec,nanos:info.st_ctimespec.tv_nsec)
    }

    private func find(_ text:String,current:@MainActor () -> Bool) async -> Bool? {
        clear()
        guard (2...128).contains(text.utf8.count), !text.contains("/"), !text.contains("\\"),
              text.contains(where:{ $0.isLetter || $0.isNumber }) else { return nil }
        let id = session
        let search = NSMetadataQuery()
        let home = FileManager.default.homeDirectoryForCurrentUser
        search.searchScopes = ["Desktop","Documents","Downloads","Pictures"].map {
            home.appendingPathComponent($0,isDirectory:true)
        }
        search.predicate = NSPredicate(format:"%K CONTAINS[cd] %@",NSMetadataItemFSNameKey,text)
        guard current(), !Task.isCancelled, search.start() else { return nil }
        query = search
        defer { if query === search { search.stop(); query = nil } }
        let end = ContinuousClock.now.advanced(by:.seconds(4))
        while search.isGathering {
            guard session == id, current(), !Task.isCancelled, ContinuousClock.now < end else { return nil }
            do { try await Task.sleep(for:.milliseconds(35)) } catch { return nil }
        }
        guard session == id, current(), !Task.isCancelled, !search.isStopped else { return nil }
        search.disableUpdates()
        guard search.resultCount <= 64 else { return nil }
        // The query-level accessor may return nil for paths outside the
        // precomputed value list. Read each actual metadata item instead.
        let paths = (0..<search.resultCount).compactMap {
            (search.result(at:$0) as? NSMetadataItem)?.value(forAttribute:NSMetadataItemPathKey) as? String
        }
        guard paths.count == search.resultCount else { return nil }
        let worker = Task.detached(priority:.userInitiated) { () -> [Result]? in
            var found = [Result]()
            for path in paths {
                guard !Task.isCancelled, ContinuousClock.now < end else { return nil }
                guard (path as NSString).lastPathComponent.localizedStandardContains(text),
                      let match = Self.inspect(path) else { continue }
                found.append(match)
                if found.count > 12 { return nil }
            }
            return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        let matches = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard let matches, session == id, current(), !Task.isCancelled, ContinuousClock.now < end else { return nil }
        results = matches
        expiry = .now.advanced(by:.seconds(45))
        expiryTask = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(45)) } catch { return }
            if self?.session == id { self?.clear() }
        }
        return true
    }

    /// A launch acknowledgement alone is not a verified document or selection.
    private nonisolated static func visible(_ file:Result,pid:pid_t,reveal:Bool) -> Bool {
        let tree = BrowserManual.LiveTree(pid:pid,deadline:.now.advanced(by:.milliseconds(90)),timeout:0.008)
        guard let pair = try? tree.focused(), (try? tree.owned(pair.window)) == true,
              (try? tree.owned(pair.focus)) == true else { return false }
        let raw:String?
        if reveal {
            guard let selection = try? tree.elements(pair.focus,key:"AXSelectedChildren",limit:1),
                  selection.count == 1, (try? tree.owned(selection[0])) == true else { return false }
            raw = try? tree.text(selection[0],"AXURL")
        } else {
            raw = try? tree.text(pair.window,"AXDocument")
        }
        guard let raw, let url = URL(string:raw), url.isFileURL, (url.host ?? "").isEmpty,
              url.path.utf8.elementsEqual(file.path.utf8) else { return false }
        return inspect(file.path) == file
    }

    func perform(_ step:AgentStep,current:@MainActor () -> Bool) async -> Bool? {
        guard current(), !Task.isCancelled, !IsSecureEventInputEnabled() else { return nil }
        if step.op == .findFile, let text = step.text { return await find(text,current:current) }
        guard let file = selected(step), let viewer = Self.viewer(file.path) else { return nil }
        let id = session
        let reveal = step.op == .revealInFinder
        let target = await Task.detached(priority:.userInitiated) {
            LaunchTarget.resolve(reveal ? "Finder" : viewer)
        }.value
        guard let target, session == id, selected(step) == file, !Task.isCancelled,
              AXIsProcessTrusted(), !IsSecureEventInputEnabled(), current(),
              Self.inspect(file.path) == file, current() else { return nil }
        clear()
        let receipt = session
        let url = URL(fileURLWithPath:file.path)
        if reveal {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let config = NSWorkspace.OpenConfiguration()
            config.promptsUserIfNeeded = false
            config.addsToRecentItems = false
            NSWorkspace.shared.open([url],withApplicationAt:target.url,configuration:config,completionHandler:nil)
        }
        for _ in 0..<2 {
            do { try await Task.sleep(for:.milliseconds(350)) } catch { return false }
            guard session == receipt, !Task.isCancelled, !IsSecureEventInputEnabled(), AXIsProcessTrusted() else { return false }
            guard let app = NSWorkspace.shared.frontmostApplication, target.matches(app) else { continue }
            let pid = app.processIdentifier
            let verified = await Task.detached {
                Self.visible(file,pid:pid,reveal:reveal)
            }.value
            if verified, session == receipt, !Task.isCancelled, !IsSecureEventInputEnabled(),
               NSWorkspace.shared.frontmostApplication == app { return true }
        }
        return false
    }

    static func check() {
        let home = "/Users/Example"
        precondition(allowed(home+"/Documents/Project/Sketch.pdf",home:home))
        for path in ["Documents/../Library/test.txt","Documents/.hidden.txt","Documents/App.app/file.txt",
                     "Pictures/photo.png.command","Library/test.txt","Downloads/a\u{202E}.txt","Desktop//a.txt"] {
            precondition(!allowed(home+"/"+path,home:home))
        }
        let store = AgentFiles()
        let item = Result(path:home+"/Desktop/Test.txt",device:1,inode:2,seconds:3,nanos:4)
        store.results = [item]
        store.expiry = .now.advanced(by:.seconds(1))
        precondition(store.path(for:"Test.txt") == item.path)
        func step(_ op:String,_ args:[String] = []) -> AgentStep {
            let data = try! JSONEncoder().encode([UUID().uuidString,op] + args)
            return try! AgentStep.decode(data)
        }
        let reveal = step("revealInFinder")
        let open = step("openFile",[item.path])
        precondition(store.resolved(open) && store.resolved(reveal))
        precondition(!store.resolved(step("openFile",[home+"/Desktop/Other.txt"])))
        precondition(!store.resolved(step("openURL",["https://example.org"])))
        store.results.append(item)
        precondition(store.path(for:"Test.txt") == nil)
        precondition(!store.resolved(open) && !store.resolved(reveal))
        store.results = [item]
        store.expiry = .now
        precondition(!store.resolved(open) && !store.resolved(reveal))
        store.clear()
        precondition(store.names.isEmpty)
    }
}
