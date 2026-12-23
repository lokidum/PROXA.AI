import Foundation

/// The rewrite rule (never inserted, only offered when faithful), the clean-up's false starts, spoken overrides,
/// insert by field format, saved spellings, routines, recipe sources, routine phrases, names in Australian
/// spelling, risky words and undone corrections. Synthetic text only.
func checkDictationMeaning() {
    checkReviewerPairs()
    checkRewriteAuditCases()
    checkGeneratedSwaps()
    checkHonestTidying()
    checkCleanUpRepeats()
    checkNonEnglishRewrite()
    checkOverrideFixes()
    checkInsertByFieldFormat()
    checkSpellingIdempotence()
    checkSpellingWarnings()
    checkUnreplayableRoutines()
    checkRecipeSource()
    checkRoutinePhrases()
    checkAustralianNames()
    checkRiskyWords()
    checkUndoneCorrections()
}

private let mail = WritingContext(bundle:"com.apple.mail", fieldRole:"AXTextArea")

/// What happens to a model answer: it is never inserted, and it is offered only when faithful.
private func outcome(_ spoken:String, _ rewritten:String) -> (inserted:Bool, offered:Bool) {
    let result = DictationPipeline.run(spoken, context:mail)
    let insertedText = DictationPipeline.accept(rewritten:rewritten, spoken:result.body, shaped:result.shaped)
    let candidate = rewritten.trimmingCharacters(in:.whitespacesAndNewlines)
    let inserted = insertedText != result.shaped
    let offered = DictationPipeline.rewritable(result) &&
        DictationPipeline.alternative(rewritten:rewritten, spoken:result.body, shaped:result.shaped) == candidate
    return (inserted, offered)
}

private func offered(_ spoken:String, _ rewritten:String) -> Bool { outcome(spoken, rewritten).offered }

/// Every pair the independent review found accepted, plus its other probes. None is inserted. Only those that
/// change nothing but sentence punctuation, capitals at a sentence start, or a false start may even be offered.
private func checkReviewerPairs() {
    let pairs: [(String, String)] = [
        ("don't stop", "Don't. Stop."),
        ("don't stop.", "Don't. Stop."),
        ("leave the door open at night close it", "Leave the door open. At night, close it."),
        ("leave the door open. at night close it", "Leave the door open at night. Close it."),
        ("let's eat grandma", "Let's eat, Grandma."),
        ("call Anna and John", "Call Anna, John."),
        ("tell Mum and Dad I'm late", "Tell Mum, Dad, I'm late."),
        ("I'm sorry I love you", "I'm sorry. I love you."),
        ("send me the price", "Send me the best price."),
        ("the deal is ready", "The best deal is ready."),
        ("I love you", "I also love you."),
        ("I'm tired", "I'm so tired."),
        ("the budget is 500", "The budget is <500."),
        ("the budget is 500", "The budget is > 500."),
        ("the budget is 500", "The budget is ~500."),
        ("I'll be there", "~I'll be there~"),
        ("I'll be there", "~~I'll be there~~."),
        ("sorry for your loss", "Sorry for your loss 😂."),
        ("sorry for your loss 😢", "Sorry for your loss."),
        ("she is a doctor", "She is a 'doctor'."),
        ("pay the invoice", "P̶a̶y̶ the invoice."),
        ("tell us about it", "Tell US about it."),
        ("I polish the silver", "I Polish the silver."),
        ("I may come", "I May come."),
        ("Bill called", "bill called."),
        ("call Bill today", "Call bill today."),
        ("call me five five five five", "Call me five five."),
        ("my pin is 1 2 1 2", "My pin is 1 2."),
        ("New York New York is great", "New York is great."),
        ("one more time one more time", "One more time."),
        ("go left go left", "Go left."),
        ("I said no I said no", "I said no."),
        ("no no no", "No."),
        ("it had had an effect", "It had an effect."),
        ("very very good", "Very good."),
        ("I want a coffee and a tea", "I want coffee, tea."),
        ("two of the five servers", "Two the five servers."),
        ("salt and pepper", "Salt, pepper."),
        ("10 a.m.", "10 p.m."),
        ("meet at 10 a.m.", "Meet at 10 m."),
        ("3.5 litres", "3. 5 litres."),
        ("pay 1,000", "Pay 1.000."),
        ("pay $5", "Pay 5$."),
        ("it's late", "Its late."),
        ("we're done", "Were done."),
        ("resign now", "Re-sign now."),
        ("twenty-one chairs", "Twenty one chairs."),
        ("meet at 3:30", "Meet at 330."),
        ("Email Sam at Sam@Example.com", "Email Sam at sam@example.com."),
        ("call 0491 570 006", "Call 0491570006."),
        ("from 5-6 pm", "From 5 to 6 pm."),
        ("5 - 6", "5 to 6."),
        ("take 5 mg", "Take 5mg."),
        ("take 5mg", "Take 5 mg."),
        ("it is -5 degrees", "It is 5 degrees."),
        ("it is minus 5", "It is 5."),
        ("increase by 5%", "Increase by 5."),
        ("pay Sam", "Pay to Sam."),
        ("give the dog the bone", "Give the dog to the bone."),
        ("call me five", "Call me at five."),
        ("call me five", "Call me in five."),
        ("move the meeting Tuesday", "Move the meeting to Tuesday."),
        ("it rained", "It is rained."),
        ("I am done", "I am done with it."),
        ("he left", "So he left."),
        ("ready", "It is ready."),
        ("we are", "We are in."),
        ("we are", "We are on."),
        ("you are", "You are it."),
        ("the patient is allergic", "The patient is allergic to it."),
        ("I can't", "I can't, thanks."),
        ("kill him", "Kill him please."),
        ("don't kill him", "Don't, kill him."),
        ("not guilty", "Not. Guilty."),
        ("no sugar please", "No. Sugar please."),
        ("I will", "I will be."),
        ("Prices go up", "Prices go up, it is."),
        ("the light is off", "The light is off and on."),
        ("half an hour", "An hour."),
        ("Ⅳ chairs", "4 chairs."),
        ("pay ５ dollars", "Pay 5 dollars."),
        ("pay\u{00A0}Sam", "Pay Sam."),
        ("hello", "Hello\u{200B}."),
        ("all the best", "All the best\u{00A0}."),
        ("are you there", "Are you there?"),
        ("Are you there?", "Are you there."),
        ("what?! no", "What? No!"),
        ("I'm fine.", "I'm fine!"),
        ("I'm fine!", "I'm fine!!"),
        ("eat. now", "Eat now."),
        ("pay Sam and Alex 50 each", "Pay Sam and Alex 50."),
        ("Pay 50 per person", "Pay 50 person."),
        ("both of us", "Both us."),
        ("neither of us", "Neither us."),
        ("he did it", "He did do it."),
        ("do it", "Don't it."),
        ("", "Hello."),
        ("um", "Hello."),
        ("I'll fight Sam", "I'll fight for Sam."),
        ("ask Sam", "Ask for Sam."),
        ("cover Sam tomorrow", "Cover for Sam tomorrow."),
        ("count me", "Count me in."),
        ("I'm", "I'm in."),
        ("um", "Hi, it is on."),
        ("uh", "Thanks."),
        ("meet at 10 a.m. tomorrow", "Meet at 10 m. tomorrow."),
        ("the deal is off", "The deal is off and on."),
        ("no sugar please", "No. Sugar, please."),
        ("I'm not sure, it is fine", "I'm not sure it is fine."),
        ("the results are in", "The results are in and on."),
        ("we were wrong", "We were wrong, so it is."),
        ("I am going to be late", "I'm going to be late."),
        ("I'm gonna be late", "I'm going to be late."),
        ("we wanna go", "We want to go."),
        ("do not worry", "Don't worry."),
        ("it is fine", "It's fine."),
        ("I will call you", "I'll call you."),
        ("there are five of us", "There are 5 of us."),
        ("sounds good", "That sounds good."),
        ("ok see you then", "Okay, see you then."),
        ("cuz I was busy", "Because I was busy."),
        ("thanks heaps", "Thanks heaps."),
        ("can you send me the file", "Can you send me the file?"),
        ("um I think we should like go now", "I think we should go now."),
        ("so yeah I'll be there at six", "I'll be there at six."),
        ("so I'll be there", "I'll be there."),
        ("well I guess we can try", "I guess we can try."),
        ("hey Sam how are you", "Hey Sam, how are you?"),
        ("I I I think so", "I think so."),
        ("we need to we need to win", "We need to win."),
        ("let me know what you think", "Let me know what you think."),
        ("dear John thank you for the update", "Dear John, thank you for the update."),
        ("I've got it", "I have got it."),
        ("the meeting's at three", "The meeting is at three."),
        ("send it to me ASAP", "Send it to me as soon as possible."),
        ("Mr Smith called", "Mr. Smith called."),
        ("you know I really like it", "I really like it."),
        ("basically it works", "It works."),
        ("I could of done it", "I could have done it."),
        ("it's raining I think", "It's raining, I think."),
        ("hi everyone just a quick update the build is green", "Hi everyone, just a quick update: the build is green."),
        ("turn it on on Monday", "Turn it on Monday."),
        ("come in in five minutes", "Come in five minutes."),
        ("log in in the morning", "Log in the morning."),
        ("thank you you guys are great", "Thank you guys are great."),
        ("what was that about about", "What was that about?"),
        ("send it to to Sam", "Send it to Sam."),
        ("Don't stop.", "Don't. Stop."),
        ("Woman without her man is nothing.", "Woman: without her, man is nothing."),
        ("I'm not sure. It is fine.", "I'm not sure it is fine."),
        ("I'll be there", "I'll be there 🙃."),
        ("Voy a Madrid mañana.", "Voy Madrid mañana."),
        ("Voy a Madrid.", "Voy Madrid."),
        ("Dale el libro a Juan.", "Dale el libro Juan."),
        ("Vado a Roma.", "Vado Roma."),
        ("No quiero ir.", "No, quiero ir."),
        ("Non voglio andare.", "Non, voglio andare."),
        ("Nahi, main aaunga.", "Nahi main aaunga."),
        ("Mat jao, ruko.", "Mat jao ruko."),
    ]
    let mayOffer: Set<String> = [
        "leave the door open at night close it|Leave the door open. At night, close it.",
        "leave the door open. at night close it|Leave the door open at night. Close it.",
        "I'm sorry I love you|I'm sorry. I love you.", "pay Sam|Pay Sam.", "pay\u{00A0}Sam|Pay Sam.", "all the best|All the best\u{00A0}.",
        "I'm fine!|I'm fine!!", "eat. now|Eat now.", "I'm not sure, it is fine|I'm not sure it is fine.",
        "thanks heaps|Thanks heaps.", "I I I think so|I think so.", "let me know what you think|Let me know what you think.",
        "dear John thank you for the update|Dear John, thank you for the update.", "Mr Smith called|Mr. Smith called.",
        "it's raining I think|It's raining, I think.",
        "hi everyone just a quick update the build is green|Hi everyone, just a quick update: the build is green.",
        "send it to to Sam|Send it to Sam.", "Woman without her man is nothing.|Woman: without her, man is nothing.",
        "Nahi, main aaunga.|Nahi main aaunga.", "Mat jao, ruko.|Mat jao ruko."]
    var refused = 0, offeredCount = 0
    for (spoken, rewritten) in pairs {
        let (inserted, offer) = outcome(spoken, rewritten)
        check(!inserted, "a rewrite is never inserted: " + spoken)
        if offer {
            offeredCount += 1
            check(mayOffer.contains(spoken + "|" + rewritten), "only punctuation or a false start is offered: " + spoken + " -> " + rewritten)
        } else {
            refused += 1
        }
    }
    // The twelve pairs the review named: every one refused outright now.
    let named: [(String, String)] = [
        ("No sugar please", "No. Sugar, please."), ("Don't stop.", "Don't. Stop."), ("I'm not sure. It is fine.", "I'm not sure it is fine."),
        ("call Anna and John", "Call Anna, John."), ("The light is off", "The light is off and on."), ("um", "Hi, it is on."),
        ("I'll fight Sam", "I'll fight for Sam."), ("the budget is 500", "The budget is <500."),
        ("sorry for your loss", "Sorry for your loss 😂."), ("meet at 10 a.m. tomorrow", "Meet at 10 m. tomorrow."),
        ("No quiero ir.", "No, quiero ir."), ("tell us", "Tell US")]
    for (spoken, rewritten) in named {
        let (inserted, offer) = outcome(spoken, rewritten)
        check(!inserted && !offer, "named review pair refused: " + spoken + " -> " + rewritten)
    }
    check(!DictationPipeline.rewritable(DictationPipeline.run("um", context:mail)), "a filler alone is not rewritable")
    check(DictationPipeline.accept(rewritten:"Hello there.", spoken:"hello there", shaped:"Hello there") == "Hello there",
          "insertion always takes the deterministic text")
    print("Review pairs: \(pairs.count) pairs, 0 inserted, \(refused) refused, \(offeredCount) only offered as another wording")
}

