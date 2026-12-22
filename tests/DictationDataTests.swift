import Foundation

private struct MemorySource: SnippetSource {
    var items: [MemorySnapshot.Snippet]?
    var accepts = true
    func snippets() -> [MemorySnapshot.Snippet]? { items }
    func save(name:String, text:String) -> Bool { accepts && items != nil }
}

/// A source that records saves, to show that only the explicit phrase saves.
private final class RecordingSource: SnippetSource {
    var items: [MemorySnapshot.Snippet] = []
    var saves = 0
    func snippets() -> [MemorySnapshot.Snippet]? { items }
    func save(name:String, text:String) -> Bool {
        var memory = MemorySnapshot(snippets:items)
        guard memory.saveSnippet(name:name, text:text) else { return false }
        items = memory.snippets
        saves += 1
        return true
    }
}

private func target(_ context:WritingContext, pid:Int32 = 100) -> InsertTarget { InsertTarget(pid:pid, context:context) }

func checkDictationData() {
    checkWritingRulesFile()
    checkSnippets()
    checkInsertDecision()
    checkInsertScope()
    checkInsertClaims()
    checkInsertGateTable()
    checkInsertGateRules()
}

// MARK: Rules as data

private func fixtureContexts() -> [WritingContext] {
    func make(_ bundle:String?, _ host:String? = nil, _ role:String? = "AXTextArea", _ label:String? = nil,
              _ single:Bool = false, _ buttons:[String] = []) -> WritingContext {
        WritingContext(bundle:bundle, windowTitle:nil, host:host, fieldRole:role, fieldLabel:label, singleLine:single, nearbyButtons:buttons)
    }
    let chrome = "com.google.Chrome"
    var list: [WritingContext] = []
    let bundles = ["com.apple.mail", "com.microsoft.Outlook", "com.apple.MobileSMS", "com.apple.Messages", "com.apple.iChat",
                   "net.whatsapp.WhatsApp", "com.tinyspeck.slackmacgap", "com.microsoft.teams2", "com.hnc.Discord",
                   "com.apple.Notes", "com.apple.iWork.Pages", "com.microsoft.Word", "md.obsidian", "notion.id",
                   "com.apple.TextEdit", "com.apple.iCal", "com.apple.reminders", "com.apple.Terminal", "com.googlecode.iterm2",
                   "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.mitchellh.ghostty",
                   "dev.warp.Warp-Stable", "dev.zed.Zed", "com.sublimetext.4", "com.exafunction.windsurf",
                   "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.apple.Spotlight", "com.openai.chat",
                   "com.anthropic.claudefordesktop", "com.example.unknown", "com.apple.Safari", chrome]
    for bundle in bundles { list.append(make(bundle)) }
    let hosts = ["chatgpt.com", "chat.openai.com", "claude.ai", "gemini.google.com", "copilot.microsoft.com", "perplexity.ai",
                 "midjourney.com", "mail.google.com", "outlook.live.com", "outlook.office.com", "web.whatsapp.com",
                 "app.slack.com", "discord.com", "messenger.com", "teams.microsoft.com", "canva.com", "www.canva.com",
                 "design.canva.com", "calendar.google.com", "docs.google.com", "notion.so", "www.notion.so", "example.com"]
    for host in hosts {
        list.append(make(chrome, host))
        list.append(make(chrome, host, "AXTextField", "Search", true))
    }
    let labels = ["Message ChatGPT", "Ask anything", "Describe your idea", "Prompt", "Search", "URL", "Address bar",
                  "Search or enter address", "Address and search bar", "Search mail", "Heading", "Title", "Text box", "Password"]
    for label in labels {
        list.append(make(chrome, "example.com", "AXTextField", label, true))
        list.append(make(nil, nil, "AXTextArea", label, false))
    }
    list.append(make(nil, nil, "AXSearchField"))
    list.append(make(nil, nil, "AXSecureTextField"))
    list.append(make(chrome, "example.com", "AXTextArea", nil, false, ["Cancel", "Generate"]))
    list.append(make(chrome, "example.com", "AXTextArea", nil, false, ["Send"]))
    list.append(make(nil, nil, nil))
    return list
}

