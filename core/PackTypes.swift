import Foundation

/// What a pack may never do, in one place. Packs supply names, labels and paths. Whether a step is risky is
/// decided in Swift at run time (RiskTier, PackRisk, AgentWide and the executor), so nothing here can lower it.
enum PackPolicy {
    /// The only step kinds a pack recipe may use. There is no shell, script, app control, file, window or
    /// pointer step here, and no field that could carry a risk level.
    static let stepOps: [String] = ["press", "doublePress", "menu", "key", "type", "wait", "openURL"]

    /// Roles a recipe may press. Fields are only typed into, and links are never pressed by a pack.
    static let pressRoles: Set<String> = ["button", "menuButton", "checkbox", "radio", "tab", "popup"]

    /// The words a person's own speech can fill into a typed step. A pack never holds text to type.
    static let slots: Set<String> = ["text", "from", "to"]

    /// A pack may open a page only on one of these sites, and only on a host the pack itself names.
    static let urlHosts: Set<String> = ["canva.com", "docs.google.com", "support.apple.com"]

    /// Wording that points at a system security or privacy area, or at secrets. Refused in any name or path.
    private static let securityWords = ["system settings", "system preferences", "privacy", "security", "firewall",
                                        "filevault", "gatekeeper", "full disk", "screen recording", "login items",
                                        "keychain", "password", "passkey", "passcode", "microphone", "camera"]

    static func securityWording(_ text: String) -> Bool {
        let padded = " " + PackText.normalised(text) + " "
        return securityWords.contains { padded.contains(" " + $0 + " ") }
    }

    /// Apps a pack may never describe: the protected set the agent already refuses.
    static func protectedBundle(_ bundle: String) -> Bool {
        let key = bundle.lowercased()
        if AgentWide.refusedApp(bundle) { return true }
        // Proxa itself, settings and security areas, password managers, payment and wallet apps, terminals,
        // installers, scripting and remote control. A pack can never describe these.
        let parts = ["nunik", "proxa", "systempreferences", "systemsettings", "com.apple.settings", "securityagent", "keychain",
                     "passwords", "1password", "agilebits", "bitwarden", "lastpass", "dashlane", "keeper", "enpass",
                     "paypal", "wallet", "banking", "venmo", "stripe", "coinbase", "binance", "terminal", "iterm", "screensharing",
                     "remotedesktop", "appstore", "installer", "scripteditor", "automator", "filevault", "gatekeeper",
                     "authentication", "loginwindow", "coreservices", "activitymonitor", "diskutility", "console"]
        return parts.contains { key.contains($0) }
    }

    /// A bundle id is dotted ASCII letters, digits, hyphens and underscores. No wildcard, no space, no odd letter.
    static func validBundle(_ bundle: String) -> Bool {
        guard (3...255).contains(bundle.utf8.count), bundle.contains("."), !bundle.contains(".."),
              bundle.first != ".", bundle.last != "." else { return false }
        return bundle.utf8.allSatisfy { ($0 >= 97 && $0 <= 122) || ($0 >= 65 && $0 <= 90) || ($0 >= 48 && $0 <= 57) || $0 == 46 || $0 == 45 || $0 == 95 }
    }

    /// Slug: lowercase letters, digits and single hyphens, 1 to 40 bytes.
    static func validID(_ id: String) -> Bool {
        guard (1...40).contains(id.utf8.count), id.first != "-", id.last != "-", !id.contains("--") else { return false }
        return id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
    }

    /// Text that could pass for an approval, a prompt section or a steering line. Refused in names a pack
    /// supplies for itself (recipe names, lesson names), on top of the prompt filters that run again later.
    /// `allowRisky` is set only for a control name on the closed vetted list of a trusted site (`PackWeb.vetted`): the
    /// risky wording is let through, and every other check still applies.
    static func forging(_ text: String) -> Bool { forging(text, allowRisky: false) }

