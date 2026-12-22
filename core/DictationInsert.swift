import Foundation

/// Decision logic for "Proxa, insert it" into the field that was focused when the person began to speak
/// (`proxa.dictation.insert`, off by default). Pure Foundation. It decides what text may go and whether the
/// target still matches. It writes nothing and presses nothing: the text goes through the existing reviewed and
/// verified draft insertion (`DraftTransfer`, `WriteIdentity` in Desktop.swift), which also owns undo.
/// `DictationInsert.gate` is the one place that says insert, ask or refuse for a field read at the moment of asking.

/// The field as it was at speech onset, reduced to what must still match when the person asks to insert.
struct InsertTarget: Equatable {
    var pid: Int32
    var bundle: String?
    var fieldRole: String?
    var fieldLabel: String?
    var host: String?
    var singleLine: Bool

    init(pid:Int32, context:WritingContext) {
        self.pid = pid
        bundle = context.bundle
        fieldRole = context.fieldRole
        fieldLabel = context.fieldLabel
        host = context.host
        singleLine = context.singleLine
    }
}

enum DictationInsert {
    static let key = "proxa.dictation.insert"
    /// Nothing here ever presses Return, Enter or a Send button. Tests pin this.
    static let pressesReturn = false

    enum Phrase: Equatable { case insert, useWhatISaid, undo }

    /// The spoken phrases, after the wake word. "Insert draft" stays the existing TextEdit command.
    static func parse(_ command:String) -> Phrase? {
        var text = PackText.normalised(command)
        if text.hasPrefix("proxa ") { text = String(text.dropFirst(6)) }
        switch text {
        case "insert it", "insert that", "insert it now": return .insert
        case "use what i said", "use what i said please", "use my words": return .useWhatISaid
        case "undo that", "undo the insert", "undo the insertion": return .undo
        default: return nil
        }
    }

    /// Whether Drive takes this phrase for dictation insert, or lets it fall through to the agent and the rest.
    /// "Undo that" is ours only while an insertion that actually wrote text is held, so the agent's own undo can run
    /// otherwise. "Use what I said" is ours only while an insertion is held. "Insert it" is always ours, so the
    /// person hears why nothing went in.
    static func claims(_ phrase:Phrase, held:DictationInsertion?) -> Bool {
        switch phrase {
        case .insert: return true
        case .useWhatISaid: return held != nil
        case .undo: return held?.inserted != nil
        }
    }

    enum Decision: Equatable {
        /// This whole text goes to the existing reviewed insertion for the field that was focused at onset.
        case insert(String)
        /// Same text, but the window has a send or submit control. The review card says so. Nothing is ever sent.
        case ask(String, warning: String)
        /// Remove the last verified insertion through the existing undo.
        case undo
        case refuse(String)
    }
}

/// One app where dictation may be inserted. Data, not code: the bundle id and the signed system path must both
/// match, and only the listed roles are written. Anything not listed refuses.
struct InsertApp: Equatable {
    let bundle: String
    let name: String
    let path: String
    let roles: [String]
}

/// The field as read at the moment of asking, reduced to values. Native code fills it from the same Accessibility
/// reads the verified write uses; this file only decides.
struct InsertField: Equatable {
    var pid: Int32
    var context: WritingContext
    /// The role as the app reports it, for example AXTextField or AXTextArea.
    var role: String?
    var secure = false
    /// False for a read-only or disabled field.
    var writable = true
    /// A web text box (a DOM tag, or inside a web area).
    var web = false
    /// A sheet is attached to the window now.
    var sheet = false
    /// UTF-16 length of the text already in the field.
    var length = 0
    /// The app, window and field are the very ones that were bound at speech onset.
    var sameWindow = true
    var sameField = true
    /// A send, post, submit or pay control sits in the same form.
    var consequentialControl = false
    /// A text box on a web page in an allowed browser (core/WebFieldInsert.swift). Nil for a native field.
    var webField: WebField?

    init(pid:Int32, context:WritingContext, role:String? = nil) {
        self.pid = pid
        self.context = context
        self.role = role ?? context.fieldRole
    }
}

extension DictationInsert {
    /// The most text already in a field that the verified write accepts. `WriteIdentity.maximumLength` is this value.
    static let documentLimit = 50_000
    /// The most text one insertion carries. `DraftTransfer.maximumLength` is the existing cap.
    static var textLimit: Int { DraftTransfer.maximumLength }

    static let textRoles: Set<String> = ["AXTextField", "AXTextArea"]

