import Foundation

func checkDraftAlternatives() {
    let sample = DraftAlternatives(parts:["Draft","does stop."],options:[[],[" does stop.", " just stop.", " does Stop.", " bus stop.", " dust stop."]])
    check(sample?.original == "does stop." && sample?.choices == ["just stop.","bus stop.","dust stop."],"keep primary and distinct local wordings")
    let split = DraftAlternatives(parts:["Draft meet","Mia","at 10."],options:[["Draft call"],["Lea"],["at 11."]])
    check(split?.choices == ["call Mia at 10.","meet Lea at 10.","meet Mia at 11."],"each wording changes only one segment")
    for prefix in ["Type", "Dictate", "Search", "Open", "New line", "Proxa draft", "Create a plan draft"] {
        let other = prefix + " red"
        check(DraftAlternatives(parts:[other],options:[["Draft blue"]]) == nil,"never promote other intents")
        check(DraftAlternatives(parts:["Draft blue"],options:[[other]]) == nil,"never offer a different verb")
    }
    for unsafe in ["Draft", "Draft \u{200b}hidden", "Draft Proxa stop", "Draft hello\n", "Draft A\u{2028}B", "Draft ,", "Draft " + String(repeating:"🎈",count:501)] {
        check(DraftAlternatives(parts:["Draft hi"],options:[[unsafe]]) == nil,"reject unsafe suggestion")
        check(DraftAlternatives(parts:[unsafe],options:[["Draft hi"]]) == nil,"reject unsafe primary")
    }
    check(DraftAlternatives(parts:["Draft, red."],options:[["Draft, RED!", "Draft, red"]]) == nil,"ignore duplicate punctuation and case")
    check(DraftAlternatives(parts:["Draft red"],options:[]) == nil,"reject missing segment options")
    check(DraftAlternatives(parts:["Draft red"],options:[["Draft open Chrome"]])?.choices == ["open Chrome"],"literal content stays local")
}
