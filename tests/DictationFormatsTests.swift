import Foundation

/// The dictation gate's formatter suite: five realistic dictated phrases for each of eight formats, run through
/// the deterministic pipeline. Every case states its expected text and the protected tokens that must come out
/// exactly as they went in (names, numbers, prices, dates, links, addresses, quoted text).
private struct FormatCase {
    let format: WritingFormat
    let context: WritingContext
    let said: String
    let expected: String
    let protected: [String]
}

private func ctx(_ bundle:String? = nil, host:String? = nil, role:String? = "AXTextArea", label:String? = nil,
                 single:Bool = false, buttons:[String] = []) -> WritingContext {
    WritingContext(bundle:bundle, windowTitle:nil, host:host, fieldRole:role, fieldLabel:label,
                   singleLine:single, nearbyButtons:buttons)
}

private func formatCases() -> [FormatCase] {
    let chrome = "com.google.Chrome"
    var list: [FormatCase] = []
    func add(_ format:WritingFormat, _ context:WritingContext, _ said:String, _ expected:String, _ protected:[String]) {
        list.append(FormatCase(format:format, context:context, said:said, expected:expected, protected:protected))
    }
    // Email
    add(.email, ctx("com.apple.mail"),
        "um hi Priya the quote for the Bondi fit out is $12,450 and it is valid until 30 June",
        "Hi Priya the quote for the Bondi fit out is $12,450 and it is valid until 30 June",
        ["Priya", "Bondi", "$12,450", "30 June"])
    add(.email, ctx("com.apple.mail"),
        "uh please send the signed copy to accounts@nunik.co by Friday 14 March",
        "Please send the signed copy to accounts@nunik.co by Friday 14 March",
        ["accounts@nunik.co", "Friday", "14 March"])
    add(.email, ctx("com.microsoft.Outlook"),
        "thanks Marcus I read the proposal at https://nunik.co/proposal and um it looks good",
        "Thanks Marcus I read the proposal at https://nunik.co/proposal and it looks good",
        ["Marcus", "https://nunik.co/proposal"])
    add(.email, ctx(chrome, host:"mail.google.com"),
        "um as discussed invoice 4471 is not overdue",
        "As discussed invoice 4471 is not overdue",
        ["4471", "not"])
    add(.email, ctx("com.apple.mail"),
        "uh the sign said \"No Parking After 6pm\" so we moved the van to Elizabeth Street",
        "The sign said \"No Parking After 6pm\" so we moved the van to Elizabeth Street",
        ["\"No Parking After 6pm\"", "Elizabeth Street"])
    // Message
    add(.message, ctx("com.apple.MobileSMS"),
        "um running 10 minutes late sorry",
        "Running 10 minutes late sorry",
        ["10"])
    add(.message, ctx("com.tinyspeck.slackmacgap"),
        "uh can you send the deck to dana@example.com before 3pm",
        "Can you send the deck to dana@example.com before 3pm",
        ["dana@example.com", "3pm"])
    add(.message, ctx("net.whatsapp.WhatsApp"),
        "ok um I booked a table for 6 at 7:30 on Saturday",
        "Ok I booked a table for 6 at 7:30 on Saturday",
        ["6", "7:30", "Saturday"])
    add(.message, ctx("com.hnc.Discord"),
        "um check this out www.nunik.co it is really good",
        "Check this out www.nunik.co it is really good",
        ["www.nunik.co"])
    add(.message, ctx("com.microsoft.teams2"),
        "uh the the meeting with Tom Nguyen moved to 2:15 not 2:45",
        "The meeting with Tom Nguyen moved to 2:15 not 2:45",
        ["Tom Nguyen", "2:15", "2:45", "not"])
    // Prompt
    add(.prompt, ctx(chrome, host:"chatgpt.com", label:"Message ChatGPT"),
        "um write a 200 word summary of the Sydney Morning Herald article",
        "Write a 200 word summary of the Sydney Morning Herald article",
        ["200", "Sydney Morning Herald"])
    add(.prompt, ctx(chrome, host:"claude.ai"),
        "uh draft a reply to jo@example.com and keep it under 100 words",
        "Draft a reply to jo@example.com and keep it under 100 words",
        ["jo@example.com", "100"])
    add(.prompt, ctx(chrome, host:"canva.com", label:"Describe your idea"),
        "make a poster for Bondi Surf Co um with the text \"Summer Sale\" in blue",
        "Make a poster for Bondi Surf Co with the text \"Summer Sale\" in blue",
        ["Bondi Surf Co", "\"Summer Sale\""])
    add(.prompt, ctx(chrome, host:"gemini.google.com"),
        "um list 3 cafes near 12 George Street that do not serve dairy",
        "List 3 cafes near 12 George Street that do not serve dairy",
        ["3", "12", "George Street", "not"])
    add(.prompt, ctx(chrome, host:"example.com", buttons:["Cancel", "Generate"]),
        "uh explain what happened on 4 July 1776",
        "Explain what happened on 4 July 1776",
        ["4 July 1776"])
    // Document
    add(.document, ctx("com.apple.Notes"),
        "um the budget is $48,000 and the deadline is 1 December",
        "The budget is $48,000 and the deadline is 1 December",
        ["$48,000", "1 December"])
    add(.document, ctx("com.apple.Notes"),
        "uh we agreed not to hire before February",
        "We agreed not to hire before February",
        ["not", "February"])
    add(.document, ctx("com.apple.TextEdit"),
        "um see https://example.com/specs for Priya's notes",
        "See https://example.com/specs for Priya's notes",
        ["https://example.com/specs", "Priya's"])
    add(.document, ctx(chrome, host:"docs.google.com"),
        "the report by Ravi Patel um is due 3 May and the contact is ravi@example.com",
        "The report by Ravi Patel is due 3 May and the contact is ravi@example.com",
        ["Ravi Patel", "3 May", "ravi@example.com"])
    add(.document, ctx("md.obsidian"),
        "meeting with Alex at 9:30 um about \"Project Atlas\"",
        "Meeting with Alex at 9:30 about \"Project Atlas\"",
        ["Alex", "9:30", "\"Project Atlas\""])
    // Literal: exactly as heard
    add(.literal, ctx("com.apple.Terminal"),
        "um git commit dash m fix 3 bugs", "um git commit dash m fix 3 bugs", ["3"])
    add(.literal, ctx("com.microsoft.VSCode"),
        "uh const total equals 4 times $5", "uh const total equals 4 times $5", ["4", "$5"])
    add(.literal, ctx("com.apple.dt.Xcode"),
        "see https://example.com/a?b=1 um", "see https://example.com/a?b=1 um", ["https://example.com/a?b=1"])
    add(.literal, ctx("com.googlecode.iterm2"),
        "ssh admin@example.com um", "ssh admin@example.com um", ["admin@example.com"])
    add(.literal, ctx("com.jetbrains.intellij"),
        "print \"hello um world\"", "print \"hello um world\"", ["\"hello um world\""])
    // Query
    add(.query, ctx(chrome, role:"AXTextField", label:"Address and search bar", single:true),
        "search for um best coffee near 2000 Sydney.", "best coffee near 2000 Sydney", ["2000", "Sydney"])
    add(.query, ctx(nil, role:"AXSearchField"),
        "uh plumber in Parramatta open 24 hours", "plumber in Parramatta open 24 hours", ["Parramatta", "24"])
    add(.query, ctx("com.apple.Spotlight", role:nil),
        "look up um Nunik pricing", "Nunik pricing", ["Nunik"])
    add(.query, ctx("com.apple.Safari", role:"AXTextField", label:"Smart Search field", single:true),
        "um flights from Perth to Sydney on 3 March for $199.", "flights from Perth to Sydney on 3 March for $199",
        ["Perth", "Sydney", "3 March", "$199"])
    add(.query, ctx(chrome, host:"mail.google.com", role:"AXTextField", label:"Search mail", single:true),
        "um from:sam@example.com invoice 4471", "from:sam@example.com invoice 4471", ["sam@example.com", "4471"])
    // Design copy
    add(.designCopy, ctx(chrome, host:"canva.com", label:"Text box"),
        "um Summer Sale 50% off.", "Summer Sale 50% off", ["50%"])
    add(.designCopy, ctx(chrome, host:"canva.com", label:"Heading"),
        "uh Open 7 days from 8am.", "Open 7 days from 8am", ["7", "8am"])
    add(.designCopy, ctx(chrome, host:"www.canva.com", label:"Text"),
        "um Call 0412 345 678 or visit www.nunik.co", "Call 0412 345 678 or visit www.nunik.co", ["0412 345 678", "www.nunik.co"])
    add(.designCopy, ctx(chrome, host:"canva.com", label:"Text"),
        "uh Win a $500 voucher!", "Win a $500 voucher!", ["$500"])
    add(.designCopy, ctx(chrome, host:"design.canva.com", label:"Text"),
        "um Email hello@nunik.co to book", "Email hello@nunik.co to book", ["hello@nunik.co"])
    // Entry
    add(.entry, ctx("com.apple.iCal"),
        "um dentist with Dr Chen at 3pm on Thursday 12 June", "Dentist with Dr Chen at 3pm on Thursday 12 June",
        ["Dr Chen", "3pm", "Thursday", "12 June"])
    add(.entry, ctx("com.apple.reminders"),
        "uh pay the $240 electricity bill by 5 July", "Pay the $240 electricity bill by 5 July", ["$240", "5 July"])
    add(.entry, ctx(chrome, host:"calendar.google.com"),
        "um coffee with Mia at Single Origin on 9 May at 8:15", "Coffee with Mia at Single Origin on 9 May at 8:15",
        ["Mia", "Single Origin", "9 May", "8:15"])
    add(.entry, ctx("com.apple.reminders"),
        "call sam@example.com about order 4471", "Call sam@example.com about order 4471", ["sam@example.com", "4471"])
    add(.entry, ctx("com.apple.iCal", role:"AXTextField", label:"Title", single:true),
        "team standup with Jo and Ali at 9:15", "Team standup with Jo and Ali at 9:15", ["Jo", "Ali", "9:15"])
    return list
}

