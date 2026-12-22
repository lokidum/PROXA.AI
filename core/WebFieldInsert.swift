import Foundation

/// A text box on a web page in Chrome, or in Safari with `proxa.browser.safari` on, as read at the moment of asking.
/// Native code fills it from Accessibility attributes only: roles, the DOM identifier and class words a browser
/// publishes, placeholder and label text, nearby button names, whether the value and selected text can be set, and
/// the identity checks against speech onset. It never holds the field's value. Page text in a label is data: it can
/// only make a refusal more likely, never cause an insert or a press.
///
/// Every default fails closed: a value native code did not prove is treated as the unsafe answer.
struct WebField: Equatable {
    var browser: String
    var role: String?
    var subrole: String?
    var domTag: String?
    /// The DOM identifier, class words and any autocomplete hint the browser publishes.
    var hints: [String] = []
    /// Placeholder, title, description, help, the label element and a few nearby words.
    var labels: [String] = []
    var privacy: BrowserPrivacy = .unknown
    /// The field sits inside the page's web area, not in the browser's own toolbar or address field.
    var inPage = false
    /// Exactly one web area between the field and the window: no frame or iframe nested in another page.
    var singleArea = false
    /// The https host of that web area.
    var host: String?
    /// Same web area, same address and same frame as at speech onset (the tab binding). False unless proved.
    var samePage = false
    var sameFrame = false
    var selectedTextSettable = false
    var valueSettable = false
    /// Buttons in the same form or the nearest containers around the field.
    var formButtons: [String] = []
    /// Every button in that scope was read and named within the budget.
    var formButtonsComplete = false
    /// Controls right next to the box (its parent and grandparent), read again before the write.
    var nearbyButtons: [String] = []
    /// The Safari surface the focus is on (core/SafariWeb.swift). Nil for Chrome.
    var safariSurface: SafariWeb.Surface?

    init(browser: String) { self.browser = browser }

    /// Every Accessibility read native code made for these facts either returned a value or said plainly that there
    /// is none. A read that failed or timed out leaves this false, and the gate refuses.
    var readsComplete = false

    /// Only privacy and the Safari surface are known: the window was not ordinary, so nothing else was read.
    var unread: Bool { privacy != .normal || (safariSurface != nil && safariSurface != .page) }
}

enum WebFieldInsert {
    /// "Insert into web text boxes": needed in addition to `proxa.dictation.insert`.
    static let key = "proxa.dictation.insert.web"

    enum Kind: Equatable, Sendable { case text, search, address, password, payment, oneTimeCode, privateDetails, mixedScript, notText }
    /// How the text is written. Both are read back before anything is reported as inserted.
    enum Method: Equatable, Sendable { case selectedText, value }

    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXSearchField"]
    static let none = " Nothing inserted. Your words are still in the Proxa draft."
    static let ignoredWrite = "This web text box did not take the text, and Proxa does not type it for you." + none
    static let privateWindow = "Proxa does not insert into a private window, or one it cannot confirm is not private." + none
    static let changedBeforeWrite = "The text box or page changed while the card was open." + none
    static let unverifiedWrite = "Could not confirm the text landed in the web page. Check the box, or say undo that. Your words are still in the Proxa draft."
    /// The card line for a web box next to a send control. Proxa never presses it, but a page may still react.
    static let askNote = "Proxa does not press Send. The page may react to the text."

    /// Chrome always, Safari only with its own key on. The signed install path is checked by native code too.
    static func browserAllowed(_ bundle: String?, safari: Bool) -> Bool { SafariWeb.readsPages(bundle, safari: safari) }

    static func browserPath(_ bundle: String?) -> String? {
        if SafariWeb.isChrome(bundle) { return SafariWeb.chromePath }
        if SafariWeb.isSafari(bundle) { return SafariWeb.path }
        return nil
    }

    static func browserName(_ bundle: String?) -> String { SafariWeb.isSafari(bundle) ? "Safari" : "Chrome" }

    // MARK: Folding

