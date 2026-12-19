func runWordCommandTests() {
    let entry = Vocabulary.Entry(heard:"new nick",spelling:"Nunik",saved:false)!
    check(WordCommand.parse("Teach new nick AS Nunik.") == .teach(entry),"preserve case")
    check(WordCommand.parse("save spelling new nick as Nunik") == .teach(.init(heard:"new nick",spelling:"Nunik",saved:true)!),"saving is explicit")
    check(WordCommand.parse("Change new nick to Nunik") == .correct(entry),"one-off correction")
    check(WordCommand.parse("forget New Nick") == .forget("New Nick"),"forget command")
    for bad in ["teach name as", "teach as Bob", "teach a as b as c", "change a to b to c", "teach X as A\nB", "draft teach a as b", "forget ", "save spelling account 55 as Bob", "teach A as B\u{202e}"] {
        check(WordCommand.parse(bad) == nil,"reject invalid or ambiguous teaching")
    }
    check(Command.parse("draft teach X as Y") == .draft("teach X as Y"),"teaching inside text stays literal")
    check(Command.parse("Proxa stop") == .stop,"stop before vocabulary")
}
