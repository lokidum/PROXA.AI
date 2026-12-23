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
        "quit","revert","eject","unsubscribe","revoke"
    ]
    /// Two words that together end or leave something, read from the label split at spaces and at camel case
    /// ("EndCall", "HangUp").
    private static let endPairs:Set<String> = ["endcall","hangup","leavemeeting","endmeeting","leavecall"]
    /// "Archive" is an action only as a button or menu label of its own: "Archive", "Archive…", "Archive
    /// Message", "Archive Conversation", "Move to Archive". "Archives", "Archive Utility", "Show Archive" and a
    /// mailbox, tab, row or text named Archive are not.
    private static let archiveObjects:Set<String> = ["message","messages","conversation","conversations","thread","threads",
                                                     "email","emails","mail","item","items","chat","chats","all","selected","note","notes"]
    /// Roles that name a place or a piece of text, never an action.
    private static let placeRoles:Set<String> = ["axtab","tab","axrow","row","axoutlinerow","outlinerow","axstatictext","statictext",
                                                 "axcell","cell","axradiobutton","axtabgroup","axoutline","axgroup","heading","axheading"]

    static func archiveAction(_ words:[String]) -> Bool {
        if words == ["archive"] || words == ["move","to","archive"] || words == ["move","to","the","archive"] { return true }
        return words.count == 2 && words[0] == "archive" && archiveObjects.contains(words[1])
    }

    /// The same as `label`, with the element role when the caller has it. A tab, row or text named Archive is a
    /// place, so only the archive rule looks at the role; every other word is judged as before.
    /// Roles that act when pressed: a button, a menu item or a link. A numbered link always shows a card anyway
    /// (core/NumberOverlay.swift), and the tier now says the same.
    private static let actionRoles:Set<String> = ["button","axbutton","menubutton","axmenubutton","item","menuitem","axmenuitem","popup",
                                                  "link","axlink"]
    /// A button or menu item that ends or leaves something, or cuts someone off, asks first. Its first word is
    /// one of these, followed by at most three more words: "Leave", "End for All", "Block this Caller", "Decline",
    /// "Reject Call", "Disconnect Call", "Ban", "Kick". "Stop Sharing", "Stop Recording", "Exit Meeting", "Hang Up",
    /// "Report and Block" and "Remove from" a call or group start the same way. Whole words only, so "EndNote",
    /// "Endpoint", "Kickoff" and "Weekend Call" stay plain, and so do the plain uses below.
    private static let endFirstWords:Set<String> = ["leave","end","block","ban","kick","decline","reject","disconnect","deactivate","forget",
                                                    "wipe","terminate","destroy"]
    private static let endOpenings:[[String]] = [["stop","sharing"],["stop","recording"],["stop","share"],["exit","meeting"],
                                                 ["exit","call"],["exit","group"],["drop","call"],["hang","up"],["report","and","block"],["remove","from"],
                                                 ["factory","restore"],["factory","reset"],["restore","factory"]]
    /// Openings that end or leave something however long the label is: "End the call for everyone in this meeting".
    private static let endLongOpenings:[[String]] = [["leave","the","meeting"],["end","the","meeting"],["end","the","call"],["leave","the","call"],
                                                     ["leave","this","meeting"],["end","this","meeting"],["end","this","call"],["leave","this","call"],
                                                     ["exit","the","meeting"],["exit","the","call"],["exit","the","group"]]
    private static let diskWords:Set<String> = ["disk","disks","drive","drives","volume","volumes"]
    /// The last word of a label that names a part of the app, not the thing itself: "Close Account Menu", "Clear
    /// Chat Search", "Disable User Tips".
    private static let partWords:Set<String> = ["menu","search","field","box","bar","tab","window","panel","picker","sidebar","tip","tips","tooltip","tooltips",
                                               "filter","filters"]
    /// What a drawing or editing app switches off. Nothing is lost.
    private static let toolWords:Set<String> = ["layer","layers","tool","tools","guide","guides","grid","mask","masks","effect","effects"]
    /// Leaving, ending or blocking one of these asks first however long the label is: "Leave the shared family account".
    private static let endPeople:Set<String> = ["account","accounts","organisation","organisations","organization","organizations",
                                                "subscription","subscriptions","everyone","person","people","user","users"]
    private static let clearOpenings:[[String]] = [["clear","history"],["clear","all"],["clear","browsing"],["clear","everything"]]
    /// Clearing one of these asks first, unless the label goes on to name a part of the app.
    private static let clearObjects:Set<String> = ["chat","chats","conversation","conversations","message","messages","data","storage",
                                                   "cache","caches"]
    private static let accountWords:Set<String> = ["account","accounts","subscription","subscriptions","membership"]
    private static let wipeObjects:Set<String> = ["device","devices","disk","drive","data","mac","iphone","ipad","phone","computer","storage",
                                                  "all","everything"]
    /// A longer label about the notes or the recording of a meeting, or its window, leaves nothing.
    private static let endObjects:Set<String> = ["note","notes","window","chat","page","tab","panel","transcript","summary","open"]
    /// Labels that use those words and end nothing. Each is a whole label, with nothing after it but marks such as an
    /// ellipsis. A longer label that only starts this way asks first: "Leave Review Meeting", "Leave Comment Thread".
    private static let plainLabels:Set<String> = [
        "block quote","block quotes","block comment","block comments","block format","block formats","block formatting",
        "block style","block styles","block element","block elements","block settings","block type","block types","block editor","block library",
        "end of document","end of the document","end of line","end of page","end of file","end of section","end of list",
        "end of text","end of row","end of paragraph","end of sentence","end of day","end of week","end of month","end of year",
        "end date","end dates","end date picker","end date and time","end time","end times","end note","end notes","end key","end to end","end point","end slide",
        "end to end encryption","end to end encrypted",
        "leave request","leave requests","leave request form","leave balance","leave balances","leave policy","leave management","leave type","leave types",
        "leave blank","leave as is","leave a comment","leave comment","leave comments","leave feedback","leave a review","leave review",
        "leave a reply","leave reply","leave a note","leave full screen","leave fullscreen","leave full screen mode",
        "leave fullscreen mode","ban list","kick drum","end credits","wipe transition","wipe transitions","forget it"]
    /// Whole labels that stop something Proxa's person started and lose nothing already saved.
    private static let plainWhole:Set<String> = ["cancel upload","cancel uploads"]
    /// The first of these openings that the label starts with.
    private static func opening(of words:[String], in list:[[String]]) -> [String]? {
        for item in list where words.starts(with:item) { return item }
        return nil
    }
    static func endsSomething(_ words:[String]) -> Bool {
        guard let first = words.first else { return false }
        if plainLabels.contains(words.joined(separator:" ")) { return false }
        let last = words[words.count - 1]
        let namesPart = words.count >= 3 && partWords.contains(last)
        if words.starts(with:["forget","this","device"]) { return true }
        if first == "format", !diskWords.isDisjoint(with:words) { return true }
        if first == "disable", !endPeople.isDisjoint(with:words) { return !namesPart }
        if first == "deactivate", toolWords.contains(last) { return false }
        if ["leave","end","block","deactivate","terminate"].contains(first), !endPeople.isDisjoint(with:words) { return true }
        if ["close","cancel","delete"].contains(first), !accountWords.isDisjoint(with:words) { return !namesPart }
        if first == "cancel", words.contains(where:{ planWords.contains($0) }) { return !namesPart }
        if first == "clear", words.count >= 2, clearObjects.contains(words[1]) { return !namesPart }
        if first == "clear", words.count <= 4, clearObjects.contains(last) { return true }
        if first == "wipe", !wipeObjects.isDisjoint(with:words) { return true }
        if opening(of:words, in:clearOpenings) != nil { return true }
        if opening(of:words, in:endLongOpenings) != nil {
            if words.count == 3 { return true }
            if !endObjects.contains(words[3]) { return true }
        }
        if let found = opening(of:words, in:endOpenings) { return words.count <= found.count + 3 }
        return endFirstWords.contains(first) && words.count <= 4
    }

    /// Turning off the second step of signing in, in any spelling: "Disable Two-Factor", "Turn off 2FA",
    /// "Disable 2-Step Verification", "Remove multi-factor authentication".
    private static func weakensSignIn(_ raw:String) -> Bool {
        let joined = String(foldedText(raw).filter { $0.isLetter || $0.isNumber })
        let verbs = ["disable","turnoff","switchoff","deactivate","remove","stopusing"]
        guard verbs.contains(where:{ joined.hasPrefix($0) }) else { return false }
        let checks = ["twofactor","2factor","2fa","twofa","twostep","2step","mfa","multifactor"]
        return checks.contains(where:{ joined.contains($0) })
    }

    /// Words that keep a long link, or one with a colon, from being taken for a headline.
    private static let neverHeadline:Set<String> = accountWords.union(endPeople).union([
        "memberships","plan","plans","trial","trials","access","data","device","devices","history"])
    private static let planWords:Set<String> = ["plan","plans","trial","trials"]
    private static let neverHeadlineFirst:Set<String> = ["delete","erase","remove","wipe"]

    static func label(_ raw:String, role:String?) -> Self {
        var tier = label(raw)
        let folded = foldedText(raw)
        let spoken = folded.split(whereSeparator:{ !$0.isLetter }).map(String.init)
        if let role, actionRoles.contains(role.lowercased()) {
            if tier == .consequential, plainWhole.contains(spoken.joined(separator:" ")) { return .read }
            // A long link, or one with a colon, is a headline: "Block Party: 10 ideas for the weekend".
            let link = ["link","axlink"].contains(role.lowercased())
            let plainWords = neverHeadline.isDisjoint(with:spoken) && !neverHeadlineFirst.contains(spoken.first ?? "")
            let headline = link && plainWords && (spoken.count > 4 || folded.contains(":"))
            let ends = !headline && endsSomething(spoken)
            if tier < .consequential, ends || weakensSignIn(raw) { tier = .consequential }
        }
        guard tier == .consequential, let role, placeRoles.contains(role.lowercased()) else { return tier }
        let words = foldedText(raw).split(whereSeparator:{ !$0.isLetter }).map(String.init)
        guard archiveAction(words) else { return tier }
        // Only the archive rule made it consequential: judge the label again without it.
        return basic(raw, archive:false)
    }

    private static func foldedText(_ raw:String) -> String {
        raw.precomposedStringWithCompatibilityMapping.folding(options:[.diacriticInsensitive,.caseInsensitive,.widthInsensitive],
                                                              locale:Locale(identifier:"en_AU"))
    }
    /// A leading word that names an action in the present participle or third
    /// person (Sending, Deletes). Only the first word counts, so a noun phrase
    /// such as "Shared with You" or "Installed Apps" stays plain, and past forms
    /// (-ed, -d) never match.
    private static let leading:Set<String> = {
        var forms = Set<String>()
        for word in review where word.count >= 3 {
            forms.formUnion([word + "s",word + "es",word + "ing"])
            if word.hasSuffix("e") { forms.insert(String(word.dropLast()) + "ing") }
            if word.hasSuffix("y") { forms.insert(String(word.dropLast()) + "ies") }
            if let last = word.last, !"aeiouwxy".contains(last) { forms.insert(word + String(last) + "ing") }
        }
        return forms
    }()
    private static let refuse:Set<String> = [
        "pay","payment","payments","checkout","password","passcode","keychain","cvv","otp",
        "paynow","applepay","placeorder","creditcard","buynow","paymentmethod","wallet","banking","bank","authenticate","sudo","unlock","autofill","paypal"
    ]

    /// Process the original AX name, before a number or email masks its meaning.
    /// Ignore format controls for comparison, but never treat them as safe metadata.
    static func label(_ raw:String) -> Self { basic(raw, archive:true) }

    private static func basic(_ raw:String, archive:Bool) -> Self {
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
        // Camel case read as two words, for the end and leave pairs only ("EndCall", "HangUp").
        var spaced = ""
        var previous:Character?
        for char in plain {
            if let previous, previous.isLowercase, char.isUppercase { spaced.append(" ") }
            spaced.append(char)
            previous = char
        }
        let camel = foldedText(spaced).split(whereSeparator:{ !$0.isLetter }).map(String.init)
        let camelPairs = Set(zip(camel,camel.dropFirst()).map { $0 + $1 })
        if !tokens.isDisjoint(with:refuse) || refuse.contains(joined) ||
            !pairs.isDisjoint(with:["creditcard","placeorder","buynow","paynow","applepay",
                                    "checkout","systemsettings","securitysettings","paymentmethod"]) { return .blocked }
        if !tokens.isDisjoint(with:review) || review.contains(joined) ||
            words.first.map(leading.contains) == true ||
            joined.contains("withoutsaving") || joined.contains("dontsave") || joined.contains("donotsave") ||
            !pairs.isDisjoint(with:["logout","signout","signin","logoff","movebin","tobin"]) ||
            !camelPairs.isDisjoint(with:endPairs) || endPairs.contains(joined) || (archive && archiveAction(words)) ||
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
    /// Set only for a fixed spoken view only step (core/ScreenPrivacy.swift). It lets a window frame stand for the screen and lifts the mail and messages review floor.
    var windowOnlyOK = false
    /// Set only by the executor for a press the person named by number, after the native proof found a named,
    /// plain, native control (core/NumberOverlay.swift). It is the one way a press is `.reversible`, not
    /// `.consequential`. Every other press, and every risky or unnamed numbered press, still takes a card.
    var numberedPlain = false
    /// The context menu a right click just opened and left open (core/AgentPointer.swift). Only a `choose` on
    /// the same element may use it, and it is set by native code from its own record, never from a step.
    var contextHold:AgentPointer.Hold?
    /// Set only by the executor for a drag that is not a slider, with `proxa.pointer.drag` on and a native proof
    /// prepared (core/AgentDrag.swift). It lets a vision end reach the drag rules, where it is always a card.
    var dragGeneral = false
}