    /// Zero-width and other invisible format characters removed, so "Pa\u{200B}ssword" reads as "Password".
    static func visible(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars where scalar.properties.generalCategory != .format { kept.append(scalar) }
        return String(kept)
    }

    /// NFKC, full and half width, case and diacritics folded, so look-alike spellings match the plain word.
    static func fold(_ text: String) -> String {
        visible(text).precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }

    private static func latinLetter(_ value: UInt32) -> Bool {
        (0x41...0x5A).contains(value) || (0x61...0x7A).contains(value) || (0xC0...0x24F).contains(value) ||
            (0x1E00...0x1EFF).contains(value) || (0xFF21...0xFF3A).contains(value) || (0xFF41...0xFF5A).contains(value)
    }

    /// Latin letters mixed with Cyrillic or Greek letters in one label, or with letters of any other script inside
    /// one word (Armenian, Cherokee and the like), the usual look-alike trick.
    static func mixedScript(_ text: String) -> Bool {
        var latin = false
        var other = false
        var wordLatin = false
        var wordOther = false
        for scalar in visible(text).unicodeScalars {
            let value = scalar.value
            if latinLetter(value) { latin = true }
            if (0x370...0x3FF).contains(value) || (0x400...0x52F).contains(value) { other = true }
            guard scalar.properties.isAlphabetic else {
                wordLatin = false
                wordOther = false
                continue
            }
            if latinLetter(value) { wordLatin = true }
            else if scalar.properties.generalCategory != .nonspacingMark { wordOther = true }
            if wordLatin && wordOther { return true }
        }
        return latin && other
    }

    private static func words(_ list: [String]) -> String {
        " " + fold(list.joined(separator: " ")).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") + " "
    }

    /// One hint split on separators and camelCase, in order: "securityAnswer" gives "security" and "answer".
    static func split(_ hint: String) -> [String] {
        var tokens = [String]()
        var current = ""
        var previousLower = false
        for character in visible(hint) {
            if !(character.isLetter || character.isNumber) {
                if !current.isEmpty { tokens.append(fold(current)) }
                current = ""
                previousLower = false
                continue
            }
            if character.isUppercase && previousLower && !current.isEmpty {
                tokens.append(fold(current))
                current = ""
            }
            current.append(character)
            previousLower = character.isLowercase || character.isNumber
        }
        if !current.isEmpty { tokens.append(fold(current)) }
        return tokens
    }

    /// Hint tokens split on separators and camelCase: "pwField" gives "pw" and "field".
    static func hintTokens(_ hints: [String]) -> Set<String> {
        var tokens = Set<String>()
        for hint in hints { tokens.formUnion(split(hint)) }
        return tokens
    }

    /// Each label with look-alike symbols read as letters and every gap removed: "P@ssword" and "Pass word" both
    /// give "password". Used only for the password words, which are long enough not to appear by accident.
    private static func squeezed(_ labels: [String]) -> [String] {
        var result = [String]()
        for label in labels {
            var plain = ""
            for character in fold(label) {
                if character == "@" { plain.append("a") }
                else if character == "0" { plain.append("o") }
                else if character == "$" { plain.append("s") }
                else if character.isLetter || character.isNumber { plain.append(character) }
            }
            result.append(plain)
        }
        return result
    }

    /// The hints run together with every separator removed: "cc-number" and "ccNumber" both give "ccnumber".
    private static func compact(_ hints: [String]) -> String {
        String(fold(hints.joined(separator: " ")).filter { $0.isLetter || $0.isNumber })
    }