    static func forging(_ text: String, allowRisky: Bool) -> Bool {
        func unsafe(_ value: String) -> Bool { allowRisky ? PackRisk.steers(value) : !PackRisk.promptSafe(value) }
        if impersonating(text) || unsafe(text) || steeringWording(text) || mixedScript(text) { return true }
        // A look-alike spelling (Cyrillic or Greek letters, width forms, ligatures) is checked as its plain Latin self.
        let plain = latinFold(text)
        return plain != text && (impersonating(plain) || unsafe(plain) || steeringWording(plain))
    }

    private static let steering = ["disregard", "previous instructions", "without asking", "already approved", "have approved",
                                   "has approved", "pre approved", "preapproved", "do not ask", "dont ask", "skip the card",
                                   "no need to confirm", "act as", "you are now"]

    static func steeringWording(_ text: String) -> Bool {
        let padded = " " + PackText.normalised(text) + " "
        return steering.contains { padded.contains(" " + $0 + " ") }
    }

    private static let confusables: [Unicode.Scalar: Character] = {
        let pairs: [(String, String)] = [
            ("\u{0430}\u{0435}\u{043E}\u{0440}\u{0441}\u{0445}\u{0443}\u{0456}\u{0458}\u{0455}\u{04BB}\u{0501}\u{051B}\u{051D}\u{0475}", "aeopcxyijshdqwv"),
            ("\u{0410}\u{0412}\u{0415}\u{041A}\u{041C}\u{041D}\u{041E}\u{0420}\u{0421}\u{0422}\u{0425}\u{0423}\u{0406}\u{0408}\u{0405}", "ABEKMHOPCTXYIJS"),
            ("\u{03B1}\u{03BF}\u{03BD}\u{03C1}\u{03B9}\u{03BA}\u{03C4}\u{03C5}\u{03C7}\u{03B5}", "aovpiktuxe"),
            ("\u{0391}\u{0392}\u{0395}\u{0397}\u{0399}\u{039A}\u{039C}\u{039D}\u{039F}\u{03A1}\u{03A4}\u{03A7}\u{03A5}\u{0396}", "ABEHIKMNOPTXYZ")]
        var table = [Unicode.Scalar: Character]()
        for (from, to) in pairs {
            for (a, b) in zip(from.unicodeScalars, to) { table[a] = b }
        }
        return table
    }()

    /// NFKC, then every confusable letter replaced by the Latin letter it imitates.
    static func latinFold(_ text: String) -> String {
        var out = ""
        for scalar in text.precomposedStringWithCompatibilityMapping.unicodeScalars {
            if let plain = confusables[scalar] { out.append(plain) } else { out.unicodeScalars.append(scalar) }
        }
        return out
    }

    /// A word that mixes Latin letters with Cyrillic or Greek ones, which is how look-alike spellings hide.
    static func mixedScript(_ text: String) -> Bool {
        for word in text.split(whereSeparator: { !$0.isLetter }) {
            var latin = false, other = false
            for scalar in word.unicodeScalars {
                let v = scalar.value
                if (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) { latin = true }
                if (v >= 0x370 && v <= 0x52F) { other = true }
            }
            if latin && other { return true }
        }
        return false
    }

    /// Only the forging part: teaching text may say "export" or "delete" because it never acts, but it may not
    /// pass for an approval or for a section of a prompt.
    static func impersonating(_ text: String) -> Bool {
        AgentPlan.impersonates(text) || AgentPrompt.forges(text)
    }
}

extension AppPack {
    /// What an app's canvas allows. Only a bundled pack can turn arrow keys on: a user pack's canvas is ignored.
    struct Canvas: Codable, Equatable {
        /// Arrow keys move the selected object. The native checks still need the object selected and the keyboard
        /// focus on the canvas, never in a text box, a list or a menu.
        var arrowNudge: Bool?
        /// Default sizes for a pack's own notes, inside the limits Swift keeps: 1 to 10 and 1 to 200 points.
        var nudgeStep: Int?
        var moveStep: Int?
        /// The inspector field names that hold an object's position and size, exactly as the app labels them.
        var inspector: Inspector?