/// True when a protected token, a fact or a verbatim text came out different from what was said.
private func protectedChange(_ item:FormatCase, _ result:DictationResult, _ text:String) -> Bool {
    var changed = false
    // Every listed protected token survives as the same exact text, and the facts match.
    for token in item.protected where !text.contains(token) { changed = true }
    if !ProtectedTokens.sameFacts(item.said, text) { changed = true }
    if result.format != .literal, !ProtectedTokens.preserved(raw:item.said, shaped:text) { changed = true }
    if result.format == .literal, text != item.said { changed = true }
    return changed
}

func checkDictationFormats() {
    let cases = formatCases()
    var perFormat = [WritingFormat: Int]()
    var changes = 0
    for item in cases {
        let result = DictationPipeline.run(item.said, context:item.context)
        check(result.format == item.format, "format for: " + item.said)
        check(result.shaped == item.expected, "shaped text for: " + item.said)
        check(!result.sensitive && result.transforms.isEmpty, "ordinary field, no style phrase: " + item.said)
        let changed = protectedChange(item, result, result.shaped)
        if changed { changes += 1 }
        check(!changed, "protected tokens unchanged: " + item.said)
        perFormat[item.format, default:0] += 1
    }
    let eight: [WritingFormat] = [.email, .message, .prompt, .document, .literal, .query, .designCopy, .entry]
    for format in eight { check(perFormat[format] == 5, "five cases for " + format.rawValue) }
    check(cases.count == 40 && changes == 0, "forty cases with no protected-token change")
    print("Dictation formats: \(cases.count) cases, \(changes) protected-token changes")
    checkInsertKeepsProtectedTokens(cases)
}

