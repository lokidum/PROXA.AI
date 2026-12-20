func checkChromeVoice() {
    typealias Proof = ChromeVoiceEvidence
    let parts = ["Open","crime."]
    let matches = [["Open"],[" crime.", " Chrome.", " chrome.", " Crime."]]
    check(Proof.needsReading(parts,alternatives:matches),"segmented Chrome alternative permits a second reading")
    check(Proof.needsReading(["Open crime."],alternatives:[["Open Chrome.", "Open crime."]]),"single segment candidate")
    check(Proof.needsReading(parts,alternatives:[["Open"],[" crime.", " Chrome.", " chrome.", " Crime.", " Chrime."]]),
          "a fifth spelling can coexist with an explicit Chrome candidate")
    check(!Proof.needsReading(parts,alternatives:[["Open"],["crime","Chrime"]]),"Chrime cannot request another reading")
    for list in [[],[["open"]],[["open"],[]],[["open"],["crime."]],[["open"],["chrome","home"]],
                 [["open"],["chrome","stop"]],[["open"],["chrome","chrome","chrome","chrome","chrome","chrome"]],
                 [["open."],["chrome"]],[["open"],["chrome?"]],[["open"],["chrome\n"]],[["open"],["chrome then send"]]] {
        check(!Proof.needsReading(parts,alternatives:list),"unverified Chrome alternatives stay in review")
    }
    for text in ["Open crime", "Open chrome", "Open cream","Open prime","Draft open Chrome",
                 "Search for crime","Proxa stop","Open Chrome, Proxa stop","Confirm open now",
                 "Open Chrome then send","Open Chrome?", "Open Chrome!!","Open\nChrome","Open\u{200b} Chrome","Open Chrome. Stop"] {
        if text != "Open crime" {
            check(!Proof.needsReading([text],alternatives:[["Open Chrome"]]),"no replay outside a single specific miss")
        }
        check(Proof.corroborates(text) == (text == "Open chrome"),"require literal second top final")
    }
    check(Proof.needsReading(parts,alternatives:[["Open"],[" crime.", " Prime.", " Chrome.", " crime", " Crime"]]),
          "noise can request a check without deciding between Chrome and Prime")
    check(!Proof.needsReading(parts,alternatives:[["Open"],[" crime.", " Prime."]]),"Prime alone never qualifies")
    check(Proof.consistentFinal(["Open Chrome"],alternatives:[["Open Chrome","Open chrome","Chrome"]]),"same destination")
    check(Proof.consistentFinal(["Open","Chrome"],alternatives:[["Open "],["Chrome","chrome"]]),"split final")
    for other in ["Open Chrime","Open prime","Open crime","Open Chrome then send","Open chrome?","Stop","Open Notes",""] {
        check(!Proof.consistentFinal(["Open Chrome"],alternatives:[["Open Chrome",other]]),"competing second candidate")
        check(!Proof.consistentFinal(["Open","Chrome"],alternatives:[["Open"],["Chrome",other]]),"segment conflict")
    }
    check(!Proof.consistentFinal(["Open Chrome"],alternatives:[[]]),"no corroborating choices")
    check(!Proof.consistentFinal(["Open Chrome"],alternatives:[Array(repeating:"Open Chrome",count:6)]),"second read overflow")
    check(Proof.corroborates("Open Chrome."),"sentence-final full stop")
    check(Command.parse("Open crime") == nil && ChromeSuggestion.recognise("Open crime") == .openChrome,
          "typed and unsupported misses cannot directly launch Chrome")
}
