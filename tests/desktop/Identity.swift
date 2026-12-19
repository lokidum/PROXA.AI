import Foundation

// Run with swiftc core/*.swift apps/macos/Desktop.swift tests/desktop/Identity.swift -o /tmp/proxa-identity
@main
struct IdentityChecks {
    static func main() {
        func prepare(_ original: String, _ text: String = "Nunik", at offset: Int = 0, length: Int = 0, isDraft: Bool = false) -> WriteIdentity? {
            let state = DocumentState(original.utf16.count, NSRange(location:offset, length:length))!
            return WriteIdentity(original:original, text:text, state:state, isDraft:isDraft)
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
        let revision = UUID()
        let text = "Hello 🦘\nOpen Finder"
        let snapshot = DraftTransfer(text:text, revision:revision)!
        precondition(snapshot.matches(text:text,revision:revision))
        precondition(!snapshot.matches(text:text,revision:UUID()))
        precondition(!snapshot.matches(text:text + " ",revision:revision))
        precondition(!DraftTransfer(text:"Å",revision:revision)!.matches(text:"Å",revision:revision))
        let ready = prepare("abc",text,at:1,isDraft:true)!
        precondition(ready.matches(original:"abc",text:text))
        precondition(!ready.matches(original:"abc",text:text.lowercased()))
        precondition(!ready.matches(original:"abd",text:text))
        precondition(prepare("abc",text,at:1,length:1,isDraft:true) == nil)
        let maximum = String(repeating:"🦘",count:5000)
        precondition(prepare("",maximum,isDraft:true)!.matches(original:"",text:maximum))
        precondition(prepare("a","\u{301}",at:1,isDraft:true) == nil)
        precondition(prepare("\u{301}","a",isDraft:true) == nil)
        precondition(prepare("A","e\u{301}",at:1,isDraft:true) != nil)
        let invalid = ["", " \n ", "x\ry", "x\ty", "x\u{2028}y", "x\u{202E}y", "x\u{2066}y", "x\u{200B}y", "x\u{FEFF}y", maximum + "x"]
        for value in invalid {
            precondition(DraftTransfer(text:value,revision:revision) == nil)
            precondition(prepare("abc",value,isDraft:true) == nil)
        }
        print("\(26 + 2 * invalid.count) insertion and draft identity checks passed")
    }
}
