import Foundation

func runNumberTests() {
    let options: [(NumberChoice, String, String)] = [
        (.draft, "one", "Draft"), (.words, "two", "Words"),
        (.activity, "three", "Activity"), (.commands, "four", "Commands"),
        (.settings, "five", "Settings")
    ]
    check(NumberChoice.allCases == options.map { $0.0 }, "stable numbered destinations")
    for (index, option) in options.enumerated() {
        let (choice, word, title) = option
        let digit = String(index + 1)
        check(choice.rawValue == index + 1 && choice.title == title && !choice.symbol.isEmpty, "number and label agree")
        for value in [digit, word] {
            check(NumberChoice.parse(value) == nil, "bare speech never chooses a destination")
            check(NumberChoice.parse("choose number " + value) == choice,"explicit numbered phrase")
            for suffix in ["", ".", "?", "!"] {
                check(NumberChoice.parse("  CHOOSE \(value.uppercased())\(suffix)\n") == choice, "recognise explicit numbered choice")
            }
        }
    }
    check(NumberChoice.parse("Choose to.") == .words && NumberChoice.parse("Choose for.") == .commands,"Australian English homophones")
    check(Command.parse("choose to") == nil && Command.parse("choose for") == nil,"homophones never act as normal commands")
    for phrase in ["choose to send","choose for me","choose number to","", "choose", "choose 0", "choose 6", "choose six", "choose 01",
                   "choose 1.0", "choose 1 and 2", "choose 2 then stop", "draft choose one",
                   "please choose one", "choose\none", "choose  one", ".choose one", "choose one;", "choose 1\u{200B}"] {
        check(NumberChoice.parse(phrase) == nil, "reject ambiguous or embedded choices")
    }
}