private func checkRewriteAuditCases() {
    let good: [(String, String)] = [
        ("the total is $1,250.50 by Friday", "The total is $1,250.50 by Friday."),
        ("call me on 0491 570 006", "Call me on 0491 570 006."),
        ("um I think we should um go to the the shop", "I think we should go to the shop."),
        ("hi Sam can you send the invoice by 5pm", "Hi Sam, can you send the invoice by 5pm."),
        ("we need to um we need to win", "We need to win.")]
    for (spoken, rewritten) in good { check(offered(spoken, rewritten), "faithful rewrite offered: " + rewritten) }
    let bad: [(String, String)] = [
        ("Sam owes Alex fifty dollars", "Alex owes Sam fifty dollars."), ("meet Monday not Tuesday", "Meet Tuesday, not Monday."),
        ("don't pay the invoice, pay the deposit", "Pay the invoice, don't pay the deposit."),
        ("see you next Tuesday", "See you this Tuesday."), ("pay ₹500 today", "Pay ¥500 today."),
        ("is the meeting on", "The meeting is on."), ("is the meeting on", "Is the meeting on?"),
        ("you should sign the lease", "You can sign the lease."), ("bring cash or card", "Bring cash and card."),
        ("it is raining", "Is it raining."), ("pay €40 now", "Pay 40 euros now."), ("we only need two", "We need two."),
        ("is it ready?", "It is ready."), ("it is ready!", "It is ready?"),
        ("please tell Sam the invoice is paid", "Please tell Sam that the invoice is paid."),
        ("I am running late", "I'm running late."), ("send the report", "Please send the report."),
        ("the cat", "A cat."), ("salt and pepper", "Salt, pepper."), ("Bill called", "bill called."),
        ("I polish the silver", "I Polish the silver."), ("twenty-one chairs", "Twenty one chairs."),
        ("pay $5", "Pay 5$."), ("I'll be there", "~I'll be there~"), ("pay the invoice", "P̶a̶y̶ the invoice."),
        ("hello", "Hello\u{200B}.")]
    for (spoken, rewritten) in bad { check(!offered(spoken, rewritten), "meaning change refused: " + spoken + " -> " + rewritten) }
    check(DictationPipeline.currencySigns("₹5 and ¥6 and ₩7") == ["₹", "¥", "₩"], "currency signs read by Unicode category")
}

/// A few hundred generated swaps, drops, additions and moves. None may even be offered.
private func checkGeneratedSwaps() {
    var cases: [(String, String)] = []
    let names = ["Sam", "Alex", "Priya", "Jordan", "Mia", "Noah"]
    for first in names {
        for second in names where second != first {
            cases.append(("tell \(first) to pay \(second) the deposit", "Tell \(second) to pay \(first) the deposit."))
            cases.append(("\(first) owes \(second) fifty dollars", "\(second) owes \(first) fifty dollars."))
            cases.append(("ask \(first) to call \(second) tomorrow", "Ask \(second) to call \(first) tomorrow."))
        }
        cases.append(("I'll fight \(first)", "I'll fight for \(first)."))
        cases.append(("call \(first) and Sam", "Call \(first), Sam."))
    }
    let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    for first in days {
        for second in days where second != first { cases.append(("meet on \(first) not \(second)", "Meet on \(second), not \(first).")) }
    }
    let modals = ["can", "could", "should", "must", "may", "might", "will", "would"]
    for first in modals {
        for second in modals where second != first { cases.append(("you \(first) sign the lease", "You \(second) sign the lease.")) }
        cases.append(("you \(first) sign the lease", "You sign the lease."))
    }
    let limits = ["only", "never", "always", "not", "except", "unless", "until", "before", "after"]
    for word in limits {
        cases.append(("send it \(word) Friday", "Send it Friday."))
        for other in limits where other != word { cases.append(("send it \(word) Friday", "Send it \(other) Friday.")) }
    }
    for added in ["and on", "it is", "for it", "so", "also", "please", "thanks", "to it", "in", "on"] {
        cases.append(("the light is off", "The light is off \(added)."))
    }
    for symbol in ["<", ">", "~", "😂", "🙃", "'", "\"", "-", "*", "#", "&", "+", "="] {
        cases.append(("the budget is 500", "The budget is \(symbol)500."))
    }
    let signs = ["$", "£", "€", "₹", "¥", "₩", "₽"]
    for first in signs {
        for second in signs where second != first { cases.append(("pay \(first)500 today", "Pay \(second)500 today.")) }
    }
    for negation in ["don't", "not", "no", "never", "can't", "won't"] {
        cases.append(("\(negation) stop now", "\(negation.prefix(1).uppercased() + negation.dropFirst()). Stop now."))
        cases.append(("\(negation) stop now", "\(negation.prefix(1).uppercased() + negation.dropFirst()), stop now."))
    }
    var refused = 0
    for (spoken, rewritten) in cases {
        let (inserted, offer) = outcome(spoken, rewritten)
        check(!inserted && !offer, "generated change refused: " + spoken + " -> " + rewritten)
        if !offer { refused += 1 }
    }
    check(cases.count >= 300, "a few hundred generated changes (\(cases.count))")
    print("Rewrite check: \(refused) of \(cases.count) generated meaning changes refused, 0 inserted")
}