private func checkWritingRulesFile() {
    let path = FileManager.default.currentDirectoryPath + "/packs/writing.json"
    guard let data = FileManager.default.contents(atPath:path) else { check(false, "packs/writing.json is missing"); return }
    check(data.count <= WritingRules.maxFileBytes, "the rules file is small")
    guard let table = WritingRules.validated(data) else { check(false, "packs/writing.json is invalid"); return }
    check(table.version == WritingRules.builtIn.version && table.rules == WritingRules.builtIn.rules,
          "the file holds exactly the rules of the Swift table")
    let loaded = WritingRules.load(data)
    check(loaded.usedFile, "a valid file is used")
    // Identical in effect on a fixture set, for every spoken field and every format.
    let contexts = fixtureContexts()
    check(contexts.count > 100, "a broad fixture set")
    var seen = Set<WritingFormat>()
    for context in contexts {
        let fromFile = WritingContext.format(for:context, rules:loaded.rules)
        let fromSwift = WritingContext.format(for:context, rules:.builtIn)
        check(fromFile == fromSwift, "file and table agree for " + (context.bundle ?? context.host ?? context.fieldLabel ?? "unknown"))
        seen.insert(fromFile)
    }
    for format in [WritingFormat.email, .message, .prompt, .document, .literal, .query, .designCopy, .entry, .clean] {
        check(seen.contains(format), "the fixture set reaches " + format.rawValue)
    }
    let cases = [("um hi Sam", "com.apple.mail"), ("um running late", "com.apple.MobileSMS"), ("um ls", "com.apple.Terminal")]
    for (said, bundle) in cases {
        let context = WritingContext(bundle:bundle, fieldRole:"AXTextArea")
        let a = DictationPipeline.run(said, context:context, rules:loaded.rules)
        let b = DictationPipeline.run(said, context:context, rules:.builtIn)
        check(a == b, "the pipeline gives the same result from either source")
    }

    // A missing or bad file falls back to the Swift table.
    check(WritingRules.load(nil).usedFile == false && WritingRules.load(nil).rules.rules == WritingRules.builtIn.rules, "no file uses the table")
    let broken: [Data] = [Data(), Data("not json".utf8), Data("{}".utf8), Data("{\"version\":1,\"rules\":[]}".utf8),
                          Data("{\"version\":2,\"rules\":[{\"format\":\"email\",\"bundles\":[\"a\"]}]}".utf8),
                          Data("{\"version\":1,\"rules\":[{\"format\":\"poem\",\"bundles\":[\"a\"]}]}".utf8),
                          Data("{\"version\":1,\"rules\":[{\"format\":\"email\"}]}".utf8),
                          Data("{\"version\":1,\"rules\":[{\"format\":\"email\",\"bundles\":[\"\"]}]}".utf8),
                          Data("{\"version\":1,\"rules\":[{\"format\":\"email\",\"bundles\":[\"a b\"]}]}".utf8),
                          Data(String(repeating:" ", count:WritingRules.maxFileBytes + 1).utf8)]
    for bytes in broken {
        check(WritingRules.validated(bytes) == nil, "a bad file is refused")
        let fallback = WritingRules.load(bytes)
        check(!fallback.usedFile && fallback.rules.rules == WritingRules.builtIn.rules, "a bad file falls back to the table")
    }
    let good = Data("{\"version\":1,\"rules\":[{\"format\":\"email\",\"bundles\":[\"com.example.mail\"]}]}".utf8)
    check(WritingRules.load(good).usedFile && WritingRules.load(good).rules.rules.count == 1, "a small valid file replaces the table")
    var tooMany = "{\"version\":1,\"rules\":["
    tooMany += (0..<201).map { _ in "{\"format\":\"email\",\"bundles\":[\"a\"]}" }.joined(separator:",") + "]}"
    check(WritingRules.validated(Data(tooMany.utf8)) == nil, "too many rules are refused")
}

// MARK: Snippets

private func snippet(_ name:String, _ text:String) -> MemorySnapshot.Snippet { .init(name:name, text:text) }

