import Foundation

/// A stand-in for Contacts. It reads nothing from this Mac and counts every call.
private final class FakeContacts: EmailContactsLookup, @unchecked Sendable {
    var access: EmailContactsAccess
    var list: [EmailCompose.Candidate]
    var lookups = 0
    init(_ access: EmailContactsAccess, _ list: [EmailCompose.Candidate] = []) { self.access = access; self.list = list }
    func candidates(matching name: String) -> [EmailCompose.Candidate] {
        lookups += 1
        return list
    }
}

func checkEmailCompose() {
    checkEmailParse()
    checkEmailNearMisses()
    checkEmailHostile()
    checkEmailResolution()
    checkEmailContactsBoundary()
    checkEmailPlans()
    checkEmailSubjects()
    checkEmailBodies()
    checkEmailKey()
    checkEmailStages()
    checkEmailFiles()
}

private func person(_ name: String, _ addresses: [String]) -> EmailCompose.Candidate {
    EmailCompose.Candidate(name: name, addresses: addresses)
}

// MARK: parsing

private func expectNew(_ spoken: String, _ recipient: String, _ subject: String?, _ body: String?) {
    let request = EmailCompose.parse(spoken)
    check(request != nil, "parses: \(spoken)")
    check(request?.kind == .new, "new email: \(spoken)")
    check(request?.recipient == recipient, "recipient of: \(spoken)")
    check(request?.subject == subject, "subject of: \(spoken)")
    check(request?.body == body, "body of: \(spoken)")
}

private func checkEmailParse() {
    expectNew("email Sam that Thursday works", "Sam", nil, "Thursday works")
    expectNew("Proxa, email Sam that Thursday works", "Sam", nil, "Thursday works")
    expectNew("proxa email Sam that Thursday works.", "Sam", nil, "Thursday works")
    expectNew("EMAIL SAM THAT YES", "SAM", nil, "YES")
    expectNew("Email Sam Taylor that I will be late", "Sam Taylor", nil, "I will be late")
    expectNew("email Sam about Thursday's meeting", "Sam", "Thursday's meeting", nil)
    expectNew("email Priya about the invoice", "Priya", "the invoice", nil)
    expectNew("send an email to Sam saying Thursday works", "Sam", nil, "Thursday works")
    expectNew("Send an email to Sam Taylor saying I'm running late.", "Sam Taylor", nil, "I'm running late")
    expectNew("send email to Sam saying ok", "Sam", nil, "ok")
    expectNew("write an email to Sam: Thursday works", "Sam", nil, "Thursday works")
    expectNew("write an email to Sam saying hello", "Sam", nil, "hello")
    expectNew("write email to Sam that hello", "Sam", nil, "hello")
    expectNew("write an email to Sam about the budget", "Sam", "the budget", nil)
    expectNew("email sam@example.com that hello", "sam@example.com", nil, "hello")
    expectNew("email sam at example dot com that hello", "sam at example dot com", nil, "hello")
    expectNew("email Jo-Anne O'Brien that ok", "Jo-Anne O'Brien", nil, "ok")
    expectNew("email Sam that the invoice 4471 is due 30 June", "Sam", nil, "the invoice 4471 is due 30 June")
    expectNew("email Sam that we met at 3:30 about it", "Sam", nil, "we met at 3:30 about it")
    let reply = EmailCompose.parse("reply saying Thursday works")
    check(reply?.kind == .reply && reply?.body == "Thursday works" && reply?.recipient == nil, "reply saying")
    let reply2 = EmailCompose.parse("Proxa, reply to this email saying yes please")
    check(reply2?.kind == .reply && reply2?.body == "yes please", "reply to this email saying")
    let long = EmailCompose.parse("email Sam that " + String(repeating: "x", count: 900))
    check(long?.body?.count == 900, "a long body inside the limit is kept")
}

private func checkEmailNearMisses() {
    let misses = ["email is down", "the email from Sam", "email Sam", "email", "email that Thursday works",
                  "email me that I am late", "emails Sam that hello", "I will email Sam that Thursday works",
                  "did you email Sam that hello", "don't email Sam", "email Sam that", "email Sam about",
                  "send an email", "send Sam an email", "write an email", "write an email to Sam", "reply", "reply saying",
                  "reply to Sam saying hello", "my email is sam@example.com", "email the team that hello",
                  "email address list that hello", "email Sam, Thursday works", "emailing Sam that hello",
                  "forward email to Sam", "Proxa, stop", "", "   ", "email a b c d e that hello", "email 123 that hello",
                  "email that is down about Sam", "check my email about Sam", "email is not working that is bad",
                  "send an email to Sam", "write an email to :", "email : hello", "email Sam that ...", "email Sam about ,"]
    for text in misses { check(EmailCompose.parse(text) == nil, "near miss is not an email request: \(text)") }
    for text in misses { check(EmailCompose.decide(text, enabled: true) == .ignore, "decide ignores: \(text)") }
}