    /// Native AppKit fields only. A web text box has no row here: Chrome and Safari pages go through `WebFieldInsert`.
    static let apps: [InsertApp] = [
        InsertApp(bundle: "com.apple.TextEdit", name: "TextEdit", path: "/System/Applications/TextEdit.app", roles: ["AXTextArea"]),
        InsertApp(bundle: "com.apple.Notes", name: "Notes", path: "/System/Applications/Notes.app", roles: ["AXTextArea"]),
        InsertApp(bundle: "com.apple.mail", name: "Mail", path: "/System/Applications/Mail.app", roles: ["AXTextArea", "AXTextField"]),
        InsertApp(bundle: "com.apple.MobileSMS", name: "Messages", path: "/System/Applications/Messages.app", roles: ["AXTextArea", "AXTextField"]),
        InsertApp(bundle: "com.apple.reminders", name: "Reminders", path: "/System/Applications/Reminders.app", roles: ["AXTextArea", "AXTextField"]),
        InsertApp(bundle: "com.apple.iCal", name: "Calendar", path: "/System/Applications/Calendar.app", roles: ["AXTextArea", "AXTextField"])
    ]

    /// The row for this bundle, matched without regard to case.
    static func app(bundle:String?) -> InsertApp? {
        guard let key = bundle?.lowercased() else { return nil }
        return apps.first { $0.bundle.lowercased() == key }
    }

    /// The row only when the running app's bundle id and its install path both match.
    static func app(bundle:String?, path:String?) -> InsertApp? {
        guard let row = app(bundle: bundle), path == row.path else { return nil }
        return row
    }

    private static let browserFragments = ["chrome", "safari", "firefox", "msedge", "brave", "thebrowser", "opera", "vivaldi"]
    static func isBrowser(_ bundle:String?) -> Bool {
        guard let key = bundle?.lowercased() else { return false }
        return browserFragments.contains { key.contains($0) }
    }

    /// Formats where a send control in the window is expected, so the text may go in behind a warning card.
    static let composeFormats: Set<WritingFormat> = [.email, .message]
    /// Formats where a line break could send or submit.
    static let lineBreakFormats: Set<WritingFormat> = [.message, .query, .entry]

    enum Gate: Equatable {
        case insert(String)
        case ask(String, warning: String)
        case refuse(String)
    }

    /// The text that may go, or nil: no trailing line break ever, no line break at all in a one line field or where a
    /// line break could send, plain text only, and within the existing cap.
    static func finalText(_ text:String, oneLine:Bool) -> String? {
        var kept = text
        while let last = kept.last, last.isNewline { kept.removeLast() }
        guard DraftTransfer.accepts(kept), kept.utf16.count <= textLimit else { return nil }
        if oneLine, kept.contains(where: { $0.isNewline }) { return nil }
        return kept
    }

