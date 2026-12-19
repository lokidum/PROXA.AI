import Cocoa

@MainActor extension App {
    func findText(_ query:String,pid:pid_t,ticket id:UUID) {
        model.heard = ""
        guard AXIsProcessTrusted() else {
            searchError("Choose Allow TextEdit control in Proxa Settings.")
            return
        }
        island.searchPID = pid
        present(.thinking)
        desktop.prepareSearch(query,pid:pid) { [weak self] snapshot in
            guard let self, self.ticket == id, self.island.phase == .thinking,
                  self.island.searchPID == pid else { return }
            guard ProcessInfo.processInfo.systemUptime < self.capturedAt + 23 else {
                self.searchError("Search expired. Repeat the command.")
                return
            }
            guard let snapshot, snapshot.pid == pid, self.front == pid else {
                self.searchError("Focus a TextEdit document up to 50,000 characters and try again.")
                return
            }
            guard !snapshot.matches.isEmpty else {
                self.searchError("No matching text in this document.")
                return
            }
            self.showMatch(snapshot,index:0)
            self.watchSearch(snapshot.id)
        }
    }

    private func watchSearch(_ id:UUID) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [weak self] in
            guard let self, case .search(let current,_) = self.island.request?.action, current.id == id else { return }
            self.desktop.validateSearch(id:id) { [weak self] valid in
                guard let self, case .search(let active,_) = self.island.request?.action, active.id == id else { return }
                if valid { self.watchSearch(id) }
                else { self.searchError("TextEdit changed. Search again.") }
            }
        }
    }

    private func searchError(_ message:String) {
        desktop.cancel()
        island.searchPID = nil
        resetIsland()
        report(message)
        present(.idle,page:.inspector)
    }

    func showMatch(_ snapshot:SearchSnapshot,index:Int) {
        guard snapshot.matches.indices.contains(index), snapshot.pid == front,
              island.searchPID == snapshot.pid, !model.practice, !model.guided, !model.active,
              !model.checking else { searchError("Search cancelled. Check TextEdit and try again."); return }
        ask(.init(action:.search(snapshot,index),title:"Select match \(index+1) of \(snapshot.matches.count)?",
                  detail:"TextEdit",symbol:"magnifyingglass",confirm:"Select"))
    }

    func moveSearch(_ offset:Int,id:UUID) {
        guard offset == 1 || offset == -1, island.phase == .approval, let request = island.request,
              request.id == id, case .search(let snapshot,let index) = request.action,
              snapshot.matches.indices.contains(index+offset) else { return }
        guard ProcessInfo.processInfo.systemUptime < island.deadline else { expireRequest(); return }
        showMatch(snapshot,index:index+offset)
    }

    func cancelSearch(_ id:UUID) {
        guard let request = island.request, request.id == id, case .search = request.action else { return }
        searchError("Search cancelled")
    }

    func queueSearch(_ snapshot:SearchSnapshot,index:Int) {
        let id = ticket
        let searchID = snapshot.id
        let pid = snapshot.pid
        let deadline = snapshot.deadline + 1.8
        guard snapshot.matches.indices.contains(index), island.searchPID == pid, front == pid else {
            searchError("TextEdit changed. Try again.")
            return
        }
        // After approval keep only the chosen ordinal and the opaque search ID.
        island.queued = { [weak self] in
            guard let self, self.ticket == id, self.island.searchPID == pid else { return }
            guard self.front == pid, !self.model.practice, !self.model.guided, !self.model.checking,
                  !self.model.active, ProcessInfo.processInfo.systemUptime < deadline else {
                self.searchError("Search expired or TextEdit changed. Try again.")
                return
            }
            self.island.progress = 0.67
            self.report("Checking selection")
            self.desktop.selectMatch(id:searchID,index:index) { [weak self] verified in
                guard let self, self.ticket == id, self.island.searchPID == pid else { return }
                self.island.searchPID = nil
                if verified && self.front == pid {
                    self.report("Text selected")
                    self.finish("Text selected",outcome:.verified)
                } else { self.searchError("Couldn’t verify selection. Check TextEdit.") }
            }
        }
        island.progress = 0.33
        present(.working)
        schedule()
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,deadline-ProcessInfo.processInfo.systemUptime)) { [weak self] in
            guard let self, self.ticket == id, self.island.searchPID == pid, self.island.queued != nil else { return }
            self.searchError("Search expired. Try again.")
        }
    }
}