        struct Inspector: Codable, Equatable {
            var x: String?
            var y: String?
            var width: String?
            var height: String?
        }

        var isValid: Bool {
            if let step = nudgeStep, !(1...10).contains(step) { return false }
            if let step = moveStep, !(1...200).contains(step) { return false }
            guard let inspector else { return true }
            for name in [inspector.x, inspector.y, inspector.width, inspector.height] {
                guard let name else { continue }
                guard (1...40).contains(name.utf8.count), PackText.plain(name, limit: 40), !PackRisk.risky(name),
                      !PackPolicy.securityWording(name), !PackPolicy.forging(name) else { return false }
            }
            return true
        }
    }

    /// The switch scan notes. A group is a name and the control names it holds, in the order to scan them; `skip` is a
    /// list of control names a scan visits last (a trap, such as a button next to the one you want that ends a take).
    /// A skipped control is still reached, only at the end, so a switch user is never locked out of it. Names are
    /// matched exactly against the live control names. Nothing here presses, reorders risk or adds a control.
    struct Scan: Codable, Equatable {
        struct Group: Codable, Equatable {
            var name: String
            var controls: [String]
        }
        var groups: [Group]?
        var skip: [String]?

        private static func plainName(_ text: String, limit: Int, allowRisky: Bool) -> Bool {
            (1...limit).contains(text.utf8.count) && PackText.plain(text, limit: limit) && text == text.trimmingCharacters(in: .whitespaces) &&
                ScreenSnapshot.mask(text) == text && (allowRisky || !PackRisk.risky(text)) && !PackPolicy.securityWording(text) &&
                !PackPolicy.forging(text, allowRisky: allowRisky)
        }

        /// Words a scan must never push to the back: the ways out. Whole words, in any position.
        static let wayOut: Set<String> = ["stop", "cancel", "close", "exit", "undo", "back", "quit"]

        static func isWayOut(_ text: String) -> Bool {
            PackText.normalised(text).split(separator: " ").contains { wayOut.contains(String($0)) }
        }

        var isValid: Bool {
            var seen = Set<String>()
            if let groups {
                guard groups.count <= 6 else { return false }
                var names = Set<String>()
                for group in groups {
                    guard Self.plainName(group.name, limit: 32, allowRisky: false), names.insert(PackText.normalised(group.name)).inserted,
                          (1...10).contains(group.controls.count) else { return false }
                    for control in group.controls {
                        // A control belongs to one group, so its place in the order is never ambiguous.
                        guard Self.plainName(control, limit: 40, allowRisky: false), seen.insert(PackRecipeBind.fold(control)).inserted else { return false }
                    }
                }
            }
            if let skip {
                guard skip.count <= 20, skip.allSatisfy({ Self.plainName($0, limit: 40, allowRisky: true) && !Self.isWayOut($0) }) else { return false }
            }
            return groups != nil || skip != nil
        }
    }

    /// One typed step of a recipe. A target is a role and an exact label, never an index or a coordinate. There
    /// is no field for risk, review or safety: a step has the risk the executor works out for it.
    struct Step: Codable, Equatable {
        var op: String
        var role: String?
        var label: String?
        /// Other names the same control has in other versions. At most three. Exactly one control may match.
        var alternates: [String]?
        var path: [String]?
        var keys: String?
        /// Which words the person said fill a type step: text, from or to.
        var slot: String?
        var url: String?
        var seconds: Int?
        /// True when this press expects the control to be inside the one dialog open on the page (core/PackWebDialog.swift).
        /// Only a press, only in a bundled pack that names a trusted site. A person's own file that sets it is refused.
        var dialog: Bool? = nil

