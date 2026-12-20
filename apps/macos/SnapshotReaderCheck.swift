import Foundation

extension SnapshotReader {
    /// Exercise the same paged walk as the native reader without touching a window.
    private final class Fixture:SnapshotTree {
        var count = 3
        var pages = 0
        var focusReads = 0
        var moveFocus = false
        var secure = false
        var foreign = false
        var hidden = false
        var web = false
        var duplicate = false
        var nested = false
        var zoom = false
        var proven = false
        func standardZoom(_ node:Int,window:Int) -> Bool { proven && node == 2 && window == 0 }
        var cycle = false
        var short = false
        var unavailable = false
        var timedOut = false
        var privateWindow = false
        let bounds = CGRect(x:-600,y:30,width:600,height:400)
        func focused() -> (window:Int,focus:Int) {
            focusReads += 1
            return (0,moveFocus && focusReads > 1 ? 2 : 1)
        }
        func owned(_ n:Int) -> Bool { !foreign || n != 2 }
        func containerEnabled(_ n:Int) -> Bool { true }
        func writable(_ n:Int) -> Bool { false }
        func parent(_ n:Int) -> Int? { n == 0 ? nil : 0 }
        func frame(_ n:Int) -> CGRect? { n == 0 ? bounds : CGRect(x:-480,y:45,width:80,height:24) }
        func childCount(_ n:Int) -> Int { n == 0 ? count : ((nested && n == 3) || (zoom && n == 2) ? 1 : 0) }
        func children(_ n:Int,limit:Int) -> [Int] { preconditionFailure("unbounded read") }
        func page(_ n:Int,offset:Int,count:Int) throws -> [Int] {
            precondition(n == 0 && (1...32).contains(count))
            pages += 1
            if unavailable && offset > 0 { throw BrowserManual.UnavailableAttribute() }
            if timedOut && offset > 0 { throw BrowserManual.ReadTimeout() }
            if short { return [] }
            return (1...count).map { i in
                if i == 2 && cycle { return 0 }
                return duplicate && i == 2 ? 1 : i+offset
            }
        }
        func flag(_ n:Int,_ key:String) -> Bool {
            switch key {
            case "AXEnabled": return n != 3
            case "AXHidden": return hidden && n == 2
            case "AXPrivateBrowsing": return privateWindow
            default: return false
            }
        }
        func text(_ n:Int,_ key:String) -> String? {
            switch key {
            case "AXRole":
                if web && n == 2 { return "AXWebArea" }
                return n == 0 ? "AXWindow" : n == 1 ? "AXTextField" : n == 3 ? "AXRow" : "AXButton"
            case "AXSubrole" where zoom && n == 2: return "AXFullScreenButton"
            case "AXSubrole": return n == 0 ? "AXStandardWindow" : n == 1 && secure ? "AXSecureTextField" : nil
            case "AXHelp": return "Send"
            case "AXTitle","AXDescription":
                precondition(n == 2 || n > 3)
                return "Crop"
            case "AXDOMTag": return nil
            default: preconditionFailure("unexpected text read")
            }
        }
    }

    static func check() {
        func sample(_ tree:Fixture,limit:Int = 1024,bundle:String = "example.fixture") -> ScreenSnapshot? {
            let origin = AppIdentity(pid:1,path:"/Example.app",bundle:bundle,launched:Date())
            return try? read(tree,origin:origin,window:.init(id:1,bounds:tree.bounds),limit:limit)
        }
        let titleBar = Fixture()
        titleBar.zoom = true
        precondition(sample(titleBar)?.partial == true)
        titleBar.proven = true
        precondition(sample(titleBar)?.partial == false && sample(titleBar)?.elements.count == 2)
        let tree = Fixture()
        let first = sample(tree)
        precondition(first?.elements.first(where: { $0.label == "Crop" })?.labelRisk == .consequential)
        precondition(first?.partial == false && first?.elements.count == 3)
        precondition(first?.elements.first?.role == .field && first?.elements.first?.label == "")
        precondition(first?.elements.last?.enabled == false && first?.elements.last?.role == .row)
        tree.count = 401
        tree.pages = 0
        let wide = sample(tree)
        precondition(tree.pages == 13 && wide?.partial == true && wide?.elements.count == 150)
        let limited = sample(tree,limit:33)
        precondition(limited?.elements.count == 33 && limited?.partial == true)
        tree.unavailable = true
        let incomplete = sample(tree)
        precondition(incomplete?.partial == true && incomplete?.elements.count == 32)
        tree.unavailable = false
        tree.timedOut = true
        let interrupted = sample(tree)
        precondition(interrupted?.elements.count == 32 && interrupted?.partial == true)
        for flag in [\Fixture.secure,\.web,\.foreign,\.privateWindow,\.moveFocus] {
            let fixture = Fixture()
            fixture[keyPath:flag] = true
            precondition(sample(fixture) == nil)
        }
        for flag in [\Fixture.duplicate,\.cycle,\.short,\.nested] {
            let fixture = Fixture()
            fixture[keyPath:flag] = true
            precondition(sample(fixture)?.partial == true)
        }
        let shifted = Fixture()
        let owner = AppIdentity(pid:2,path:"/Example.app",bundle:"example.fixture",launched:Date())
        let wrong = try? read(shifted,origin:owner,window:.init(id:1,bounds:shifted.bounds),expected:.init(window:0,focus:2,role:"AXButton",area:nil,selection:nil))
        precondition(wrong == nil && shifted.pages == 0)
        let hidden = Fixture()
        hidden.hidden = true
        precondition(sample(hidden)?.elements.count == 2)
        precondition(sample(Fixture(),bundle:"com.apple.KeychainAccess") == nil)
        precondition(sample(Fixture(),bundle:"com.google.Chrome") == nil)
        print("Paged native snapshots, focus, privacy, truncation and stale selection guards passed")
    }
}