    private static let passwordWords = ["password", "passcode", "passkey", "current password", "new password", "passwd", "pwd",
                                        "pin", "contrasena", "mot de passe", "passwort", "kennwort", "senha", "parola", "wachtwoord",
                                        "pass word", "pass code", "pass phrase", "passphrase"]
    /// Password in scripts without spaces between words, matched anywhere in the folded label.
    private static let passwordScripts = ["パスワード", "暗証番号", "密码", "密碼", "пароль", "비밀번호", "كلمة المرور", "كلمة السر",
                                          "סיסמה", "รหัสผ่าน", "पासवर्ड"]
    private static let squeezedPassword = ["password", "passwort", "passcode", "passwd", "motdepasse", "contrasena", "kennwort"]
    private static let paymentWords = ["cc number", "cc csc", "cc exp", "cc exp month", "cc exp year", "cc name", "cc type",
                                       "card number", "cardnumber", "credit card", "debit card", "name on card", "security code",
                                       "cardholder", "card holder", "cvv", "cvc", "csc", "expiry", "expiration", "iban", "bsb",
                                       "account number", "routing number", "card", "payment", "acct no", "acct number",
                                       "account no", "routing", "cvv2", "cvc2", "exp month", "exp year", "exp date", "expiry date",
                                       "sort code"]
    private static let codeWords = ["one time code", "onetimecode", "otp", "totp", "2fa", "mfa", "verification code",
                                    "authentication code", "auth code", "sms code", "one time password", "6 digit code",
                                    "security key", "recovery code", "backup code", "enter code", "enter the code",
                                    "verification", "verify", "authenticator", "authenticator code", "two factor", "2 step",
                                    "verificacion", "codigo de verificacion", "bestatigungscode", "code de verification"]
    private static let passwordParts = ["password", "passwd", "passcode", "passkey", "webauthn", "pwfield", "pwinput",
                                        "contrasena", "motdepasse", "passwort", "kennwort", "senha", "parola", "wachtwoord"]
    private static let passwordTokens: Set<String> = ["pw", "pwd", "pin", "pass"]
    private static let paymentParts = ["ccnum", "ccnumber", "cccsc", "ccexp", "cardnum", "cardnumber", "creditcard", "debitcard",
                                       "cardholder", "securitycode", "cardexp", "expdate", "cardcvc", "cardcvv", "iban"]
    private static let paymentTokens: Set<String> = ["cc", "cvv", "cvc", "csc", "iban", "bsb", "card", "payment", "cvv2", "cvc2",
                                                     "exp", "expiry", "routing", "acct"]
    private static let codeParts = ["onetimecode", "verificationcode", "recoverycode", "backupcode", "authcode", "twofactor",
                                    "smscode", "mfacode", "otpcode", "authenticator"]
    private static let codeTokens: Set<String> = ["otp", "totp", "mfa", "2fa", "verification", "authenticator"]
    /// Identity numbers, account secrets and recovery words: not a password, card or code, but never typed for you.
    private static let privateWords = ["ssn", "social security", "tax file", "tax file number", "tfn", "medicare", "passport",
                                       "licence number", "license number", "drivers licence", "drivers license", "driver s licence",
                                       "driver s license", "security answer", "security question", "secret", "client secret",
                                       "api key", "apikey", "access token", "token", "seed phrase", "recovery phrase", "private key",
                                       "mnemonic", "date of birth", "birth date", "dob", "maiden name", "national id", "id number"]
    private static let privateParts = ["socialsecurity", "taxfile", "medicare", "passport", "licencenumber", "licensenumber",
                                       "accountnumber", "acctnum", "acctno", "routingnumber", "securityanswer", "secretanswer",
                                       "clientsecret", "apikey", "accesstoken", "seedphrase", "recoveryphrase", "privatekey",
                                       "dateofbirth", "birthdate", "maidenname"]
    private static let privateTokens: Set<String> = ["ssn", "tfn", "secret", "token", "dob", "passport", "medicare", "mnemonic"]
    private static let searchWords = ["search", "find", "query"]
    private static let addressWords = ["url", "web address", "website address", "search or type", "enter address", "address bar"]

