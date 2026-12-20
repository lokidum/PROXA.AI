import AppKit

protocol SnapshotMenuTree: SnapshotTree {
    func menuRoot() throws -> (app:Node,bar:Node)?
}

extension BrowserManual.LiveTree: SnapshotMenuTree {
    func menuRoot() throws -> (app:Node,bar:Node)? {
        let app = AXUIElementCreateApplication(pid)
        guard try flag(app,"AXFrontmost"), let bar = try related(app,"AXMenuBar") else { return nil }
        return (app,bar)
    }
}

/// Only the menu bar enters an inventory. A local path lookup may inspect the
/// requested branch, but never exports submenu contents or opens a menu.
enum SnapshotMenu {
    private static func usable<T:SnapshotMenuTree>(_ tree:T,_ node:T.Node) throws -> Bool {
        try tree.containerEnabled(node) && !tree.flag(node,"AXHidden") && !tree.flag(node,"AXBusy")
    }

    private static func root<T:SnapshotMenuTree>(_ tree:T) throws -> (app:T.Node,bar:T.Node)? {
        try Task.checkCancellation()
        guard let pair = try tree.menuRoot(), pair.app != pair.bar,
              try tree.owned(pair.app), try tree.owned(pair.bar),
              try tree.text(pair.app,"AXRole") == "AXApplication",
              try tree.text(pair.bar,"AXRole") == "AXMenuBar",
              try tree.parent(pair.bar) == pair.app, try usable(tree,pair.bar) else { return nil }
        return pair
    }

    /// A missing page, a repeated identity or a changing list cannot prove a
    /// unique match. Never use a prefix of an incomplete list.
    private static func children<T:SnapshotMenuTree>(_ tree:T, of parent:T.Node, role:String,
                                                     seen:inout Set<T.Node>) throws -> [T.Node]? {
        let count = try tree.childCount(parent)
        let bound = role == "AXMenu" ? 1 : role == "AXMenuBarItem" ? 64 : 256
        guard (1...bound).contains(count) else { return nil }
        var list = [T.Node]()
        while list.count < count {
            try Task.checkCancellation()
            let size = min(32,count-list.count)
            let page = try tree.page(parent,offset:list.count,count:size)
            guard page.count == size else { return nil }
            for node in page {
                try Task.checkCancellation()
                guard seen.insert(node).inserted, try tree.owned(node), try tree.parent(node) == parent,
                      try tree.text(node,"AXRole") == role else { return nil }
                list.append(node)
            }
        }
        guard try tree.childCount(parent) == count else { return nil }
        return list
    }

    static func top<T:SnapshotMenuTree>(_ tree:T) throws -> [ScreenSnapshot.Element]? {
        guard let (app,bar) = try root(tree) else { return nil }
        var seen: Set<T.Node> = [app,bar]
        guard let nodes = try children(tree,of:bar,role:"AXMenuBarItem",seen:&seen) else { return nil }
        var entries = [ScreenSnapshot.Element]()
        var labels = Set<String>()
        for (index,node) in nodes.enumerated() {
            try Task.checkCancellation()
            guard try usable(tree,node), try tree.flag(node,"AXEnabled"),
                  let title = try tree.text(node,"AXTitle"), !title.isEmpty else { continue }
            let label = ScreenSnapshot.mask(title)
            guard !label.isEmpty else { continue }
            guard labels.insert(label).inserted, let rect = try tree.frame(node),
                  rect.width > 0, rect.height > 0, rect.minX.isFinite, rect.minY.isFinite,
                  rect.maxX.isFinite, rect.maxY.isFinite else { return nil }
            entries.append(.init(role:.menu,label:label,enabled:true,focused:false,
                                 frame:rect,source:.menu,path:[index]))
        }
        guard let final = try root(tree), final.app == app, final.bar == bar,
              try tree.childCount(bar) == nodes.count else { return nil }
        return entries
    }

    /// Exact, case-sensitive components. The result is a discovery handle only.
    static func resolve<T:SnapshotMenuTree>(_ tree:T,path:[String]) throws -> T.Node? {
        guard (2...6).contains(path.count), path.allSatisfy({ title in
            !title.isEmpty && title.utf8.count <= 96 && ScreenSnapshot.mask(title) == title &&
                !title.lowercased().contains("recent")
        }), let (app,bar) = try root(tree) else { return nil }
        var seen: Set<T.Node> = [app,bar]
        var parent = bar
        for (level,title) in path.enumerated() {
            let role = level == 0 ? "AXMenuBarItem" : "AXMenuItem"
            guard let nodes = try children(tree,of:parent,role:role,seen:&seen) else { return nil }
            var match: T.Node?
            for node in nodes {
                try Task.checkCancellation()
                guard try tree.text(node,"AXTitle") == title else { continue }
                guard match == nil, try tree.flag(node,"AXEnabled"), try usable(tree,node) else { return nil }
                match = node
            }
            guard let match, try tree.childCount(parent) == nodes.count else { return nil }
            if level == path.count - 1 {
                guard try tree.childCount(match) == 0, let end = try root(tree),
                      end.app == app, end.bar == bar else { return nil }
                return match
            }
            guard let menu = try children(tree,of:match,role:"AXMenu",seen:&seen)?.first,
                  try usable(tree,menu) else { return nil }
            parent = menu
        }
        return nil
    }
}