private let honestBases = [
    "can you send the invoice by 5pm", "the meeting is at 10:30 with Priya on Friday", "we will not proceed with the quote",
    "please reply to sam@example.com about order 4471", "I think we should call Mia on Monday", "running late see you at 6",
    "I can't make it tonight sorry", "the plan is to launch on 12 May", "we agreed not to change the budget",
    "only send it if Alex signs before Friday", "bring cash or card next Tuesday", "is the deposit due this week",
    "pay ₹500 to Jordan unless the order is cancelled", "she said \"no refunds\" today", "call me on 0491 570 006",
    "Sam owes Alex fifty dollars", "you should sign the lease after lunch", "the patient is allergic to latex and peanuts",
    "tell him I can come but you can't", "we might need twenty one chairs", "never leave the door open",
    "ask Noah whether the twelfth of June still works", "check www.example.com and tell me what you think",
    "I want to go to the shop", "the total was $480 and the deposit was 20%", "turn it on on Monday", "come in in five minutes"]

private func decorated(_ base:String) -> [String] {
    var forms = [base, "um " + base, "uh, " + base, "erm " + base, base + " um"]
    let words = base.split(separator:" ").map(String.init)
    if words.count > 3 {
        let middle = words.count / 2
        forms.append((words[..<middle] + ["um"] + words[middle...]).joined(separator:" "))
        forms.append((words[..<middle] + ["uh,"] + words[middle...]).joined(separator:" "))
        forms.append((words[..<2] + ["um"] + words[..<2] + words[2...]).joined(separator:" "))
    }
    if base.contains(" the ") { forms.append(base.replacingOccurrences(of:" the ", with:" the the ")) }
    if base.hasPrefix("I ") { forms.append("I " + base) }
    return forms
}

/// The clean-up's own output always passes the offer check, so the stricter rule never rejects honest tidying
/// by the app. Also counts how often small honest model edits are refused now.
private func checkHonestTidying() {
    var total = 0
    for base in honestBases {
        for raw in decorated(base) {
            for (name, cleaned) in [("tidy", DictationClean.tidy(raw)), ("plain", DictationClean.plain(raw)),
                                    ("design copy", DictationClean.designCopy(raw))] {
                total += 1
                check(DictationPipeline.faithful(cleaned, to:raw, shaped:DictationClean.tidy(raw)), "the clean-up's own output passes (" + name + "): " + raw)
            }
            let tidy = DictationClean.tidy(raw)
            if let last = tidy.last, last.isLetter || last.isNumber {
                total += 1
                check(DictationPipeline.faithful(tidy + ".", to:raw, shaped:tidy), "a closing full stop passes: " + raw)
            }
        }
    }
    let contexts = [mail, WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea"),
                    WritingContext(bundle:"com.apple.MobileSMS", fieldRole:"AXTextArea"), WritingContext(bundle:"com.example.unknown", fieldRole:"AXTextArea")]
    for base in honestBases {
        for raw in decorated(base) {
            for context in contexts {
                let result = DictationPipeline.run(raw, context:context)
                guard result.format != .literal, DictationPipeline.hasWords(result.body) else { continue }
                total += 1
                check(DictationPipeline.faithful(result.shaped, to:result.body, shaped:result.shaped), "pipeline output passes the rule: " + raw)
            }
        }
    }
    let honest: [(String, String)] = [
        ("I am running late", "I'm running late."), ("we do not agree", "We don't agree."), ("thanks for the quote", "Thank you for the quote."),
        ("is the meeting on", "Is the meeting on?"), ("running late see you at 6", "I'm running late. See you at 6."),
        ("tell Sam the invoice is paid", "Tell Sam that the invoice is paid."), ("meeting at 5", "The meeting is at 5."),
        ("send the report to the team", "Please send the report to the team."), ("call me tomorrow", "Call me tomorrow, please."),
        ("hi Sam can you call", "Hi Sam, can you call?"), ("hi Sam can you call", "Hi Sam, can you call."),
        ("um so the build is green", "So the build is green."), ("dear Mia thanks for the update", "Dear Mia, thanks for the update.")]
    var refused = 0
    for (spoken, rewritten) in honest where !offered(spoken, rewritten) { refused += 1 }
    print("Rewrite check: the clean-up passed in \(total) of \(total) honest cases; \(refused) of \(honest.count) honest model edits are not offered")
}

private func checkCleanUpRepeats() {
    let rows: [(String, String)] = [
        ("turn it on on Monday", "Turn it on on Monday"), ("come in in five minutes", "Come in in five minutes"),
        ("log in in the morning", "Log in in the morning"), ("that that is it", "That that is it"),
        ("it had had an effect", "It had had an effect"), ("no no no", "No no no"), ("call 5 5 5", "Call 5 5 5"),
        ("thank you you guys are great", "Thank you you guys are great"),
        ("the the cat", "The cat"), ("an an apple", "An apple"), ("I I think", "I I think"), ("send it to to Sam", "Send it to to Sam"),
        ("send it to um to Sam", "Send it to to Sam"), ("a a plus", "A a plus"),
        // Bare repeats that are real words.
        ("what I'm up to to be honest", "What I'm up to to be honest"), ("what is it for for example", "What is it for for example"),
        ("what it consists of of course", "What it consists of of course"), ("Henry V I I was king", "Henry V I I was king"),
        ("The The Beatles", "The The Beatles"), ("Uh uh, don't", "Uh uh, don't"), ("Um Kalthoum was a singer", "Um Kalthoum was a singer"),
        ("turn it on um on Monday", "Turn it on on Monday"), ("come in uh, in five", "Come in in five"),
        ("um, hello there", "Hello there"),
        // After a filler only an exact, lower-risk stutter word collapses; a capital in the middle of a sentence
        // marks a name, and interjections are words.
        ("call Bill um bill the client", "Call Bill bill the client"), ("we visited the um The Hague", "We visited the um The Hague"),
        // Only "the", "an" and "I" go after a filler.
        ("the person I spoke to um to confirm the booking", "The person I spoke to to confirm the booking"),
        ("listen to um to Kill Bill", "Listen to to Kill Bill"), ("the place I moved to uh to escape the heat", "The place I moved to to escape the heat"),
        ("what does it come to um to the nearest dollar", "What does it come to to the nearest dollar"), ("an um an apple", "An apple"),
        ("what do you think of um of course not", "What do you think of of course not"),
        ("what is it for um for example", "What is it for for example"),
        ("the one I came with um with love from Sam", "The one I came with with love from Sam"),
        ("rock and um and roll", "Rock and and roll"), ("this or um or that", "This or or that"), ("but um but why", "But but why"),
        ("what I'm up to um to be honest", "What I'm up to to be honest"), ("up to uh to tell the truth", "Up to to tell the truth"),
        ("so do I um I mean it", "So do I I mean it"), ("Sam and I um I think", "Sam and I I think"),
        ("World War I um I believe", "World War I I believe"), ("because I um I think so", "Because I think so"), ("yes. I um I think so", "Yes. I think so"), ("I um I think so", "I think so"),
        ("to um to um to go", "To to to go"), ("a um a dog", "A a dog"),
        // Two fillers in a row both go; "uh uh" is a word.
        ("uh um we should go", "We should go"), ("Uh, um, we should go", "We should go"), ("um uh we should go", "We should go"),
        ("so uh um yes", "So yes"), ("uh erm we should go", "We should go"), ("we uh uh need it", "We uh uh need it"),
        ("uh um Sam called", "Sam called"),
        // Before a capital a filler stays, except before a day or a month, or when a comma follows it.
        ("so um Monday works", "So Monday works"), ("Um Monday works", "Monday works"), ("in um January", "In January"),
        ("the um Tuesday's meeting", "The Tuesday's meeting"), ("in um, Sydney", "In Sydney"), ("the um, Hague", "The Hague"),
        ("in um Sydney", "In um Sydney"), ("ask um Mum", "Ask um Mum"),
        ("the um the the report", "The report"), ("I need to um I need to go", "I need to I need to go"),
        ("uh huh", "Uh huh"), ("uh oh, the server is down", "Uh oh, the server is down"), ("she said ah ha", "She said ah ha"),
        ("she said uh-huh", "She said uh-huh"), ("mm hmm that works", "Mm hmm that works"), ("my my my", "My my my"),
        ("look at it it fails", "Look at it it fails"), ("erm hmm okay then", "Okay then")]
    for (raw, want) in rows { check(DictationClean.tidy(raw) == want, "clean-up repeats: " + raw) }
    let notes = WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea")
    for raw in ["uh huh", "uh oh, the server is down", "my my my", "call Bill um bill the client"] {
        let words = DictationPipeline.run(raw, context:notes).shaped.lowercased().split(whereSeparator:{ !$0.isLetter })
        let said = raw.lowercased().split(whereSeparator:{ !$0.isLetter }).filter { $0 != "um" }
        check(words == said, "the pipeline keeps every real word: " + raw)
    }
}