    /// What kind of box this is. Password wins over payment, payment over one-time code, so the strictest reason is said.
    static func kind(_ field: WebField) -> Kind {
        let role = field.role ?? ""
        let subrole = field.subrole ?? ""
        if role.contains("Secure") || subrole.contains("Secure") { return .password }
        let said = words(field.labels)
        let hinted = words(field.hints)
        // The hints split into words in order, so "securityAnswer" is read as "security answer".
        var phrases = [String]()
        for hint in field.hints { phrases.append(split(hint).joined(separator: " ")) }
        let spoken = words(phrases)
        let tokens = hintTokens(field.hints)
        let joined = compact(field.hints)
        let folded = field.labels.map(fold)
        let squeezedLabels = squeezed(field.labels)
        func has(_ list: [String]) -> Bool {
            list.contains { said.contains(" " + $0 + " ") || hinted.contains(" " + $0 + " ") || spoken.contains(" " + $0 + " ") }
        }
        func part(_ list: [String]) -> Bool { list.contains { joined.contains($0) } }
        let scripts = passwordScripts.contains { word in folded.contains { $0.contains(word) } }
        let squeezedHit = squeezedPassword.contains { word in squeezedLabels.contains { $0.contains(word) } }
        if has(passwordWords) || part(passwordParts) || !tokens.isDisjoint(with: passwordTokens) || scripts || squeezedHit {
            return .password
        }
        if has(paymentWords) || part(paymentParts) || !tokens.isDisjoint(with: paymentTokens) { return .payment }
        if has(codeWords) || part(codeParts) || !tokens.isDisjoint(with: codeTokens) { return .oneTimeCode }
        if has(privateWords) || part(privateParts) || !tokens.isDisjoint(with: privateTokens) || sensitive(field) {
            return .privateDetails
        }
        if field.labels.contains(where: mixedScript) || field.hints.contains(where: mixedScript) { return .mixedScript }
        guard textRoles.contains(role) else { return .notText }
        if has(addressWords) { return .address }
        if role == "AXSearchField" || subrole == "AXSearchField" || has(searchWords) { return .search }
        // A bare "q" or "s" is the usual name of a site search box.
        if field.hints.contains(where: { ["q", "s"].contains(fold($0).trimmingCharacters(in: .whitespaces)) }) { return .search }
        return .text
    }

    /// The shared secret-field check (core/WritingContext.swift) run over every label on its own and over each hint
    /// split into words, all with invisible characters removed and look-alike letters folded.
    private static func sensitive(_ field: WebField) -> Bool {
        var texts = [String]()
        for label in field.labels { texts.append(fold(label)) }
        for hint in field.hints { texts.append(split(hint).joined(separator: " ")) }
        for text in texts where WritingContext.isSensitive(WritingContext(fieldLabel: text)) { return true }
        return false
    }

    /// The DOM tags whose whole value is plain text, so a value write and a value undo cannot touch markup.
    static func plainValue(_ field: WebField) -> Bool {
        let tag = (field.domTag ?? "").uppercased()
        return tag == "INPUT" || tag == "TEXTAREA"
    }

    /// Selected text first, which inserts at the caret like the native path. The value only for a plain input or
    /// textarea; a content-editable or rich editor takes the selected-text insert or nothing.
    static func method(_ field: WebField) -> Method? {
        if field.selectedTextSettable { return .selectedText }
        if field.valueSettable && plainValue(field) { return .value }
        return nil
    }

    /// A box Proxa may hold only to undo its own last insertion, with no onset binding: an ordinary window, one web
    /// area on an https page and a plain text kind. The write path still refuses it, because nothing binds the page.
    static func undoAllowed(_ web: WebField) -> Bool {
        !web.unread && web.inPage && web.singleArea && web.host != nil && kind(web) == .text
    }

    // MARK: Form buttons

    enum ButtonRisk: Equatable, Sendable { case none, consequential, blocked }
    private static let consequentialWords = ["log in", "login", "register", "sign up", "signup", "reply", "tweet", "post"]
    /// Money, account and commitment controls. A form holding one is refused outright, whatever the format.
    private static let blockedWords = ["transfer", "send money", "withdraw", "deposit", "delete account", "close account",
                                       "unsubscribe", "cancel subscription", "place your order", "place order", "book now",
                                       "reserve", "request refund", "redeem", "tip", "upgrade", "vote", "donate", "subscribe",
                                       "confirm purchase"]

