import Foundation

func runDocumentSearchTests() {
    for phrase in ["Find Summer  launch in TextEdit.", "find Summer  launch in text edit", "Find Summer  launch in the text editor!"] {
        check(DocumentSearch.query(phrase) == "Summer  launch","require named destination and preserve spacing")
    }
    for bad in ["find title", "find  in TextEdit", "find in TextEdit", "find x in Safari", "find x in TextEdit then send",
                "find a\nb in TextEdit","find a\u{202e} in TextEdit","find " + String(repeating:"x",count:161) + " in TextEdit"] {
        check(DocumentSearch.query(bad) == nil,"reject unsupported destination, empty or hidden input")
    }
    let source = "🦘 Launch today\r\nLater LAUNCH tomorrow\nDo not share"
    let found = DocumentSearch.matches(in:source,query:"launch")
    check(found.count == 2 && found[0].range == NSRange(location:3,length:6),"UTF16 offsets after emoji")
    check(found[1].preview.line == 2 && found[1].preview.before == "Later " && found[1].preview.after == " tomorrow","context stays on one line")
    check(found[1].preview.text == "LAUNCH" && found[0].preview.text == "Launch","preserve exact casing")
    check(DocumentSearch.matches(in:"a.b axb",query:"a.b").count == 1,"punctuation is literal")
    check(DocumentSearch.matches(in:"aaaaa",query:"aa").count == 2,"nonoverlapping occurrences")
    check(DocumentSearch.matches(in:"e\u{301} e",query:"e").map(\.range) == [NSRange(location:3,length:1)],"reject partial grapheme")
    check(DocumentSearch.matches(in:"👩‍💻",query:"👩").isEmpty,"reject partial joined emoji")
    check(DocumentSearch.matches(in:String(repeating:"x",count:50000),query:"x").count == 20,"bounded search")
    check(DocumentSearch.matches(in:String(repeating:"x",count:50001),query:"x").isEmpty,"document bound")
    check(DocumentSearch.matches(in:"abc",query:"").isEmpty,"empty query")
    check(DocumentSearch.matches(in:"\u{202e}abc",query:"abc").first?.preview.before == "","omit unsafe context")
}