private func checkEmailHostile() {
    check(EmailCompose.parse("email Sam%0ABcc:evil@example.com that hi") == nil, "percent in the recipient is refused")
    check(EmailCompose.parse("email sam@example.com,evil@example.com that hi") == nil, "comma inside the recipient is refused")
    check(EmailCompose.parse("email sam@example.com?bcc=evil@example.com that hi") == nil, "query characters in the recipient")
    check(EmailCompose.parse("email Sam<evil@example.com> that hi") == nil, "angle brackets in the recipient")
    check(EmailCompose.parse("email \"Sam\" that hi") == nil, "quotes in the recipient")
    check(EmailCompose.parse("email Sam that " + String(repeating: "x", count: 5000)) == nil, "very long text is refused")
    check(EmailCompose.parse("email Sam about " + String(repeating: "x", count: 200)) == nil, "very long subject is refused")
    let lines = EmailCompose.parse("email Sam that hi\nBcc: evil@example.com")
    check(lines?.body == "hi Bcc: evil@example.com", "a line break becomes a space, never a header line")
    let subjectLines = EmailCompose.parse("email Sam about hi\nTo: evil@example.com")
    check(subjectLines?.subject == "hi To: evil@example.com", "a line break in a subject becomes a space")
    let marks = EmailCompose.parse("email Sam that \u{200F}hello\u{202E}evil\u{2066}")
    check(marks?.body == "helloevil", "direction marks are dropped from the body")
    let marked = EmailCompose.parse("email Sa\u{202E}m that hi")
    check(marked?.recipient == "Sam", "direction marks are dropped from the recipient")
    let tab = EmailCompose.parse("email Sam that a\tb\u{0}c")
    check(tab?.body == "a b c", "controls become spaces")

    let hostile = ["email Sam that hi%0ABcc:evil@example.com", "email Sam that body=x&cc=evil@example.com",
                   "email Sam that hi, Bcc: evil@example.com", "email Sam that ?bcc=evil@example.com",
                   "email Sam that he said \"ok\" & left", "email Sam that 100% sure", "email Sam that hi\nBcc: evil@example.com",
                   "email Sam about subject=x&bcc=evil@example.com", "email Sam about hi%0D%0ABcc: evil@example.com",
                   "email Sam that \u{200F}hi\u{202E} there", "email Sam that mailto:evil@example.com?bcc=x",
                   "email Sam that a;b,c<d>e#f", "email Sam that \u{1F600} caf\u{E9} \u{4F60}\u{597D}"]
    for text in hostile {
        guard let request = EmailCompose.parse(text), let draft = EmailCompose.draft(request, name: "Sam", address: "sam@example.com") else {
            check(false, "hostile text still makes a draft: \(text)")
            continue
        }
        checkUrlIsSafe(draft, text)
    }
}

/// The mailto link carries one recipient, no other header, and exactly the text of the draft.
private func checkUrlIsSafe(_ draft: EmailCompose.Draft, _ label: String) {
    guard let plan = EmailPlan.make(draft) else { check(false, "plan for \(label)"); return }
    let text = plan.url.absoluteString
    let lowered = text.lowercased()
    check(text.hasPrefix("mailto:" + draft.address), "one recipient first: \(label)")
    check(!lowered.contains("%0a") && !lowered.contains("%0d"), "no line break in the link: \(label)")
    check(!text.contains(",") && !text.contains(";") && !text.contains(" ") && !text.contains("\""), "no separator in the link: \(label)")
    check(!text.contains("<") && !text.contains(">") && !text.contains("#"), "no markup or fragment in the link: \(label)")
    let parts = text.dropFirst("mailto:".count).split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
    check(parts.count <= 2 && String(parts[0]) == draft.address, "the path is the one address: \(label)")
    var names: [String] = []
    var subjectValue: String?
    var bodyValue: String?
    if parts.count == 2 {
        for pair in parts[1].split(separator: "&", omittingEmptySubsequences: false) {
            let halves = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            check(halves.count == 2, "each field has a name and a value: \(label)")
            guard halves.count == 2 else { continue }
            names.append(String(halves[0]))
            let value = String(halves[1])
            check(!value.contains("=") && !value.contains("&") && !value.contains("?"), "a value holds no syntax: \(label)")
            if halves[0] == "subject" { subjectValue = value.removingPercentEncoding }
            if halves[0] == "body" { bodyValue = value.removingPercentEncoding }
        }
    }
    check(Set(names).count == names.count, "no field twice: \(label)")
    check(Set(names).isSubset(of: ["subject", "body"]), "only subject and body: \(label)")
    check(!names.contains("cc") && !names.contains("bcc") && !names.contains("to") && !names.contains("from"), "no cc, bcc, to or from: \(label)")
    check(draft.subject.isEmpty ? subjectValue == nil : subjectValue == draft.subject, "subject round trips: \(label)")
    check(draft.body.isEmpty ? bodyValue == nil : bodyValue == draft.body, "body round trips: \(label)")
    if let components = URLComponents(url: plan.url, resolvingAgainstBaseURL: false) {
        check(components.scheme == "mailto" && components.path == draft.address, "URLComponents agrees: \(label)")
        let items = components.queryItems ?? []
        check(items.allSatisfy { $0.name == "subject" || $0.name == "body" }, "URLComponents sees only subject and body: \(label)")
    } else {
        check(false, "URLComponents reads the link: \(label)")
    }
    check(plan.steps.first == .openCompose(text), "the first step opens exactly this link: \(label)")
}