private func checkSnippets() {
    check(SnippetCommand.parse("insert my signature") == .insert("my signature"), "insert my signature")
    check(SnippetCommand.parse("Insert Sign off.") == .insert("Sign off"), "insert a named snippet, punctuation dropped")
    check(SnippetCommand.parse("save this as snippet Sign off") == .save("Sign off"), "save phrase")
    check(SnippetCommand.parse("Save this as a snippet, Sign off.") == .save("Sign off"), "save phrase with a comma and an article")
    check(SnippetCommand.parse("save this as snippet") == .invalid, "a save without a name is invalid")
    check(SnippetCommand.parse("save this as snippet " + String(repeating:"a", count:61)) == .invalid, "a too long name is invalid")
    // Other commands are not taken over.
    for other in ["insert draft", "Insert draft into TextEdit.", "insert draft into the text editor", "insert it", "insert that",
                  "insert the draft into TextEdit", "insert", "insertion point", "add to draft insert my signature", "make a note",
                  "save this routine as morning", "save routine as lunch", "undo draft"] {
        check(SnippetCommand.parse(other) == nil, "not a snippet command: " + other)
    }
    check(DriveDraftEdit.parse("insert my signature") == .insertSnippet("my signature"), "draft edit: insert snippet")
    check(DriveDraftEdit.parse("save this as snippet Hello") == .saveSnippet("Hello"), "draft edit: save snippet")
    check(DriveDraftEdit.parse("insert draft") == nil && DriveDraftEdit.parse("insert it") == nil, "draft edit leaves the other insert phrases alone")
    check(DriveDraftEdit.parse("make a note, insert my signature") == .add("insert my signature"), "literal draft text stays literal")
    check(DriveDraftEdit.parse("save this as snippet") == .invalid, "draft edit: bad save is invalid")

    // Resolution by exact normalised name.
    let source = MemorySource(items:[snippet("Signature", "Kind regards,\nAlex"), snippet("Sign  OFF", "Cheers"), snippet("my address", "1 George St")])
    check(SnippetCommand.resolve("my signature", in:source) == "Kind regards,\nAlex", "my signature finds Signature")
    check(SnippetCommand.resolve("signature", in:source) == "Kind regards,\nAlex", "exact name")
    check(SnippetCommand.resolve("SIGN off", in:source) == "Cheers", "case and spacing do not matter")
    check(SnippetCommand.resolve("my address", in:source) == "1 George St", "a saved name that starts with my")
    check(SnippetCommand.resolve("address", in:source) == nil, "no fuzzy match")
    check(SnippetCommand.resolve("sig", in:source) == nil && SnippetCommand.resolve("signatures", in:source) == nil, "no partial match")
    check(SnippetCommand.resolve("", in:source) == nil, "an empty name finds nothing")
    check(SnippetCommand.resolve("signature", in:MemorySource(items:nil)) == nil, "an unavailable store finds nothing")

    // Insert into the draft.
    var draft = Draft()
    _ = draft.append("Thanks for the quote")
    let added = DraftSnippets.insert("my signature", into:draft, from:source)
    check(added.draft?.text == "Thanks for the quote Kind regards,\nAlex" && added.message == "Snippet added to draft", "snippet added after the draft text")
    check(draft.text == "Thanks for the quote", "the original draft is not changed")
    check(added.draft?.canUndo == true, "the snippet can be undone like any phrase")
    let missing = DraftSnippets.insert("nothing", into:draft, from:source)
    check(missing.draft == nil && missing.message == "I don't have a snippet called that", "a missing snippet says so")
    let unavailable = DraftSnippets.insert("signature", into:draft, from:MemorySource(items:nil))
    check(unavailable.draft == nil && unavailable.message == "I don't have a snippet called that", "an unavailable store says the same")
    let none = DraftSnippets.insert("signature", into:draft, from:nil)
    check(none.draft == nil && none.message == SnippetCommand.missing, "no store at all says the same")
    let tabbed = DraftSnippets.insert("tabbed", into:draft, from:MemorySource(items:[snippet("tabbed", "a\tb")]))
    check(tabbed.draft == nil, "a snippet the draft cannot hold is refused")

    // Save only on the explicit phrase.
    let recording = RecordingSource()
    var work = Draft()
    _ = work.append("Kind regards,")
    _ = work.append("Alex")
    check(recording.saves == 0, "nothing is saved by dictating")
    _ = DraftSnippets.insert("signature", into:work, from:recording)
    _ = SnippetCommand.parse("add to draft hello")
    check(recording.saves == 0, "resolving and parsing never save")
    let saved = DraftSnippets.save("Signature", draft:work, to:recording)
    check(saved.saved && saved.message == "Saved as snippet" && recording.saves == 1 && recording.items.first?.text == "Kind regards, Alex",
          "the explicit phrase saves the whole current draft")
    check(SnippetCommand.resolve("my signature", in:recording) == "Kind regards, Alex", "a saved snippet can be inserted")
    let empty = DraftSnippets.save("Empty", draft:Draft(), to:recording)
    check(!empty.saved && recording.saves == 1, "an empty draft is not saved")
    let badName = DraftSnippets.save(" padded", draft:work, to:recording)
    check(!badName.saved && recording.saves == 1, "an invalid name is not saved")
    var long = Draft()
    _ = long.append(String(repeating:"a", count:2001))
    check(!DraftSnippets.save("Long", draft:long, to:recording).saved, "a draft over the snippet limit is not saved")
    let off = DraftSnippets.save("Signature", draft:work, to:MemorySource(items:nil))
    check(!off.saved && off.message.contains("not available"), "an unavailable store saves nothing and says so")
    check(!DraftSnippets.save("Signature", draft:work, to:nil).saved, "no store saves nothing")
    check(!DraftSnippets.save("Signature", draft:work, to:MemorySource(items:[], accepts:false)).saved, "a refused save is reported")
}

// MARK: Insert into the focused field

