import AppKit

/// Opt-in live Spotlight regression. Never open the result or print its path.
@main struct AgentFileCheck {
    private enum Failure:Error { case unsafeFolder, noExactResult, staleResult }

    @MainActor static func main() async {
        do { try await run() }
        catch {
            print("Spotlight check failed. Check indexing and Downloads access.")
            exit(1)
        }
    }

    @MainActor private static func run() async throws {
        let files = FileManager.default
        let name = "ProxaCheck" + UUID().uuidString.replacingOccurrences(of:"-",with:"")
        let downloads = files.homeDirectoryForCurrentUser.appendingPathComponent("Downloads",isDirectory:true)
        guard downloads.resolvingSymlinksInPath().path == downloads.path else { throw Failure.unsafeFolder }
        let folder = downloads.appendingPathComponent(name,isDirectory:true)
        try files.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { if rmdir(folder.path) != 0 { print("Test folder retained") } }
        let file = folder.appendingPathComponent(name+".txt")
        let sample = Data(("Fictional Proxa file trial " + name).utf8)
        try sample.write(to:file,options:.withoutOverwriting)
        var original = stat()
        guard lstat(file.path,&original) == 0 else { throw Failure.unsafeFolder }
        defer {
            var current = stat()
            if lstat(file.path,&current) == 0, current.st_dev == original.st_dev,
               current.st_ino == original.st_ino, current.st_size == sample.count,
               (try? Data(contentsOf:file)) == sample {
                _ = unlink(file.path)
            }
        }

        func step(_ op:String,_ argument:String) throws -> AgentStep {
            try AgentStep.decode(JSONEncoder().encode([UUID().uuidString,op,argument]))
        }
        let store = AgentFiles()
        let search = try step("findFile",name)
        let proposal = try step("openFile",file.path)
        // Allow indexing to settle. The same-named directory is not a file.
        for _ in 1...10 {
            try await Task.sleep(for:.seconds(1))
            guard await store.perform(search,current:{ true }) == true,
                  store.path(for:file.lastPathComponent) == file.path else { continue }
            guard store.names == [file.lastPathComponent], store.resolved(proposal) else { throw Failure.noExactResult }
            store.clear()
            guard !store.resolved(proposal), store.names.isEmpty else { throw Failure.staleResult }
            print("Spotlight exact file, folder exclusion and result revocation passed")
            return
        }
        throw Failure.noExactResult
    }
}
