import Foundation

// Run with swiftc core/*.swift apps/macos/Desktop.swift tests/desktop/Identity.swift -o /tmp/proxa-identity
@main
struct IdentityChecks {
    static func main() {
        func prepare(_ original: String, _ text: String = "Nunik", at offset: Int = 0, length: Int = 0) -> WriteIdentity? {
            let state = DocumentState(original.utf16.count, NSRange(location:offset, length:length))!
            return WriteIdentity(original:original, text:text, state:state)
        }
        let identity = prepare("ABC")!
        precondition(identity.matches(original:"ABC", text:"Nunik"))
        precondition(!identity.matches(original:"ABD", text:"Nunik"))
        precondition(!identity.matches(original:"ABC", text:"nunik"))
        precondition(prepare("", "draft") != nil)
        precondition(prepare("🦘", at:1) == nil)
        precondition(prepare("🦘", at:2) != nil)
        precondition(prepare("abc", length:1) == nil)
        precondition(prepare("abc", "") == nil)
        precondition(prepare("abc", "a\nb") == nil)
        precondition(prepare("abc", String(repeating:"x",count:1001)) == nil)
        precondition(prepare(String(repeating:"x",count:50000)) != nil)
        precondition(prepare(String(repeating:"x",count:50001)) == nil)
        let equivalent = prepare("Å","Å")!
        precondition(!equivalent.matches(original:"Å", text:"Å"))
        precondition(!equivalent.matches(original:"Å", text:"Å"))
        print("14 insertion identity checks passed")
    }
}
