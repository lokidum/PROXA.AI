import Foundation

func runDraftCorrectionTests() {
    checkDriveDraftEdits()
    checkLastWords()
    var draft = Draft()
    check(draft.latest == nil && !draft.replaceLatest(with: "First"), "no correction on an empty draft")
    check(draft.append("First") && draft.append(" new nick"), "add two phrases")
    check(draft.latest == " new nick", "omit only the automatic separator")
    check(draft.replaceLatest(with: " Nunik") && draft.text == "First  Nunik", "keep the caller's leading space")
    check(draft.replaceLatest(with: "Nunik Co") && draft.text == "First Nunik Co", "keep the separator")
    check(draft.append("\n") && draft.latest == nil, "newline is never a correction target")
    check(!draft.replaceLatest(with: "No") && draft.text == "First Nunik Co\n", "do not replace a newline")
    check(draft.append("a") && draft.replaceLatest(with: "B") && draft.text == "First Nunik Co\nB", "correction after newline")
    for expected in ["First Nunik Co\na", "First Nunik Co\n", "First Nunik Co", "First  Nunik", "First  new nick", "First", ""] {
        draft.undo()
        check(draft.text == expected, "undo edits and appends in reverse order")
    }
    check(!draft.canUndo && draft.canRedo, "undo down to empty")
    for expected in ["First", "First  new nick", "First  Nunik", "First Nunik Co", "First Nunik Co\n", "First Nunik Co\na", "First Nunik Co\nB"] {
        draft.redo()
        check(draft.text == expected, "redo edits and appends in order")
    }
    check(!draft.canRedo, "redo exhausted")
    draft.undo()
    for invalid in ["", "a", "\n", "one\rtwo", "a\u{2028}b", "a\u{0}b"] {
        check(!draft.replaceLatest(with: invalid) && draft.latest == "a" && draft.canRedo, "invalid edits preserve redo")
    }
    check(draft.replaceLatest(with: "C") && !draft.canRedo, "branch with a correction")
    draft.undo()
    check(draft.append("new") && !draft.canRedo && draft.text == "First Nunik Co\na new", "branch with an append")
    draft = Draft()
    check(draft.append(String(repeating: "x", count: 9_997)) && draft.append("Z"), "near UTF-16 limit")
    check(draft.replaceLatest(with: "🦘") && draft.text.utf16.count == 10_000, "correction fits exactly")
    check(!draft.replaceLatest(with: "🦘!") && draft.latest == "🦘", "reject overflowing correction")
    draft.undo()
    check(draft.latest == "Z", "rejected edit does not affect history")
    draft = Draft()
    for _ in 0..<500 { _ = draft.append("x") }
    check(!draft.append("no") && draft.replaceLatest(with: "y") && draft.latest == "y", "correction consumes no phrase slot")
    for n in 1...105 { _ = draft.replaceLatest(with: String(n)) }
    for _ in 0..<100 { draft.undo() }
    check(draft.latest == "5", "bounded correction history retains latest hundred edits")
    draft.undo()
    check(draft.latest == "x", "old correction eviction preserves phrase undo")
    for _ in 0...100 { draft.redo() }
    check(draft.latest == "105" && !draft.canRedo, "redo after history eviction")
}

