import Foundation

private func ctx(_ bundle:String? = nil, host:String? = nil, role:String? = "AXTextArea", label:String? = nil,
                 single:Bool = false) -> WritingContext {
    WritingContext(bundle:bundle, windowTitle:nil, host:host, fieldRole:role, fieldLabel:label, singleLine:single,
                   nearbyButtons:[])
}

private func entry(_ heard:String, _ spelling:String) -> Vocabulary.Entry {
    Vocabulary.Entry(heard:heard, spelling:spelling, saved:true)!
}

private func vocabulary(_ pairs:[(String, String)]) -> Vocabulary {
    var book = Vocabulary()
    for (heard, spelling) in pairs { _ = book.put(entry(heard, spelling)) }
    return book
}

func checkDictationStyle() {
    checkDictationVocabulary()
    checkStylePhrases()
    checkShorter()
    checkFormal()
    checkAustralianSpelling()
    checkStyleInPipeline()
}

// MARK: Vocabulary in shaping

private func checkDictationVocabulary() {
    let mail = ctx("com.apple.mail")
    let book = vocabulary([("new nick", "Nunik"), ("proxy", "Proxa")])
    let step = DictationVocabulary.step(book)

    check(DictationVocabulary.apply(book, to:"ask new nick about proxy") == "ask Nunik about Proxa", "vocabulary corrects heard words")
    check(DictationVocabulary.apply(Vocabulary(), to:"ask new nick") == "ask new nick", "empty vocabulary changes nothing")
    let shaped = DictationPipeline.run("um ask new nick about proxy at 5", context:mail, vocabulary:step)
    check(shaped.shaped == "Ask Nunik about Proxa at 5" && shaped.spoken == "um ask Nunik about Proxa at 5" &&
          shaped.transcript == "um ask new nick about proxy at 5", "vocabulary runs before the filler clean-up and the raw transcript is kept")
    let overridden = DictationPipeline.run("as an email, um ask new nick", context:ctx("net.whatsapp.WhatsApp"), vocabulary:step)
    check(overridden.format == .email && overridden.shaped == "Ask Nunik", "vocabulary runs before the spoken override")

    // Quotes, links, addresses, numbers and handles are never changed by a spelling.
    let sign = "the sign says \"new nick\" at 5"
    check(DictationVocabulary.apply(book, to:sign) == sign, "quoted text is left alone")
    let links = "write to new.nick@example.com or see www.new-nick.com about new nick"
    check(DictationVocabulary.apply(book, to:links) == "write to new.nick@example.com or see www.new-nick.com about Nunik",
          "addresses and links are left alone, the name is not")
    check(DictationVocabulary.apply(book, to:"call new nick on 0412 345 678 about invoice 4471") ==
          "call Nunik on 0412 345 678 about invoice 4471", "numbers stay exactly")
    check(DictationVocabulary.apply(book, to:"tag @proxy and #proxy then proxy") == "tag @proxy and #proxy then Proxa",
          "handles and tags are left alone")

    // A spelling with a digit cannot hold back the others, and cannot change a number or number word.
    let digits = vocabulary([("a four", "A4"), ("new nick", "Nunik")])
    check(DictationVocabulary.apply(digits, to:"ask new nick to print a four poster at 5") == "ask Nunik to print a four poster at 5",
          "a spelling that would change a number is skipped, the rest apply")
    check(DictationVocabulary.apply(vocabulary([("a four", "A4")]), to:"print a four poster at 5") == "print a four poster at 5",
          "nothing applies when the only spelling would change a fact")
    let negating = vocabulary([("maybe", "not")])
    check(DictationVocabulary.apply(negating, to:"maybe go") == "maybe go", "a spelling cannot add a negation")

    // Sensitive and unreadable fields never see the vocabulary.
    var called = false
    let spy: (String) -> String? = { called = true; return $0 }
    _ = DictationPipeline.run("new nick", context:ctx(nil, role:"AXSecureTextField"), vocabulary:spy)
    _ = DictationPipeline.run("new nick", context:nil, vocabulary:spy)
    check(!called, "vocabulary never touches a secret or unreadable field")
}

