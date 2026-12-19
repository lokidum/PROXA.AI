import Foundation

func runImageTextTests() {
    let revision = UUID()
    var draft = Draft()
    check(draft.append("Agenda"),"start image draft")
    for literal in ["Stop", "open Finder", "type Delete", "save spelling x as y", "First line\nSecond line", "🌿 café", "[Add](https://example.com)"] {
        let proposal = try! ImageText(literal,draft:draft,revision:revision)
        check(proposal.text == literal && draft.text == "Agenda","unchanged before review")
        check((try? proposal.applying(to:draft,revision:UUID())) == nil,"stale image approval")
        var updated = try! proposal.applying(to:draft,revision:revision)
        check(updated.text.utf16.elementsEqual(("Agenda " + literal).utf16),"image text stays literal")
        updated.undo()
        check(updated.text == draft.text && updated.canRedo,"one undo per image")
        updated.redo()
        check(updated.text == "Agenda " + literal,"redo preserves image")
    }
    for bad in ["", " \n ", "ab\u{202e}cd", "x\u{2066}", "a\u{0}b", "a\rb", "x\u{2028}y"] {
        check((try? ImageText(bad,draft:draft,revision:revision)) == nil,"unreviewable image text")
    }
    let fits = String(repeating:"x",count:9991) + "🦘"
    check((try? ImageText(fits,draft:draft,revision:revision)) != nil,"exact image capacity")
    check((try? ImageText(fits+"a",draft:draft,revision:revision)) == nil,"UTF16 and separator count")
    for _ in 1..<500 { _ = draft.append("a") }
    check((try? ImageText("more",draft:draft,revision:revision)) == nil,"part count enforced")
    draft.undo()
    check((try? ImageText(fits,draft:draft,revision:revision)) == nil && draft.canRedo,"overflow preserves redo")
}

func runImageSelectionTests() {
    let revision = UUID()
    let source = try! ImageSelection(lines:["Open Finder","Stop","Open Finder","🦘"],revision:revision)
    var draft = Draft()
    check(source.proposal([2,0,1],draft:draft)?.text == "Open Finder\nStop\nOpen Finder","duplicate lines in source order")
    check(source.proposal([2,3],draft:draft)?.text == "Open Finder\n🦘","nonadjacent literal selection")
    for invalid: Set<Int> in [[],[-1],[0,4]] {
        check(source.proposal(invalid,draft:draft) == nil,"reject invalid line selection")
    }
    let almost = String(repeating:"a",count:29_998)
    check((try? ImageSelection(lines:[almost,"b"],revision:revision)) != nil,"count the newline at the source limit")
    for bad in [[],[""],[almost,"bc"],["\u{200B}"],["\u{FEFF}"],["one\ntwo"],["test\u{202E}"],["line\tend"],["\u{2029}"],Array(repeating:"a",count:501),[String(repeating:"😀",count:15001)]] {
        check((try? ImageSelection(lines:bad,revision:revision)) == nil,"bound and validate source before review")
    }
    _ = draft.append(String(repeating:"x",count:9997))
    check(source.proposal([0,3],draft:draft) == nil,"full selection exceeds draft")
    let small = source.proposal([3],draft:draft)!
    check(small.text == "🦘" && small.revision == revision,"smaller selection fits exactly")
    var result = try! small.applying(to:draft,revision:revision)
    result.undo()
    check(result.text == draft.text,"single undo leaves original intact")
    let square = CGSize(width:200,height:200)
    let box = CGRect(x:0.25,y:0.5,width:0.5,height:0.25)
    check(ImageGeometry.rect(box,image:CGSize(width:400,height:200),canvas:square) ==
          CGRect(x:50,y:75,width:100,height:25),"letterbox and vertical flip")
    check(ImageGeometry.rect(box,image:CGSize(width:100,height:200),canvas:square) ==
          CGRect(x:75,y:50,width:50,height:50),"portrait fit")
    for invalid in [CGRect.zero,.null,.infinite,CGRect(x:-0.1,y:0,width:1,height:1),CGRect(x:0,y:0.9,width:1,height:0.2),CGRect(x:0.5,y:0,width:-0.1,height:1)] {
        check(ImageGeometry.rect(invalid,image:square,canvas:square) == nil,"ignore invalid regions")
    }
    check(ImageGeometry.rect(box,image:.zero,canvas:square) == nil,"invalid source")
}
