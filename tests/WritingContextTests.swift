import Foundation

func checkWritingContext() {
    func ctx(_ bundle:String? = nil, host:String? = nil, role:String? = "AXTextArea", label:String? = nil,
             single:Bool = false, buttons:[String] = []) -> WritingContext {
        WritingContext(bundle:bundle, windowTitle:nil, host:host, fieldRole:role, fieldLabel:label,
                       singleLine:single, nearbyButtons:buttons)
    }
    let chrome = "com.google.Chrome"
    let cases: [(WritingContext, WritingFormat, String)] = [
        (ctx("com.apple.Terminal"), .literal, "Terminal"),
        (ctx("com.googlecode.iterm2"), .literal, "iTerm"),
        (ctx("com.apple.dt.Xcode"), .literal, "Xcode"),
        (ctx("com.microsoft.VSCode"), .literal, "VS Code"),
        (ctx("com.jetbrains.intellij"), .literal, "JetBrains prefix"),
        (ctx("COM.APPLE.TERMINAL"), .literal, "bundle match ignores case"),
        (ctx("com.apple.Notes", role:"AXSearchField"), .query, "search field inside Notes beats document"),
        (ctx(chrome, role:"AXTextField", label:"Address and search bar", single:true), .query, "address bar"),
        (ctx(chrome, host:"mail.google.com", role:"AXTextField", label:"Search mail", single:true), .query, "Gmail search"),
        (ctx("com.apple.Spotlight", role:nil), .query, "Spotlight"),
        (ctx("com.apple.Safari", role:"AXTextField", label:"Smart Search field", single:true), .query, "Safari bar"),
        (ctx(chrome, host:"chatgpt.com", label:"Message ChatGPT"), .prompt, "ChatGPT in Chrome"),
        (ctx(chrome, host:"claude.ai"), .prompt, "claude.ai"),
        (ctx(chrome, host:"gemini.google.com"), .prompt, "Gemini"),
        (ctx(chrome, host:"www.perplexity.ai"), .prompt, "Perplexity subdomain"),
        (ctx("com.anthropic.claudefordesktop"), .prompt, "Claude desktop"),
        (ctx("com.openai.chat"), .prompt, "ChatGPT desktop"),
        (ctx(chrome, host:"example.com", label:"Describe your idea"), .prompt, "prompt label on any site"),
        (ctx(chrome, host:"example.com", buttons:["Cancel", "generate"]), .prompt, "Generate button"),
        (ctx("com.apple.mail"), .email, "Mail"),
        (ctx("com.microsoft.Outlook"), .email, "Outlook"),
        (ctx(chrome, host:"mail.google.com", label:"Message Body"), .email, "Gmail in Chrome"),
        (ctx(chrome, host:"outlook.office.com"), .email, "Outlook web"),
        (ctx(chrome, host:"outlook.live.com"), .email, "Outlook live"),
        (ctx("com.apple.MobileSMS"), .message, "Messages"),
        (ctx("com.tinyspeck.slackmacgap"), .message, "Slack"),
        (ctx("net.whatsapp.WhatsApp"), .message, "WhatsApp"),
        (ctx(chrome, host:"app.slack.com"), .message, "Slack web"),
        (ctx(chrome, host:"web.whatsapp.com"), .message, "WhatsApp web"),
        (ctx("com.hnc.Discord"), .message, "Discord"),
        (ctx(chrome, host:"www.canva.com", label:"Text box"), .designCopy, "Canva text box"),
        (ctx(chrome, host:"canva.com", label:"Magic Media prompt"), .prompt, "Canva Magic prompt field"),
        (ctx(chrome, host:"canva.com", label:"Describe your idea"), .prompt, "Canva describe your idea"),
        (ctx(chrome, host:"canva.com"), .designCopy, "Canva plain"),
        (ctx("com.apple.Safari", host:"design.canva.com", role:"AXTextField"), .designCopy, "Canva subdomain"),
        (ctx(chrome, host:"canva.com", role:"AXTextArea", label:"Heading"), .designCopy, "Canva heading"),
        (ctx("com.apple.iCal"), .entry, "Calendar"),
        (ctx("com.apple.reminders"), .entry, "Reminders"),
        (ctx(chrome, host:"calendar.google.com"), .entry, "Google Calendar"),
        (ctx("com.apple.iCal", role:"AXTextField", label:"Title", single:true), .entry, "Calendar title"),
        (ctx("com.apple.reminders", role:"AXTextField"), .entry, "Reminder title"),
        (ctx("com.apple.Notes"), .document, "Notes"),
        (ctx("com.apple.iWork.Pages"), .document, "Pages"),
        (ctx("com.microsoft.Word"), .document, "Word"),
        (ctx("md.obsidian"), .document, "Obsidian"),
        (ctx(chrome, host:"docs.google.com"), .document, "Google Docs"),
        (ctx(chrome, host:"www.notion.so"), .document, "Notion web"),
        (ctx("com.example.unknown"), .clean, "unknown app"),
        (ctx(nil, role:nil), .clean, "empty context"),
        (ctx(chrome, host:"evilcanva.com"), .clean, "host suffix needs a dot"),
        (ctx(chrome, host:"example.com", label:"Search", single:false), .clean, "search label needs single line")
    ]
    for (context, expected, name) in cases {
        check(WritingContext.format(for:context) == expected, "writing format: " + name)
    }

    let secure = ctx("com.apple.mail", role:"AXSecureTextField")
    check(WritingContext.format(for:secure) == .literal && WritingContext.isSensitive(secure), "secure field is literal")
    for label in ["Password", "Enter your passcode", "PIN", "Card number", "CVV"] {
        let context = ctx(chrome, host:"chatgpt.com", label:label)
        check(WritingContext.isSensitive(context) && WritingContext.format(for:context) == .literal, "sensitive label " + label)
    }
    check(!WritingContext.isSensitive(ctx(chrome, label:"Shipping address")), "pin inside a word is not sensitive")
    check(!WritingContext.isSensitive(ctx("com.apple.mail")), "ordinary field is not sensitive")

    let table = WritingRules(version:1, rules:[WritingRule(.email, bundles:["com.example.app"], singleLine:true)])
    let json = try! JSONEncoder().encode(table)
    let decoded = WritingRules.decode(json)
    check(decoded?.rules == table.rules && decoded?.version == 1, "rules round trip")
    check(WritingRules.decode(Data("{\"version\":1,\"rules\":[{\"format\":\"prompt\",\"hosts\":[\"claude.ai\"]}]}".utf8))?.rules.first?.format == .prompt,
          "hand written rules decode")
    check(WritingRules.decode(Data("not json".utf8)) == nil, "garbage rejected")
    check(WritingRules.decode(Data("{\"version\":1,\"rules\":[{\"format\":\"shout\",\"hosts\":[\"a.com\"]}]}".utf8)) == nil, "unknown format rejected")
    let long = WritingRules(version:1, rules:[WritingRule(.email, hosts:[String(repeating:"a", count:121)])])
    check(WritingRules.decode(try! JSONEncoder().encode(long)) == nil, "over-long string rejected")
    let edge = WritingRules(version:1, rules:[WritingRule(.email, hosts:[String(repeating:"a", count:120)])])
    check(WritingRules.decode(try! JSONEncoder().encode(edge)) != nil, "120 character string accepted")
    let many = WritingRules(version:1, rules:Array(repeating:WritingRule(.email, hosts:["a.com"]), count:201))
    check(WritingRules.decode(try! JSONEncoder().encode(many)) == nil, "201 rules rejected")
    let limit = WritingRules(version:1, rules:Array(repeating:WritingRule(.email, hosts:["a.com"]), count:200))
    check(WritingRules.decode(try! JSONEncoder().encode(limit)) != nil, "200 rules accepted")
    check(!WritingRule(.email).matches(ctx("com.apple.mail")), "rule with no criteria never matches")
    check(!WritingRule(.email, bundles:[], hosts:[""]).matches(ctx("com.apple.mail")), "empty lists are no criteria")
    check(WritingRule(.email, bundles:["com.apple.mail"], singleLine:false).matches(ctx("com.apple.mail")), "AND of criteria")
    check(!WritingRule(.email, bundles:["com.apple.mail"], singleLine:true).matches(ctx("com.apple.mail")), "AND fails on one criterion")
    check(!WritingRule(.email, hosts:["a.com"]).matches(ctx("com.apple.mail")), "host criterion needs a host")
    let custom = WritingRules(version:1, rules:[WritingRule(.message, bundles:["com.apple.mail"])])
    check(WritingContext.format(for:ctx("com.apple.mail"), rules:custom) == .message, "custom rules override")
    check(WritingContext.format(for:ctx("com.apple.Notes"), rules:custom) == .clean, "custom table has no defaults")
    check(WritingContext.format(for:secure, rules:custom) == .literal, "sensitive beats custom rules")
    check(WritingRules.builtIn.rules.count <= WritingRules.maxRules, "built in table within limits")

    let overrides: [(String, WritingFormat?, String, String)] = [
        ("as an email tell Sam I'm late", nil, "as an email tell Sam I'm late", "start phrase needs punctuation"),
        ("As an email marketer, I recommend it", nil, "As an email marketer, I recommend it", "a start phrase inside prose"),
        ("Tell Sam I'm late as an email", nil, "Tell Sam I'm late as an email", "an end phrase needs a comma"),
        ("Tell Sam I'm late. As an email.", nil, "Tell Sam I'm late. As an email.", "a full stop does not set an end phrase apart"),
        ("As an email. Hi Sam", nil, "As an email. Hi Sam", "a full stop does not set a start phrase apart"),
        ("as an email - hi Sam", nil, "as an email - hi Sam", "a dash does not set a start phrase apart"),
        ("Tell Sam I'm late, as a message.", .message, "Tell Sam I'm late", "end message with punctuation"),
        ("as an email, tell Sam I'm late", .email, "tell Sam I'm late", "start email with comma"),
        ("As a text, running late", .message, "running late", "start text"),
        ("running late as a text", nil, "running late as a text", "bare end text is prose"),
        ("running late, as a text", .message, "running late", "end text after comma"),
        ("Make it a prompt: a cat on a bike", .prompt, "a cat on a bike", "make it a prompt"),
        ("a cat on a bike as a prompt", nil, "a cat on a bike as a prompt", "bare as a prompt is prose"),
        ("a cat on a bike, as a prompt", .prompt, "a cat on a bike", "as a prompt after comma"),
        ("Verbatim, call me on 0412", .literal, "call me on 0412", "verbatim start"),
        ("Verbatim call me", nil, "Verbatim call me", "a leading verbatim needs a comma, colon or full stop"),
        ("Verbatim. Call me.", .literal, "Call me.", "a leading verbatim with a full stop"),
        ("Verbatim transcripts are required", nil, "Verbatim transcripts are required", "verbatim as an adjective keeps its word"),
        ("Verbatim means exact", nil, "Verbatim means exact", "verbatim as a subject keeps its word"),
        ("word for word is how she wrote it", nil, "word for word is how she wrote it", "word for word as a subject keeps its words"),
        ("Verbatim-style quotes are fine", nil, "Verbatim-style quotes are fine", "a hyphen joins a word"),
        ("Verbatim? No, paraphrase it", nil, "Verbatim? No, paraphrase it", "a question mark keeps the word"),
        ("Verbatim's meaning is exact", nil, "Verbatim's meaning is exact", "a possessive keeps the word"),
        ("Verbatim... I think so", nil, "Verbatim... I think so", "an ellipsis keeps the word"),
        ("He quoted me. Verbatim.", nil, "He quoted me. Verbatim.", "verbatim elsewhere is an ordinary word"),
        ("The summary is: verbatim.", nil, "The summary is: verbatim.", "verbatim after a colon is an ordinary word"),
        ("call me on 0412, word for word", .literal, "call me on 0412", "word for word at the end after a comma"),
        ("call me on 0412 word for word", nil, "call me on 0412 word for word", "bare end word for word is not an override"),
        ("AS AN EMAIL: Hello there", .email, "Hello there", "case and punctuation"),
        ("As an email marketer, I recommend it", nil, "As an email marketer, I recommend it", "as an email marketer is not an override"),
        ("as a message, are you coming?", .message, "are you coming?", "question mark kept"),
        ("verbatim: the discount is 15%", .literal, "the discount is 15%", "verbatim keeps percent"),
        ("-5 degrees tonight, as a message", .message, "-5 degrees tonight", "leading minus kept"),
        ("@sam running late, as a message", .message, "@sam running late", "handle kept"),
        ("verbatim say \"hello\"", nil, "verbatim say \"hello\"", "a leading verbatim with no mark is a word"),
        ("verbatim, say \"hello\"", .literal, "say \"hello\"", "quotes kept"),
        ("Verbatim transcripts are ready, as an email", .email, "Verbatim transcripts are ready", "verbatim as a word, the format phrase at the end"),
        ("Verbatim, transcripts are ready, as an email", .literal, "transcripts are ready, as an email", "a leading verbatim wins and keeps the rest"),
        ("say \"hello\", verbatim", .literal, "say \"hello\"", "end verbatim after a comma"),
        ("I'd rather say it verbatim", nil, "I'd rather say it verbatim", "bare end verbatim is not an override"),
        ("the code is alpha nine, verbatim", .literal, "the code is alpha nine", "end verbatim after a comma"),
        ("the code is alpha nine. Verbatim.", nil, "the code is alpha nine. Verbatim.", "end verbatim after full stop is a word"),
        ("copy it word for word: 12 Main St", nil, "copy it word for word: 12 Main St", "word for word mid is not an override"),
        ("word for word, 12 Main St", .literal, "12 Main St", "word for word at start"),
        ("12 Main St: word for word", nil, "12 Main St: word for word", "word for word at the end is a phrase"),
        ("I sent it as an email", nil, "I sent it as an email", "an end phrase needs a comma"),
        ("  spaced out, as a text  ", .message, "spaced out", "only whitespace trimmed"),
        ("I sent it: as an email", nil, "I sent it: as an email", "a colon does not set an end phrase apart"),
        ("I sent it as an email yesterday", nil, "I sent it as an email yesterday", "mid sentence kept"),
        ("say it verbatim to him please", nil, "say it verbatim to him please", "mid verbatim kept"),
        ("the verbatimly spoken text", nil, "the verbatimly spoken text", "no partial words"),
        ("as an email", nil, "as an email", "empty remainder"),
        ("Verbatim.", nil, "Verbatim.", "empty remainder with punctuation"),
        ("As a message,", nil, "As a message,", "empty remainder after separator"),
        ("see you at five as a textbook", nil, "see you at five as a textbook", "text prefix of longer word")
    ]
    for (input, format, rest, name) in overrides {
        let result = WritingContext.override(in:input)
        check(result.0 == format && result.1 == rest, "override: " + name)
    }

    let tidied: [(String, String, String)] = [
        ("um hello there", "Hello there", "leading filler"),
        ("hello, uh, world", "Hello, world", "bracketed filler"),
        ("I think er we should go", "I think we should go", "er filler"),
        ("erm hmm okay then", "Okay then", "erm and hmm"),
        ("the the cat sat", "The cat sat", "repeat"),
        ("I went to to the shop", "I went to to the shop", "a bare repeat other than the the is kept"),
        ("I went to um to the shop", "I went to to the shop", "to is never collapsed, even after a filler"),
        ("it was very very good.", "It was very very good.", "non stutter word kept"),
        ("the the end.", "The end.", "stutter before full stop"),
        ("what it is is a scam", "What it is is a scam", "is is kept"),
        ("Will will come tomorrow", "Will will come tomorrow", "case differs kept"),
        ("jaldi jaldi karo", "Jaldi jaldi karo", "other language repeat kept"),
        ("The the cat", "The the cat", "mixed case repeat kept"),
        ("I I think so", "I I think so", "a bare pronoun repeat is kept"),
        ("I um I think so", "I think so", "pronoun stutter after a filler"),
        ("she had had enough", "She had had enough", "had had kept"),
        ("I know that that is true", "I know that that is true", "that that kept"),
        ("no, no, it is fine", "No, no, it is fine", "comma separated repeat kept"),
        ("22 22 people", "22 22 people", "number repeat kept"),
        ("I have 3 3 cats", "I have 3 3 cats", "digit repeat kept"),
        ("call 0412 345 678 now", "Call 0412 345 678 now", "digits untouched"),
        ("price is $1,200.50 today", "Price is $1,200.50 today", "currency untouched"),
        ("see https://nunik.co/about um please", "See https://nunik.co/about please", "URL untouched"),
        ("email sam@example.com er today", "Email sam@example.com today", "email untouched"),
        ("he said \"um the the end\" ok", "He said \"um the the end\" ok", "quoted untouched"),
        ("he said “uh the the end” ok", "He said “uh the the end” ok", "curly quoted untouched"),
        ("hello  there   friend", "Hello there friend", "whitespace"),
        ("hello , world !", "Hello, world!", "space before punctuation"),
        ("well uh.", "Well.", "filler before full stop"),
        ("iPhone is great", "iPhone is great", "mixed case first word kept"),
        ("already Fine", "Already Fine", "capitalise first"),
        ("umbrella and uhura", "Umbrella and uhura", "fillers are whole words only"),
        ("uh-huh", "Uh-huh", "hyphenated filler kept"),
        ("um", "", "only a filler"),
        ("ER visit today", "ER visit today", "acronym ER kept"),
        ("line one\num line two", "Line one\nline two", "newline kept")
    ]
    for (input, expected, name) in tidied {
        check(DictationClean.tidy(input) == expected, "tidy: " + name)
    }
    let samples = tidied.map { $0.0 } + ["", "  ", "the the the cat", "um, uh, er", "Hello. Hello hello.", "a a b b", "...", "Um, the the, dog"]
    for sample in samples {
        let once = DictationClean.tidy(sample)
        check(DictationClean.tidy(once) == once, "tidy idempotent")
    }
    check(DictationClean.query("search for best pizza near me.") == "best pizza near me", "query strips prefix and full stop")
    check(DictationClean.query("Look up iPhone cases") == "iPhone cases", "query look up keeps case")
    check(DictationClean.query("google docs pricing") == "google docs pricing", "query keeps google")
    check(DictationClean.query("Google um nunik.co") == "Google nunik.co", "query google not stripped")
    check(DictationClean.query("weather today?") == "weather today", "query strips question mark")
    check(DictationClean.query("search for") == "search for", "query keeps lone prefix")
    check(DictationClean.query("looked up results") == "looked up results", "query prefix only at start")
    check(DictationClean.designCopy("Summer sale starts now.") == "Summer sale starts now", "design copy drops full stop")
    check(DictationClean.designCopy("Ready to go?") == "Ready to go?", "design copy keeps question mark")
    check(DictationClean.designCopy("Wow!") == "Wow!", "design copy keeps exclamation")
    check(DictationClean.designCopy("um big sale") == "Big sale", "design copy tidies")
    check(DictationClean.shape("  um keep this  ", as:.literal) == "  um keep this  ", "literal is unchanged")
    check(DictationClean.shape("um hello", as:.email) == "Hello", "email shape tidies")
    check(DictationClean.shape("search for cats.", as:.query) == "cats", "query shape")
    check(DictationClean.shape("Sale on.", as:.designCopy) == "Sale on", "design copy shape")
    for format in WritingFormat.allCases where format != .literal && format != .query && format != .designCopy {
        check(DictationClean.shape("uh the the plan", as:format) == "The plan", "shape tidies " + format.rawValue)
    }

    let raw = "tell Sam the quote is $1,200.50 due on 21/12/2026 at 3:30 see https://nunik.co/a or mail bob@x.com said \"call me\" @sam #deal 15% off"
    let tokens = ProtectedTokens.extract(raw)
    for token in ["$1,200.50", "21/12/2026", "3:30", "https://nunik.co/a", "bob@x.com", "\"call me\"", "@sam", "#deal", "15%"] {
        check(tokens.contains(token), "extract " + token)
    }
    check(ProtectedTokens.extract("Hello Sam and Mia. Then Jo left")  == ["Sam", "Mia", "Jo"], "proper nouns skip sentence starts")
    check(ProtectedTokens.extract("then I met Anna's dog") == ["Anna's"], "I is not a proper noun")
    check(ProtectedTokens.extract("pay 3.5 or 1,000 or 22") == ["3.5", "1,000", "22"], "numbers in order")
    check(ProtectedTokens.extract("done in 2026.") == ["2026"], "trailing full stop excluded")
    check(ProtectedTokens.extract("see nunik.co now") == ["nunik.co"], "bare domain")
    check(ProtectedTokens.extract("“Big Sale 50” ends") == ["“Big Sale 50”", "Sale", "50"], "tokens inside quotes are extracted")

    let email = "tell Sam the price is $1,200.50 and the meeting is on 21/12/2026 at https://nunik.co/a"
    let good = "Hi Sam,\n\nThe price is $1,200.50 and the meeting is on 21/12/2026 at https://nunik.co/a.\n\nKind regards"
    check(ProtectedTokens.preserved(raw:email, shaped:good), "faithful email rewrite")
    check(ProtectedTokens.preserved(raw:email, shaped:email), "identical text preserved")
    check(ProtectedTokens.preserved(raw:"tell Sam hi", shaped:"Sam, hi"), "name moved to sentence start")
    check(!ProtectedTokens.preserved(raw:email, shaped:good.replacingOccurrences(of:"$1,200.50", with:"$1,250.50")), "changed price fails")
    check(!ProtectedTokens.preserved(raw:email, shaped:good.replacingOccurrences(of:"Sam", with:"there")), "dropped name fails")
    check(!ProtectedTokens.preserved(raw:email, shaped:good.replacingOccurrences(of:"21/12/2026", with:"22/12/2026")), "changed date fails")
    check(!ProtectedTokens.preserved(raw:email, shaped:good.replacingOccurrences(of:"21/12/2026", with:"21 December 2026")), "reformatted date fails")
    check(!ProtectedTokens.preserved(raw:email, shaped:good.replacingOccurrences(of:"nunik.co/a", with:"nunik.co/b")), "altered URL fails")
    check(!ProtectedTokens.preserved(raw:email, shaped:good + "\nPS call me on 0412 345 678"), "new number fails")
    check(!ProtectedTokens.preserved(raw:email, shaped:good + "\nPS write to hi@nunik.co"), "new email fails")
    check(!ProtectedTokens.preserved(raw:email, shaped:good + "\nPS follow @nunik"), "new handle fails")
    check(!ProtectedTokens.preserved(raw:email, shaped:good + "\n#sale"), "new tag fails")
    check(!ProtectedTokens.preserved(raw:"he said \"call me\" later", shaped:"He said, \"phone me\" later."), "reworded quote fails")
    check(ProtectedTokens.preserved(raw:"he said \"call me\" later", shaped:"He said \"call me\" later."), "kept quote passes")
    check(!ProtectedTokens.preserved(raw:"2 apples and 2 pears", shaped:"2 apples and pears"), "dropped repeat of a number fails")
    check(ProtectedTokens.preserved(raw:"buy milk", shaped:"Hi,\n\nPlease buy milk.\n\nThanks,\nKind regards"), "greeting and sign off words allowed")
    check(!ProtectedTokens.preserved(raw:"buy milk", shaped:"Hi,\n\nPlease buy milk.\n\nThanks,\nSam"), "new name fails")

    // Safety review regressions.
    func fails(_ raw:String, _ shaped:String, _ name:String) {
        check(!ProtectedTokens.preserved(raw:raw, shaped:shaped), "strict: " + name)
    }
    func passes(_ raw:String, _ shaped:String, _ name:String) {
        check(ProtectedTokens.preserved(raw:raw, shaped:shaped), "faithful: " + name)
    }
    fails("it is -5 degrees", "It is 5 degrees.", "minus sign dropped")
    fails("it is 5 degrees", "It is -5 degrees.", "minus sign added")
    fails("it is +5 degrees", "It is 5 degrees.", "plus sign dropped")
    fails("meet at 3:30pm", "Meet at 3:30am.", "pm to am")
    fails("budget is $50k", "Budget is $50m.", "k to m")
    fails("we raised 4B", "We raised 4C.", "suffix letter changed")
    fails("it is 15%", "It is 15.", "percent dropped")
    passes("meet at 3:30pm", "Meet at 3:30pm.", "time kept")
    fails("Sam owes 50 and Mia owes 20", "Sam owes 20 and Mia owes 50.", "numbers reordered")
    fails("call 0412 345 678", "Call 0412 678 345.", "phone groups reordered")
    passes("call 0412 345 678", "Call 0412 345 678.", "phone groups kept")
    fails("pay 50", "Pay 50 and 50.", "number added")
    fails("pay 50 and 60", "Pay 50.", "number removed")
    fails("tell him to pay", "Tell him \"pay 500 now\".", "quote with number invented")
    fails("he said hi", "He said \"I agree to the terms\".", "quote invented")
    fails("he said \"call me 5\"", "He said \"call me 6\".", "number inside quote changed")
    fails("see \"a.com\" now", "See \"b.com\" now.", "url inside quote changed")
    check(ProtectedTokens.extract("he said \"mail bob@x.com 5\"").contains("bob@x.com"), "email inside quote extracted")
    check(ProtectedTokens.extract("he said \"mail bob@x.com 5\"").contains("5"), "number inside quote extracted")
    check(ProtectedTokens.extract("he said \"see #deal @sam\"").contains("#deal"), "tag inside quote extracted")
    fails("½ cup of sugar", "¼ cup of sugar.", "fraction changed")
    passes("½ cup of sugar", "½ cup of sugar.", "fraction kept")
    fails("five people came", "Six people came.", "number word changed")
    fails("twenty two people", "22 people.", "word replaced by digits")
    fails("22 people", "Twenty two people.", "digits replaced by words")
    fails("pay it twice", "Pay it once.", "twice to once")
    fails("the third floor", "The fourth floor.", "ordinal changed")
    fails("a dozen eggs", "Half a dozen eggs.", "half added")
    passes("five people came", "Five people came.", "number word case ignored")
    fails("Sam is late", "Tom is late.", "name swapped")
    fails("I met Sam. Sam left", "I met Sam. Tom left.", "second name swapped")
    fails("tell Sam hi", "Tell Sam and Tom hi.", "name added")
    fails("I met Sam. Sam left", "I met Sam. He left.", "repeat name dropped")
    passes("The plan is good", "I think the plan is good.", "sentence start word lowercased")
    fails("Tell Sam hi", "Hi Sam.", "sentence start word dropped")
    passes("tell Sam I am late", "Hi Sam,\n\nPlease note I am late.\n\nKind regards", "greeting and sign off added")
    passes("tell Sam I am late", "Dear Sam,\n\nCould you note I am late.\n\nThanks", "dear and thanks added")
    fails("I can come", "I can't come.", "negation added")
    fails("I can't come", "I can come.", "negation removed")
    fails("I won’t go", "I will go.", "curly negation removed")
    fails("go without it", "Go with it.", "without removed")
    fails("do it never", "Do it always.", "never removed")
    fails("it is no good", "It is good.", "no removed")
    passes("I can't come", "Sorry, I can't come.", "negation kept")
    fails("visit nunik.me", "Visit nunlk.me.", "bare domain altered")
    passes("visit nunik.me", "Visit nunik.me.", "bare domain kept")
    check(ProtectedTokens.extract("see nunik.me now") == ["nunik.me"], "any ending is a domain")
    let stress = String(repeating:"a.", count:4000)
    var started = Date()
    _ = DictationClean.tidy(stress)
    check(Date().timeIntervalSince(started) < 0.2, "tidy is fast on dotted input")
    started = Date()
    _ = ProtectedTokens.preserved(raw:stress, shaped:stress)
    check(Date().timeIntervalSince(started) < 0.2, "preserved is fast on dotted input")

    check(DictationClean.tidy("I use .NET daily") == "I use .NET daily", "dot before letter keeps space")
    check(DictationClean.tidy("it costs .5 dollars") == "It costs .5 dollars", "dot before digit keeps space")
    check(DictationClean.tidy("pay 1, .5 more") == "Pay 1, .5 more", "no 1.5 from 1, .5")
    check(DictationClean.tidy("wait , what") == "Wait, what", "space before comma still fixed")
    check(DictationClean.tidy("Wir treffen uns um 5 Uhr", english:false) == "Wir treffen uns um 5 Uhr", "German um kept")
    check(DictationClean.tidy("Eu tenho um carro", english:false) == "Eu tenho um carro", "Portuguese um kept")
    check(DictationClean.tidy("Er ist hier", english:false) == "Er ist hier", "German Er kept")
    check(DictationClean.tidy("um hello", english:false) == "Um hello", "fillers kept when not English")
    check(DictationClean.tidy("Wir treffen uns um 5 Uhr") == "Wir treffen uns um 5 Uhr", "um before a digit kept")
    check(DictationClean.tidy("Er ist hier") == "Er ist hier", "capitalised Er kept")
    check(DictationClean.tidy("Ah that is right") == "Ah that is right", "capitalised Ah kept")
    check(DictationClean.tidy("Er, I think so") == "I think so", "capitalised Er with comma removed")
    check(DictationClean.tidy("Ah, right") == "Right", "capitalised Ah with comma removed")
    check(DictationClean.query("um search for cats", english:false) == "um search for cats", "query english flag")
    check(DictationClean.designCopy("um big sale", english:false) == "Um big sale", "design copy english flag")
    check(DictationClean.shape("um hello", as:.email, english:false) == "Um hello", "shape english flag")
    check(DictationClean.designCopy("Open 9 a.m.") == "Open 9 a.m.", "a.m. keeps its stop")
    check(DictationClean.designCopy("Close 5 p.m.") == "Close 5 p.m.", "p.m. keeps its stop")
    check(DictationClean.designCopy("Made in the U.S.A.") == "Made in the U.S.A.", "abbreviation keeps its stop")
    check(DictationClean.designCopy("Visit nunik.co.") == "Visit nunik.co.", "inner full stop token kept")
    check(DictationClean.shape(" \num  keep\n", as:.literal) == " \num  keep\n", "literal not trimmed")

    func resolved(_ text:String, _ context:WritingContext) -> (WritingFormat, String, Bool) {
        let result = WritingContext.resolve(text, in:context)
        return (result.format, result.text, result.sensitive)
    }
    let passwordField = ctx(chrome, host:"mail.google.com", label:"Password")
    check(resolved("verbatim hunter two", passwordField) == (.literal, "verbatim hunter two", true), "sensitive ignores override")
    check(resolved("tell Sam hi as an email", passwordField) == (.literal, "tell Sam hi as an email", true), "sensitive keeps text")
    check(resolved("tell Sam hi, as a message", ctx("com.apple.mail")) == (.message, "tell Sam hi", false), "resolve applies override")
    check(resolved("tell Sam hi", ctx("com.apple.mail")) == (.email, "tell Sam hi", false), "resolve falls back to context")
    check(resolved("tell Sam hi", ctx("com.example.unknown")) == (.clean, "tell Sam hi", false), "resolve unknown is clean")
    check(resolved("as an email", ctx("com.apple.Notes")) == (.document, "as an email", false), "resolve empty remainder keeps context")

    for label in ["One-time code", "Verification code", "Security code", "Auth code", "OTP", "2FA code", "TFN", "Tax file number",
                  "BSB", "Account number", "Routing number", "Social security number", "SSN", "Security answer",
                  "Expiry date", "Expiration", "API key", "Access token", "Client secret", "Recovery phrase",
                  "Seed phrase", "Passwort", "Contraseña", "Mot de passe", "Senha", "Card number", "Enter your PIN"] {
        check(WritingContext.isSensitive(ctx(chrome, label:label)), "sensitive: " + label)
    }
    for label in ["Shipping address", "Postcode", "Discount code", "Promo code", "Country code", "Street address", "Message"] {
        check(!WritingContext.isSensitive(ctx(chrome, label:label)), "not sensitive: " + label)
    }

    for bundle in ["com.mitchellh.ghostty", "dev.warp.Warp-Stable", "dev.zed.Zed", "com.sublimetext.4", "com.exafunction.windsurf"] {
        check(WritingContext.format(for:ctx(bundle)) == .literal, "literal editor: " + bundle)
    }
    check(WritingContext.format(for:ctx(chrome, role:"AXTextField", label:"Street address", single:true)) == .clean, "street address is not a query")
    check(WritingContext.format(for:ctx(chrome, role:"AXTextField", label:"Research title", single:true)) == .clean, "research is not search")
    check(WritingContext.format(for:ctx(chrome, role:"AXTextField", label:"Address bar", single:true)) == .query, "address bar phrase")
    check(WritingContext.format(for:ctx(chrome, role:"AXTextField", label:"Search or enter address", single:true)) == .query, "search or enter address")
    check(WritingContext.format(for:ctx(chrome, role:"AXTextField", label:"Search", single:true)) == .query, "search whole word")
    check(WritingContext.format(for:ctx(chrome, role:"AXTextField", label:"Enter URL", single:true)) == .query, "url whole word")
    check(WritingContext.format(for:ctx(chrome, role:"AXTextField", label:"Curl options", single:true)) == .clean, "url inside a word is not a query")
    check(WritingContext.format(for:ctx(chrome, host:"claude.ai.")) == .prompt, "trailing dot host")
    check(WritingContext.format(for:ctx(chrome, host:"chatgpt.com:443")) == .prompt, "host with port")
    check(WritingContext.format(for:ctx(chrome, host:"CLAUDE.AI.:8080")) == .prompt, "upper case host dot and port")
    check(WritingContext.format(for:ctx(chrome, host:"evilchatgpt.com")) == .clean, "lookalike host suffix")
    check(WritingContext.format(for:ctx(chrome, host:"chatgpt.com.evil.io")) == .clean, "lookalike host prefix")
    check(WritingContext.format(for:ctx(chrome, host:"chatgpt.com.evil.io:443")) == .clean, "lookalike host with port")
}
