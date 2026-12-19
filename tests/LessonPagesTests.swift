func checkLessonPages() {
    let empty = LessonPages()
    check(empty.count == 0 && empty.current.isEmpty, "no lesson")
    var short = LessonPages("A short answer.")
    check(short.count == 1 && !short.handle("more") && !short.handle("back"), "keep normal commands for short replies")
    let words = Array(repeating:"note", count:45).joined(separator:" ")
    check(LessonPages(words).count == 1, "exact 45 word boundary")
    let edge = String(repeating:"a",count:450) + " " + String(repeating:"b",count:450)
    var pair = LessonPages(edge)
    let beginning = pair.current
    check(pair.count == 2 && pair.handle("next") && beginning + pair.current == edge, "no empty part between long words")
    check(LessonPages("  ").count == 0, "skip blank replies")
    let title = LessonPages("Start here. Now ask Dr. " + words)
    check(title.current == "Start here. ", "avoid breaking after an abbreviated title")
    let intro = "  Hear that?\n\n"
    var lesson = LessonPages(intro + words + "  Now play.")
    check(lesson.current == intro && lesson.count == 3, "prefer full sentences")
    check(lesson.handle("keep reading") && lesson.current == words + "  ", "long sentence uses word boundary")
    check(!lesson.handle("more information") && !lesson.handle("stop"), "exact navigation only")
    for _ in 0..<200 { _ = lesson.handle("more") }
    check(lesson.index == 2 && !lesson.canGoForward && lesson.current == "Now play.", "rapid More holds last part")
    check(lesson.handle("previous part") && lesson.index == 1, "voice previous part")
    for _ in 0..<200 { _ = lesson.handle("back") }
    check(lesson.index == 0 && !lesson.canGoBack && lesson.current == intro, "rapid Back holds first part")
    for line in ["拍子を数えましょう。", "🧑🏾‍🎨音楽と拍子", "\t👨‍👩‍👧‍👦 café\r\n音楽！  ", " A\u{301}  🥁\n", " “What next?” "] {
        let text = String(repeating:line,count:100)
        var pages = LessonPages(text)
        var result = ""
        for _ in 0..<pages.count {
            check(pages.current.split(whereSeparator: \.isWhitespace).count <= 45, "at most 45 words")
            check(pages.current.count <= 450, "long unspaced passages fit follow-up context")
            result += pages.current
            _ = pages.handle("next part")
        }
        check(result.utf8.elementsEqual(text.utf8), "exact Unicode and whitespace round trip")
    }
}
