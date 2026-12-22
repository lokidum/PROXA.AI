import Foundation

func checkSecureSubrole() {
    check(SecureSubrole.allows(.absent), "no subrole is an ordinary control")
    check(SecureSubrole.allows(.text("AXSearchField")) && SecureSubrole.allows(.text("AXStandardWindow")), "another subrole is allowed")
    check(!SecureSubrole.allows(.text("AXSecureTextField")) && !SecureSubrole.allows(.text("AXSecureTextArea")), "a secure subrole is refused")
    check(!SecureSubrole.allows(.unreadable), "an unreadable or timed-out subrole counts as secure and is refused")

    // The three call sites read the subrole through the strict reader, not through an optional that hides a timeout.
    for (file, fragment) in [("apps/macos/DirectControlFlow.swift", "SecureSubrole.allows(subroleRead(target))"),
                             ("apps/macos/PointerDriver.swift", "SecureSubrole.allows(subroleRead(hit))")] {
        let source = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
        check(source.contains(fragment), "\(file) refuses an unreadable subrole")
        check(!source.contains("\"AXSubrole\") as String? != \"AXSecureTextField\""), "\(file) no longer treats nil as not secure")
    }
    let desktop = (try? String(contentsOfFile: "apps/macos/Desktop.swift", encoding: .utf8)) ?? ""
    check(desktop.contains("default: return .unreadable") && desktop.contains("guard let text = value as? String else { return .unreadable }"),
          "the reader maps every failure and any non-text value to unreadable")
    let manual = (try? String(contentsOfFile: "apps/macos/BrowserManual.swift", encoding: .utf8)) ?? ""
    check(manual.contains("if key == \"AXSubrole\", value != nil, !(value is String) { throw Failure.rejected }"),
          "a non-text subrole in the browser reader is a refusal")
}
