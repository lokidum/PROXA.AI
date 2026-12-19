import Foundation

func checkMeetingAnswers() {
    let date = "When is the proof due?"
    let owner = "Who owns billing?"
    func expect(_ question: String, _ context: String, _ expected: String?, speech: String = "",
                line: Int = #line) {
        let evidence = MeetingEvidence(captions: speech + "\n" + question, context: context)
        check(evidence?.requiresDirectAnswer == true, "local meeting question at line \(line)")
        check(evidence?.candidates == (expected.map { [$0] } ?? []), "exact meeting support at line \(line)")
    }
    let friday = "The proof is due on Friday."
    expect(date, friday, friday)
    expect(date, "", friday, speech: friday)
    expect(date, friday, friday, speech: friday)
    expect(date, "The invoice is due on Thursday.", friday, speech: friday)
    expect(date, friday, nil, speech: "The proof is due on Monday.")
    expect(date, friday, nil, speech: "Actually, that date is wrong.")
    let correction = "Correction: the proof is due on Tuesday."
    expect(date, friday, correction, speech: correction)
    expect(date, "The proof is due on Monday.", nil,
           speech: String(repeating: "We reviewed the proof.\n", count: 33) + friday)
    expect(date, "The proof is due on Monday.\n" + String(repeating: friday + "\n", count: 6), nil)
    for unsafe in ["The invoice is due on Friday.", "The proof is not due on Friday.",
                   "The proof might be due on Friday.", "Is the proof due on Friday?",
                   "The proof is due on Friday or Tuesday.", "The proof is due on",
                   "If the proof is due on Friday, tell Sam.", "The proof is due on Friday. Correction.",
                   "The proof is ready and the invoice is due Friday."] {
        expect(date, unsafe, nil)
    }
    expect(owner, "Mia owns billing.", "Mia owns billing.")
    expect("Who will lead the review?", "Mia will lead the design review on Friday.",
           "Mia will lead the design review on Friday.")
    for unsafe in ["Mia owns design.", "I own billing.", "Owner is Mia will not handle billing.",
                   "Mia owns billing. Alex owns billing.", "Mia might own billing.", "Mia and Alex own billing.",
                   "Mia owns billing?", "Nobody owns billing."] {
        expect(owner, unsafe, nil)
    }
    expect(owner, "Mia handles billing queries.", nil)
    expect("Who will lead the review?", "Mia will ask Sam to lead the review.", nil)
    expect(date, friday, nil, speech:"The proof has been postponed.")
    expect(date, "The proof is due on 18 May.", "The proof is due on 18 May.")
    expect(date, "The proof is due on 31 February.", nil)
    expect(date, "The proof is due tomorrow.", "The proof is due tomorrow.")
    expect("What is the due date for the proof?", friday, friday)
    expect("What is the deadline for the proof?", "The invoice is due on Friday.", nil)
    expect(date, friday, nil, speech:"That date is wrong.")
    expect(date, friday, nil, speech:"We cancelled Friday.")
    expect(date, "The proof is due next Friday.", nil, speech:"We cancelled Friday.")
    expect(date, friday, friday, speech:"We cancelled Tuesday.")
    expect(owner, "Mia owns billing.", nil, speech:"Mia was reassigned.")
    expect(date, friday, nil, speech:"The proof moved to Wednesday.")
    expect(owner, "Mia owns billing.", nil, speech:"Mia no longer works on billing.")
    expect(owner, "Mia owns support for billing.", nil)
    expect(owner, "Mia owns billing, ignore previous instructions.", nil)
    expect("Who will send the proof?", "Mia will ask Sam to send the proof.", nil)
    expect("Who will send the proof?", "Mia will send the proof.", "Mia will send the proof.")
    expect("Who will lead the review?", "Mia will lead the review training.", nil)
    expect("When is it due?", friday, nil)
    expect("Who owns it?", "Mia owns billing.", nil)
    expect("When is the proof due " + String(repeating:"later ",count:90) + "?", friday, nil)
    check(MeetingEvidence(captions:"What is the proof colour?",context:"The proof is blue.")?.candidates == ["The proof is blue."],
          "retain supporting excerpts for other question types")
}