// MARK: resolution

private func checkEmailResolution() {
    let sam = person("Sam Taylor", ["sam@example.com"])
    let samantha = person("Samantha Lee", ["samantha@example.com"])
    let sam2 = person("Sam Jones", ["sjones@example.com"])
    let two = person("Sam Reed", ["reed@example.com", "sam.reed@example.org"])
    let r1 = EmailCompose.resolve(recipient: "Sam", candidates: [sam, samantha])
    check(r1 == .review(name: "Sam Taylor", address: "sam@example.com"), "whole words only: Sam is not Samantha")
    let r2 = EmailCompose.resolve(recipient: "Sam", candidates: [sam, sam2])
    if case .choose(let options) = r2 {
        check(options.map { $0.number } == [1, 2], "numbered from one")
        check(options.map { $0.address } == ["sam@example.com", "sjones@example.com"], "choices keep the order")
    } else { check(false, "two matches ask") }
    let r3 = EmailCompose.resolve(recipient: "Sam Reed", candidates: [two])
    if case .choose(let options) = r3 { check(options.count == 2, "two addresses ask") } else { check(false, "two addresses ask") }
    let r4 = EmailCompose.resolve(recipient: "Nobody", candidates: [sam])
    if case .needAddress(let words) = r4 { check(words.contains("Say or type the address"), "none asks for the address") }
    else { check(false, "none asks for the address") }
    check(EmailCompose.resolve(recipient: "Sam", candidates: []) != .review(name: "", address: ""), "no candidates is not a review")
    let exact = EmailCompose.resolve(recipient: "Sam Taylor", candidates: [sam, person("Sam Taylor Jones", ["stj@example.com"])])
    check(exact == .review(name: "Sam Taylor", address: "sam@example.com"), "an exact full name wins")
    let bad = person("Sam Bad", ["not an address", "sam@@example.com", "sam@example"])
    check(EmailCompose.resolve(recipient: "Sam Bad", candidates: [bad]) != .review(name: "Sam Bad", address: "not an address"), "bad addresses are ignored")
    if case .needAddress = EmailCompose.resolve(recipient: "Sam Bad", candidates: [bad]) { check(true, "only bad addresses means none") }
    else { check(false, "only bad addresses means none") }
    let mixed = person("Sam Mixed", ["bad", "mixed@example.com"])
    check(EmailCompose.resolve(recipient: "Sam Mixed", candidates: [mixed]) == .review(name: "Sam Mixed", address: "mixed@example.com"), "one good address of two proceeds")
    let twin = person("Sam Taylor", ["SAM@example.com"])
    check(EmailCompose.resolve(recipient: "Sam", candidates: [sam, twin]) == .review(name: "Sam Taylor", address: "sam@example.com"), "the same address twice counts once")
    check(EmailCompose.resolve(recipient: "zoe", candidates: [person("Zo\u{EB} Park", ["zoe@example.com"])]) == .review(name: "Zo\u{EB} Park", address: "zoe@example.com"), "accents and case are ignored")
    var crowd: [EmailCompose.Candidate] = []
    for index in 1...10 { crowd.append(person("Sam \(index)", ["s\(index)@example.com"])) }
    if case .needAddress(let words) = EmailCompose.resolve(recipient: "Sam", candidates: crowd) { check(words.contains("Too many"), "ten matches ask for the address") }
    else { check(false, "ten matches ask for the address") }
    var nine: [EmailCompose.Candidate] = []
    for index in 1...9 { nine.append(person("Sam \(index)", ["s\(index)@example.com"])) }
    if case .choose(let options) = EmailCompose.resolve(recipient: "Sam", candidates: nine) { check(options.count == 9, "nine matches are numbered") }
    else { check(false, "nine matches are numbered") }
    // Spoken and typed literal addresses are validated strictly and never need Contacts.
    check(EmailCompose.resolve(recipient: "sam@example.com", candidates: []) == .review(name: "sam@example.com", address: "sam@example.com"), "typed address")
    check(EmailCompose.resolve(recipient: "sam at example dot com", candidates: []) == .review(name: "sam@example.com", address: "sam@example.com"), "spoken address")
    check(EmailCompose.resolve(recipient: "sam dot smith at example dot co dot uk", candidates: []) == .review(name: "sam.smith@example.co.uk", address: "sam.smith@example.co.uk"), "spoken dots")
    check(EmailCompose.resolve(recipient: "sam plus work at example dot com", candidates: []) == .review(name: "sam+work@example.com", address: "sam+work@example.com"), "spoken plus")
    let invalid = ["sam@example", "@example.com", "sam@@example.com", "sam@example.com evil@example.com", "sam smith at example dot com",
                   "sam@example.com,evil@example.com", "sam@exa mple.com", "sam@-example.com", "sam@example..com", ".sam@example.com",
                   "sam.@example.com", "sam@example.c", "sam@example.123", "s\u{E4}m@example.com", "sam@example.com%0ABcc:x@example.com",
                   "sam at dot com", "dot at example dot com", "sam at example dot", "\"sam\"@example.com", "sam@example.com;x@example.com"]
    for text in invalid {
        if case .needAddress = EmailCompose.resolve(recipient: text, candidates: [sam]) { check(true, "invalid address refused: \(text)") }
        else { check(false, "invalid address refused: \(text)") }
    }
    check(EmailCompose.validAddress("a.b_c+d-e@sub.example.com.au"), "a plain address is valid")
    check(!EmailCompose.validAddress(String(repeating: "a", count: 65) + "@example.com"), "a long local part is refused")
    check(!EmailCompose.validAddress("sam@" + String(repeating: "a", count: 64) + ".com"), "a long label is refused")
    // Choosing by number.
    let options = [EmailCompose.Option(number: 1, name: "A", address: "a@example.com"),
                   EmailCompose.Option(number: 2, name: "B", address: "b@example.com")]
    check(EmailCompose.pick("two", from: options)?.address == "b@example.com", "pick by word")
    check(EmailCompose.pick("Proxa, number 1", from: options)?.address == "a@example.com", "pick by digit")
    check(EmailCompose.pick("3", from: options) == nil && EmailCompose.pick("one two", from: options) == nil, "pick refuses a number out of range or two words")
    check(EmailCompose.pick("the first one please", from: options) == nil, "pick is exact")
}