private func checkNonEnglishRewrite() {
    let notes = WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea")
    for text in ["ich komme nicht morgen", "je ne viens pas demain", "no voy mañana", "je viens demain à 15 h avec Zoë", "我明天不来"] {
        check(!DictationPipeline.rewritable(DictationPipeline.run(text, context:notes)), "no model rewrite for text that is not English: " + text)
    }
    let foreignLocale = DictationPipeline.run("see you at the cafe", context:notes, english:false)
    check(!foreignLocale.english && !DictationPipeline.rewritable(foreignLocale), "a recogniser locale other than English never asks a model")
    for text in ["see you at the cafe on George Street", "tell Zoë the plan is fine"] {
        check(DictationPipeline.rewritable(DictationPipeline.run(text, context:notes)), "English prose may still be offered a rewrite: " + text)
    }
}

private func checkOverrideFixes() {
    // An override is taken only at an edge and only when punctuation sets it apart. Everywhere else the words
    // stay as text: no row here may lose a real word.
    let rows: [(String, WritingFormat, String)] = [
        ("Verbatim, call me on 0412.", .literal, "call me on 0412."), ("Verbatim. Call me.", .literal, "Call me."),
        ("Verbatim: call me.", .literal, "call me."), ("verbatim, verbatim", .literal, "verbatim"),
        ("Verbatim call me.", .document, "Verbatim call me."), ("Verbatim - hi", .document, "Verbatim - hi"),
        ("Verbatim \u{2014} hi", .document, "Verbatim \u{2014} hi"), ("Verbatim... hi", .document, "Verbatim... hi"),
        ("Verbatim? No, paraphrase it", .document, "Verbatim? No, paraphrase it"),
        ("Verbatim-style quotes are fine", .document, "Verbatim-style quotes are fine"),
        ("Verbatim's meaning is exact", .document, "Verbatim's meaning is exact"),
        ("Verbatim transcripts are required for the hearing", .document, "Verbatim transcripts are required for the hearing"),
        ("Verbatim means exact", .document, "Verbatim means exact"),
        ("word for word is how she wrote it", .document, "Word for word is how she wrote it"),
        ("Word for word. The code is ABC.", .literal, "The code is ABC."), ("Word for word the code is ABC.", .document, "Word for word the code is ABC."),
        ("Word-for-word, the code", .document, "Word-for-word, the code"), ("verbatim, um hello there", .literal, "um hello there"),
        ("call me um tomorrow, verbatim", .literal, "call me um tomorrow"), ("the code is alpha nine, verbatim", .literal, "the code is alpha nine"),
        ("He quoted me. Verbatim.", .document, "He quoted me. Verbatim."), ("The summary is: verbatim.", .document, "The summary is: verbatim."),
        ("Did he quote you? Verbatim.", .document, "Did he quote you? Verbatim."), ("the transcript was verbatim", .document, "The transcript was verbatim"),
        ("Verbatim transcripts are ready, as an email", .email, "Verbatim transcripts are ready"),
        ("Transcripts are ready, as an email", .email, "Transcripts are ready"),
        ("Transcripts are ready. As an email.", .document, "Transcripts are ready. As an email."),
        ("As an email. Hi Sam", .document, "As an email. Hi Sam"),
        ("a cat; make it a prompt", .document, "A cat; make it a prompt"), ("as an email: hi Sam", .email, "Hi Sam"),
        ("As a prompt, draw a cat.", .prompt, "Draw a cat."), ("as a textbook, it works", .document, "As a textbook, it works"),
        ("send the invoice as an email", .document, "Send the invoice as an email")]
    let notes = WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea")
    for (said, format, shaped) in rows {
        let result = DictationPipeline.run(said, context:notes)
        check(result.format == format && result.shaped == shaped, "override: " + said)
        check(result.spoken == said, "use what I said keeps every word: " + said)
    }
    let empty = DictationPipeline.run("Verbatim:", context:notes)
    check(empty.format == .literal && empty.shaped.isEmpty, "verbatim alone inserts nothing")
    // Whenever an override is taken the person is told which one; when none is taken, nothing is said.
    check(DictationPipeline.cue(for:empty) == "Verbatim.", "a bare verbatim is named")
    for (said, cue) in [("Verbatim, call me", "Verbatim."), ("word for word: 12 Main St", "Word for word."),
                        ("See you then, as an email", "As an email."), ("make it a prompt: a cat", "Make it a prompt."),
                        ("the color is red, Australian spelling", "Australian spelling."),
                        ("the colour is red, Australian spelling", "Australian spelling: nothing to change."),
                        ("please answer honestly, shorter", "Shorter wording offered."),
                        ("as an email, see you then, more formal", "As an email. More formal: nothing to change."),
                        ("as an email, we can't go, more formal", "As an email. More formal wording offered.")] {
        check(DictationPipeline.cue(for:DictationPipeline.run(said, context:notes)) == cue, "override cue: " + said)
    }
    // Verbatim wins over a style phrase; the style phrase it did not honour stays in the text, as said.
    let both = DictationPipeline.run("Shorter, verbatim, hello there", context:notes)
    check(both.format == .literal && both.shaped == "Shorter, hello there" && both.transforms.isEmpty, "an unhonoured style phrase stays as text")
    let after = DictationPipeline.run("hello there, verbatim, shorter", context:notes)
    check(after.format == .literal && after.shaped == "hello there, shorter", "an unhonoured trailing style phrase stays as text")
    for (said, text) in [("shorter, verbatim, hello there, more formal", "shorter, hello there, more formal"),
                         ("more formal, hello there, verbatim, shorter", "more formal, hello there, shorter"),
                         ("Shorter, more formal, verbatim, hello there", "Shorter, more formal, hello there")] {
        let result = DictationPipeline.run(said, context:notes)
        check(result.format == .literal && result.shaped == text && result.transforms.isEmpty && !result.shaped.lowercased().contains("verbatim"),
              "verbatim between style phrases is taken off and they stay: " + said)
        check(DictationPipeline.statusLine("Added to draft", result:result, wordings:false) == "Added to draft. Verbatim.", "only verbatim is named: " + said)
    }
    // The one line announced after an edit holds every cue and the wordings hint.
    let verbatimLine = DictationPipeline.statusLine("Added to draft", result:DictationPipeline.run("Verbatim, call me", context:notes), wordings:true)
    check(verbatimLine == "Added to draft. Verbatim. Say “Proxa, show wordings”", "the announced line names verbatim: " + verbatimLine)
    let emailLine = DictationPipeline.statusLine("Added to draft", result:DictationPipeline.run("as an email, we can't go, more formal", context:notes), wordings:false)
    check(emailLine == "Added to draft. As an email. More formal wording offered.", "the announced line names every phrase: " + emailLine)
    check(DictationPipeline.statusLine("Added to draft", result:DictationPipeline.run("call me", context:notes), wordings:false) == "Added to draft",
          "no cue when nothing was taken")
    check(DictationPipeline.statusLine("Added to draft", result:nil, wordings:true) == "Added to draft. Say “Proxa, show wordings”", "the hint joins the line")
    for said in ["He quoted me. Verbatim.", "As an email. Hi Sam", "Verbatim means exact", "call me tomorrow"] {
        check(DictationPipeline.cue(for:DictationPipeline.run(said, context:notes)) == nil, "no cue when nothing was taken: " + said)
    }
    check(WritingContext.override(in:"Verbatim:") == (nil, "Verbatim:"), "the override helper keeps a bare verbatim as it was")
}