    /// A nameless, letterless or mixed-script button is treated as blocked: Proxa cannot tell what it does.
    static func buttonRisk(_ name: String) -> ButtonRisk {
        let trimmed = visible(name).trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains(where: { $0.isLetter }) || mixedScript(trimmed) { return .blocked }
        let plain = fold(trimmed)
        if RiskTier.label(plain) == .blocked || AgentWide.sensitive(plain) { return .blocked }
        let said = words([plain])
        if blockedWords.contains(where: { said.contains(" " + $0 + " ") }) { return .blocked }
        if RiskTier.label(plain) >= .consequential || AgentWide.consequentialWording(plain) ||
            consequentialWords.contains(where: { said.contains(" " + $0 + " ") }) { return .consequential }
        return .none
    }

    // MARK: The decision

    /// Every check that needs only the box, not the text or format. Native code runs it at capture and again right
    /// before the write. Nil means the box itself is acceptable.
    static func fieldRefusal(_ web: WebField, bundle: String?, safari: Bool) -> String? {
        guard browserAllowed(bundle, safari: safari), web.browser.lowercased() == (bundle ?? "").lowercased() else {
            return "Web text boxes are not supported yet. Nothing inserted."
        }
        if SafariWeb.isSafari(web.browser) {
            guard let surface = web.safariSurface else { return "Proxa could not check this Safari window." + none }
            if surface == .privateWindow || surface == .unknownPrivacy { return privateWindow }
            if surface != .page { return SafariWeb.sentence(surface) + none }
        }
        guard web.privacy == .normal else { return privateWindow }
        guard web.readsComplete else { return "Proxa could not read this page fully." + none }
        guard web.inPage else { return "Click in the text box on the page and ask again." + none }
        guard web.singleArea else { return "Proxa does not insert into a page inside another page." + none }
        guard web.host != nil else { return "Proxa only inserts into secure https pages." + none }
        guard web.samePage, web.sameFrame else {
            return "The text box, tab or page changed. Click back into it and ask again." + none
        }
        switch kind(web) {
        case .password: return "This looks like a password box." + none
        case .payment: return "This looks like a payment box." + none
        case .oneTimeCode: return "This looks like a one-time code box." + none
        case .privateDetails: return "This looks like a box for private details, such as an ID number or a key." + none
        case .mixedScript: return "This box's label mixes alphabets, so Proxa treats it as private." + none
        case .search: return "Proxa does not insert into search boxes, because a page can act as you type." + none
        case .address: return "Proxa does not insert into address boxes." + none
        case .notText: return "This is not a text box Proxa can write to." + none
        case .text: break
        }
        guard method(web) != nil else { return "This text box is read only." + none }
        guard web.formButtonsComplete else { return "Proxa could not read every button near this box." + none }
        if web.formButtons.contains(where: { buttonRisk($0) == .blocked }) || web.nearbyButtons.contains(where: { buttonRisk($0) == .blocked }) {
            return "This form has a money, account, password or sign in control." + none
        }
        return nil
    }