private func checkEmailContactsBoundary() {
    let request = EmailCompose.Request(kind: .new, recipient: "Sam", subject: nil, body: "hi")
    for access in [EmailContactsAccess.notAsked, .denied, .restricted] {
        let fake = FakeContacts(access, [person("Sam Taylor", ["sam@example.com"])])
        let result = EmailCompose.lookup(request, using: fake)
        check(fake.lookups == 0, "Contacts is never read when access is \(access)")
        if case .needAddress(let words) = result {
            check(words.contains("Say or type the address"), "plain words when access is \(access)")
            check(words.contains("Contacts"), "says Contacts when access is \(access)")
        } else { check(false, "asks for an address when access is \(access)") }
    }
    let allowed = FakeContacts(.allowed, [person("Sam Taylor", ["sam@example.com"])])
    check(EmailCompose.lookup(request, using: allowed) == .review(name: "Sam Taylor", address: "sam@example.com"), "allowed access resolves")
    check(allowed.lookups == 1, "one lookup")
    let literal = EmailCompose.Request(kind: .new, recipient: "sam@example.com", subject: nil, body: "hi")
    let untouched = FakeContacts(.allowed, [])
    _ = EmailCompose.lookup(literal, using: untouched)
    check(untouched.lookups == 0, "a typed address never reads Contacts")
    let spoken = EmailCompose.Request(kind: .new, recipient: "sam at example dot com", subject: nil, body: "hi")
    _ = EmailCompose.lookup(spoken, using: untouched)
    check(untouched.lookups == 0, "a spoken address never reads Contacts")
    check(EmailCompose.unavailable(.notAsked, name: "Sam").contains("Settings"), "not asked points at Settings")
    check(EmailCompose.unavailable(.allowed, name: "Sam").isEmpty, "allowed has no complaint")
}