    /// Whether text may go into the field read now, for a draft that was dictated into `onset`. Pure: it reads
    /// nothing, writes nothing and never decides to press anything. Every refusal says plainly that nothing was
    /// inserted. `stopped` is true once Stop has been pressed.
    /// `web` is `proxa.dictation.insert.web` and `safari` is `proxa.browser.safari`. A web text box goes to
    /// `WebFieldInsert.gate` only with `web` on, in Chrome, or in Safari with `safari` on too. Every other web text
    /// box is refused with the sentence the build always said.
    /// `fieldFormat` is the format of the field bound at speech onset, before any spoken override. The compose rule
    /// and the line break rule read it, so "verbatim" said into a Mail or Messages compose field is decided like any
    /// other text there. Nil means the same as `format`.
    static func gate(text:String, format:WritingFormat, onset:InsertTarget, now:InsertField?,
                     onsetSheet:Bool = false, stopped:Bool = false, web:Bool = false, safari:Bool = false,
                     fieldFormat:WritingFormat? = nil) -> Gate {
        let none = " Nothing inserted."
        if stopped { return .refuse("Stopped." + none) }
        guard let now else { return .refuse("Could not read the field." + none) }
        let bundle = now.context.bundle ?? ""
        if AgentWide.refusedApp(bundle) || AgentWide.refusedApp(onset.bundle ?? "") {
            return .refuse("This app is protected." + none)
        }
        if web, now.webField != nil, WebFieldInsert.browserAllowed(bundle, safari: safari) {
            return WebFieldInsert.gate(text: text, format: format, onset: onset, now: now, safari: safari, onsetSheet: onsetSheet,
                                       fieldFormat: fieldFormat)
        }
        guard let row = app(bundle: bundle) else {
            if now.web || now.context.host != nil || isBrowser(bundle) {
                return .refuse("Web text boxes are not supported yet." + none)
            }
            return .refuse("Insert is not set up for this app yet." + none)
        }
        if now.web || now.context.host != nil { return .refuse("Web text boxes are not supported yet." + none) }
        let secretRole = now.role?.contains("Secure") == true
        if now.secure || secretRole || WritingContext.isSensitive(now.context) ||
            WritingContext.isSensitive(WritingContext(bundle: onset.bundle, fieldRole: onset.fieldRole, fieldLabel: onset.fieldLabel)) {
            return .refuse("This looks like a secret field." + none)
        }
        guard let role = now.role, textRoles.contains(role), row.roles.contains(role) else {
            return .refuse("This is not a text field Proxa can write to." + none)
        }
        guard now.writable else { return .refuse("This field is read only." + none) }
        guard now.pid == onset.pid, onset.bundle?.lowercased() == bundle.lowercased(), now.sameWindow, now.sameField,
              InsertTarget(pid: now.pid, context: now.context) == onset else {
            return .refuse("The field changed. Click back into it and ask again." + none)
        }
        if now.sheet || onsetSheet { return .refuse("A sheet is open in this window." + none) }
        guard now.length <= documentLimit else { return .refuse("There is too much text in this field." + none) }
        let oneLine = role == "AXTextField" || onset.singleLine || now.context.singleLine
        guard text.utf16.count <= textLimit else { return .refuse("The draft is too long for one insertion." + none) }
        let breaks = oneLine || lineBreakFormats.contains(format) || fieldFormat.map(lineBreakFormats.contains) == true
        guard let final = finalText(text, oneLine: breaks) else {
            return .refuse((breaks ? "A line break could send this, or this field takes one line. Insert it yourself." :
                "Use plain text and line breaks in your draft.") + none)
        }
        let control = now.consequentialControl || now.context.nearbyButtons.contains {
            RiskTier.label($0) >= .consequential || AgentWide.consequentialWording($0)
        }
        let compose = AgentWide.consequentialBundles.contains(bundle.lowercased())
        if control || compose {
            guard compose, composeFormats.contains(fieldFormat ?? format) else {
                return .refuse("This window has a send or submit control." + none)
            }
            return .ask(final, warning: "Proxa only inserts the text. It never sends. Check it, then send it yourself.")
        }
        return .insert(final)
    }
}

/// The text dictated since speech onset into one bound field, with both versions kept so "use what I said" and
/// "undo that" work. Only text dictated into this same field (same app, window and field) is ever held. Earlier
/// text in the draft that came from another app or field is left out, and `excluded` remembers it so the draft
/// can still be checked for changes.
struct DictationInsertion: Equatable {
    enum Version: Equatable { case shaped, raw }

    let onset: InsertTarget
    let format: WritingFormat
    /// The format of the field bound at onset, before any spoken override.
    let fieldFormat: WritingFormat
    /// What goes in: the phrases dictated into this field, latest phrase as shaped.
    private(set) var shaped: String
    /// The same text with the latest phrase as heard, override and style words included.
    private(set) var raw: String
    private(set) var inserted: Version?
    /// The draft before the held text, which belongs elsewhere and is never inserted.
    let excluded: String
    /// Held text before the latest phrase, with the join, as shaped and as heard.
    private let lead: String
    private let leadRaw: String
    /// Set when the start of the held text could not be established. Every request then refuses.
    let refusal: String?

    static let boundaryRefusal = "Could not tell which words belong to this field. Nothing inserted"

    /// The whole draft this insertion was made from.
    var fullDraft: String { excluded + shaped }

    /// nil for a secret field, for an empty or unplain draft, and when the draft no longer ends with the shaped phrase.
    /// `previous` is the insertion held before this phrase joined the draft. Its text is carried only when it was
    /// bound to this same field and has not been inserted already. Any other earlier text is left out.
    init?(draft:String, result:DictationResult, onset:InsertTarget, previous:DictationInsertion? = nil) {
        guard !result.sensitive, !result.shaped.isEmpty, draft.hasSuffix(result.shaped), DraftTransfer.accepts(draft) else { return nil }
        let head = String(draft.dropLast(result.shaped.count))
        self.onset = onset
        format = result.format
        fieldFormat = result.fieldFormat ?? result.format
        inserted = nil
        var excluded = head
        var lead = ""
        var leadRaw = ""
        var refusal: String?
        if head.isEmpty {
            excluded = ""
        } else if let last = previous, last.onset == onset, last.inserted == nil {
            let join = head.hasPrefix(last.fullDraft) ? String(head.dropFirst(last.fullDraft.count)) : nil
            if let join, join.count <= 2, join.allSatisfy({ $0.isWhitespace }) {
                excluded = last.excluded
                lead = last.shaped + join
                leadRaw = last.raw + join
            } else {
                refusal = DictationInsertion.boundaryRefusal
            }
        }
        self.excluded = excluded
        self.lead = lead
        self.leadRaw = leadRaw
        self.refusal = refusal
        shaped = lead + result.shaped
        raw = leadRaw + result.spoken
    }