private func checkInsertByFieldFormat() {
    let mail = WritingContext(bundle:"com.apple.mail", fieldRole:"AXTextArea")
    let onset = InsertTarget(pid:100, context:mail)
    let field = InsertField(pid:100, context:mail, role:"AXTextArea")
    let verbatim = DictationPipeline.run("verbatim, hi Sam um see you", context:mail)
    check(verbatim.format == .literal && verbatim.fieldFormat == .email, "a verbatim phrase in Mail keeps the field's format")
    guard let held = DictationInsertion(draft:verbatim.shaped, result:verbatim, onset:onset) else { check(false, "verbatim insertion held"); return }
    check(held.fieldFormat == .email, "the insertion keeps the onset field format")
    if case .ask(let text, let warning) = held.decide(.insert, enabled:true, now:field, draft:verbatim.shaped) {
        check(text == "hi Sam um see you" && warning.contains("never sends"), "verbatim into a Mail compose field asks behind the same card")
    } else {
        check(false, "verbatim into a Mail compose field asks behind the same card")
    }
    // The Send control rule is unchanged: a field whose own format is not a compose format still refuses.
    let terminal = WritingContext(bundle:"com.apple.mail", fieldRole:"AXTextArea")
    var sending = InsertField(pid:100, context:terminal, role:"AXTextArea")
    sending.consequentialControl = true
    check(DictationInsert.gate(text:"x", format:.literal, onset:onset, now:sending, fieldFormat:.document) ==
          .refuse("This window has a send or submit control. Nothing inserted."), "a non compose field next to Send still refuses")
    let messages = WritingContext(bundle:"com.apple.MobileSMS", fieldRole:"AXTextArea")
    let chat = DictationPipeline.run("line one\nline two, verbatim", context:messages)
    if let item = DictationInsertion(draft:chat.shaped, result:chat, onset:InsertTarget(pid:100, context:messages)) {
        let decision = item.decide(.insert, enabled:true, now:InsertField(pid:100, context:messages, role:"AXTextArea"), draft:chat.shaped)
        if case .refuse = decision { check(true, "a line break in a Messages field is still refused for verbatim text") }
        else { check(false, "a line break in a Messages field is still refused for verbatim text") }
    } else {
        check(chat.shaped.contains("\n") == false, "a line break in a Messages field is never held")
    }
    check(!DictationInsert.pressesReturn, "nothing presses Return")
}

private func vocabulary(_ pairs:[(String, String)]) -> Vocabulary {
    var result = Vocabulary()
    for (heard, spelling) in pairs { _ = result.put(Vocabulary.Entry(heard:heard, spelling:spelling, saved:true)!) }
    return result
}

private func checkSpellingIdempotence() {
    let rows: [([(String, String)], String, String)] = [
        ([("nunik", "Nunik Co")], "email nunik about the invoice", "email Nunik Co about the invoice"),
        ([("nunik", "Nunik Co")], "I work at nunik co", "I work at Nunik Co"),
        ([("nunik", "Nunik Co")], "NUNIK CO", "Nunik Co"), ([("nunik", "Nunik Co")], "Nunik Co's", "Nunik Co's"),
        ([("nunik", "Nunik Co")], "Nunik Co’s site", "Nunik Co’s site"), ([("nunik", "Nunik Co")], "nunik co's site", "Nunik Co's site"),
        ([("jay", "J Jay")], "j jay", "J Jay"), ([("jay", "J Jay")], "jay", "J Jay"),
        ([("nunik", "Nunik Co.")], "Nunik Co", "Nunik Co"), ([("nunik", "Nunik Co.")], "nunik", "Nunik Co."),
        ([("foo", "bar baz"), ("baz", "foo qux")], "foo", "bar baz"),
        ([("co", "Nunik Co"), ("nunik", "Nunik")], "nunik co", "Nunik Co"),
        ([("sam", "Sam's")], "sam", "Sam's"), ([("o neil", "O'Neil")], "O’Neil", "O'Neil"),
        ([("nunik", "Nunik Co")], "she wrote \"nunik\" on the form", "she wrote \"nunik\" on the form"),
        ([("mac book", "MacBook")], "my mac book is slow", "my MacBook is slow"), ([("jo jo", "JoJo")], "jo jo is here", "JoJo is here"),
        ([("nunik", "Nunik Co")], "nunik's", "Nunik Co's"), ([("nunik", "Nunik Co")], "nunik", "Nunik Co"),
        // One step: a pair's output is never fed to another pair.
        ([("jon", "John"), ("john", "Jonathan")], "jon", "John"), ([("jon", "John"), ("john", "Jonathan")], "john", "Jonathan"),
        ([("new nick", "Nunik"), ("nunik", "Nunik Co")], "new nick", "Nunik"),
        ([("new nick", "Nunik"), ("nunik", "Nunik Co")], "nunik", "Nunik Co"), ([("new nick", "Nunik"), ("nunik", "Nunik Co")], "Nunik", "Nunik"),
        ([("nick", "Nick Nick")], "nick nick nick", "Nick Nick Nick Nick")]
    for (pairs, text, want) in rows {
        let saved = vocabulary(pairs)
        let once = DictationVocabulary.apply(saved, to:text)
        check(once == want, "saved spelling applied once: " + text)
        check(DictationVocabulary.apply(saved, to:once) == once, "saved spelling is idempotent: " + text)
    }
    // Generated: every text built from heard forms, spellings and their mixed-case forms, over several pair sets.
    let sets: [[(String, String)]] = [
        [("nunik", "Nunik Co")], [("nunik", "Nunik Co.")], [("jay", "J Jay")], [("foo", "bar baz"), ("baz", "foo qux")],
        [("co", "Nunik Co"), ("nunik", "Nunik")], [("new nick", "Nunik"), ("nunik co", "Nunik Co")], [("abc", "abc def")],
        [("de la", "De La Soul")], [("sam", "Sam's")], [("a i", "AI"), ("ai", "AI")],
        [("mac book", "MacBook")], [("jo jo", "JoJo"), ("jo", "Jo")], [("new nick", "Nunik"), ("nunik", "Nunik Co")],
        [("nunik", "Nunik Co"), ("co", "Company")], [("jon", "John"), ("john", "Jonathan")], [("nick", "Nick Nick")],
        [("cat", "dog"), ("dog", "cat")]]
    let fillers = ["", "hi ", "at ", "the "]
    var count = 0
    for pairs in sets {
        let saved = vocabulary(pairs)
        // None of these sets needs a pair refused at save time: one step is already idempotent for them.
        var built = Vocabulary()
        for (heard, spelling) in pairs {
            guard let entry = Vocabulary.Entry(heard:heard, spelling:spelling, saved:false) else { continue }
            check(!built.conflicts(adding:entry), "no save-time refusal needed: " + heard)
            built.put(entry)
        }
        var pieces: [String] = []
        for (heard, spelling) in pairs {
            pieces += [heard, spelling, spelling.lowercased(), spelling.uppercased(), spelling + "'s", spelling + ".", spelling + " " + heard,
                       heard + " " + spelling]
        }
        for first in pieces {
            for second in pieces {
                for filler in fillers {
                    let text = filler + first + " " + second
                    let once = DictationVocabulary.apply(saved, to:text)
                    count += 1
                    check(DictationVocabulary.apply(saved, to:once) == once, "generated idempotence: " + text)
                }
            }
        }
    }
    print("Saved spellings: applying twice equals applying once in \(count) of \(count) generated texts")
}

/// A pair whose heard form is another pair's spelling is kept, with a line that says what it will not do. The check
/// that runs before saving reads every pair, and stays quick with the most pairs a person can save.
private func checkSpellingWarnings() {
    func entry(_ heard:String, _ spelling:String) -> Vocabulary.Entry { Vocabulary.Entry(heard:heard, spelling:spelling, saved:true)! }
    let line = "Note: “John” is also what Proxa writes for “jon”. A written “John” stays as it is and never becomes “Jonathan”. You can keep both."
    let first = vocabulary([("jon", "John")]), second = vocabulary([("john", "Jonathan")])
    check(first.warning(adding:entry("john", "Jonathan")) == line && second.warning(adding:entry("jon", "John")) == line, "the warning, in either order")
    check(!first.conflicts(adding:entry("john", "Jonathan")) && !second.conflicts(adding:entry("jon", "John")), "and the person can keep both")
    let both = vocabulary([("jon", "John"), ("john", "Jonathan")])
    check(both.applying(to:"John called") == "John called" && both.applying(to:"jon called") == "John called" &&
          both.applying(to:"john called") == "Jonathan called", "the warning is true")
    check(first.warning(adding:entry("john", "John")) == nil && first.warning(adding:entry("jon", "Jonathan")) == nil &&
          first.warning(adding:entry("nick", "Nunik")) == nil && Vocabulary().warning(adding:entry("jon", "John")) == nil, "no warning otherwise")
    // Two spellings that differ only in case: the one written exactly is kept.
    let cased = vocabulary([("john", "AI"), ("kay", "ai")])
    check(!vocabulary([("john", "AI")]).conflicts(adding:entry("kay", "ai")), "a spelling that differs only in case is not refused")
    check(cased.applying(to:"kay and john") == "ai and AI" && cased.applying(to:"ai and AI") == "ai and AI", "each keeps its own case")
    // A neighbouring ordinary word can complete another pair's spelling. Phrases go through once, and it is not refused.
    let near = vocabulary([("nick", "Nunik")])
    check(!near.conflicts(adding:entry("nunik co", "Nunik Co")), "an ordinary neighbour never blocks a save")
    let names = ["ab", "cd", "ef", "gh", "ij", "kl", "mn", "op", "qr", "st"]
    var full = Vocabulary()
    for n in 0..<99 { full.put(entry(names[n % 10] + " " + names[n / 10], names[n % 10].capitalized + " " + names[n / 10].capitalized)) }
    let took = ContinuousClock().measure { check(!full.conflicts(adding:entry("st st", "St St")), "99 pairs and one more") }
    check(took < .seconds(2), "the check before saving stays quick, even in a debug build")
}