extension RiskTier {
    /// Classifies a proposal only. Dispatch still needs a live hit test and,
    /// where applicable, a separate, expiring human decision.
    static func assess(_ step:AgentStep, in snapshot:ScreenSnapshot, evidence e:AgentEvidence,
                       now:ContinuousClock.Instant = .now) -> Self {
        guard !snapshot.windowOnly || step.op.usesWindowFrame || (e.windowOnlyOK && ScreenPrivacy.isViewOnly(step.op,zoomRoute:true)),
              e.proposal == step, step.generation == snapshot.generation,
              e.pid == snapshot.pid, e.bundle == snapshot.bundle, e.window == snapshot.window,
              !e.secureInput, e.context != .blocked, e.gate.accepts(e.token),
              now >= snapshot.takenAt, now - snapshot.takenAt <= .seconds(8) else { return .blocked }
        var tier = e.context
        for index in [step.target,step.destination].compactMap({ $0 }) {
            guard let item = snapshot.element(snapshot.id(index)), item.enabled else { return .blocked }
            // Reading, pointing and hovering do not act, so wording alone never
            // makes them need review. A blocked label (a password, a payment) still blocks.
            let passive = [.read,.point,.hover].contains(step.op)
            tier = max(tier,passive && item.labelRisk == .consequential ? .read : item.labelRisk)
            if item.source == .vision { tier = max(tier,.consequential) }
            switch step.op {
            case .type,.select,.clear:
                guard item.role == .field, item.focused, item.source == .ax,
                      snapshot.elements.filter({ $0.focused }).count == 1,
                      let form = e.fieldRisk else { return .blocked }
                tier = max(tier,form)
            case .scroll:
                guard item.role == .scrollArea else { return .blocked }
            case .choose:
                // Only a pop-up button, or the control whose context menu was just opened and held, offers a list.
                let held = e.contextHold?.matches(item,in:snapshot) == true
                guard (item.role == .popup || held), item.source == .ax else { return .blocked }
            case .press,.secondaryPress,.doublePress:
                guard [.button,.menuButton,.checkbox,.radio,.tab,.popup,.link,.item,.row].contains(item.role)
                else { return .blocked }
                let navigation = item.source == .ax && e.verifiedNavigation && step.op == .press &&
                    [.button,.radio,.tab].contains(item.role) &&
                    DirectControl.navigationLabels.contains(item.label.lowercased()) &&
                    !snapshot.elements.contains(where:{ $0.path != item.path && $0.label == item.label })
                // A numbered press of a control on NumberOverlay's allow-list is the one other way to stay below
                // review. The flag is set by the executor only for a clean spoken number outside a dialog, and the
                // allow-list is checked again here, so the flag alone is never enough.
                let plain = e.numberedPlain && step.op == .press && NumberOverlay.tier(item,bundle:e.bundle) == .reversible
                // A right click only opens the control's own menu, closed again unless the next step chooses from it.
                let opensMenuOnly = step.op == .secondaryPress && item.source == .ax
                if !navigation && !plain && !opensMenuOnly { tier = max(tier,.consequential) }
            case .selectObject,.moveObject,.resizeObject,.nudge:
                guard [.item,.row].contains(item.role) else { return .blocked }
            default: break
            }
        }
        if tier == .blocked { return .blocked }
        switch step.op {
        case .read,.point,.hover,.describeScreen,.listApps,.wait,.ask,.done,.recallRoutine:
            return tier
        case .readPage,.lookupManual:
            // Read only: the page's own text through its web area, or help text from an app's manual. Nothing is
            // dispatched into either, so a partial snapshot does not stop them. A planned lookup whose words the
            // person did not say is still raised to a card by AgentPlan.reviewTier.
            return tier
        case .findOnPage,.readSelection:
            // Read only: the snapshot's own labels, or the selected text of the one focused native field.
            // Nothing is dispatched, so a partial view or Mail does not need a card for it.
            return tier
        default: break
        }
        guard !snapshot.partial else { return .blocked }
        // A fixed spoken view only step (scroll, zoom, switch, minimise, full screen) changes and sends nothing,
        // so the review floor for mail and messages does not apply to it. Every other step keeps the floor.
        let viewOnly = e.windowOnlyOK && ScreenPrivacy.isViewOnly(step.op,zoomRoute:true)
        if !viewOnly, ["com.apple.mail","com.apple.ichat","com.apple.messages","com.apple.mobilesms"].contains(snapshot.bundle.lowercased()) {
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
        case .drag:
            // Only a slider moving along its own track is reversible. Every other drag, a general drag included, is a
            // card (core/AgentDrag.swift is card only).
            return AgentPointer.sliderStep(step,in:snapshot) ? max(.reversible,tier) : .consequential
        case .clear,.searchWeb: return .consequential
        // Always a card: a list choice, a View menu or pack shortcut for zoom, and a link opened in the browser.
        case .choose,.zoom: return max(.consequential,tier)
        case .findFile: return tier
        default: break
        }
        return max(.reversible,tier)
    }
}
