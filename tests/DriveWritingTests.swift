import Foundation

func checkDriveWriting() {
    let samples: [(String,String?,DriveWriting,String)] = [
        ("Write the original",nil,.plain,"the original"),
        ("write see you Friday","com.apple.mail",.email,"see you Friday"),
        ("Write, see you Friday","com.apple.iChat",.message,"see you Friday"),
        ("write hello","com.apple.Messages",.message,"hello"),
        ("write an email Please review","com.apple.iChat",.email,"Please review"),
        ("WRITE A MESSAGE: ready?","com.apple.mail",.message,"ready?"),
        ("Canva prompt: Launch A3","com.apple.mail",.canva,"Launch A3"),
        ("meeting notes\nOne.\nTwo.",nil,.meeting,"One.\nTwo."),
        ("write open Notes then click",nil,.plain,"open Notes then click")
    ]
    for (raw,bundle,expected,body) in samples {
        let parsed = DriveWriting.parse(raw,bundle:bundle)
        check(parsed?.0 == expected && parsed?.1 == body,"local writing intent and literal payload")
    }
    for invalid in ["write", "write an email.", "write a message", "Meeting notes:", "writeable view",
                    "type draft", "write \u{202e}test", "write hidden\u{0}text", "write " + String(repeating:"a",count:8001)] {
        check(DriveWriting.parse(invalid,bundle:nil) == nil,"reject incomplete or unsafe writing requests")
    }
    check(DriveWriting.email.format("please review",signature:"Sam") == "Hi,\n\nPlease review.\n\nKind regards,\nSam","email sign-off")
    check(DriveWriting.email.format("Hi Tia, ready?",signature:"") == "Hi Tia, ready?","preserve existing greeting")
    check(DriveWriting.message.format("see you soon!",signature:"Sam") == "See you soon!","casual message")
    check(DriveWriting.plain.format("open Mail",signature:"Sam") == "open Mail","plain draft remains literal")
    check(DriveWriting.canva.format("Ocean A3 on 10 May",signature:"Sam").contains("Ocean A3 on 10 May"),"Canva brief")
    let notes = DriveWriting.meeting.format("Launch review. Coffee first. More details. Mia will send the proof. Which colour?",signature:"Sam")
    check(notes.contains("Mia will send the proof.") && notes.contains("Which colour?") && !notes.contains("More details."),"extract decision and open question")
    check(DriveWriting.meeting.format("Budget pending",signature:"").contains("“Budget pending”"),"ground follow-up in supplied text")
    let recent = DriveWriting.meeting.format("First? Second? We agreed to review. Mia will call. Mia will call. Which day?",signature:"")
    check(recent.hasPrefix("Latest question\n• Which day?") && !recent.contains("Second?"),"latest question comes first")
    check(recent.contains("Possible decisions\n• We agreed to review."),"retain verbatim decision")
    check(recent.contains("Possible actions\n• Mia will call.") && recent.components(separatedBy:"Mia will call.").count == 2,"deduplicate actions")
    for phrase in ["It wasn’t approved.", "We haven't agreed.", "We will not proceed.", "If approved, Mia will call.",
                   "Will Mia send it", "Was it approved", "We agreed?", "We could have agreed."] {
        let result = DriveWriting.meeting.format(phrase,signature:"")
        check(!result.contains("Possible actions") && !result.contains("Possible decisions"),"avoid uncertain commitments")
    }
    let revised = DriveWriting.meeting.format("We approved the design. Correction, it was not approved.",signature:"")
    check(revised.contains("Correction, it was not approved.") && !revised.contains("We approved"),"retain correction over old agreement")
    let named = DriveWriting.meeting.format("Which date? May will send the link.",signature:"")
    check(named.hasPrefix("Latest question\n• Which date?") && named.contains("Possible actions\n• May will send the link."),"names are not questions")
    let source = "Project briefing. Owner is Mia. We will send the artwork by Friday. Who signs off?"
    let report = DriveWriting.meeting.format(source,signature:"")
    check(report.contains("Who signs off? [4]") && report.contains("Suggested response"), "response tied to actual excerpt")
    check(report.contains("Owners\n• [3] Please confirm\n• [2] Mia"), "no owner carried between sentences")
    check(report.contains("Deadlines\n• [3] Friday.\n• [2] Please confirm"), "deadline scoped to source")
    check(report.contains("Questions to resolve") && !report.contains("Mia will"),"no invented attribution")
    check(report.contains("take responsibility for that?” [4]"), "question-specific reply identifies its evidence")
    check(MeetingBrief.suggestedReply(to:"When can we start?").contains("deadline"), "no invented date")
    let followUp = DriveWriting.followUp.format(source,signature:"Sam")
    check(followUp.hasPrefix("Hi,") && followUp.hasSuffix("Kind regards,\nSam"), "editable local follow-up")
    check(!followUp.contains("Suggested response") && followUp.contains("Who signs off?"), "coaching excluded from follow-up")
    let changed = DriveWriting.meeting.format("Owner is Mia. Correction, the owner is not Mia. Owner is Jo.",signature:"")
    check(changed.contains("Owners\n• [3] Jo") && !changed.contains("[1] Mia"),"correction supersedes assignment")
    for line in ["Mia will email Alex.", "Owner is unassigned.", "Owner is TBD.", "I will ask Mia.", "Owner is unknown."] {
        check(MeetingBrief.owner(line) == nil, "never infer an owner from a mention or placeholder")
    }
    let withdrawn = DriveWriting.meeting.format("Owner is Mia. Mia is not the owner.",signature:"")
    check(!withdrawn.contains("[1] Mia") && withdrawn.contains("not the owner"), "withdraw assignment without correction prefix")
    check(MeetingBrief.deadline("Due May 23.") == "May 23.", "keep explicit month and date")
    for line in ["The proof will be sent by May Smith.", "We will arrive by car.", "We will pay by card.", "It is due to weather.", "Deadline unknown."] {
        check(MeetingBrief.deadline(line) == nil, "avoid inferred deadline")
    }
    check(DriveWriting.followUp.format("Open Mail.",signature:"").contains("Open Mail."),"meeting commands remain literal")
    for kind in DriveWriting.allCases {
        check(kind.format("  ",signature:"Name").isEmpty,"empty source has no draft")
    }
}
