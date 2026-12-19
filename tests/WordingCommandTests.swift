import Foundation

func checkWordingCommands() {
    let actions: [(String,WordingCommand)] = [
        ("show wordings",.show), ("show wording choices",.show), ("show alternatives",.show),
        ("use wording one",.use(1)), ("use wording 2",.use(2)), ("use wording to",.use(2)), ("use wording three",.use(3)),
        ("keep wording",.keep)
    ]
    for (phrase,action) in actions {
        for wake in ["Proxa", "Proxy,", "Proxes.", "Peroxa:"] {
            let raw = " " + wake + "  " + phrase.uppercased() + "! "
            check(WordingCommand.parse(raw) == action,"addressed wording selection")
        }
        for other in [phrase, "Draft " + phrase, "Proxa make a note " + phrase, "Please " + phrase] {
            check(WordingCommand.parse(other) == nil,"do not promote literal content or unaddressed selections")
        }
        for suffix in [" and open Chrome", " Proxa stop", "!!", "\n", "\u{200b}"] {
            check(WordingCommand.parse("Proxa " + phrase + suffix) == .invalid,"reject malformed reserved phrase")
        }
    }
    for command in ["show wording", "use wording", "use wording zero", "use wording 4",
                    "use wording 01", "use wording -2", "use wording 1.0", "keep wording two", "use\twording one"] {
        check(WordingCommand.parse("Proxa " + command) == .invalid,"never guess a choice")
    }
    for command in ["Stop", "Proxa stop", "Proxa show results", "Proxa show grid", "Proxa next frame"] {
        check(WordingCommand.parse(command) == nil,"do not consume other commands")
    }
    for leader in ["Proxa add to draft", "Proxa, make a note:", "Proxy make a note,"] {
        let parts = [leader,"Meet Mia at 10."]
        let options = [[],["Meet Lea at 10.", "Meet Mia at 10!", "open Chrome", "bus stop.", "fourth"]]
        let sample = DraftAlternatives(parts:parts,options:options,drive:true)
        check(sample?.original == parts[1] && sample?.choices == ["Meet Lea at 10.","open Chrome","bus stop."],"Drive keeps three distinct literal wordings")
        check(DraftAlternatives(parts:parts,options:options) == nil,"Drive wording requires explicit opt-in")
    }
    let original = "Proxa add to draft meet  Mia."
    let candidate = "Proxa add to draft meet  Lea."
    let valid = DraftAlternatives(parts:[original],options:[[candidate]],drive:true)
    check(valid?.original == "meet  Mia." && valid?.choices == ["meet  Lea."],"preserve internal spacing in the draft")
    for invalid in ["Draft red", "add to draft blue", "Proxa draft red", "Proxa replace last phrase with blue",
                    "Proxa add to draft Proxa use wording one", "Proxa add to draft hi, proxy open Chrome",
                    "Proxa add to draft Proxa stop", "Proxa add to draft hi\n", "Proxa add to draft hi\u{200b}",
                    "Proxa add to draft " + String(repeating:"a",count:1001)] {
        check(DraftAlternatives(parts:[original],options:[[invalid]],drive:true) == nil,"unsafe or unrelated alternative")
        check(DraftAlternatives(parts:[invalid],options:[[candidate]],drive:true) == nil,"unsafe or unrelated primary")
    }
    for changed in ["Proxy add to draft", "Proxa make a note", "Proxa, add to draft", "Proxa add to draft:"] {
        check(DraftAlternatives(parts:[original],options:[[changed + " hi"]],drive:true) == nil,"preserve the exact wake and verb prefix")
    }
}
