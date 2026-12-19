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
    for kind in DriveWriting.allCases {
        check(kind.format("  ",signature:"Name").isEmpty,"empty source has no draft")
    }
}