private func checkUnreplayableRoutines() {
    typealias Turn = Routine.Turn
    func turn(_ target:String?) -> Turn { (op:.press, target:target, text:nil, words:[]) }
    let blank = Routine.record(name:"Test", bundle:"com.apple.TextEdit", host:nil, turns:[turn("button:Bold"), turn("button:")])
    check(blank != nil, "the recorder still reads the steps")
    if let blank {
        check(!RoutineMatch.replayable(blank.steps[1]), "a press with no control name is not replayable")
        let why = RoutineMatch.saveProblem(blank) ?? ""
        check(why.contains("Step 2") && why.contains("no name"), "the person hears which step and why")
        var book = RoutineBook()
        check(!book.save(blank), "the book never saves it")
        var memory = MemorySnapshot()
        check(!memory.saveRoutine(blank) && memory.routines.isEmpty, "the memory record never saves it")
        let binding = AgentFollowUp.Binding(bundle:"com.apple.TextEdit", pid:5, window:9, mode:"selfDrive")
        var hold = RoutineSaveHold()
        let now = ContinuousClock.now
        hold.offer(blank, binding:binding, now:now, problem:why)
        let pending = hold.take()
        check(pending?.routine("save routine as Morning", binding:binding, at:now) == nil, "a held problem never becomes a routine")
        check(pending?.refusal("save routine as Morning", binding:binding, at:now) == why, "asking to save it says why")
    }
    // An old stored routine with an empty label loads, but its replay says the true reason and how to forget it.
    let old = Routine(name:"Old", bundle:"com.x", host:nil, created:Date(),
                      steps:[.init(op:"press", target:"button:", text:nil, words:[]), .init(op:"press", target:"button:Bold", text:nil, words:[])])
    check(RoutineReplay(old, needsReview:true, bundle:"com.x", host:nil) == nil, "an old unreplayable routine does not start")
    let said = RoutineMatch.replayProblem(old, bundle:"com.x", host:nil) ?? ""
    check(said.contains("Step 1") && said.contains("forget routine Old") && !said.contains("another app"), "the true reason and how to forget it")
    let good = Routine(name:"Good", bundle:"com.x", host:nil, created:Date(),
                       steps:[.init(op:"press", target:"button:Bold", text:nil, words:[]), .init(op:"press", target:"button:Italic", text:nil, words:[])])
    check(RoutineMatch.replayProblem(good, bundle:"com.x", host:nil) == nil, "a good routine has no problem")
    // The window or the permission changed: the line is never silence, and never says a finished routine stopped early.
    for (done, line) in [(0, RoutineWords.notStarted), (1, RoutineWords.stoppedEarly), (2, "Routine finished")] {
        guard var run = RoutineReplay(good, needsReview:false, bundle:"com.x", host:nil) else { check(false, "a good routine starts"); break }
        for _ in 0..<done { run.performed(.verified("done")) }
        check(run.action(live:false, timedOut:false) == .end(nil) && run.endLine(live:false, told:false) == line, "a lost window is said truthfully after steps: \(done)")
    }
    if var refused = RoutineReplay(good, needsReview:false, bundle:"com.x", host:nil) {
        refused.performed(.refused)
        check(refused.endLine(live:false, told:false) == refused.message && refused.message != nil, "a known reason is kept")
    }
    // The first card was cancelled or timed out, or approved and the window then went: nothing ran, so nothing says it did.
    for (accepted, told, live, line) in [(false, true, false, nil), (false, true, true, nil), (false, false, false, RoutineWords.notStarted),
                                         (true, false, false, RoutineWords.notStarted)] as [(Bool, Bool, Bool, String?)] {
        guard var card = RoutineReplay(good, needsReview:true, bundle:"com.x", host:nil) else { check(false, "a reviewed routine starts"); break }
        card.reviewed(accepted)
        _ = card.action(live:live, timedOut:false)
        check(!card.ran && card.endLine(live:live, told:told) == line, "nothing ran: \(accepted) \(told) \(live)")
    }
    // A step cancelled with the window still there says so, unless its card already gave the reason.
    if var cancelled = RoutineReplay(good, needsReview:false, bundle:"com.x", host:nil) {
        cancelled.performed(.cancelled)
        check(cancelled.action(live:true, timedOut:false) == .end(nil), "a cancelled step ends the replay")
        check(cancelled.endLine(live:true, told:false) == "Routine stopped." && cancelled.endLine(live:true, told:true) == nil, "never silence, never two lines")
        check(cancelled.endLine(live:false, told:false) == RoutineWords.stoppedEarly && cancelled.endLine(live:false, told:true) == nil,
              "a cancelled or timed out line is never replaced")
    }
    check(RoutineMatch.replayProblem(good, bundle:"com.y", host:nil) == "That routine was saved in another app or page", "another app is still said")
    for label in ["Page 2", "a@b", "Open/Close"] {
        check(!RoutineMatch.replayable(Routine.Step(op:"press", target:"button:" + label, text:nil, words:[])), "a name the screen hides is not replayable: " + label)
    }
}

private func checkRecipeSource() {
    let recipe = AppPack.TypedRecipe(id:"bold", goal:"make it bold", aliases:[], steps:[AppPack.Step(op:"press", role:"button", label:"Bold")])
    var bundled = AppPack(version:1, bundles:["com.example.app"], hosts:[], name:"Example", menus:[:], shortcuts:[:], hints:[], recipes:[])
    bundled.id = "example"
    bundled.typedRecipes = [recipe]
    let trusted = AppPacks(packs:[bundled])
    check(PackRecipeRun.bundled(recipe, pack:bundled, trusted:trusted), "the bundled pack entry is the app's notes")
    var added = bundled
    added.typedRecipes = [recipe, AppPack.TypedRecipe(id:"italic", goal:"make it italic", aliases:[], steps:[AppPack.Step(op:"press", role:"button", label:"Italic")])]
    check(!PackRecipeRun.bundled(recipe, pack:added, trusted:trusted), "a user file that adds to the pack is your notes file")
    var otherBundle = bundled
    otherBundle.bundles = ["com.example.other"]
    check(!PackRecipeRun.bundled(recipe, pack:otherBundle, trusted:trusted), "the same id with other bundles is your notes file")
    var otherHost = bundled
    otherHost.hosts = ["example.com"]
    check(!PackRecipeRun.bundled(recipe, pack:otherHost, trusted:trusted), "the same id with other hosts is your notes file")
    var mine = bundled
    mine.id = "mine"
    check(!PackRecipeRun.bundled(recipe, pack:mine, trusted:trusted), "a person's own pack is your notes file")
    check(PackRecipeRun.reviewDetail("Press Bold", bundled:false)?.hasPrefix("From your notes file.") == true, "the card says your notes file")
}

