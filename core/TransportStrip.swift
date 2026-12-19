import Foundation

/// Native player controls only. The walker never reads document text or values.
/// A named player or a complete transport row establishes the scope of a button.
enum TransportStrip {
    protocol Tree {
        associatedtype Node: Equatable
        func role(_ node:Node) throws -> String
        func children(_ node:Node, limit:Int) throws -> [Node]
        func labels(_ node:Node) throws -> [String]
        func visibleButton(_ node:Node) throws -> CGRect?
    }

    struct Match<Node:Equatable>:Equatable {
        let button:Node
        let frame:CGRect
        let action:EditorTransport
        let labels:[String]
    }

    enum Failure:Error { case unsafe, ambiguous, limit }

    static func find<T:Tree>(_ tree:T, window:T.Node, editor:EditorApp,
                             action:EditorTransport) throws -> Match<T.Node>? {
        var budget = 900
        var scopes = 0
        var matches = [Match<T.Node>]()
        let players:Set<String>
        switch editor {
        case .premiere: players = ["program monitor", "source monitor"]
        case .capcut: players = ["player"]
        case .iMovie, .finalCut: players = ["viewer"]
        case .resolve: return nil
        }
        func visit(_ node:T.Node, inPlayer:Bool, depth:Int, knownRole:String? = nil) throws {
            try Task.checkCancellation()
            guard budget > 0, depth <= 20 else { throw Failure.limit }
            budget -= 1
            let role = try knownRole ?? tree.role(node)
            guard depth != 0 || role == "AXWindow" else { throw Failure.unsafe }
            if role == "AXButton" {
                let labels = try tree.labels(node)
                guard let intent = EditorTransport.allCases.first(where:{ $0.matches(labels:labels,editor:editor) }),
                      let rect = try tree.visibleButton(node) else { return }
                if inPlayer && action == intent {
                    matches.append(Match(button:node,frame:rect,action:intent,labels:labels))
                }
                return
            }
            guard depth == 0 || ["AXGroup","AXSplitGroup","AXToolbar","AXScrollArea","AXTabGroup","AXLayoutArea","AXLayoutItem"].contains(role) else { return }
            let names = depth == 0 ? [] : try tree.labels(node).map { $0.lowercased() }
            let player = inPlayer || (Set(names).count == 1 && names.contains(where:players.contains))
            if player && !inPlayer { scopes += 1 }
            let nodes = try tree.children(node,limit:budget)
            guard nodes.count <= budget, depth < 20 || nodes.isEmpty else { throw Failure.limit }
            var row = [Match<T.Node>]()
            for child in nodes {
                let childRole = try tree.role(child)
                if !player, childRole == "AXButton" {
                    guard budget > 0 else { throw Failure.limit }
                    budget -= 1
                    let labels = try tree.labels(child)
                    if let intent = EditorTransport.allCases.first(where:{ $0.matches(labels:labels,editor:editor) }),
                       let rect = try tree.visibleButton(child) {
                        row.append(Match(button:child,frame:rect,action:intent,labels:labels))
                    }
                } else {
                    try visit(child,inPlayer:player,depth:depth+1,knownRole:childRole)
                }
            }
            // Unlabelled toolbars must have both frame controls flanking one
            // playback button. A general Play button can start other tasks.
            if depth > 0, names.allSatisfy(\.isEmpty), row.count == 3, let back = row.first(where:{ $0.action == .previousFrame }),
               let next = row.first(where:{ $0.action == .nextFrame }),
               let middle = row.first(where:{ [.play,.pause,.toggle].contains($0.action) }),
               back.frame.maxX <= middle.frame.minX, middle.frame.maxX <= next.frame.minX,
               next.frame.maxX - back.frame.minX <= 420,
               back.frame.minY <= middle.frame.midY, back.frame.maxY >= middle.frame.midY,
               next.frame.minY <= middle.frame.midY, next.frame.maxY >= middle.frame.midY {
                scopes += 1
                matches += row.filter { $0.action == action }
            }
        }
        try visit(window,inPlayer:false,depth:0)
        guard scopes <= 1, matches.count <= 1 else { throw Failure.ambiguous }
        return matches.first
    }
}