extension SnapshotMenu {
    private struct Fixture: SnapshotMenuTree {
        var edges = [0:[1],1:[2,3],2:[4],4:[5,6,7],6:[8],8:[9],7:[10],10:[11]]
        var labels = [2:"File",3:"Edit",5:"Open",6:"Export",7:"Open Recent",9:"PNG",11:"Private Document"]
        var blocked: Int?
        var hidden: Int?
        var foreign: Int?
        var wrongParent: Int?
        var shortPage = false
        var mismatch = false

        func menuRoot() -> (app:Int,bar:Int)? { (0,1) }
        func focused() -> (window:Int,focus:Int) { preconditionFailure("No document access") }
        func owned(_ node:Int) -> Bool { node != foreign }
        func containerEnabled(_ node:Int) -> Bool { node != blocked }
        func parent(_ node:Int) -> Int? {
            if node == wrongParent { return 0 }
            return edges.first(where:{ $0.value.contains(node) })?.key
        }
        func children(_ node:Int,limit:Int) -> [Int] { preconditionFailure("Use paging") }
        func writable(_ node:Int) -> Bool { preconditionFailure("No field access") }
        func frame(_ node:Int) -> CGRect? { CGRect(x:node*50,y:0,width:50,height:24) }
        func childCount(_ node:Int) -> Int {
            precondition(node != 10, "Never enumerate recent documents")
            return edges[node]?.count ?? 0
        }
        func page(_ node:Int,offset:Int,count:Int) -> [Int] {
            precondition(count <= 32 && node != 10)
            let page = (edges[node] ?? []).dropFirst(offset).prefix(count)
            return shortPage && node == 4 ? Array(page.dropLast()) : Array(page)
        }
        func flag(_ node:Int,_ key:String) -> Bool {
            key == "AXEnabled" ? node != blocked : key == "AXHidden" && node == hidden
        }
        func text(_ node:Int,_ key:String) -> String? {
            precondition(node != 11 && (key == "AXRole" || key == "AXTitle"))
            if key == "AXTitle" { return labels[node] }
            switch node {
            case 0: return "AXApplication"
            case 1: return "AXMenuBar"
            case 2,3: return "AXMenuBarItem"
            case 4,8,10: return "AXMenu"
            default: return mismatch && node == 5 ? "AXButton" : "AXMenuItem"
            }
        }
    }

    static func check() {
        let base = Fixture()
        let path = ["File","Export","PNG"]
        let entries = try? top(base)
        precondition(entries?.map(\.label) == ["File","Edit"])
        precondition(entries?.allSatisfy({ $0.source == .menu && $0.role == .menu }) == true)
        precondition((try? resolve(base,path:path)) == 9)
        precondition((try? resolve(base,path:["File","Open"])) == 5)
        for invalid in [[], ["File"], ["file","Open"], ["File","Ope"], ["File","Export"],
                        ["File","Open Recent","Private Document"], ["File","Open","Nested"]] {
            precondition((try? resolve(base,path:invalid)) == nil)
        }
        for node in [1,2,4,6,8,9] {
            precondition((try? resolve(Fixture(blocked:node),path:path)) == nil)
            precondition((try? resolve(Fixture(hidden:node),path:path)) == nil)
            precondition((try? resolve(Fixture(foreign:node),path:path)) == nil)
            if node != 1 { precondition((try? resolve(Fixture(wrongParent:node),path:path)) == nil) }
        }
        precondition((try? resolve(Fixture(shortPage:true),path:path)) == nil)
        precondition((try? resolve(Fixture(mismatch:true),path:path)) == nil)
        var cycle = base
        cycle.edges[6] = [4]
        precondition((try? resolve(cycle,path:path)) == nil)
        var duplicate = base
        duplicate.labels[3] = "File"
        precondition((try? top(duplicate)) == nil)
        precondition((try? resolve(duplicate,path:path)) == nil)
        var paged = base
        paged.edges[4] = Array(12...50) + [5,6,7]
        precondition((try? resolve(paged,path:path)) == 9)
        paged.labels[12] = "Export"
        precondition((try? resolve(paged,path:path)) == nil)
        paged.edges[4] = Array(12...300)
        precondition((try? resolve(paged,path:path)) == nil)
    }
}