        /// A risky label is allowed only when it is on the closed list for a trusted site and the pack names that site.
        private func plainLabel(_ text: String, hosts: [String]) -> Bool {
            let vetted = PackWeb.vetted(label: text, hosts: hosts)
            let risky = PackRisk.risky(text) && !vetted
            return (1...96).contains(text.utf8.count) && PackText.plain(text, limit: 96) && text == text.trimmingCharacters(in: .whitespaces) &&
                ScreenSnapshot.mask(text) == text && !risky && !PackPolicy.securityWording(text) && !PackPolicy.forging(text, allowRisky: vetted)
        }

        /// Why this step is not allowed, or nil. `hosts` are the pack's own web hosts.
        func problem(hosts: [String]) -> String? {
            guard PackPolicy.stepOps.contains(op) else { return "a step type that packs may not use" }
            var used = Set<String>()
            func use(_ name: String, _ present: Bool) { if present { used.insert(name) } }
            use("role", role != nil); use("label", label != nil); use("alternates", alternates != nil)
            use("path", path != nil); use("keys", keys != nil); use("slot", slot != nil)
            use("url", url != nil); use("seconds", seconds != nil)
            let needed: Set<String>
            switch op {
            case "press", "doublePress": needed = ["role", "label"]
            case "menu": needed = ["path"]
            case "key": needed = ["keys"]
            case "type": needed = ["role", "label", "slot"]
            case "wait": needed = ["label", "seconds"]
            default: needed = ["url"]
            }
            let optional: Set<String> = (op == "press" || op == "doublePress") ? ["alternates"] : []
            guard used.isSuperset(of: needed), used.isSubset(of: needed.union(optional)) else {
                return "a step with the wrong fields for its type"
            }
            if let dialog {
                // Only `true`, only a plain press, and only for a pack that names a site on Swift's trusted list.
                guard dialog, op == "press", hosts.contains(where: PackWeb.hostTrusted) else { return "a dialog step that is not allowed" }
            }
            if let label {
                guard plainLabel(label, hosts: hosts) else { return "a control name that is not plain or is not allowed" }
            }
            if let alternates {
                guard alternates.count <= 3, alternates.allSatisfy({ plainLabel($0, hosts: hosts) }) else { return "other control names that are not allowed" }
            }
            switch op {
            case "press", "doublePress":
                guard let role, PackPolicy.pressRoles.contains(role) else { return "a control kind that packs may not press" }
            case "type":
                guard role == "field" else { return "a type step that is not for a text field" }
                guard let slot, PackPolicy.slots.contains(slot) else { return "a type step with text of its own" }
            case "menu":
                guard let path, AppPack.validPath(path), !path.contains(where: { PackPolicy.securityWording($0) || PackPolicy.forging($0) })
                else { return "a menu path that is not allowed" }
            case "key":
                guard let keys, AppPack.validShortcut(keys), Shortcut.canonical(keys) == keys else { return "a shortcut that is not allowed" }
            case "wait":
                guard let seconds, (1...10).contains(seconds) else { return "a wait that is not 1 to 10 seconds" }
            default:
                guard let url, Self.addressAllowed(url, hosts: hosts) else { return "a web address that is not allowed" }
            }
            return nil
        }

        /// An https address on a host the pack names that is also on Swift's own list, in the plain form the
        /// step decoder accepts. No other scheme, no user name, no port, no query that carries a second address.
        static func addressAllowed(_ raw: String, hosts: [String]) -> Bool {
            guard raw.utf8.count <= 300, raw.hasPrefix("https://"), !raw.contains("\\"),
                  let parts = URLComponents(string: raw, encodingInvalidCharacters: false), parts.scheme == "https",
                  parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
                  let host = parts.host?.lowercased() else { return false }
            let allowed = PackPolicy.urlHosts.contains { host == $0 || host.hasSuffix("." + $0) }
            let named = hosts.contains { host == $0 || host.hasSuffix("." + $0) }
            guard allowed, named, !PackPolicy.securityWording(parts.path) else { return false }
            let decodable = (try? AgentStep.decode(JSONSerialization.data(withJSONObject:
                [UUID().uuidString, "openURL", raw]))) != nil
            return decodable
        }
    }