private func checkInsertDecision() {
    let mail = WritingContext(bundle:"com.apple.mail", fieldRole:"AXTextArea")
    let onset = target(mail)
    let result = DictationPipeline.run("um hi Sam the total is $50", context:mail)
    check(result.shaped == "Hi Sam the total is $50", "shaped for the insert tests")
    let draftText = result.shaped
    guard var item = DictationInsertion(draft:draftText, result:result, onset:onset) else { check(false, "insertion is created"); return }

    check(DictationInsert.pressesReturn == false, "insertion never presses Return")
    check(DictationInsert.key == "proxa.dictation.insert", "the key name")
    check(DictationInsert.parse("insert it") == .insert && DictationInsert.parse("Proxa, insert that.") == .insert, "insert phrases")
    check(DictationInsert.parse("use what I said") == .useWhatISaid && DictationInsert.parse("undo that") == .undo, "use what I said and undo that")
    check(DictationInsert.parse("insert draft") == nil && DictationInsert.parse("insert my signature") == nil, "other insert phrases are not claimed")

    // The key is off: nothing is decided.
    check(item.plan(.insert, enabled:false, now:onset, draft:draftText) == .refuse("Dictation insert is off"), "off by default")
    // On, same field, same draft: the shaped whole draft goes through the existing insertion.
    check(item.plan(.insert, enabled:true, now:onset, draft:draftText) == .insert(draftText), "the shaped draft is the text to insert")
    check(item.shaped == draftText && item.raw == "um hi Sam the total is $50", "both versions are kept")
    // Target checks.
    check(item.plan(.insert, enabled:true, now:nil, draft:draftText) == .refuse("The field changed. Click back into it and ask again"), "an unreadable field refuses")
    let otherApp = target(WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea"))
    check(item.plan(.insert, enabled:true, now:otherApp, draft:draftText) != .insert(draftText), "another app refuses")
    var otherField = onset
    otherField.fieldLabel = "Subject"
    check(item.plan(.insert, enabled:true, now:otherField, draft:draftText) != .insert(draftText), "another field refuses")
    check(item.plan(.insert, enabled:true, now:target(mail, pid:101), draft:draftText) != .insert(draftText), "another process refuses")
    check(item.plan(.insert, enabled:true, now:onset, draft:draftText + " more") == .refuse("The draft changed. Nothing inserted"), "a changed draft refuses")

    // Use what I said inserts the raw version, and only when it differs.
    check(item.plan(.useWhatISaid, enabled:true, now:onset, draft:draftText) == .insert(item.raw), "use what I said inserts the heard words")
    let plain = DictationPipeline.run("Hi Sam", context:mail)
    if let same = DictationInsertion(draft:plain.shaped, result:plain, onset:onset) {
        check(same.plan(.useWhatISaid, enabled:true, now:onset, draft:plain.shaped) == .refuse("What you said is the same text"), "nothing different to use")
    } else { check(false, "plain insertion") }

    // Undo and the sequence.
    check(item.plan(.undo, enabled:true, now:onset, draft:draftText) == .refuse("Nothing inserted to undo"), "nothing to undo yet")
    item.didInsert(.shaped)
    check(item.inserted == .shaped, "recorded as inserted")
    check(item.plan(.insert, enabled:true, now:onset, draft:draftText) == .refuse("Already inserted. Say undo that first"), "no second insert")
    check(item.plan(.undo, enabled:true, now:nil, draft:draftText) == .undo, "undo goes to the existing undo")
    item.didUndo()
    check(item.inserted == nil && item.plan(.useWhatISaid, enabled:true, now:onset, draft:draftText) == .insert(item.raw), "after undo, use what I said works")
    item.didInsert(.raw)
    check(item.inserted == .raw, "raw recorded")

    // Never a line break that could send, never a secret field.
    let chat = WritingContext(bundle:"com.apple.MobileSMS", fieldRole:"AXTextArea")
    let said = DictationPipeline.run("um see you at 6", context:chat)
    let firstChat = DictationResult(format:.message, transcript:"first", spoken:"First line\nSecond line", body:"First line\nSecond line",
                                    shaped:"First line\nSecond line", sensitive:false)
    let heldChat = DictationInsertion(draft:firstChat.shaped, result:firstChat, onset:target(chat))
    if let lines = DictationInsertion(draft:"First line\nSecond line " + said.shaped, result:said, onset:target(chat), previous:heldChat) {
        check(lines.plan(.insert, enabled:true, now:target(chat), draft:lines.shaped) == .refuse("A line break could send this. Insert it yourself"),
              "a multi-line draft is not inserted into a message field")
    } else { check(false, "multi-line insertion") }
    let note = WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea")
    let noteSaid = DictationPipeline.run("um the plan", context:note)
    let firstNote = DictationResult(format:.document, transcript:"first", spoken:"First line", body:"First line",
                                    shaped:"First line", sensitive:false)
    let heldNote = DictationInsertion(draft:firstNote.shaped, result:firstNote, onset:target(note))
    if let lines = DictationInsertion(draft:"First line\n" + noteSaid.shaped, result:noteSaid, onset:target(note), previous:heldNote) {
        check(lines.plan(.insert, enabled:true, now:target(note), draft:lines.shaped) == .insert(lines.shaped), "a document field takes line breaks")
    } else { check(false, "document insertion") }
    let secret = DictationPipeline.run("um hunter2", context:WritingContext(bundle:"com.example", fieldRole:"AXSecureTextField"))
    check(DictationInsertion(draft:secret.shaped, result:secret, onset:target(mail)) == nil, "a secret field is never offered for insertion")
    check(DictationInsertion(draft:"unrelated", result:result, onset:onset) == nil, "a draft that no longer ends with the phrase is refused")
    check(DictationInsertion(draft:"a\u{7}b " + result.shaped, result:result, onset:onset) == nil, "control characters are refused")
    for decision in [item.plan(.insert, enabled:true, now:onset, draft:draftText), item.plan(.undo, enabled:true, now:onset, draft:draftText)] {
        if case .insert(let text) = decision { check(!text.hasSuffix("\n"), "inserted text never ends with a line break") }
    }
}

// MARK: The gate, as a table

private func gateOnset(_ bundle:String, role:String, single:Bool) -> InsertTarget {
    var context = WritingContext(bundle:bundle, fieldRole:role)
    context.singleLine = single
    return InsertTarget(pid:100, context:context)
}

private func gateField(_ bundle:String, role:String, single:Bool) -> InsertField {
    var context = WritingContext(bundle:bundle, fieldRole:role)
    context.singleLine = single
    return InsertField(pid:100, context:context, role:role)
}

private func kind(_ gate:DictationInsert.Gate) -> String {
    switch gate {
    case .insert: return "insert"
    case .ask: return "ask"
    case .refuse: return "refuse"
    }
}

private struct GateRow {
    var name = ""
    var bundle = "com.apple.Notes"
    var role = "AXTextArea"
    var single = false
    var secure = false
    var sheet = false
    var changed = false
    var length = 10
    var text = "Hello there"
    var format = WritingFormat.document
    var expect = "insert"
}

private func runGate(_ row:GateRow) -> DictationInsert.Gate {
    let onset = gateOnset(row.bundle, role:row.role, single:row.single)
    var field = gateField(row.bundle, role:row.role, single:row.single)
    field.secure = row.secure
    field.sheet = row.sheet
    field.length = row.length
    if row.changed { field.sameField = false }
    return DictationInsert.gate(text:row.text, format:row.format, onset:onset, now:field)
}

private func checkInsertGateTable() {
    var rows: [GateRow] = []
    func add(_ name:String, _ expect:String, _ change:(inout GateRow) -> Void) {
        var row = GateRow()
        row.name = name
        row.expect = expect
        change(&row)
        rows.append(row)
    }
    // App and role.
    add("Notes body", "insert") { _ in }
    add("Mail body", "ask") { $0.bundle = "com.apple.mail"; $0.format = .email }
    add("Mail subject", "ask") { $0.bundle = "com.apple.mail"; $0.role = "AXTextField"; $0.single = true; $0.format = .email }
    add("Messages compose", "ask") { $0.bundle = "com.apple.MobileSMS"; $0.format = .message }
    add("Reminders title", "insert") { $0.bundle = "com.apple.reminders"; $0.role = "AXTextField"; $0.single = true; $0.format = .entry }
    add("Calendar title", "insert") { $0.bundle = "com.apple.iCal"; $0.role = "AXTextField"; $0.single = true; $0.format = .entry }
    add("TextEdit body", "insert") { $0.bundle = "com.apple.TextEdit" }
    add("Pages is not in scope", "refuse") { $0.bundle = "com.apple.iWork.Pages" }
    add("Notes has no single line field", "refuse") { $0.role = "AXTextField"; $0.single = true }
    add("combo box", "refuse") { $0.role = "AXComboBox" }
    add("static text", "refuse") { $0.role = "AXStaticText" }
    add("button", "refuse") { $0.role = "AXButton" }
    // Secure, protected, sheet.
    add("secure field", "refuse") { $0.secure = true }
    add("secure role", "refuse") { $0.role = "AXSecureTextField" }
    add("Terminal is protected", "refuse") { $0.bundle = "com.apple.Terminal" }
    add("password manager is protected", "refuse") { $0.bundle = "com.1password.1password" }
    add("keychain is protected", "refuse") { $0.bundle = "com.apple.keychainaccess" }
    add("sheet attached now", "refuse") { $0.sheet = true }
    // Identity.
    add("field changed", "refuse") { $0.changed = true }
    // Length.
    add("ten thousand units is the cap", "insert") { $0.text = String(repeating:"a", count:10_000) }
    add("one over the cap", "refuse") { $0.text = String(repeating:"a", count:10_001) }
    add("field at its limit", "insert") { $0.length = 50_000 }
    add("field over its limit", "refuse") { $0.length = 50_001 }
    add("empty text", "refuse") { $0.text = "" }
    add("control character", "refuse") { $0.text = "a\u{7}b" }
    // Line breaks.
    add("Notes keeps inner line breaks", "insert") { $0.text = "One\nTwo" }
    add("Notes drops a trailing line break", "insert") { $0.text = "One\n" }
    add("single line refuses a line break", "refuse") { $0.bundle = "com.apple.reminders"; $0.role = "AXTextField"; $0.single = true; $0.format = .entry; $0.text = "a\nb" }
    add("message refuses a line break", "refuse") { $0.bundle = "com.apple.MobileSMS"; $0.format = .message; $0.text = "a\nb" }
    add("Mail body keeps a paragraph", "ask") { $0.bundle = "com.apple.mail"; $0.format = .email; $0.text = "Hi\n\nThanks" }
    add("Mail subject refuses a line break", "refuse") { $0.bundle = "com.apple.mail"; $0.role = "AXTextField"; $0.single = true; $0.format = .email; $0.text = "a\nb" }
    for row in rows {
        let outcome = kind(runGate(row))
        check(outcome == row.expect, "gate table: " + row.name + " gave " + outcome)
    }
    check(rows.count >= 30, "the gate table has its rows")
}

private func checkInsertGateRules() {
    // The inserted text never ends with a line break, in any field.
    var notes = GateRow()
    notes.text = "One\nTwo\n\n"
    check(runGate(notes) == .insert("One\nTwo"), "trailing line breaks are dropped, inner ones kept")
    var title = GateRow()
    title.bundle = "com.apple.reminders"
    title.role = "AXTextField"
    title.single = true
    title.format = .entry
    title.text = "Call Sam\n"
    check(runGate(title) == .insert("Call Sam"), "a single line field gets text only, with no trailing newline")
    var mail = GateRow()
    mail.bundle = "com.apple.mail"
    mail.format = .email
    mail.text = "Hi Sam\n"
    if case .ask(let text, let warning) = runGate(mail) {
        check(text == "Hi Sam" && warning.contains("never sends"), "Mail asks, with the text and a warning, and no trailing newline")
    } else { check(false, "Mail asks") }
    check(DictationInsert.finalText("a\n", oneLine:true) == "a" && DictationInsert.finalText("a\nb", oneLine:true) == nil, "final text rule")
    check(DictationInsert.pressesReturn == false, "the gate never presses Return")

    // Reasons are plain and always say that nothing was inserted.
    var web = GateRow()
    web.bundle = "com.google.Chrome"
    var chrome = gateField("com.google.Chrome", role:"AXTextArea", single:false)
    chrome.web = true
    let webGate = DictationInsert.gate(text:"Hello", format:.document, onset:gateOnset("com.google.Chrome", role:"AXTextArea", single:false), now:chrome)
    if case .refuse(let reason) = webGate { check(reason.contains("Web text boxes") && reason.contains("Nothing inserted"), "a web text box refuses plainly") }
    else { check(false, "a web text box refuses") }
    // A page host alone is enough to refuse, even from an app that reports no web flag.
    var hosted = gateField("com.apple.Notes", role:"AXTextArea", single:false)
    hosted.context.host = "docs.google.com"
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:gateOnset("com.apple.Notes", role:"AXTextArea", single:false), now:hosted)) == "refuse", "a host refuses")

    // Read only, secret label, sheet at onset, unreadable field, Stop.
    let onset = gateOnset("com.apple.Notes", role:"AXTextArea", single:false)
    var readOnly = gateField("com.apple.Notes", role:"AXTextArea", single:false)
    readOnly.writable = false
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:onset, now:readOnly)) == "refuse", "a read only field refuses")
    var secret = WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea", fieldLabel:"Password")
    secret.singleLine = false
    var labelled = InsertField(pid:100, context:secret, role:"AXTextArea")
    labelled.length = 0
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:onset, now:labelled)) == "refuse", "a secret label refuses")
    let plainField = gateField("com.apple.Notes", role:"AXTextArea", single:false)
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:onset, now:plainField, onsetSheet:true)) == "refuse", "a sheet at onset refuses")
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:onset, now:nil)) == "refuse", "an unreadable field refuses")
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:onset, now:plainField, stopped:true)) == "refuse", "nothing is inserted after Stop")
    check(DictationInsert.gate(text:"Hello", format:.document, onset:onset, now:plainField, stopped:true) ==
          .refuse("Stopped. Nothing inserted."), "Stop says so")
    var otherWindow = plainField
    otherWindow.sameWindow = false
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:onset, now:otherWindow)) == "refuse", "another window refuses")
    var otherProcess = plainField
    otherProcess.pid = 101
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:onset, now:otherProcess)) == "refuse", "another process refuses")
    var otherLabel = gateField("com.apple.Notes", role:"AXTextArea", single:false)
    otherLabel.context.fieldLabel = "Title"
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:onset, now:otherLabel)) == "refuse", "another label refuses")

    // A send or submit control: only Mail and Messages compose formats may go in, and only behind a warning.
    var withSend = gateField("com.apple.Notes", role:"AXTextArea", single:false)
    withSend.context.nearbyButtons = ["Send"]
    let sendOnset = gateOnset("com.apple.Notes", role:"AXTextArea", single:false)
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:sendOnset, now:withSend)) == "refuse", "a send control in a document refuses")
    var consequential = gateField("com.apple.Notes", role:"AXTextArea", single:false)
    consequential.consequentialControl = true
    check(kind(DictationInsert.gate(text:"Hello", format:.document, onset:sendOnset, now:consequential)) == "refuse", "a flagged control refuses")
    var mailPrompt = GateRow()
    mailPrompt.bundle = "com.apple.mail"
    mailPrompt.format = .prompt
    check(kind(runGate(mailPrompt)) == "refuse", "Mail with a format the table does not allow refuses")

    // Through the insertion: the key, the draft, the version and the gate, in that order.
    let context = WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea")
    let said = DictationResult(format:.document, transcript:"the plan", spoken:"the plan", body:"the plan",
                               shaped:"The plan is to launch on 12 May\n", sensitive:false)
    guard var item = DictationInsertion(draft:said.shaped, result:said, onset:InsertTarget(pid:100, context:context)) else {
        check(false, "a draft with a trailing line break is held"); return
    }
    let clean = "The plan is to launch on 12 May"
    let now = InsertField(pid:100, context:context, role:"AXTextArea")
    check(item.decide(.insert, enabled:false, now:now, draft:item.shaped) == .refuse("Dictation insert is off"), "off by default, so nothing is decided")
    check(item.decide(.insert, enabled:true, now:now, draft:item.shaped) == .insert(clean), "decide drops the trailing line break")
    check(item.decide(.useWhatISaid, enabled:true, now:now, draft:item.shaped) == .insert(item.raw), "use what I said goes through the gate too")
    check(item.decide(.insert, enabled:true, now:now, draft:"changed") == .refuse("The draft changed. Nothing inserted"), "a changed draft refuses")
    item.didInsert(.shaped)
    check(item.decide(.undo, enabled:true, now:nil, draft:item.shaped) == .undo, "undo goes to the existing undo")
    check(item.decide(.insert, enabled:true, now:now, draft:item.shaped) == .refuse("Already inserted. Say undo that first"), "no second insert")
    item.didUndo()
    check(item.decide(.useWhatISaid, enabled:true, now:now, draft:item.shaped) == .insert(item.raw), "after undo the heard words can go in")
}