// MARK: Spoken style phrases

private func checkStylePhrases() {
    func extract(_ text:String) -> ([DictationTransform], String)? { DictationTransform.extract(from:text) }
    let leading = extract("more formal, tell Sam")
    check(leading?.0 == [.moreFormal] && leading?.1 == "tell Sam", "leading more formal")
    let trailing = extract("tell Sam we are late, shorter.")
    check(trailing?.0 == [.shorter] && trailing?.1 == "tell Sam we are late", "trailing shorter")
    check(extract("tell Sam we are late: Australian spelling") == nil, "a colon does not set a trailing phrase apart")
    check(extract("tell Sam we are late. Australian spelling") == nil, "a full stop does not set a trailing phrase apart")
    check(extract("Australian spelling: tell Sam")?.0 == [.australianSpelling], "a colon sets a leading phrase apart")
    let stacked = extract("make it shorter, more formal, tell Sam the plan")
    check(stacked?.0 == [.shorter, .moreFormal] && stacked?.1 == "tell Sam the plan", "stacked phrases")
    for words in ["make the days shorter", "a more formal letter", "shorter", "more formal,", "the days are shorter in winter"] {
        check(extract(words) == nil, "without a comma or colon, or with nothing left, the words stay words: " + words)
    }
    check(extract("Australian spelling, color") != nil && extract("Australian spelling, color")!.1 == "color", "case ignored, words kept")
    check(extract("tell Sam, as an email, more formal")?.1 == "tell Sam, as an email", "style phrase comes off before a format phrase")
}

// MARK: Shorter

private func shorter(_ text:String) -> String { DictationTransform.apply([.shorter], to:text) }

private func checkShorter() {
    check(shorter("Basically, we should go to the shop.") == "We should go to the shop.", "leading hedge with comma")
    check(shorter("I think we need milk, actually.") == "We need milk.", "I think and trailing adverb")
    check(shorter("We should, actually, go home.") == "We should go home.", "adverb between commas")
    check(shorter("We should go, you know, it is late.") == "We should go, it is late.", "clause hedge between commas keeps one comma")
    check(shorter("It is late, to be honest.") == "It is late.", "clause hedge at the end after a comma")
    check(shorter("We actually need milk.") == "We need milk.", "inline adverb")
    check(shorter("We should go home we should go home.") == "We should go home.", "repeated phrase")
    check(shorter("The plan is clear the plan is clear.") == "The plan is clear.", "repeated phrase keeps its closing mark")
    // Words that look like hedges but are not.
    check(shorter("Do you know the way?") == "Do you know the way?", "do you know is a question")
    check(shorter("I think about it a lot.") == "I think about it a lot.", "think about is a verb")
    check(shorter("I think so.") == "I think so.", "I think so is an answer")
    check(shorter("That is what I mean.") == "That is what I mean.", "I mean at the end without a comma stays")
    check(shorter("The film was so so good.") == "The film was so so good.", "single repeated words stay")
    check(shorter("I believe in Sam.") == "I believe in Sam.", "I believe in stays")
    check(shorter("Call Sam Lee Sam Lee now.") == "Call Sam Lee Sam Lee now.", "repeated names stay")
    check(shorter("Pay 5 dollars pay 5 dollars.") == "Pay 5 dollars pay 5 dollars.", "repeated numbers stay")
    check(shorter("Only pay if he signs, just in case.") == "Only pay if he signs, just in case.", "only, if and just are never dropped")
    check(shorter("Send it to \"I think so\" at sam@example.com literally.") == "Send it to \"I think so\" at sam@example.com.",
          "quotes and addresses are hidden from the rules")
    check(shorter("Actually.") == "Actually.", "nothing left means no change")
    let facts = ["Basically, call Mia on 5 May at 9:30, actually.", "I think the total is $1,250 and it is not paid, you know, yet.",
                 "Honestly, www.example.com is down, to be fair."]
    for text in facts { check(ProtectedTokens.sameFacts(text, shorter(text)), "shorter keeps every fact: " + text) }
}