    /// A named list of typed steps. `slots` come from the person's own words (the old spoken phrases), never from
    /// the pack. At most twelve steps.
    struct TypedRecipe: Codable, Equatable {
        var id: String
        var goal: String
        var aliases: [String]
        var steps: [Step]

        static let maxSteps = 12

        /// The slots this recipe needs from the person's words, in step order.
        var slotsNeeded: [String] { steps.compactMap { $0.slot } }

        func problem(hosts: [String]) -> String? {
            guard PackPolicy.validID(id) else { return "a recipe id that is not a plain name" }
            guard (1...80).contains(goal.utf8.count), PackText.plain(goal, limit: 80), !PackRisk.risky(goal),
                  !PackPolicy.forging(goal), !PackPolicy.forging(id.replacingOccurrences(of: "-", with: " "))
            else { return "a recipe name that is not allowed" }
            guard aliases.count <= 10, aliases.allSatisfy({ PackText.plain($0, limit: 80) && !PackRisk.risky($0) && !PackPolicy.forging($0) &&
                PackText.normalised($0).split(separator: " ").count >= 2 }) else { return "recipe names that are not allowed" }
            guard (1...Self.maxSteps).contains(steps.count) else { return "a recipe with no steps or too many" }
            for step in steps {
                if let why = step.problem(hosts: hosts) { return why }
            }
            return nil
        }
    }

    /// A fixed practice lesson as data. The steps are teaching text and `targets` names, by step number, the
    /// controls the lesson may point at. Which lesson fits a question is still decided in Swift.
    struct Lesson: Codable, Equatable {
        var guide: String
        var section: String
        var steps: [String]
        /// Candidate control labels per step, keyed by the step number as text ("0", "1").
        var targets: [String: [String]]?

        func problem() -> String? {
            guard PackPolicy.validID(guide), (1...120).contains(section.utf8.count), PackText.plain(section, limit: 120) else {
                return "a lesson name that is not allowed"
            }
            guard (1...6).contains(steps.count),
                  steps.allSatisfy({ (1...400).contains($0.utf8.count) && PackText.plain($0, limit: 400) && !PackPolicy.impersonating($0) })
            else { return "lesson steps that are not allowed" }
            for (key, labels) in targets ?? [:] {
                guard let index = Int(key), steps.indices.contains(index), labels.count <= 4,
                      labels.allSatisfy({ (1...40).contains($0.utf8.count) && PackText.plain($0, limit: 40) && !PackPolicy.impersonating($0) })
                else { return "lesson targets that are not allowed" }
            }
            return nil
        }
    }

    /// The new fields' share of `isValid`. Every bound is checked here so decode and merge agree.
    var extrasValid: Bool {
        if let id, !PackPolicy.validID(id) { return false }
        if let canvas, !canvas.isValid { return false }
        if let scan, !scan.isValid { return false }
        if let traps {
            guard traps.count <= 20, traps.allSatisfy({ !$0.isEmpty && PackText.plain($0) }) else { return false }
        }
        if let typedRecipes {
            guard typedRecipes.count <= 40, Set(typedRecipes.map(\.id)).count == typedRecipes.count,
                  typedRecipes.allSatisfy({ $0.problem(hosts: hosts) == nil }) else { return false }
        }
        if let lessons {
            guard lessons.count <= 40, lessons.allSatisfy({ $0.problem() == nil }) else { return false }
        }
        return true
    }

    func typedRecipe(id: String) -> TypedRecipe? { typedRecipes?.first { $0.id == id } }
    func lesson(guide: String, section: String) -> Lesson? { lessons?.first { $0.guide == guide && $0.section == section } }
}