// MARK: plans

private func checkEmailPlans() {
    let spoken = ["email Sam that Thursday works", "email Sam about Thursday", "send an email to Sam saying hi",
                  "write an email to Sam: hello", "email sam@example.com that hello", "email Sam that Bcc: evil@example.com",
                  "email Sam that hi\nBcc: x@example.com", "email Sam that send it now and press Send", "email Sam about Send",
                  "email Sam that please click Send on the draft"]
    var plans = 0
    for text in spoken {
        guard let request = EmailCompose.parse(text), let draft = EmailCompose.draft(request, name: "Sam", address: "sam@example.com"),
              let plan = EmailPlan.make(draft) else { check(false, "plan for \(text)"); continue }
        plans += 1
        checkPlanNeverSends(plan, text)
        checkUrlIsSafe(draft, text)
        check(plan.steps.first.map { if case .openCompose = $0 { return true } else { return false } } == true, "opens compose first: \(text)")
    }
    check(plans == spoken.count, "every request made a plan")
    check(EmailPlan.FinalState.allCases == [.waitingForYou], "the only final state is waiting for you")
    check(EmailPlan.FinalState.waitingForYou.words.contains("press Send yourself"), "the final state tells the person to send")
    let draft = EmailCompose.Draft(name: "Sam", address: "sam@example.com", subject: "Thursday", body: "Thursday works")
    let labels = EmailPlan.make(draft)?.steps.map { $0.label } ?? []
    check(labels == ["Open a new email in your mail app", "Fill in To", "Fill in Subject", "Fill in Body"], "the steps in order")
    let bare = EmailCompose.Draft(name: "Sam", address: "sam@example.com", subject: "", body: "")
    check(EmailPlan.make(bare)?.steps.count == 2, "no subject or body means no fill steps for them")
    check(EmailPlan.make(bare)?.url.absoluteString == "mailto:sam@example.com", "an empty draft is only the address")
    let wrong = EmailCompose.Draft(name: "x", address: "sam@example.com,evil@example.com", subject: "", body: "")
    check(EmailPlan.make(wrong) == nil, "a plan refuses an address that is not one valid address")
    let injected = EmailCompose.Draft(name: "x", address: "sam@example.com?bcc=evil@example.com", subject: "", body: "")
    check(EmailPlan.make(injected) == nil, "a plan refuses an address with a query")
    check(EmailPlan.encode("a b&c=d%e\n\u{200F}") == "a%20b%26c%3Dd%25e%0A%E2%80%8F", "strict encoding")
    check(EmailPlan.encode("AZaz09-._~") == "AZaz09-._~", "unreserved characters are kept")
}

private func checkPlanNeverSends(_ plan: EmailPlan, _ label: String) {
    check(plan.finalState == .waitingForYou, "waiting for you at the end: \(label)")
    for step in plan.steps {
        check(!step.label.lowercased().contains("send") && !step.label.lowercased().contains("submit"), "no send step: \(label)")
        switch step {
        case .openCompose(let link): check(link.hasPrefix("mailto:"), "only a mailto link is opened: \(label)")
        case .fillTo, .fillSubject, .fillBody: check(true, "a fill step")
        }
    }
}

// MARK: subjects and bodies

private func checkEmailSubjects() {
    let table: [(String, String)] = [
        ("Thursday works", "Thursday works"),
        ("Thursday works. Let me know", "Thursday works"),
        ("thursday works, see you then", "Thursday works"),
        ("I can do Thursday at 3.30 pm, does that suit you", "I can do Thursday at 3.30 pm"),
        ("one two three four five six seven eight nine ten", "One two three four five six seven eight"),
        ("ok.", "Ok"),
        ("Does Thursday work? I am free", "Does Thursday work?"),
        ("Great news!", "Great news!"),
        ("He said \"ok\" and left", ""),
        ("", ""),
        ("...", ""),
        ("Invoice 4471 is due 30 June", "Invoice 4471 is due 30 June"),
        ("Hi Sam. The invoice is due", "Hi Sam"),
        ("Sorry\nBcc: x@example.com", "Sorry Bcc"),
        ("yes", "Yes")
    ]
    for (body, expected) in table { check(EmailCompose.suggestSubject(from: body) == expected, "subject suggestion for: \(body)") }
    for (body, _) in table {
        let suggestion = EmailCompose.suggestSubject(from: body)
        check(!suggestion.hasSuffix(".") && suggestion.split(separator: " ").count <= 8, "subject rule holds for: \(body)")
    }
    let request = EmailCompose.parse("email Sam that Thursday works")!
    check(EmailCompose.draft(request, name: "Sam", address: "sam@example.com")?.subject == "Thursday works", "a subject is suggested when none is spoken")
    let spokenSubject = EmailCompose.parse("email Sam about thursday's meeting.")!
    let made = EmailCompose.draft(spokenSubject, name: "Sam", address: "sam@example.com")
    check(made?.subject == "Thursday's meeting" && made?.body == "", "a spoken subject is used, capitalised, with no full stop")
    check(EmailCompose.draft(request, name: "Sam", address: "nope") == nil, "no draft for an invalid address")
}

