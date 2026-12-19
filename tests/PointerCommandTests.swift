func checkPointerCommands() {
    let cases: [(String, PointerCommand)] = [
        ("Show pointer.", .show), ("hide mouse", .hide), ("CENTRE POINTER", .centre),
        ("center pointer", .centre), ("pointer here", .here), ("show grid", .grid),
        ("hide grid", .dismissGrid), ("grid five", .cell(5)), ("grid 9", .cell(9)),
        ("move right 100", .move(100, 0)), ("move up", .move(0, 80)),
        ("move left 1 point", .move(-1, 0)), ("move down five hundred", .move(0, -500)),
        ("move pointer up one hundred and twenty-three", .move(0, 123)),
        ("move right forty five points", .move(45, 0)), ("click", .click),
        (" drag left  80! ", .drag(-80, 0)), ("drag right eighty", .drag(80, 0)),
        ("drag down 500", .drag(0, -500)), ("drag up nineteen", .drag(0, 19)),
        ("next screen", .screen)
    ]
    for (phrase, command) in cases {
        check(PointerCommand.parse(phrase) == command, "pointer phrase " + phrase)
        check(PointerCommand.parse("draft " + phrase) == nil, "pointer commands never match a suffix")
        check(PointerCommand.parse(phrase + " and click") == nil, "reject compound pointer commands")
    }
    for bad in ["", "grid", "grid 0", "grid zero", "grid ten", "grid 01", "grid five now",
                "choose five", "click buy", "don't click", "double click", "click!!", "click\n",
                "cl\u{200B}ick", "click\u{202E}", "drag left", "drag up points", "drag up 0",
                "drag up 501", "move up five hundred and one", "drag down -1", "move up +1",
                "move 2", "move right 10.5", "drag 10 right", "move left 1e3",
                "move left 100 then stop", "drag right 9 9", "drag left forty-", "move up and one",
                "drag left " + String(repeating: "1", count: 100)] {
        check(PointerCommand.parse(bad) == nil, "reject invalid pointer input")
    }
}