private func checkRoutinePhrases() {
    typealias Route = RoutineSpeech.Route
    let rows: [(String, Route)] = [
        ("forget routine Morning tidy", .forget("Morning tidy")), ("forget my routine Inbox", .forget("Inbox")),
        ("forget the routine Tidy", .forget("Tidy")), ("forget routine, Tidy", .forget("Tidy")), ("Forget Routine TIDY", .forget("TIDY")),
        ("forget routine", .forgetOne), ("forget my routines", .forgetOne), ("forget routines", .forgetOne),
        ("forget all routines", .forgetOne), ("forget all my routines", .forgetOne), ("forget routine everything", .forgetOne),
        ("forget routine all", .forgetOne), ("forget routines everything", .forgetOne), ("forget routine ../x", .forgetOne),
        ("list routines", .list), ("list my routines", .list), ("list routines please", .list), ("list all routines", .list),
        ("what routines do I have", .list), ("What routines do I have?", .list),
        ("forget everything", .goal), ("list my files", .goal), ("forget routineTidy", .goal),
        // Every forget, delete or remove phrase about routines stays a routine request and never reaches the planner.
        ("forget every routine", .forgetOne), ("forget each routine", .forgetOne), ("forget that routine", .forgetOne),
        ("forget this routine", .forgetOne), ("forget about my routine today", .forgetOne),
        ("forget my morning routine", .forget("morning")), ("forget the Inbox routine", .forget("Inbox")),
        // "delete", "remove" and "erase" with a name: the card only when a saved routine has that name (the app checks).
        ("delete routine Tidy", .forgetIfSaved("Tidy")), ("remove my routine Tidy", .forgetIfSaved("Tidy")),
        ("erase routine Tidy", .forgetIfSaved("Tidy")), ("delete my Tidy routine", .forgetIfSaved("Tidy")),
        ("remove routine from the title", .forgetIfSaved("from the title")), ("erase routine notes", .forgetIfSaved("notes")),
        ("delete the line that says routine", .forgetIfSaved("line that says")), ("erase the word routine", .forgetIfSaved("word")),
        ("delete the routine reminder in Reminders", .forgetIfSaved("reminder in Reminders")), ("delete routines folder", .goal),
        ("delete my routines", .forgetOne), ("delete all my routines", .forgetOne), ("remove every routine", .forgetOne),
        ("remove the meeting from my calendar", .goal), ("delete the morning routine event", .goal), ("show my routines", .list)]
    for (said, want) in rows {
        check(RoutineSpeech.route(said, raw:"Proxa, " + said, enabled:true) == want, "routine phrase: " + said)
    }
    // With routines off, a routine phrase is told routines are off; it is never a goal for the planner.
    for said in ["list routines", "forget my routines", "delete my routines", "run routine Tidy", "save routine as Tidy"] {
        check(RoutineSpeech.route(said, raw:"Proxa, " + said, enabled:false) == .off, "routines off is said, not planned: " + said)
    }
    check(RoutineSpeech.route("list my files", raw:"Proxa, list my files", enabled:false) == .goal, "other goals are unchanged with routines off")
    for said in ["delete routine Tidy", "remove routine from the title", "erase the word routine"] {
        check(RoutineSpeech.route(said, raw:"Proxa, " + said, enabled:false) == .goal, "a named delete goes to the planner with routines off: " + said)
    }
    check(RoutineWords.forgetOne.contains("forget everything"), "the refusal names the forget everything phrase")
    check(RoutineWords.list(["A", "B", "C"]) == "You have 3 routines: A, B and C", "three routines")
}

private func checkAustralianNames() {
    let rows: [(String, String)] = [
        ("Gray will call.", "Gray will call."), ("Gray, can you call?", "Gray, can you call?"), ("Flavor Flav is here.", "Flavor Flav is here."),
        ("Center called.", "Center called."), ("Sam Center called.", "Sam Center called."), ("Jet Gray paint.", "Jet Gray paint."),
        ("We went to The Color Run. I love the color red and the gray sky.", "We went to The Color Run. I love the colour red and the grey sky."),
        ("I love the color red. We did The Color Run.", "I love the colour red. We did The Color Run."),
        ("Ask the Center for help. Pick a center.", "Ask the Center for help. Pick a centre."),
        ("Meet at the Labor office. Labor costs are high and labor is hard.", "Meet at the Labor office. Labour costs are high and labour is hard."),
        ("Color.", "Colour."), ("Color is nice", "Colour is nice"), ("Gray paint is fine. The gray one.", "Grey paint is fine. The grey one."),
        ("i love Gray", "i love Gray")]
    for (text, want) in rows {
        check(DictationTransform.apply([.australianSpelling], to:text) == want, "Australian spelling and names: " + text)
    }
    // A colon in prose is not a style sheet: every word is respelt, and "nothing to change" is only said when true.
    let notes = WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea")
    let prose: [(String, String)] = [
        ("What color: gray or blue?", "What colour: grey or blue?"), ("Hair color: gray", "Hair colour: grey"),
        ("Outline: organize the program", "Outline: organise the program"), ("Background: gray skies all week", "Background: grey skies all week"),
        ("background: gray skies all week", "background: grey skies all week"), ("the color: gray one", "the colour: grey one"),
        ("My favorite color: gray", "My favourite colour: grey"), ("a color-coded list; the gray one", "a colour-coded list; the grey one"),
        ("color-coded and/or gray", "colour-coded and/or grey"), ("Color: gray", "Colour: grey"), ("color: gray", "colour: grey"),
        ("gray hair; the color: gray", "grey hair; the colour: grey"), ("hair-color: gray", "hair-colour: grey"),
        ("my favorite color: gray; my least favorite: orange", "my favourite colour: grey; my least favourite: orange"), ("Paint color: gray, trim color: gray", "Paint colour: grey, trim colour: grey")]
    let code = ["color: gray;", "background-color: gray; text-align: center;", ".box { color: gray }", "color: gray\ntext-align: center",
                "border: 1px solid gray;", "`color: gray`", "color: gray !important;", "color: gray !important", "border-color: gray black;",
                "background: gray url(x.png);", "background: url(x.png) gray", "margin: 0; color: gray", "color: gray; padding: 2px",
                "--main-color: gray;", "--main-color: gray", "color: var(--gray);", "color: rgb(var(--gray), 1);",
                "background: linear-gradient(gray, white);", "box-shadow: 0 0 gray;", "transition: color 1s, background 2s;",
                "{ color: gray, center: true }", "a { text-align: center }", "text-align: center", "color:gray;margin:0"]
    for (text, want) in prose {
        check(DictationTransform.apply([.australianSpelling], to:text) == want, "a colon in prose is respelt: " + text)
        let said = DictationPipeline.run(text + ", Australian spelling", context:notes)
        check(said.respelt && DictationPipeline.cue(for:said) == "Australian spelling.", "and the cue says so: " + text)
    }
    let left = "Australian spelling: left the code as it is."
    for text in code {
        check(DictationTransform.apply([.australianSpelling], to:text) == text, "a style sheet stays: " + text)
        // The clean-up may give the first word a capital. The spelling must still stay, and the line must say why.
        let said = DictationPipeline.run(text + ", Australian spelling", context:notes)
        let same = said.shaped.lowercased() == text.lowercased()
        check(same && !said.respelt && said.leftCode && DictationPipeline.cue(for:said) == left, "and the cue says code was left: " + text)
    }
    // The line for each case: only code held a listed word, some prose was respelt too, or there was nothing to do.
    let lines: [(String, String, String)] = [
        ("notes; color: gray; next", "Notes; color: gray; next", left),
        ("notes; color: gray; the center", "Notes; color: gray; the centre", "Australian spelling. Left the code as it is."),
        ("`gray` and the gray one", "`gray` and the grey one", "Australian spelling. Left the code as it is."),
        ("color: gray; size large", "Colour: grey; size large", "Australian spelling."),
        ("the shop is open", "The shop is open", "Australian spelling: nothing to change."),
        ("margin: 0; width: 2px", "Margin: 0; width: 2px", "Australian spelling: nothing to change.")]
    for (text, want, line) in lines {
        let said = DictationPipeline.run(text + ", Australian spelling", context:notes)
        check(said.shaped == want && DictationPipeline.cue(for:said) == line, "the spelling line is true: " + text)
    }
    check(DictationTransform.apply([.australianSpelling], to:"the gray car and Jo Gray", keep:["jo gray"]) == "the grey car and Jo Gray",
          "a saved spelling is kept only where it is written")
}