/// The same forty cases through the insert gate. Whatever the gate lets go in must be exactly the shaped text, with
/// the same protected-token check as above. A case in a web page or a protected app must refuse.
private func checkInsertKeepsProtectedTokens(_ cases:[FormatCase]) {
    var inserted = 0
    var refused = 0
    var changes = 0
    for item in cases {
        let result = DictationPipeline.run(item.said, context:item.context)
        let onset = InsertTarget(pid:100, context:item.context)
        guard let held = DictationInsertion(draft:result.shaped, result:result, onset:onset) else { continue }
        var now = InsertField(pid:100, context:item.context)
        now.web = item.context.host != nil
        let decision = held.decide(.insert, enabled:true, now:now, draft:result.shaped)
        var text: String?
        switch decision {
        case .insert(let kept): text = kept
        case .ask(let kept, _): text = kept
        default: text = nil
        }
        guard let text else { refused += 1; continue }
        inserted += 1
        check(text == result.shaped, "the gate inserts the shaped text unchanged: " + item.said)
        if protectedChange(item, result, text) { changes += 1 }
        check(item.context.host == nil, "no web case is inserted: " + item.said)
    }
    check(changes == 0, "no protected token changes through the insert gate")
    check(inserted > 0 && refused > 0 && inserted + refused <= 40, "some cases insert and the rest refuse")
    print("Dictation insert: \(inserted) of \(cases.count) cases pass the gate with \(changes) protected-token changes, \(refused) refused")
}