// MARK: More formal

private func formal(_ text:String) -> String { DictationTransform.apply([.moreFormal], to:text) }

private func checkFormal() {
    check(formal("I can't come and we won't stay.") == "I cannot come and we will not stay.", "negative contractions")
    check(formal("Don't worry, it doesn't matter.") == "Do not worry, it does not matter.", "capital kept at the start")
    check(formal("I'm sure they're ready and we've checked.") == "I am sure they are ready and we have checked.", "be and have")
    check(formal("I’ll call you, let’s meet.") == "I will call you, let us meet.", "curly apostrophes")
    check(formal("We're gonna go.") == "We are going to go.", "gonna")
    check(formal("Hey Sam, can you send it?") == "Sam, can you send it?", "casual opener goes, the name stays")
    check(formal("Hey there, I'm Priya.") == "I am Priya.", "hey there")
    check(formal("Okay so we're going.") == "We are going.", "okay so")
    check(formal("Well, we are going.") == "We are going.", "well with a comma")
    check(formal("Well done, Sam.") == "Well done, Sam.", "well without a comma is a word")
    check(formal("So far, so good.") == "So far, so good.", "so far stays")
    check(formal("Heyday is great.") == "Heyday is great.", "an opener must be a whole word")
    check(formal("He said he'd go and it's late.") == "He said he'd go and it's late.", "ambiguous contractions are left alone")
    check(formal("Tell them, hey, it is fine.") == "Tell them, hey, it is fine.", "only the start can be an opener")
    check(formal("Call 0412 345 678 and don't forget \"don't\" at sam@example.com.") ==
          "Call 0412 345 678 and do not forget \"don't\" at sam@example.com.", "quotes and addresses are hidden from the rules")
    let facts = ["Hey, I can't pay $1,250 on 5 May.", "Don't email sam@example.com, we won't reply to www.example.com."]
    for text in facts { check(ProtectedTokens.sameFacts(text, formal(text)), "formal keeps every fact: " + text) }
}

// MARK: Australian spelling

private let spellingPairs: [(String, String)] = [
    ("color", "colour"), ("colors", "colours"), ("colored", "coloured"), ("coloring", "colouring"), ("colorful", "colourful"),
    ("honor", "honour"), ("honored", "honoured"), ("favor", "favour"), ("favorite", "favourite"), ("labor", "labour"),
    ("neighbor", "neighbour"), ("neighborhood", "neighbourhood"), ("behavior", "behaviour"), ("flavor", "flavour"),
    ("humor", "humour"), ("rumor", "rumour"), ("harbor", "harbour"), ("odor", "odour"), ("armor", "armour"),
    ("endeavor", "endeavour"), ("vigor", "vigour"), ("tumor", "tumour"), ("mold", "mould"),
    ("center", "centre"), ("centers", "centres"), ("centered", "centred"), ("theater", "theatre"), ("fiber", "fibre"),
    ("liter", "litre"), ("liters", "litres"), ("caliber", "calibre"), ("meager", "meagre"),
    ("defense", "defence"), ("offense", "offence"), ("gray", "grey"), ("catalog", "catalogue"), ("aluminum", "aluminium"),
    ("jewelry", "jewellery"), ("airplane", "aeroplane"), ("pajamas", "pyjamas"), ("mustache", "moustache"),
    ("plow", "plough"), ("skeptical", "sceptical"), ("sulfur", "sulphur"), ("artifact", "artefact"), ("enroll", "enrol"),
    ("fulfill", "fulfil"), ("installment", "instalment"), ("maneuver", "manoeuvre"), ("pediatric", "paediatric"),
    ("anesthesia", "anaesthesia"), ("diarrhea", "diarrhoea"), ("hemorrhage", "haemorrhage"), ("encyclopedia", "encyclopaedia"),
    ("organize", "organise"), ("organized", "organised"), ("organizing", "organising"), ("organization", "organisation"),
    ("recognize", "recognise"), ("realize", "realise"), ("apologize", "apologise"), ("authorize", "authorise"),
    ("summarize", "summarise"), ("customize", "customise"), ("optimize", "optimise"), ("prioritize", "prioritise"),
    ("finalize", "finalise"), ("minimize", "minimise"), ("maximize", "maximise"), ("specialize", "specialise"),
    ("utilize", "utilise"), ("categorize", "categorise"), ("emphasize", "emphasise"), ("standardize", "standardise"),
    ("synchronize", "synchronise"), ("analyze", "analyse"), ("analyzed", "analysed"), ("paralyze", "paralyse"),
    ("traveling", "travelling"), ("traveled", "travelled"), ("traveler", "traveller"), ("canceled", "cancelled"),
    ("canceling", "cancelling"), ("labeled", "labelled"), ("modeling", "modelling"), ("fueled", "fuelled"),
    ("signaling", "signalling"), ("counselor", "counsellor"), ("totaled", "totalled"), ("leveling", "levelling")
]