private func checkDriveDraftEdits() {
    check(DriveDraftEdit.parse("Make a note, Open Chrome!") == .add("Open Chrome!"), "note stays literal")
    check(DriveDraftEdit.parse("Restore draft.") == .redo, "spoken restore")
    check(DriveDraftEdit.parse("Add to draft Open Chrome!") == .add("Open Chrome!"), "keep app command literal")
    check(DriveDraftEdit.parse("Replace last phrase with Hey,   Sam.") == .replace("Hey,   Sam."), "preserve replacement punctuation")
    check(DriveDraftEdit.parse("UNDO DRAFT.") == .undo && DriveDraftEdit.parse("redo draft") == .redo, "exact draft history")
    for text in ["draft hello", "undo", "add to drafts hello", "replace window", "switch to Finder", "save spelling hi as Hi"] {
        check(DriveDraftEdit.parse(text) == nil, "unrelated commands remain separate")
    }
    for text in ["add to draft", "add to draft !", "replace last phrase", "replace last phrase with ",
                 "undo draft and send", "redo draft! now", "change x to y to z", "change Friday",
                 "add to draft a\nb", "replace last phrase with A\u{202E}b", "add to draft \u{200B}hello",
                 "add to draft " + String(repeating: "🦘", count: 501)] {
        check(DriveDraftEdit.parse(text) == .invalid, "reject malformed draft edits")
    }
    check(DriveDraftEdit.parse("add to draft " + String(repeating: "🦘", count: 500)) == .add(String(repeating: "🦘", count: 500)), "exact speech limit")
    let change = Vocabulary.Entry(heard: "new nick", spelling: "Nunik", saved: false)!
    check(DriveDraftEdit.parse("Change new nick to Nunik.") == .change(change), "parse local correction")
    check(Vocabulary.uniqueCorrection(change, in: "Hi  “NEW  Nick”, Joe!") == "Hi  “Nunik”, Joe!", "change one quoted phrase")
    for text in ["new nick and New Nick", "new nickname", "new, nick", "new\nnick", "new nick\nOther", "new nick@domain.test", "new nick_1", "https://new nick"] {
        check(Vocabulary.uniqueCorrection(change, in: text) == nil, "reject ambiguous or unsafe change")
    }
    let overlapping = Vocabulary.Entry(heard: "go go", spelling: "go", saved: false)!
    check(Vocabulary.uniqueCorrection(overlapping, in: "go go go") == nil, "overlapping matches are ambiguous")
    let same = Vocabulary.Entry(heard: "hello", spelling: "Hello", saved: false)!
    check(Vocabulary.uniqueCorrection(same, in: "Hello!") == nil, "no change leaves history intact")
}

private func checkLastWords() {
    for (noun,count) in [("word",1),("two words",2),("2 words",2),("three words",3),("3 words",3)] {
        check(DriveDraftEdit.parse("Replace last \(noun) with Friday.") == .replaceWords(count,"Friday"), "preserve case, drop dictated terminal punctuation")
        check(DriveDraftEdit.parse("replace the last \(noun) with, open Chrome!") == .replaceWords(count,"open Chrome"), "a spoken command can be literal text")
    }
    for bad in ["replace last word", "replace last word with", "replace last word with .", "replace last word with Sam...",
                "replace last four words with Friday", "replace last word with x\ny", "replace last word with x\u{200B}y",
                "replace last word with " + String(repeating:"a",count:81)] {
        check(DriveDraftEdit.parse(bad) == .invalid,"reject ambiguous or unsafe positional edit")
    }
    check(Vocabulary.replacingLastWords(1,with:"Friday",in:"Friday   “Today!”  ") == "Friday   “Friday!”  ","preserve quotes and spaces")
    check(Vocabulary.replacingLastWords(2,with:"bus stop",in:"Go to (this  shop).") == "Go to (bus stop).","two words in brackets")
    check(Vocabulary.replacingLastWords(3,with:"Jean-Luc O’Brien",in:"Dear Sam and Joe,") == "Dear Jean-Luc O’Brien,","a name can replace three words")
    check(Vocabulary.replacingLastWords(1,with:"Café",in:"Shop shop") == "Shop Café","repeated words are unambiguous by position")
    for text in ["", " ", "Hi 123", "Hi x_y", "Hi a@b.com", "Hi https://example.com", "Hi user-name", "Hi #tag",
                 "Hi \u{200B}name", "Hi\nJoe", "Hi Joe\t", "Hi O’Brien", "Hi 🙂", "Hi name"] {
        check(Vocabulary.replacingLastWords(1,with:"name",in:text) == nil,"never skip an unsafe ending or record a no-op")
    }
    for text in ["Only", "See. Tomorrow", "Hi, Sam", "hi @name today", "a_b today"] {
        check(Vocabulary.replacingLastWords(2,with:"Monday",in:text) == nil,"never cross a boundary or change an identifier")
    }
    for count in [-1,0,4] {
        check(Vocabulary.replacingLastWords(count,with:"Hi",in:"one two three four") == nil,"bounded word count")
    }
    for replacement in ["", "  ", " Sam", "Sam ", "foo.com", "a\nb", "x\u{200B}y", "-Sam", "Sam'", "A--B"] {
        check(Vocabulary.replacingLastWords(1,with:replacement,in:"Hi Jo") == nil,"only plain replacement words")
    }
    let full = String(repeating:"a",count:9_998) + " b"
    check(Vocabulary.replacingLastWords(1,with:"Joe",in:full) == nil,"word replacement respects draft limit")
}
