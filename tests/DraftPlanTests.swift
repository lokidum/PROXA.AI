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
}