    /// The same insertion after the person chose another wording for the latest phrase. The field bound at speech
    /// onset, the heard words and every check made when inserting stay as they were; only the shaped text follows
    /// the draft. Nil once inserted, for a refused insertion, or when the draft does not end with that wording.
    func choosing(_ wording:String, draft:String) -> DictationInsertion? {
        guard inserted == nil, refusal == nil, !wording.isEmpty, draft == excluded + lead + wording,
              DraftTransfer.accepts(draft) else { return nil }
        var next = self
        next.shaped = lead + wording
        return next
    }

    /// The same insertion after a rewrite changed the latest phrase. Nil once inserted or when the draft no longer fits.
    func refreshed(draft:String, result:DictationResult) -> DictationInsertion? {
        guard inserted == nil, !result.sensitive, !result.shaped.isEmpty, draft.hasPrefix(excluded + lead),
              draft.dropFirst((excluded + lead).count) == Substring(result.shaped), DraftTransfer.accepts(draft) else { return nil }
        var next = self
        next.shaped = lead + result.shaped
        next.raw = leadRaw + result.spoken
        return next
    }

    /// Whether a line break could send or submit in this kind of field.
    private var breaksSubmit: Bool {
        onset.singleLine || [.message, .query, .entry].contains(format) || [.message, .query, .entry].contains(fieldFormat)
    }

    func text(_ version:Version) -> String { version == .shaped ? shaped : raw }

    /// What to do for a spoken phrase. `now` is the field reading at the moment of the request, nil when it
    /// could not be read. `draft` is the current draft text and must still equal the draft this was made from.
    func plan(_ phrase:DictationInsert.Phrase, enabled:Bool, now:InsertTarget?, draft:String) -> DictationInsert.Decision {
        guard enabled else { return .refuse("Dictation insert is off") }
        if phrase == .undo {
            return inserted == nil ? .refuse("Nothing inserted to undo") : .undo
        }
        guard inserted == nil else { return .refuse("Already inserted. Say undo that first") }
        if let refusal { return .refuse(refusal) }
        guard let now, now == onset else { return .refuse("The field changed. Click back into it and ask again") }
        guard draft == fullDraft else { return .refuse("The draft changed. Nothing inserted") }
        let version: Version = phrase == .insert ? .shaped : .raw
        if version == .raw, raw == shaped { return .refuse("What you said is the same text") }
        let text = self.text(version)
        guard DraftTransfer.accepts(text) else { return .refuse("Use plain text and line breaks in your draft") }
        if breaksSubmit, text.contains("\n") { return .refuse("A line break could send this. Insert it yourself") }
        return .insert(text)
    }

    /// `plan` first (key, version, draft and the onset match), then the gate for the field read now. `now` is nil when
    /// the field could not be read. The text may differ from the draft only by losing trailing line breaks.
    func decide(_ phrase:DictationInsert.Phrase, enabled:Bool, now:InsertField?, draft:String,
                onsetSheet:Bool = false, stopped:Bool = false, web:Bool = false, safari:Bool = false) -> DictationInsert.Decision {
        let planned = plan(phrase, enabled:enabled, now:now.map { InsertTarget(pid:$0.pid, context:$0.context) }, draft:draft)
        guard case .insert(let text) = planned else { return planned }
        switch DictationInsert.gate(text:text, format:format, onset:onset, now:now, onsetSheet:onsetSheet, stopped:stopped, web:web,
                                    safari:safari, fieldFormat:fieldFormat) {
        case .insert(let kept): return .insert(kept)
        case .ask(let kept, let warning): return .ask(kept, warning:warning)
        case .refuse(let reason): return .refuse(reason)
        }
    }

    /// Call only after the existing insertion verified the text.
    mutating func didInsert(_ version:Version) { inserted = version }
    mutating func didUndo() { inserted = nil }
}