private func checkAustralianSpelling() {
    func au(_ text:String, keep:Set<String> = []) -> String { DictationTransform.apply([.australianSpelling], to:text, keep:keep) }
    check(DictationTransform.AustralianSpelling.pairs.count >= 60, "at least sixty word pairs")
    check(spellingPairs.count >= 60, "at least sixty pairs tested by hand")
    for (us, uk) in spellingPairs {
        check(au("the " + us + " is here") == "the " + uk + " is here", "converts " + us)
        check(au("The " + us + ".") == "The " + uk + ".", "converts " + us + " with a full stop")
    }
    // Every pair in the table is a real change.
    for pair in DictationTransform.AustralianSpelling.pairs { check(pair.us != pair.au && !pair.us.isEmpty, "pair changes the word: " + pair.us) }
    check(au("Color is nice") == "Colour is nice" && au("COLOR IS NICE") == "COLOUR IS NICE" && au("Organize it") == "Organise it",
          "case is preserved")
    check(au("The Color Run is at Center Parcs and Honor Society meets") == "The Color Run is at Center Parcs and Honor Society meets",
          "capitalised names in the middle of a sentence stay")
    // A word written with a capital in the middle of a sentence anywhere in the text is a name, so it is kept
    // even where it starts a sentence.
    check(au("Visit Center Parcs. Center it.") == "Visit Center Parcs. Centre it.", "a name mid-sentence is kept only where it is written")
    check(au("Gray will call. I spoke to Gray today.") == "Gray will call. I spoke to Gray today.", "Gray the person is not respelt")
    check(au("Gray paint is fine. The gray one.") == "Grey paint is fine. The grey one.", "gray the colour is respelt")
    check(au("Color it in.") == "Colour it in.", "a capital at a sentence start alone is still a word")
    check(au("Visit www.color.com or color.example.org/center now") == "Visit www.color.com or color.example.org/center now", "links stay")
    check(au("Email color@center.com about the color") == "Email color@center.com about the colour", "addresses stay")
    check(au("The sign says \"color center\" so the color is set") == "The sign says \"color center\" so the colour is set", "quotes stay")
    check(au("Open color.js and text-color and my_color and /usr/color/center and #color and @color") ==
          "Open color.js and text-color and my_color and /usr/color/center and #color and @color", "code, paths, handles and tags stay")
    check(au("A color-blind person") == "A colour-blind person", "a hyphenated compound of plain words is respelt")
    check(au("gray-blue color") == "grey-blue colour", "a colour compound is respelt consistently")
    check(au("the color-picker {} and background-color") == "the color-picker {} and background-color", "code-like compounds stay beside a brace")
    check(au("color: red; the color") == "color: red; the colour", "only the style sheet pair is left alone")
    check(au("background: gray and the gray wall") == "background: grey and the grey wall", "a pair with nothing that marks code is prose")
    check(au("text-align: center; and the center") == "text-align: center; and the centre", "text-align keeps its value")
    check(au("set the CSS color to gray") == "set the CSS colour to grey", "a mention of CSS is ordinary prose")
    check(au("I brew coffee in my favorite gray mug") == "I brew coffee in my favourite grey mug", "a bare brew is a word")
    check(au("run npm install color and pick a color") == "run npm install color and pick a colour", "only the package name stays")
    check(au("in the '80s the color was gray") == "in the '80s the colour was grey", "an apostrophe before digits opens no quote")
    check(au("the kids' favorite color") == "the kids' favourite colour", "a plural possessive opens no quote")
    check(au("she said 'the color red' and the color") == "she said 'the color red' and the colour", "single quotes stay")
    check(au("the `color` variable and the color") == "the `color` variable and the colour", "backticks stay")
    check(au("Sam's color") == "Sam's colour", "an apostrophe opens no quote")
    check(au("Center for Disease Control") == "Center for Disease Control", "a name with for and a capital stays")
    check(au("Center of Excellence opened") == "Center of Excellence opened", "a name with of and a capital stays")
    check(au("Center for the page") == "Centre for the page", "for without a capital after it is a word")
    check(au("My brand is colorpal and the colors") == "My brand is colorpal and the colours", "whole words only")
    check(au("The color and the Colorado river") == "The colour and the Colorado river", "longer words are not touched")
    check(au("the color and the center", keep:["color"]) == "the color and the centre", "a saved spelling is kept")
    check(au("Pay 5 dollars for 3 colors at 9:30") == "Pay 5 dollars for 3 colours at 9:30", "numbers stay")
    check(au("neighbour colour organise") == "neighbour colour organise", "already Australian text is unchanged")
    for (us, _) in spellingPairs { let text = "Call Sam on 5 May about the " + us; check(ProtectedTokens.sameFacts(text, au(text)), "facts kept: " + us) }
}