// MARK: Only text dictated into this field goes in

private func phrase(_ spoken:String, _ context:WritingContext) -> DictationResult {
    DictationResult(format:.message, transcript:spoken, spoken:spoken, body:spoken, shaped:spoken.capitalized, sensitive:false)
}

/// The text a decision would put in, whether it goes straight in or behind the send warning.
private func offered(_ decision:DictationInsert.Decision) -> String? {
    switch decision {
    case .insert(let text): return text
    case .ask(let text, _): return text
    case .undo, .refuse: return nil
    }
}

private func checkInsertScope() {
    let messages = WritingContext(bundle:"com.apple.MobileSMS", fieldRole:"AXTextField", fieldLabel:"Message", singleLine:true)
    let notes = WritingContext(bundle:"com.apple.Notes", fieldRole:"AXTextArea")
    let late = phrase("running late", messages)
    let secret = "Board notes: salary review for Sam is confidential. "
    let messagesOnset = target(messages, pid:42)
    var now = InsertField(pid:42, context:messages, role:"AXTextField")
    now.length = 0

    // An earlier phrase dictated for another app is never offered, raw or shaped.
    let mixed = secret + late.shaped
    guard let other = DictationInsertion(draft:mixed, result:late, onset:messagesOnset) else { check(false, "held"); return }
    check(other.shaped == late.shaped && other.raw == late.spoken, "an earlier phrase from another app is left out of both versions")
    check(offered(other.decide(.insert, enabled:true, now:now, draft:mixed)) == late.shaped, "only the new phrase is offered")
    check(!other.shaped.contains("salary") && !other.raw.contains("salary"), "nothing from the other app is held")
    check(other.decide(.insert, enabled:true, now:now, draft:secret) == .refuse("The draft changed. Nothing inserted"), "a changed draft refuses")

    // An earlier phrase from a different field of the same app is not carried either.
    let subject = WritingContext(bundle:"com.apple.MobileSMS", fieldRole:"AXTextField", fieldLabel:"Subject", singleLine:true)
    let earlier = phrase("hello there", subject)
    let first = DictationInsertion(draft:earlier.shaped, result:earlier, onset:target(subject, pid:42))
    let joined = earlier.shaped + " " + late.shaped
    let elsewhere = DictationInsertion(draft:joined, result:late, onset:messagesOnset, previous:first)
    check(elsewhere?.shaped == late.shaped, "a phrase from another field of the same app is left out")

    // An empty head holds the phrase alone.
    let alone = DictationInsertion(draft:late.shaped, result:late, onset:messagesOnset)
    check(alone?.shaped == late.shaped && alone?.excluded == "" && alone?.refusal == nil, "an empty head holds the phrase alone")

    // Two phrases dictated into one field are both held, raw and shaped.
    let one = phrase("see you at six", messages)
    let two = phrase("bring the keys", messages)
    let first1 = DictationInsertion(draft:one.shaped, result:one, onset:messagesOnset)
    let both = one.shaped + " " + two.shaped
    let second = DictationInsertion(draft:both, result:two, onset:messagesOnset, previous:first1)
    check(second?.shaped == both, "two phrases in one field are held together")
    check(second?.raw == one.spoken + " " + two.spoken, "the heard words follow the same rule")
    let third = phrase("thanks", messages)
    let more = both + " " + third.shaped
    let chain = second.flatMap { DictationInsertion(draft:more, result:third, onset:messagesOnset, previous:$0) }
    check(chain?.shaped == more, "a third phrase in the same field joins the held text")

    // A phrase after another app's text, then one in this field: the other app's text stays out.
    let notesFirst = phrase("budget numbers", notes)
    let notesHeld = DictationInsertion(draft:notesFirst.shaped, result:notesFirst, onset:target(notes, pid:42))
    let mixedDraft = notesFirst.shaped + " " + one.shaped
    let afterNotes = DictationInsertion(draft:mixedDraft, result:one, onset:messagesOnset, previous:notesHeld)
    let mixedTwo = mixedDraft + " " + two.shaped
    let carried = afterNotes.flatMap { DictationInsertion(draft:mixedTwo, result:two, onset:messagesOnset, previous:$0) }
    check(carried?.shaped == one.shaped + " " + two.shaped, "only the phrases dictated here are held")
    check(carried?.excluded == notesFirst.shaped + " ", "the other text is remembered only to check the draft")

    // The start cannot be established when the draft was edited under a held phrase: refuse in words.
    let edited = "Changed. " + one.shaped + " " + two.shaped
    let unclear = DictationInsertion(draft:edited, result:two, onset:messagesOnset, previous:first1)
    check(unclear?.refusal == DictationInsertion.boundaryRefusal, "an edited draft has no clear start")
    if let unclear {
        let outcome = unclear.decide(.insert, enabled:true, now:now, draft:edited)
        check(outcome == .refuse(DictationInsertion.boundaryRefusal), "it refuses with a plain sentence")
        check(unclear.decide(.useWhatISaid, enabled:true, now:now, draft:edited) == .refuse(DictationInsertion.boundaryRefusal), "use what I said refuses too")
    }

    // Text already inserted is not offered again with the next phrase.
    var done = first1
    done?.didInsert(.shaped)
    let afterDone = done.flatMap { DictationInsertion(draft:both, result:two, onset:messagesOnset, previous:$0) }
    check(afterDone?.shaped == two.shaped, "text already inserted stays out")

    // A rewrite of the latest phrase keeps the held text and the excluded head.
    let rewritten = phrase("bring the keys please", messages)
    let refreshed = second?.refreshed(draft:one.shaped + " " + rewritten.shaped, result:rewritten)
    check(refreshed?.shaped == one.shaped + " " + rewritten.shaped, "a rewrite follows the latest phrase only")
    check(second?.refreshed(draft:"other", result:rewritten) == nil, "a rewrite for a different draft is refused")
    let rewrittenOther = other.refreshed(draft:secret + rewritten.shaped, result:rewritten)
    check(rewrittenOther?.shaped == rewritten.shaped && rewrittenOther?.excluded == secret, "the excluded head survives a rewrite")

    // A wording the person chose for the latest phrase is what "Proxa, insert it" puts into the same field.
    let chosen = "Bring the keys, please"
    let chosenDraft = one.shaped + " " + chosen
    if let held = second {
        if case .ask(let text, _) = held.decide(.insert, enabled:true, now:now, draft:chosenDraft) {
            check(false, "before choosing, a changed draft is not inserted: " + text)
        } else { check(true, "before choosing, a changed draft is not inserted") }
        let picked = held.choosing(chosen, draft:chosenDraft)
        check(picked?.shaped == chosenDraft && picked?.raw == held.raw, "a chosen wording follows the latest phrase, heard words kept")
        if case .ask(let text, _)? = picked?.decide(.insert, enabled:true, now:now, draft:chosenDraft) {
            check(text == chosenDraft, "the chosen wording is inserted behind the same card")
        } else { check(false, "the chosen wording is inserted behind the same card") }
        check(held.choosing(chosen, draft:"something else") == nil, "a wording for another draft is refused")
        check(held.choosing("", draft:one.shaped + " ") == nil, "an empty wording is refused")
        var inserted = held
        inserted.didInsert(.shaped)
        check(inserted.choosing(chosen, draft:chosenDraft) == nil, "nothing is offered again once inserted")
    } else { check(false, "two phrases held for choosing") }
}

private func checkInsertClaims() {
    let mail = WritingContext(bundle:"com.apple.mail", fieldRole:"AXTextArea")
    let said = phrase("hello", mail)
    var held = DictationInsertion(draft:said.shaped, result:said, onset:target(mail))
    check(DictationInsert.claims(.insert, held:nil), "insert it is always claimed, so the person hears why nothing went in")
    check(!DictationInsert.claims(.undo, held:nil), "undo that falls through with nothing held")
    check(!DictationInsert.claims(.useWhatISaid, held:nil), "use what I said falls through with nothing held")
    check(!DictationInsert.claims(.undo, held:held), "undo that falls through when the held text was not inserted")
    check(DictationInsert.claims(.useWhatISaid, held:held), "use what I said is claimed while a phrase is held")
    held?.didInsert(.shaped)
    check(DictationInsert.claims(.undo, held:held), "undo that is claimed once text was inserted")
    held?.didUndo()
    check(!DictationInsert.claims(.undo, held:held), "undo that falls through again after the undo")
}
