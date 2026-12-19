import Foundation

/// The preview is the complete query. Never include screen content or a lesson question.
enum ManualRequest: Equatable {
    case current, named(String), openPage

    static func parse(_ text:String) -> Self? {
        let key = Command.normal(text)
        if ["use this guide","use this page as my manual","use this page as a guide","learn from this page","read this guide"].contains(key) { return .openPage }
        if ["find the manual","find a manual","find the guide","find this app's manual","find the manual for this app","find app help","use the manual","find this app’s manual"].contains(key) { return .current }
        for prefix in ["find the manual for ","find a manual for ","find the guide for ","find documentation for "] where key.hasPrefix(prefix) {
            let name = String(key.dropFirst(prefix.count))
            guard query(name) != nil else { return nil }
            return .named(name)
        }
        return nil
    }

    static func query(_ name:String) -> String? {
        guard (1...72).contains(name.count), name.utf8.count <= 180,
              name.contains(where: { $0.isLetter || $0.isNumber }),
              name.allSatisfy({ $0.isLetter || $0.isNumber || " .+#&()-".contains($0) }),
              !name.contains("..") else { return nil }
        return name + " macOS official user manual"
    }
}
