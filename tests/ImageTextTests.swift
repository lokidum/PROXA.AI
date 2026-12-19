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