// MARK: In the pipeline

private func checkStyleInPipeline() {
    let mail = ctx("com.apple.mail")
    let notes = ctx("com.apple.Notes")
    let formalRun = DictationPipeline.run("um we can't make it on 5 May, more formal", context:mail)
    // "Shorter" and "more formal" can drop or change words, so the draft keeps the clean text and the styled
    // text is only offered as a wording.
    check(formalRun.shaped == "We can't make it on 5 May", "more formal is not applied in a draft")
    check(formalRun.styled == "We cannot make it on 5 May", "more formal is offered")
    check(formalRun.transforms == [.moreFormal] && formalRun.format == .email, "more formal is recorded and the format kept")
    check(formalRun.spoken == "um we can't make it on 5 May, more formal" && formalRun.changed, "the spoken words are kept whole")
    check(DictationPipeline.wordings(for:formalRun) == ["We cannot make it on 5 May", "um we can't make it on 5 May, more formal"],
          "the styled wording is offered first, then what was said")
    let short = DictationPipeline.run("shorter, um basically I think we should go home actually", context:notes)
    check(short.shaped == "Basically I think we should go home actually" && short.transforms == [.shorter], "shorter is not applied: " + short.shaped)
    check(short.styled == "We should go home", "shorter is offered: " + (short.styled ?? "none"))
    let spelled = DictationPipeline.run("um organize the color scheme for 3 centers, Australian spelling", context:notes)
    check(spelled.shaped == "Organise the colour scheme for 3 centres", "Australian spelling in a draft: " + spelled.shaped)
    let stacked = DictationPipeline.run("make it shorter, more formal, um basically I'm not going to organize the color", context:notes)
    check(stacked.transforms == [.shorter, .moreFormal], "stacked phrases come off")
    check(stacked.shaped == "Basically I'm not going to organize the color", "stacked phrases are only offered: " + stacked.shaped)
    check(stacked.styled == "I am not going to organize the color", "stacked phrases offered, spelling stays as heard")
    let withFormat = DictationPipeline.run("as a message, um we can't go, more formal", context:mail)
    check(withFormat.format == .message && withFormat.shaped == "We can't go" && withFormat.styled == "We cannot go",
          "a style phrase and a format phrase together")
    // The review's meaning losses: the draft keeps every word, and the styled text is only a choice.
    for (said, kept, offered) in [("please answer honestly, shorter", "Please answer honestly", "Please answer"),
                                  ("speak frankly to him, shorter", "Speak frankly to him", "Speak to him"),
                                  ("anyway you look at it it fails, more formal", "Anyway you look at it it fails", "You look at it it fails")] {
        let run = DictationPipeline.run(said, context:notes)
        check(run.shaped == kept, "the draft keeps the meaning words: " + said + " gave " + run.shaped)
        check(run.styled == offered && DictationPipeline.wordings(for:run).first == offered, "the styled text is only offered: " + said)
    }
    let kept = DictationPipeline.run("um the color, Australian spelling", context:notes, keep:["color"])
    check(kept.shaped == "The color", "a saved spelling is kept in the pipeline")

    // Unchanged where style must not apply.
    check(DictationPipeline.run("um we can't go, more formal", context:ctx("com.apple.Terminal")).shaped == "um we can't go, more formal",
          "a literal field keeps every word")
    check(DictationPipeline.run("git status color, Australian spelling", context:notes).shaped == "git status color, Australian spelling",
          "code is not restyled and the words stay")
    check(DictationPipeline.run("um we can't go, more formal", context:ctx(nil, role:"AXSecureTextField")).shaped == "um we can't go, more formal",
          "a secret field keeps every word")
    check(DictationPipeline.run("um we can't go, more formal", context:nil).shaped == "um we can't go, more formal", "no context keeps every word")
    check(DictationPipeline.run("the days are getting shorter", context:notes).shaped == "The days are getting shorter", "no comma, no style phrase")
    let german = DictationPipeline.run("wir können nicht, more formal", context:notes, english:false)
    check(german.transforms.isEmpty && german.shaped == "Wir können nicht, more formal", "style phrases read English only")

    // A step that would change a protected token is dropped.
    let facts = ["um call Mia on 5 May at 9:30 for $1,250, shorter", "um don't pay invoice 4471 to sam@example.com, more formal",
                 "um the color of www.example.com is \"gray\", Australian spelling"]
    for said in facts {
        let run = DictationPipeline.run(said, context:notes)
        let bare = DictationTransform.extract(from:run.spoken)?.1 ?? run.spoken
        check(ProtectedTokens.sameFacts(bare, run.shaped), "style keeps every fact: " + said)
    }

    // Anything beyond the rules goes to the optional rewrite, which must still pass the gate.
    let prompt = DictationPipeline.rewritePrompt(spoken:"we can't go", format:.email, transforms:[.moreFormal, .shorter, .australianSpelling])
    check(prompt.contains("more formal") && prompt.contains("shorter") && prompt.contains("Australian spelling") &&
          prompt.contains("Add no facts") && prompt.contains("<<<dictation\nwe can't go\ndictation>>>"), "the rewrite prompt carries the style request and stays strict")
    check(DictationPipeline.rewritePrompt(spoken:"hi", format:.message) == DictationPipeline.rewritePrompt(spoken:"hi", format:.message, transforms:[]),
          "no style request leaves the prompt as before")
    let base = DictationPipeline.run("um tell Sam invoice 4471 is not paid, more formal", context:mail)
    check(base.shaped == "Tell Sam invoice 4471 is not paid", "base for the gate: " + base.shaped)
    for bad in ["Please tell Sam that invoice 4417 is not paid.", "Please tell Sam that invoice 4471 is paid.",
                "Please tell Jo that invoice 4471 is not paid."] {
        check(DictationPipeline.alternative(rewritten:bad, spoken:base.body, shaped:base.shaped) == nil, "a rewrite that breaks a fact is discarded")
    }
    check(DictationPipeline.alternative(rewritten:"Please tell Sam that invoice 4471 is not paid.", spoken:base.body, shaped:base.shaped) == nil,
          "a rewrite that adds words is not offered")
    check(DictationPipeline.alternative(rewritten:"Tell Sam invoice 4471 is not paid.", spoken:base.body, shaped:base.shaped) ==
          "Tell Sam invoice 4471 is not paid.", "a faithful wording is still offered")
}