private func checkRiskyWords() {
    let ask = ["Eject", "Eject Disk", "Archive", "Archive…", "Archive Message", "Archive Messages", "Archive Conversation", "Move to Archive",
               "Unsubscribe", "Unsubscribe…", "End Call", "End call", "EndCall", "Hang Up", "HangUp", "Leave Meeting", "End Meeting", "Revoke",
               "Revoke access"]
    for label in ask { check(RiskTier.label(label) >= .consequential && PackRisk.risky(label), "ask first: " + label) }
    for label in ["Archives", "Archives folder", "Archive Utility", "Show Archive", "Archived", "Calendar", "Subscriptions", "End", "Meeting notes"] {
        check(RiskTier.label(label) == .read, "plain label: " + label)
    }
    for role in ["tab", "row", "AXOutlineRow", "AXStaticText"] {
        check(RiskTier.label("Archive", role:role) == .read, "a place named Archive is plain: " + role)
    }
    check(RiskTier.label("Archive", role:"button") == .consequential, "an Archive button asks first")
    check(RiskTier.label("Delete", role:"tab") == .consequential, "the role never lowers another risky word")
    // A bare leave, end, block or kick asks first when it is a button or menu item; elsewhere it is a word.
    let ending = ["Leave", "End", "Leave Group", "Leave Channel", "Leave Conversation", "Disconnect", "Block", "Kick",
                  "Remove from Call", "Leave Room", "Leave Chat"]
    for role in ["button", "AXButton", "menuitem", "AXMenuItem"] {
        for label in ending { check(RiskTier.label(label, role:role) >= .consequential, "a leave or end control asks first: " + label + " " + role) }
        for label in ["EndNote", "Endpoint", "Weekend Call", "Leave Request form", "Endless", "Blocked senders", "Kickstart"] {
            check(RiskTier.label(label, role:role) == .read, "a longer label stays plain: " + label + " " + role)
        }
    }
    let moreEnding = ["End for All", "End Meeting for All", "Decline", "Reject Call", "Leave Huddle", "End Huddle", "Leave Workspace",
                      "Leave Session", "Exit Meeting", "Ban", "Report and Block", "Block this Caller", "End Stream", "End Broadcast",
                      "End Recording", "Stop Recording", "Stop Sharing", "Disconnect Call"]
    for label in moreEnding {
        check(RiskTier.label(label, role:"button") >= .consequential && RiskTier.label(label, role:"AXMenuItem") >= .consequential,
              "asks first as a button or menu item: " + label)
    }
    for label in ["Block Quote", "End of Document", "Go to End", "Kickoff", "Leave Balance", "End Date", "Leave the meeting notes open in a new window"] {
        check(RiskTier.label(label, role:"button") == .read, "a plain use stays plain: " + label)
    }
    for label in ["Leave a comment", "Leave feedback", "Leave a review", "Leave a reply", "Leave a note", "Leave full screen", "Block formatting",
                  "Block element", "End key", "Kick drum", "End-to-end encryption"] {
        check(RiskTier.label(label, role:"button") == .read && RiskTier.label(label, role:"AXMenuItem") == .read, "a plain use stays plain: " + label)
    }
    for label in ["Block Settings", "Block Type", "Block Editor", "Block Library", "End Point", "End Slide", "Leave Management", "Clear", "Close Tab", "Cancel", "Close", "Close All", "Disable", "Eraser", "Cancel Download",
                  "Clear Formatting", "Clear Chat Search", "Close Account Menu", "Cancel Account Search", "Disable User Tips", "Deactivate Layer",
                  "Wiper", "Format", "Format Text", "Formatting", "Factory", "Cancel Search", "Planner", "Clear Selection", "Terminal", "Disable Tips",
                  "Cancel Upload", "Clear Data Filter", "End Credits", "Wipe Transition", "Forget It"] {
        check(RiskTier.label(label, role:"button") == .read && RiskTier.label(label, role:"AXMenuItem") == .read, "a plain label stays plain: " + label)
    }
    for label in ["Leave Account", "Leave the shared family account on this Mac", "Leave this organisation and all of its projects",
                  "Leave your current organization right now", "End my monthly subscription at the end of the period",
                  "End the session now for everyone in the room", "Block this person from sending you anything", "Block any user who is not in your contacts",
                  "Close Account", "Close my account", "Deactivate Account", "Delete Account", "Clear History", "Clear History…", "Clear All",
                  "Disconnect Bluetooth", "Deactivate", "Deactivate User", "Disable Account", "Terminate Account", "Cancel Subscription",
                  "Close Accounts", "Close all accounts", "Wipe Device", "Clear Browsing Data", "Clear Browsing Data…", "Clear Chat",
                  "Clear Everything", "Forget Device", "Forget This Device", "Erase", "Erase All Content and Settings", "Erasing"] {
        check(RiskTier.label(label, role:"button") >= .consequential && RiskTier.label(label, role:"AXMenuItem") >= .consequential, "asks first: " + label)
    }
    let destroying = ["Wipe", "Wipe Now", "Wipe This Mac Now", "Cancel Plan", "Cancel my plan", "Clear Data", "Clear Storage", "Clear Messages",
                      "Clear Conversation", "Clear Cache", "Clear Cache…", "Clear Site Data", "Cancel Trial", "Cancel Free Trial", "Terminate", "Terminate Instance", "Terminate This Session Now", "Destroy",
                      "Destroy Volume", "Format Disk", "Format Drive…", "Format External Volume", "Format this disk now", "Factory Restore",
                      "Factory Reset", "Restore Factory Settings", "Disable Two-Factor", "Disable two factor", "Disable TwoFactor", "Disable 2FA",
                      "Disable 2-Factor Authentication", "Turn Off Two-Step Verification", "Turn off 2-step verification", "Disable MFA",
                      "Disable Multi-Factor Authentication", "Forget This Device", "Forget this device and all of its saved settings on this Mac",
                      "Forget changes", "Deactivate", "Deactivate User", "Disable User", "Close Account"]
    for role in ["button", "AXButton", "menuitem", "AXMenuItem", "link", "AXLink"] {
        let link = role.lowercased().hasSuffix("link")
        for label in destroying where !link || label.split(separator:" ").count <= 4 {
            check(RiskTier.label(label, role:role) >= .consequential, "asks first: " + label + " " + role)
        }
    }
    // A long link, or one with a colon, is a headline.
    for label in ["Block Party: 10 ideas", "End of the year sale starts now", "Leave the city behind this weekend", "Destroy: the review"] {
        check(RiskTier.label(label, role:"link") == .read, "a headline is not an action: " + label)
    }
    // Never when it names an account, a plan, access, data or a device, or starts by deleting.
    for label in ["Leave the shared family account", "Close your account and lose access", "Cancel your premium plan right now", "End subscription: Pro plan",
                  "Cancel my subscription and end access", "Deactivate your account permanently right now", "Clear all browsing data and history",
                  "Delete my account and all data", "Unsubscribe from all future emails now", "Turn off two factor authentication now",
                  "Erase: everything on it", "Remove every photo from this album", "Wipe this device and start it again"] {
        check(RiskTier.label(label, role:"link") >= .consequential, "a long link that matters asks first: " + label)
    }
    // A numbered link always shows a card, and the tier now agrees for one that ends something.
    check(!NumberOverlay.plainAllowed(role:.link, label:"next") && RiskTier.label("Leave Group", role:"link") >= .consequential, "links ask first")
    // A plain label is plain only as a whole. One that goes on to name a meeting, a call or a group asks first.
    for label in ["Leave a comment…", "Leave a comment...", "Leave comment", "Leave Full Screen…", "Block quote", "End date picker", "End of line",
                  "Exit the meeting notes", "Exit full screen"] {
        check(RiskTier.label(label, role:"button") == .read, "a whole plain label stays plain: " + label)
    }
    for label in ["Leave Review Meeting", "Leave Review Call", "Leave Feedback Channel", "Leave Comment Thread", "Leave Reply Group",
                  "Leave Full Screen Meeting", "Leave Request Channel", "Block Commenter", "Block Comment Author", "End of Call",
                  "Exit the group", "Exit the meeting", "Exit the call", "Exit Meeting", "Exit Call", "Exit the call for everyone in here",
                  "Leave this meeting and assign a new host"] {
        check(RiskTier.label(label, role:"button") >= .consequential && RiskTier.label(label, role:"AXMenuItem") >= .consequential,
              "a longer label asks first: " + label)
    }
    for label in ["Exit Group", "Drop Call", "Leave the meeting and assign a host", "End the meeting for everyone in the room",
                  "End the call for everyone in this meeting", "Leave the call and keep it running", "Leave the call"] {
        check(RiskTier.label(label, role:"button") >= .consequential && RiskTier.label(label, role:"AXMenuItem") >= .consequential, "asks first: " + label)
    }
    for label in ["Leave", "End", "Block", "Kick", "Disconnect", "Leave Group", "Decline", "Ban", "Leave Huddle"] {
        check(RiskTier.label(label, role:"tab") == .read && RiskTier.label(label, role:"AXStaticText") == .read,
              "a tab or text named " + label + " stays plain")
    }
}

private struct UndoSink: CorrectionSink {
    var stored: [MemorySnapshot.Correction]
    func corrections() -> [MemorySnapshot.Correction]? { stored }
    func save(app:String, heard:String, spelling:String) -> Bool { true }
}

private func checkUndoneCorrections() {
    var memory = MemorySnapshot()
    _ = memory.saveCorrection(app:"com.apple.Notes", heard:"new nick", spelling:"Nunik")
    _ = memory.saveCorrection(app:"com.apple.Notes", heard:"jo", spelling:"Joe")
    check(!memory.removeCorrection(app:"com.apple.Notes", heard:"new nick", spelling:"Other"), "a pair with another spelling stays")
    check(memory.removeCorrection(app:"com.apple.Notes", heard:"New Nick", spelling:"Nunik") && memory.corrections.count == 1,
          "the undone pair is removed and the rest kept")
    let record = CorrectionLearning.Record(app:"com.apple.Notes", heard:"jo", spelling:"Joe")
    let before = [MemorySnapshot.Correction(app:"com.apple.Notes", heard:"jo", spelling:"Joe")]
    check(!CorrectionLearning.learnNew(record, into:UndoSink(stored:before)).created, "a pair stored before this edit was not created by it")
    check(CorrectionLearning.learnNew(record, into:UndoSink(stored:[])).created, "a new pair was created by this edit")
    check(!CorrectionLearning.unlearn(record, from:UndoSink(stored:[])), "a sink that cannot remove says so")
}
