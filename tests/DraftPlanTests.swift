func runDraftPlanTests() {
    let plan = DraftPlan.parse("  PLAN  Draft Hello  Nunik!  THEN NeW line then draft My  Caption.  ")!
    check(plan.steps == ["Hello  Nunik!", "\n", "My  Caption."], "preserve phrase case and internal spaces")
    check(plan.combined(skipping: []) == "Hello  Nunik!\nMy  Caption.", "plan line break")
    check(plan.combined(skipping: [1]) == "Hello  Nunik! My  Caption.", "skip break")
    check(plan.combined(skipping: [0, 1]) == "My  Caption.", "one retained phrase")
    for skipped: Set<Int> in [[0], [2], [0, 1, 2], [-1], [3]] {
        check(plan.combined(skipping: skipped) == nil, "reject orphaned breaks, empty plans and invalid skips")
    }
    check(DraftPlan.join([]) == "", "empty staging")
    check(DraftPlan.join(["a", "\n"]) == "a\n", "intermediate staging can end in a break")
    check(DraftPlan.join(["a", "\n", "\n", "b", "c"]) == "a\n\nb c", "paragraph and phrase separators")
    let literal = DraftPlan.parse("plan draft open Finder then draft Stop now then draft press send")!
    check(literal.combined(skipping: []) == "open Finder Stop now press send", "commands stay literal")
    check(DraftPlan.parse("plan draft authentic then draft Athens")?.steps == ["authentic", "Athens"], "whole-word divider only")
    let maximum = String(repeating: "🦘", count: 500)
    let six = "plan " + Array(repeating: "draft " + maximum, count: 6).joined(separator: " then ")
    check(DraftPlan.parse(six)?.steps.count == 6, "six maximum UTF16 phrases")
    for invalid in [
        "", "plan", "draft Hello then draft World", "plan draft hello", "plan draft then draft world",
        "plan new line then draft hello", "plan draft hello then new line", "plan then draft hello then draft world",
        "plan draft hello then then draft world", "plan draft hello then draft world then",
        "plan draft hello then type world", "plan draft hello then stop", "plan open Finder then draft hi",
        "plan draft Hi then new line please then draft Bye", "plan draft hello then draft Wo\nRld",
        "plan draft Hi then draft x\u{202E}y", "plan draft a then draft x\u{2066}y", "plan draft abc\u{200B} then draft xyz",
        "plan draft hello then draft bad\u{2028}line", "plan draft a then draft b\t", "plan draft a then draft " + maximum + "x",
        six + " then draft extra", "plan " + String(repeating:" ", count: 7_000) + "draft a then draft b"
    ] {
        check(DraftPlan.parse(invalid) == nil, "reject ambiguous, unsupported or excessive plan")
    }
    var draft = Draft()
    let combined = plan.combined(skipping: [])!
    check(draft.append("Existing") && draft.append(combined), "commit plan as one phrase")
    check(draft.text == "Existing " + combined, "complete plan visible")
    draft.undo()
    check(draft.text == "Existing", "one undo removes all planned steps")
    draft.redo()
    check(draft.text == "Existing " + combined, "one redo restores the plan")
    check(DraftPlan.parse("plan draft Hi then draft Bye then.") == nil, "reject incomplete spoken step")
    check(plan.editing(2,text:"then open Finder")?.steps.last == "then open Finder", "edits stay literal")
    check(plan.editing(1,text:"no") == nil && plan.editing(-1,text:"no") == nil, "only text steps are editable")
    for invalid in ["", "  ", "A\nB", "\u{202e}x", maximum + "x"] {
        check(plan.editing(0,text:invalid) == nil, "reject invalid step edits")
    }
    let spoken = "Create a plan draft, good morning, then new line, then draft, welcome back."
    check(Command.parse(spoken) == .draftPlan(DraftPlan(steps:["good morning,","\n","welcome back."])), "spoken punctuation and literal comma")
    check(Command.parse("Land draft hello then draft world") == nil, "do not guess a misheard prefix")
    check(Command.parse("Create a plan draft, Hi then open Finder") == nil, "reject unsafe spoken plan")
    for prefix in ["Plan,", "Plan:", "Create a plan,", "Create a plan:", "Create a plan."] {
        check(Command.parse(prefix + " draft Hi then draft Bye") == .draftPlan(DraftPlan(steps:["Hi","Bye"])), "route punctuated prefix")
    }
    var rule = Vocabulary()
    rule.put(Vocabulary.Entry(heard:"World",spelling:"Earth",saved:false)!)
    var multi = Draft()
    let long = String(repeating:"a",count:1000) + "\nWorld"
    check(multi.append(long) && rule.applying(to:long) == nil, "ordinary vocabulary retains its limit")
    let revised = rule.applying(to:long,limit:10000)!
    check(revised.hasSuffix("\nEarth") && multi.replaceLatest(with:revised), "correct long plans")
    check(!multi.replaceLatest(with:"one") && !multi.replaceLatest(with:"x\ny\nz") &&
          !multi.replaceLatest(with:"x\ny\t"), "preserve line count and reject controls")
    multi.undo()
    check(multi.text == long, "undo multiline correction")
}