private func checkEmailBodies() {
    let bodies = ["um hi Priya the invoice 4471 is $12,450 and due 30 June", "please send the signed copy to accounts@nunik.co by Friday 14 March",
                  "read it at https://nunik.co/proposal and um it looks good", "he said \"do not pay yet\" so wait", "we did not agree on 5 May",
                  "call me on 0412 345 678 after 5 pm", "the code is #4471 and the handle is @nunik", "I will not be there, but Jo will",
                  "uh thanks Marcus for the 3 quotes", "Dr Um will see you at 9:30 on 2 July", "half of the 100% is done"]
    for text in bodies {
        guard let request = EmailCompose.parse("email Sam that " + text),
              let draft = EmailCompose.draft(request, name: "Sam", address: "sam@example.com") else { check(false, "body for: \(text)"); continue }
        check(ProtectedTokens.sameFacts(text, draft.body), "protected tokens unchanged: \(text)")
        check(!draft.body.isEmpty, "a body is kept: \(text)")
        check(EmailCompose.shape(text) == draft.body, "shape is the body: \(text)")
    }
    check(EmailCompose.shape("") == "", "an empty body stays empty")
    check(EmailCompose.shape("um hello") == "Hello", "filler is removed and the start is capitalised")
    check(EmailCompose.shape("a\nb") == "A b", "line breaks are not kept in a spoken body")
    check(EmailCompose.shape("sam@example.com") == "sam@example.com", "an address in a body is untouched")
    let edited = EmailCompose.Draft(name: "Sam", address: "sam@example.com", subject: "Hi", body: "Hello")
    let good = EmailCompose.edited(edited, to: "jo@example.com", subject: "New\nsubject", body: "Line one\r\nLine two\n\n\n\nLine three")
    check(good.0?.address == "jo@example.com" && good.0?.subject == "New subject", "an edit keeps one address and one line subject")
    check(good.0?.body == "Line one\nLine two\n\nLine three", "an edit may keep line breaks in the body")
    check(EmailCompose.edited(edited, to: "a@example.com,b@example.com", subject: "", body: "").0 == nil, "an edit refuses two recipients")
    check(EmailCompose.edited(edited, to: "a@example.com b@example.com", subject: "", body: "").0 == nil, "an edit refuses a space between addresses")
    check(EmailCompose.edited(edited, to: "", subject: "", body: "").1 != nil, "an edit with no address says why")
    check(EmailCompose.edited(edited, to: "a@example.com", subject: String(repeating: "x", count: 200), body: "").0 == nil, "an edit refuses a long subject")
    check(EmailCompose.edited(edited, to: "a@example.com", subject: "", body: String(repeating: "x", count: 2000)).0 == nil, "an edit refuses a long body")
    let keepName = EmailCompose.edited(edited, to: "sam@example.com", subject: "Hi", body: "Hello").0
    check(keepName?.name == "Sam", "an unchanged address keeps the name")
}

// MARK: the key