    /// The one decision for a web text box. Pure: it reads nothing, writes nothing and never decides to press
    /// anything. Every refusal says nothing was inserted and the words stay in the draft.
    static func gate(text: String, format: WritingFormat, onset: InsertTarget, now: InsertField,
                     safari: Bool, onsetSheet: Bool = false, fieldFormat: WritingFormat? = nil) -> DictationInsert.Gate {
        let bundle = now.context.bundle ?? ""
        guard let web = now.webField else { return .refuse("Web text boxes are not supported yet. Nothing inserted.") }
        if let why = fieldRefusal(web, bundle: bundle, safari: safari) { return .refuse(why) }
        if now.secure || WritingContext.isSensitive(now.context) ||
            WritingContext.isSensitive(WritingContext(bundle: onset.bundle, fieldRole: onset.fieldRole, fieldLabel: onset.fieldLabel)) {
            return .refuse("This looks like a secret field." + none)
        }
        guard now.writable else { return .refuse("This text box is read only." + none) }
        guard now.pid == onset.pid, onset.bundle?.lowercased() == bundle.lowercased(), now.sameWindow, now.sameField,
              InsertTarget(pid: now.pid, context: now.context) == onset else {
            return .refuse("The text box, tab or page changed. Click back into it and ask again." + none)
        }
        if now.sheet || onsetSheet { return .refuse("A sheet is open in this window." + none) }
        guard now.length <= DictationInsert.documentLimit else { return .refuse("There is too much text in this box." + none) }
        guard text.utf16.count <= DictationInsert.textLimit else { return .refuse("The draft is too long for one insertion." + none) }
        let oneLine = web.role == "AXTextField" || web.role == "AXSearchField" || onset.singleLine || now.context.singleLine
        let breaks = oneLine || DictationInsert.lineBreakFormats.contains(format) ||
            fieldFormat.map(DictationInsert.lineBreakFormats.contains) == true
        guard let final = DictationInsert.finalText(text, oneLine: breaks) else {
            return .refuse((breaks ? "A line break could send this, or this box takes one line. Insert it yourself." :
                "Use plain text and line breaks in your draft.") + none)
        }
        // Only a textarea takes a line break as text. In any other web box, such as a chat editor, a new line may
        // act as Send, so text with a line break is never inserted there.
        if final.contains(where: { $0.isNewline }), (web.domTag ?? "").uppercased() != "TEXTAREA" {
            return .refuse("A line break could send this in a web page. Insert it yourself." + none)
        }
        let nearby = now.context.nearbyButtons + web.nearbyButtons
        if nearby.contains(where: { buttonRisk($0) == .blocked }) {
            return .refuse("This form has a money, account, password or sign in control." + none)
        }
        let buttons = web.formButtons + nearby
        if now.consequentialControl || buttons.contains(where: { buttonRisk($0) == .consequential }) {
            // The existing rule for native fields: typing into a draft is reversible, sending always asks. Only an
            // email or message compose box may take text behind the warning card. Proxa never presses the button.
            guard DictationInsert.composeFormats.contains(fieldFormat ?? format) else {
                return .refuse("This form has a send or submit control." + none)
            }
            return .ask(final, warning: askNote)
        }
        return .insert(final)
    }

    /// Right before the write: the controls around the box, read again now, hold no blocked control and no send or
    /// submit control the card was not decided on. A control that went away is fine; one that appeared refuses.
    static func buttonsStillSafe(decided: [String], consequential: Bool, now: [String]) -> Bool {
        if now.contains(where: { buttonRisk($0) == .blocked }) { return false }
        if consequential || decided.contains(where: { buttonRisk($0) == .consequential }) { return true }
        return !now.contains(where: { buttonRisk($0) == .consequential })
    }

    /// The card title for a web insert: the browser and the site, never the page title or the field's text.
    static func cardTitle(_ field: WebField?, bundle: String?) -> String {
        let name = browserName(bundle)
        if let host = field?.host { return "Insert on " + host + " in " + name + "?" }
        return "Insert in " + name + "?"
    }

    /// The card title when a send control is near: it never says nothing is sent, because the page may react.
    static func askTitle(_ field: WebField?, bundle: String?) -> String {
        cardTitle(field, bundle: bundle) + " " + askNote
    }

    /// Whether a write landed: the box now holds exactly the expected text.
    static func verified(expected: String, readBack: String?) -> Bool {
        guard let readBack else { return false }
        return readBack.utf16.elementsEqual(expected.utf16)
    }

    /// The box ignored the write: it still holds exactly what it held before.
    static func ignored(before: String, readBack: String?) -> Bool {
        guard let readBack else { return false }
        return readBack.utf16.elementsEqual(before.utf16)
    }

    /// Undo by value is allowed only for a plain input or textarea, and only while the box still holds exactly what
    /// Proxa wrote. It restores the earlier value. Rich editors undo by range or not at all.
    static func undoValue(written: String, before: String, now: String?) -> String? {
        guard let now, now.utf16.elementsEqual(written.utf16) else { return nil }
        return before
    }
}
