import Foundation

func checkMeetingReview() {
    let friday = "The proof is due Friday."
    let approval = "We approved the design."
    let proof = "The proof is due Monday."
    for style in [DriveWriting.meeting, .followUp] {
        func render(_ captions: String) -> String { style.format(captions, signature: "") }
        for (claim, withdrawal) in [
            (friday, "We cancelled Friday."),
            (friday, "The proof has been postponed."),
            ("Owner is Mia.", "Mia was reassigned."),
            (approval, "The design was withdrawn."),
            (approval, "That decision was revoked.")
        ] {
            let result = render(claim + " " + withdrawal)
            check(!result.contains(claim) && result.contains("Check this wording"),
                  "withdrawn commitment excluded from every section")
            check(!result.contains("Possible actions") && !result.contains("Possible decisions") &&
                  !result.contains("Deadlines\n") && !result.contains("Owners\n"), "no withdrawn commitments as facts")
        }
        let correction = render(approval + " " + friday + " Correction: the proof is due Monday.")
        check(correction.contains(approval + " [1]") && !correction.contains("Friday") && correction.contains("Monday"),
              "targeted correction preserves unrelated decisions and original sentence references")
        let scoped = render("We approved the design. The proof is due Friday. The proof was cancelled.")
        check(scoped.contains(approval) && !scoped.contains("Friday"), "targeted withdrawal keeps an unrelated approval")
        let vague = render(friday + " Actually, it is due Monday.")
        check(!vague.contains("Friday") && !vague.contains("Deadlines\n") && vague.contains("Check this wording"),
              "do not assign a vague date correction to a project")
        let conflict = render(friday + " " + proof)
        check(conflict.contains("Check this wording") && !conflict.contains("Deadlines\n") &&
              !conflict.contains("Possible actions") && !conflict.contains("Opening context"),
              "conflicting deadlines need review and do not leak through opening context")
        let sameDay = render("The invoice is due Monday. The proof is due Friday. Correction: the proof is due Monday.")
        check(sameDay.contains("invoice is due Monday") && !sameDay.contains("Friday"),"shared replacement day cannot erase invoice")
        let scopedDate = render("The invoice is due Friday. The proof is due Friday. We cancelled the proof on Friday.")
        check(scopedDate.contains("invoice is due Friday") && !scopedDate.contains("proof is due Friday"),"scope withdrawal by subject first")
        let different = render("The deadline for the invoice is Friday. The deadline for the proof is Monday.")
        check(different.contains("invoice is Friday") && different.contains("proof is Monday"),"subject after deadline marker")
        let ownership = render("Mia owns billing. Mia owns design. Correction: Jo owns billing.")
        check(ownership.contains("Mia owns design") && !ownership.contains("Mia owns billing"),"keep unrelated assignment")
        let decision = render("We approved the design. We deferred the design.")
        check(!decision.contains("We approved") && decision.contains("Check this wording"),"conflicting decision needs review")
        check(!render("We approved the design. We withdrew the design.").contains("We approved"),"active withdrawal")
        let sameActor = render("Mia will send the invoice. Mia will send the proof. Mia will not send the proof.")
        check(sameActor.contains("Mia will send the invoice.") && !sameActor.contains("Mia will send the proof."),
              "same person and verb, only the named task was withdrawn")
        let sharedName = render("Mia will send the invoice. Mia will send the proof. Mia withdrew the proof.")
        check(sharedName.contains("Mia will send the invoice.") && !sharedName.contains("Mia will send the proof."),
              "shared actor does not withdraw unrelated work")
        let mixed = render(friday + " The invoice is due Monday.")
        check(mixed.contains("Friday") && mixed.contains("Monday"), "separate deadlines stay independent")
        let reassigned = render("Owner is Mia. Owner is Jo.")
        check(!reassigned.contains("Owners\n") && reassigned.contains("Check this wording"),
              "unresolved competing owners need review")
        let repeatFact = render(friday + " The proof was cancelled. " + friday)
        check(repeatFact.contains(friday + " [3]") && !repeatFact.contains(friday + " [1]"),
              "a new commitment has its own reference")
        let long = render(friday + " Jo will send the invoice. Lee will review the budget. We cancelled Friday.")
        check(!long.contains(friday) && long.contains("invoice") && long.contains("budget"),
              "withdrawals checked before display limits")
    }
    let transcript = "The proof is due on Friday. When is the proof due?"
    let summary = DriveWriting.meeting.format(transcript, signature: "")
    check(summary.contains("Suggested response\n") && summary.components(separatedBy:"Suggested response\n").last?.contains("The proof is due on Friday.") == true &&
          summary.components(separatedBy:"Suggested response\n").last?.contains("[1]") == true,
          "caption-only answer cites supporting sentence")
    for example in [transcript, approval, friday + " We cancelled Friday."] {
        let email = DriveWriting.followUp.format(example, signature: "Sam")
        check(!email.contains("Suggested response") && !email.contains("Suggested follow-up") &&
              email.hasSuffix("Kind regards,\nSam"), "email omits private coaching and keeps signature")
    }
    var edits = MeetingEdits()
    check(edits.select(.meeting,current:"",template:"Notes") == "Notes","first meeting format")
    check(edits.select(.followUp,current:"Private edit",template:"Email") == "Email","notes stay out of email")
    check(edits.select(.meeting,current:"",template:"Notes") == "Private edit","restore local notes")
    check(edits.select(.followUp,current:"Private edit",template:"New email") == "","respect deliberate deletion")
    check(edits.select(.followUp,current:"Edited email",template:"New signature") == "Edited email","reselect preserves edits")
    edits = MeetingEdits()
    check(edits.isEmpty && edits.select(.followUp,current:"",template:"Fresh") == "Fresh","new review starts clean")
    check(edits.select(.followUp,current:"Fresh",template:"Signed") == "Signed","unedited email accepts updated signature")
}