private func checkEmailKey() {
    check(ExperimentalFlags.flag(EmailCompose.key) != nil, "the key is in the table")
    check(EmailCompose.key == "proxa.dictation.email", "the key name")
    check(ExperimentalFlags.flag(EmailCompose.key)?.parent == nil, "no parent: only a mailto link is used")
    check(ExperimentalFlags.flag(EmailCompose.key)?.acts == true, "it acts, so it needs a confirmation")
    let defaults = UserDefaults(suiteName: "proxa.email.test.\(UUID().uuidString)")!
    check(!ExperimentalFlags.effective(EmailCompose.key, defaults), "off by default")
    check(ExperimentalFlags.set(EmailCompose.key, true, defaults) && ExperimentalFlags.effective(EmailCompose.key, defaults), "turns on by itself")
    check(ExperimentalFlags.set(EmailCompose.key, false, defaults) && !ExperimentalFlags.effective(EmailCompose.key, defaults), "turns off")
    let off = EmailCompose.decide("Proxa, email Sam that Thursday works", enabled: false)
    if case .off(let hint) = off {
        check(hint.contains("Email by voice") && hint.contains("Settings"), "the hint names the switch and where it is")
        check(!hint.contains("\u{2014}") && !hint.contains("\u{2013}"), "no long dash in the hint")
    } else { check(false, "key off gives a hint") }
    check(EmailCompose.decide("Proxa, email Sam about lunch", enabled: false) == .off(EmailCompose.offHint), "key off, subject only")
    check(EmailCompose.decide("reply saying yes", enabled: false) == .off(EmailCompose.offHint), "key off, reply")
    check(EmailCompose.decide("email is down", enabled: false) == .ignore, "key off, not an email request")
    check(EmailCompose.decide("open Mail", enabled: false) == .ignore && EmailCompose.decide("open Mail", enabled: true) == .ignore, "other commands are left alone")
    if case .start(let request) = EmailCompose.decide("email Sam that Thursday works", enabled: true) { check(request.recipient == "Sam", "key on starts") }
    else { check(false, "key on starts") }
    if case .reply(let words) = EmailCompose.decide("reply saying yes", enabled: true) { check(words.contains("cannot reply"), "reply says what it cannot do") }
    else { check(false, "reply is explained") }
    let text = (ExperimentalFlags.flag(EmailCompose.key)?.risk ?? "") + (ExperimentalFlags.flag(EmailCompose.key)?.allows ?? "")
    check(text.contains("never press Send") || text.contains("Proxa never does"), "the risk says Proxa never sends")
    check(text.contains("Contacts") && text.contains("default mail app"), "the risk names Contacts and the mail app")
}

// MARK: stages and Stop

private func session(to stage: EmailSession.Stage) -> EmailSession {
    let request = EmailCompose.Request(kind: .new, recipient: "Sam", subject: nil, body: "Thursday works")
    var made = EmailSession(request: request)
    let first = EmailCompose.Option(number: 1, name: "Sam Taylor", address: "sam@example.com")
    let second = EmailCompose.Option(number: 2, name: "Sam Jones", address: "sjones@example.com")
    switch stage {
    case .lookingUp: break
    case .choosing: made.resolved(.choose([first, second]))
    case .askingAddress: made.resolved(.needAddress("Say or type the address."))
    case .reviewing: made.resolved(.review(name: "Sam Taylor", address: "sam@example.com"))
    case .editing:
        made.resolved(.review(name: "Sam Taylor", address: "sam@example.com"))
        made.edit()
    case .opened:
        made.resolved(.review(name: "Sam Taylor", address: "sam@example.com"))
        _ = made.open()
    case .cancelled: made.stop()
    }
    return made
}

private func checkEmailStages() {
    for stage in EmailSession.allStages { check(session(to: stage).stage == stage, "reaches \(stage)") }
    // Stop at every stage ends cancelled, with nothing left that can open.
    for stage in EmailSession.allStages where stage != .opened {
        var made = session(to: stage)
        made.stop()
        check(made.stage == .cancelled, "Stop cancels at \(stage)")
        check(made.draft == nil && made.options.isEmpty, "Stop leaves nothing held at \(stage)")
        check(made.open() == nil, "nothing opens after Stop at \(stage)")
        made.resolved(.review(name: "Sam", address: "sam@example.com"))
        made.choose(EmailCompose.Option(number: 1, name: "Sam", address: "sam@example.com"))
        made.address("sam@example.com")
        made.edit()
        _ = made.applyEdit(to: "sam@example.com", subject: "", body: "")
        check(made.stage == .cancelled && made.open() == nil, "nothing moves after Stop at \(stage)")
    }
    var done = session(to: .opened)
    done.stop()
    check(done.stage == .opened, "Stop after the window is open changes nothing")
    check(done.message == "Your email to Sam Taylor is ready. Check it and press Send yourself.", "the closing words")
    // Open is only possible from the review card, and only once.
    for stage in EmailSession.allStages where stage != .reviewing {
        var made = session(to: stage)
        check(made.open() == nil, "no open from \(stage)")
        check(made.stage == stage, "a refused open changes nothing at \(stage)")
    }
    var once = session(to: .reviewing)
    check(once.open() != nil && once.open() == nil, "open runs once")
    // Moves.
    var choosing = session(to: .choosing)
    check(choosing.message.contains("1, Sam Taylor, sam@example.com") && choosing.message.contains("2, Sam Jones"), "numbered choices are spoken in words")
    choosing.choose(EmailCompose.Option(number: 9, name: "X", address: "x@example.com"))
    check(choosing.stage == .choosing, "a choice that is not offered is refused")
    choosing.choose(choosing.options[1])
    check(choosing.stage == .reviewing && choosing.draft?.address == "sjones@example.com", "choosing goes to review")
    var asking = session(to: .askingAddress)
    asking.address("sam@example.com,evil@example.com")
    check(asking.stage == .askingAddress && asking.message.contains("valid address"), "a bad address stays and says why")
    asking.address("sam at example dot com")
    check(asking.stage == .reviewing && asking.draft?.address == "sam@example.com", "a spoken address goes to review")
    check(asking.draft?.body == "Thursday works" && asking.draft?.subject == "Thursday works", "the draft carries the words")
    var editing = session(to: .editing)
    check(!editing.applyEdit(to: "a@example.com;b@example.com", subject: "", body: ""), "a bad edit is refused")
    check(editing.stage == .editing, "a bad edit stays in the editor")
    check(editing.applyEdit(to: "new@example.com", subject: "New", body: "New body") && editing.stage == .reviewing, "a good edit returns to review")
    check(editing.draft?.address == "new@example.com" && editing.draft?.cardText == "To: new@example.com\nSubject: New\nBody: New body", "the card shows exactly the draft")
    let plan = editing.open()
    check(plan?.url.absoluteString == "mailto:new@example.com?subject=New&body=New%20body", "the opened link is the reviewed draft")
    if let plan { checkPlanNeverSends(plan, "stage plan") }
    var cancelledEdit = session(to: .editing)
    cancelledEdit.cancelEdit()
    check(cancelledEdit.stage == .reviewing, "Cancel in the editor returns to review")
    var lookup = session(to: .lookingUp)
    lookup.resolved(.review(name: "Sam Taylor", address: "bad address"))
    check(lookup.stage == .askingAddress, "a draft that cannot be made asks for the address")
    lookup.resolved(.review(name: "Sam Taylor", address: "sam@example.com"))
    check(lookup.stage == .askingAddress, "a lookup result is taken only while looking up")
}

