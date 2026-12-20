import Foundation

/// Derived locally, never decoded from model output. Review is not approval.
enum RiskTier:Int, Comparable, Sendable {
    case read, reversible, consequential, blocked
    static func <(left:Self,right:Self) -> Bool { left.rawValue < right.rawValue }

    private static let review:Set<String> = [
        "send","post","publish","share","submit","buy","order","delete","remove","erase",
        "install","uninstall","sign","grant","allow","logout","signout","upload","invite",
        "discard","empty","replace","overwrite","transfer","subscribe","purchase","confirm",
        "authorise","authorize","approve","resend","trash","reset","paywall","export",
        "quit","close","exit","revert"
    ]
    /// Irregular forms that no suffix rule reaches.
    private static let irregular:Set<String> = ["sent","bought"]
    /// Each review word with its plain inflections: s, es, d, ed, ing, a dropped
    /// final e before ing, a final y turned to ies or ied, and a doubled final
    /// consonant (quitting, submitted). Agent nouns such as sender or closer and
    /// words that only start with a stem, such as closet or postage, are not forms.
    private static let reviewForms:Set<String> = {
        var forms = review.union(irregular)
        for word in review where word.count >= 3 {
            forms.formUnion([word + "s",word + "es",word + "d",word + "ed",word + "ing"])
            if word.hasSuffix("e") { forms.insert(String(word.dropLast()) + "ing") }
            if word.hasSuffix("y") { forms.formUnion([String(word.dropLast()) + "ied",String(word.dropLast()) + "ies"]) }
            if let last = word.last, !"aeiouwxy".contains(last) { forms.formUnion([word + String(last) + "ed",word + String(last) + "ing"]) }
        }
        return forms
    }()
    private static let refuse:Set<String> = [
        "pay","payment","payments","checkout","password","passcode","keychain","cvv","otp",
        "paynow","applepay","placeorder","creditcard","buynow","paymentmethod","wallet","banking","bank","authenticate","sudo","unlock","autofill","paypal"
    ]

    /// Process the original AX name, before a number or email masks its meaning.
    /// Ignore format controls for comparison, but never treat them as safe metadata.
    static func label(_ raw:String) -> Self {
        guard raw.utf8.count <= 1024 else { return .blocked }
        let normal = raw.precomposedStringWithCompatibilityMapping
        let stripped = normal.unicodeScalars.filter { $0.properties.generalCategory != .format }
        let plain = String(String.UnicodeScalarView(stripped))
        let folded = plain.folding(options:[.diacriticInsensitive,.caseInsensitive,.widthInsensitive],
                                   locale:Locale(identifier:"en_AU"))
        let words = folded.split(whereSeparator:{ !$0.isLetter }).map(String.init)
        let tokens = Set(words)
        let pairs = Set(zip(words,words.dropFirst()).map { $0 + $1 })
        let joined = words.joined()
        if !tokens.isDisjoint(with:refuse) || refuse.contains(joined) ||
            !pairs.isDisjoint(with:["creditcard","placeorder","buynow","paynow","applepay",
                                    "checkout","systemsettings","securitysettings","paymentmethod"]) { return .blocked }
        if !tokens.isDisjoint(with:reviewForms) || reviewForms.contains(joined) ||
            !pairs.isDisjoint(with:["logout","signout","signin","logoff","movebin","tobin"]) ||
            plain != normal || raw.rangeOfCharacter(from:.controlCharacters) != nil { return .consequential }
        return .read
    }
}

/// Evidence is supplied by the native resolver for this exact proposal.
/// Never decode it from the planner. Unknown or absent authority fails closed.
struct AgentEvidence {
    let proposal:AgentStep
    let pid:Int32
    let bundle:String
    let window:ScreenBinding.Window
    let gate:CancellationGate
    let token:UUID
    let secureInput:Bool
    var context:RiskTier = .blocked
    var resolvedBundle:String?
    var shortcuts:[String:Set<String>] = [:]
    var verifiedNavigation = false
    var fieldRisk:RiskTier?
    var verifiedWindowRestore = false
    var resolvedResource = false
}

extension RiskTier {
    /// Classifies a proposal only. Dispatch still needs a live hit test and,
    /// where applicable, a separate, expiring human decision.
    static func assess(_ step:AgentStep, in snapshot:ScreenSnapshot, evidence e:AgentEvidence,
                       now:ContinuousClock.Instant = .now) -> Self {
        guard !snapshot.windowOnly || step.op.usesWindowFrame,
              e.proposal == step, step.generation == snapshot.generation,
              e.pid == snapshot.pid, e.bundle == snapshot.bundle, e.window == snapshot.window,
              !e.secureInput, e.context != .blocked, e.gate.accepts(e.token),
              now >= snapshot.takenAt, now - snapshot.takenAt <= .seconds(8) else { return .blocked }
        var tier = e.context
        for index in [step.target,step.destination].compactMap({ $0 }) {
            guard let item = snapshot.element(snapshot.id(index)), item.enabled else { return .blocked }
            tier = max(tier,item.labelRisk)
            if item.source == .vision { tier = max(tier,.consequential) }
            switch step.op {
            case .type,.select,.clear:
                guard item.role == .field, item.focused, item.source == .ax,
                      snapshot.elements.filter({ $0.focused }).count == 1,
                      let form = e.fieldRisk else { return .blocked }
                tier = max(tier,form)
            case .scroll:
                guard item.role == .scrollArea else { return .blocked }
            case .press,.secondaryPress,.doublePress:
                guard [.button,.menuButton,.checkbox,.radio,.tab,.popup,.link,.item,.row].contains(item.role)
                else { return .blocked }
                if item.source != .ax || !e.verifiedNavigation || step.op != .press ||
                    ![.button,.radio,.tab].contains(item.role) ||
                    !DirectControl.navigationLabels.contains(item.label.lowercased()) ||
                    snapshot.elements.contains(where:{ $0.path != item.path && $0.label == item.label }) {
                    tier = max(tier,.consequential)
                }
            case .selectObject,.moveObject,.resizeObject,.nudge:
                guard [.item,.row].contains(item.role) else { return .blocked }
            default: break
            }
        }
        if tier == .blocked { return .blocked }
        switch step.op {
        case .read,.point,.describeScreen,.listApps,.wait,.ask,.done,.recallRoutine:
            return tier
        default: break
        }
        guard !snapshot.partial else { return .blocked }
        if ["com.apple.mail","com.apple.ichat","com.apple.messages"].contains(snapshot.bundle.lowercased()) {
            tier = max(tier,.consequential)
        }
        switch step.op {
        case .open,.quit,.hide,.switchTo:
            guard let bundle = e.resolvedBundle, !DirectControl.isProtected(bundle) else { return .blocked }
            if step.op == .quit { return .consequential }
        case .key:
            guard let key = step.text, e.shortcuts[snapshot.bundle]?.contains(key) == true else { return .blocked }
            tier = max(tier,.consequential)
        case .menu:
            guard e.resolvedResource else { return .blocked }
            return max(.consequential,step.path.map(label).max() ?? .blocked)
        case .undo:
            guard e.resolvedResource, e.verifiedWindowRestore else { return .blocked }
            return max(.reversible,tier)
        case .openFile,.openURL,.openResult,.revealInFinder:
            guard e.resolvedResource else { return .blocked }
            return .consequential
        case .closeWindow: return e.resolvedResource ? .consequential : .blocked
        case .drag,.clear,.searchWeb,.lookupManual: return .consequential
        case .readSelection,.readPage,.findFile: return tier
        default: break
        }
        return max(.reversible,tier)
    }
}
