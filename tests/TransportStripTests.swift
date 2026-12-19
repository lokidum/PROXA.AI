import Foundation

private struct TransportFixture: TransportStrip.Tree {
    final class Node: Equatable {
        let role: String
        let labels: [String]
        let frame: CGRect?
        var children: [Node]
        static func == (lhs: Node, rhs: Node) -> Bool { lhs === rhs }

        init(_ role: String, _ labels: [String] = [], frame: CGRect? = nil, children: [Node] = []) {
            self.role = role
            self.labels = labels
            self.frame = frame
            self.children = children
        }
    }

    func role(_ node: Node) -> String { node.role }
    func labels(_ node: Node) -> [String] { node.labels }
    func visibleButton(_ node: Node) -> CGRect? { node.frame }
    // Deliberately return an oversized result to test the walker's own budget.
    func children(_ node: Node, limit: Int) -> [Node] { node.children }
}

func checkTransportStrip() {
    typealias Node = TransportFixture.Node
    typealias Match = TransportStrip.Match<Node>
    func button(_ name: String, x: CGFloat = 50, y: CGFloat = 10) -> Node {
        Node("AXButton", [name], frame: CGRect(x:x,y:y,width:30,height:30))
    }
    func group(_ nodes: [Node], _ name: String = "Player") -> Node {
        Node("AXGroup", [name], children:nodes)
    }
    func find(_ nodes: [Node], _ action: EditorTransport = .play, _ editor: EditorApp = .capcut) throws -> Match? {
        try TransportStrip.find(TransportFixture(),window:Node("AXWindow",children:nodes),editor:editor,action:action)
    }
    func rejected(_ expected: TransportStrip.Failure, _ perform: () throws -> Match?) {
        do {
            _ = try perform()
            check(false,"transport failure expected")
        } catch let error as TransportStrip.Failure {
            check(error == expected,"reject the unsafe transport tree for the expected reason")
        } catch {
            check(false,"unexpected transport error")
        }
    }

    let play = button("Play")
    let hidden = Node("AXButton", ["Play"])
    let player = group([Node("AXToolbar",children:[hidden,play])])
    let back = button("Previous frame",x:0)
    let next = button("Next frame",x:100)
    let toggle = button("Play/Pause")
    let strip = group([next,toggle,back],"")
    let jump = button("Go To Next Edit Point",x:150)
    let program = group([jump],"Program Monitor")
    let source = group([jump],"Source Monitor")
    let extended = group([next,jump,toggle,back],"")
    rejected(.ambiguous) { try find([program,source],.nextEdit,.premiere) }
    rejected(.ambiguous) { try find([program,extended],.nextEdit,.premiere) }
    rejected(.ambiguous) { try find([group([source],"Program Monitor")],.nextEdit,.premiere) }
    rejected(.ambiguous) { try find([group([program],"Source Monitor")],.nextEdit,.premiere) }
    rejected(.ambiguous) { try find([group([jump,jump],"Program Monitor")],.nextEdit,.premiere) }
    rejected(.ambiguous) {
        try find([Node("AXGroup",["Program Monitor","Source Monitor"],children:[jump])],.nextEdit,.premiere)
    }
    do {
        for (action,name) in [(EditorTransport.nextEdit,"Go To Next Edit Point"),
                              (.previousEdit,"Go To Previous Edit Point"),(.goToIn,"Go To In Point"),(.goToOut,"Go To Out Point")] {
            let target = button(name)
            let nested = group([Node("AXToolbar",children:[target])],"Program Monitor")
            check(try find([nested],action,.premiere)?.button == target,"timeline navigation in Program Monitor")
            check(try find([group([target],"Source Monitor")],action,.premiere) == nil,"never navigate a source clip")
            check(try find([group([target],"Player")],action,.capcut) == nil,"do not borrow Premiere labels")
            check(try find([group([Node("AXButton",[name])],"Program Monitor")],action,.premiere) == nil,"hidden edit control")
            check(try find([group([Node("AXButton",[name,"Add Edit"],frame:target.frame)],"Program Monitor")],action,.premiere) == nil,"conflicting action")
        }
        check(try find([extended],.nextEdit,.premiere) == nil,"anonymous row cannot grant edit navigation")
        check(try find([extended],.toggle,.premiere)?.button == toggle,"extra edit controls preserve existing playback")
        for panel in ["Button Editor","Source Monitor: Clip","Shot Comparison","Effects"] {
            let wrapped = group([group([jump],panel)],"Program Monitor")
            check(try find([wrapped],.nextEdit,.premiere) == nil,"nested named panel cannot inherit monitor authority")
        }
        let result = try find([player])
        check(result?.button == play && result?.frame == play.frame && result?.labels == ["Play"] &&
              result?.action == .play,"match the visible native button and retain its identity")
        check(try find([group([hidden])]) == nil,"hidden controls are not targets")
        check(try find([player],.pause) == nil,"never use play to pause")
        check(try find([player],.play,.resolve) == nil,"exclude unverified editor")
        check(try find([player],.play,.iMovie) == nil,"player scope is editor specific")
        for editor in [EditorApp.iMovie,.finalCut] {
            check(try find([group([play],"Viewer")],.play,editor)?.button == play,"Apple viewer scope")
        }
        for name in ["Source Monitor","Program Monitor"] {
            let step = button("Step Forward 1 Frame")
            check(try find([group([step],name)],.nextFrame,.premiere)?.button == step,"Premiere monitor step")
        }
        for name in ["Player 2","Player\u{200B}","Cloud backup","Player controls",""] {
            check(try find([group([play],name)]) == nil,"a similar title cannot grant player scope")
        }
        check(try find([back,play,next]) == nil,"window-level siblings do not establish a transport group")
        let conflicting = Node("AXGroup",["Player","Cloud backup"],children:[play])
        check(try find([conflicting]) == nil,"conflicting group labels do not confer player scope")
        conflicting.children = [back,play,next]
        check(try find([conflicting]) == nil,"a complete strip cannot override conflicting group labels")
        check(try find([group([back,play,next],"Cloud backup")]) == nil,"no fallback in a named unrelated toolbar")
        let repeated = Node("AXGroup",["Player","Player"],children:[play])
        check(try find([repeated])?.button == play,"agreeing title and description establish scope")
        for role in ["AXWebArea","AXTextArea","AXMenu","AXSheet","AXDialog","AXWindow","AXUnknown"] {
            let wrapped = Node(role,["Player"],children:[player,strip])
            check(try find([wrapped]) == nil,"never descend into unsupported subtrees")
            check(try find([group([wrapped])],.toggle) == nil,"even a named player cannot authorise unsupported content")
        }
        for labels in [["Play","Delete"],["Play\n"],["Play","Play/Pause"],["Play\u{200B}"],["Play all"]] {
            let spoof = Node("AXButton",labels,frame:play.frame)
            check(try find([group([spoof])]) == nil,"conflicting or spoofed button label")
        }
        check(try find([strip],.toggle)?.button == toggle,"geometry rather than child ordering identifies a transport strip")
        check(try find([strip],.nextFrame)?.button == next,"next frame on a complete strip")
        check(try find([strip],.previousFrame)?.button == back,"previous frame on a complete strip")
        check(try find([strip]) == nil,"toggle cannot satisfy a play request")
        for nodes in [[back,play],[play,next],[back,hidden,next],[back,play,play,next],
                      [back,play,button("Next frame",x:60)],[back,play,button("Next frame",x:400)],
                      [back,play,button("Next frame",x:100,y:95)],[back,play,group([next],"")]] {
            check(try find([group(nodes,"")],.previousFrame) == nil,"incomplete, split, crowded or distant strips fail closed")
        }
    } catch {
        check(false,"unexpected error during native transport matching")
    }
    rejected(.ambiguous) {
        try find([group([play],"Source Monitor"),group([button("Pause")],"Program Monitor")],.play,.premiere)
    }
    rejected(.ambiguous) { try find([player,group([button("Play")])]) }
    rejected(.ambiguous) { try find([group([play,button("Play")])]) }
    rejected(.ambiguous) { try find([strip,group([button("Next frame")])],.nextFrame) }
    rejected(.unsafe) { try TransportStrip.find(TransportFixture(),window:player,editor:.capcut,action:.play) }
    rejected(.limit) { try find([player,group(Array(repeating:Node("AXStaticText"),count:900))]) }
    var deepStrip = strip
    for _ in 0..<19 { deepStrip = group([deepStrip],"") }
    rejected(.limit) { try find([deepStrip],.toggle) }
    var nested = player
    for _ in 0..<21 { nested = group([nested],"") }
    rejected(.limit) { try find([nested]) }
}