// MARK: files

private func checkEmailFiles() {
    guard let plist = try? String(contentsOfFile: "apps/macos/Info.plist", encoding: .utf8) else { check(false, "Info.plist is readable"); return }
    check(plist.contains("NSContactsUsageDescription"), "the Info.plist has a Contacts usage description")
    check(!plist.contains("\u{2014}") && !plist.contains("\u{2013}"), "no long dash in the Info.plist")
    for key in ["CFBundleInfoDictionaryVersion", "NSHumanReadableCopyright", "LSApplicationCategoryType"] {
        check(plist.contains(key), "the Info.plist has \(key)")
    }
    check(plist.contains("<string>co.nunik.proxa.local</string>"), "the bundle identifier is unchanged")
    if let entitlements = try? String(contentsOfFile: "apps/macos/Proxa.entitlements", encoding: .utf8) {
        check(entitlements.contains("com.apple.security.personal-information.addressbook"), "the entitlements allow Contacts under the hardened runtime")
        check(entitlements.contains("com.apple.security.device.audio-input"), "the entitlements keep the microphone key")
        check(!entitlements.contains("get-task-allow</key>"), "the entitlements never carry get-task-allow")
    } else { check(false, "the entitlements file is readable") }
    if let script = try? String(contentsOfFile: "tools/release-check.sh", encoding: .utf8) {
        check(script.contains("required_entitlement_keys"), "the release check verifies the entitlement keys the source needs")
    } else { check(false, "the release check script is readable") }
    if let flow = try? String(contentsOfFile: "apps/macos/EmailComposeFlow.swift", encoding: .utf8) {
        check(!flow.contains("requestAccess"), "the flow never requests Contacts access")
        check(!flow.contains("CGEvent") && !flow.contains("AXUIElementPerformAction") && !flow.contains("NSAppleScript"), "the flow presses nothing and scripts nothing")
        check(flow.contains("authorizationStatus"), "the flow reads the authorisation status first")
        check(!flow.contains("\u{2014}") && !flow.contains("\u{2013}"), "no long dash in the flow")
    } else { check(false, "the flow file is readable") }
    if let settings = try? String(contentsOfFile: "apps/macos/EmailContactsSettings.swift", encoding: .utf8) {
        check(settings.contains("requestAccess"), "the Settings button is where access is requested")
    } else { check(false, "the Settings file is readable") }
    if let core = try? String(contentsOfFile: "core/EmailCompose.swift", encoding: .utf8) {
        check(!core.contains("\u{2014}") && !core.contains("\u{2013}"), "no long dash in the core file")
        check(!core.contains("import Contacts") && !core.contains("import AppKit"), "the core file stays pure Foundation")
    } else { check(false, "the core file is readable") }
}
