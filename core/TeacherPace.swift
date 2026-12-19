import Foundation

enum TeacherPace:String, CaseIterable {
    case gentle = "Slow", natural = "Natural", quick = "Brisk"
    static let key = "proxa.learning.pace"
    var factor:Float {
        switch self {
        case .gentle: 0.74
        case .natural: 0.91
        case .quick: 1.06
        }
    }
    static func load(_ defaults:UserDefaults = .standard) -> Self {
        Self(rawValue:defaults.string(forKey:key) ?? "") ?? .natural
    }
    static func requested(_ input:String) -> Self? {
        switch Command.normal(input) {
        case "slower","speak slower","speak more slowly","slow down","talk slower","say it slowly": .gentle
        case "faster","speak faster","speed up","talk faster": .quick
        case "normal speed","normal pace","speak normally","natural speed": .natural
        default: nil
        }
    }
    static func playRequest(_ input:String) -> Bool {
        ["play example","play the example","play it","play it again","play the beat","play the melody",
         "let me hear it","what does it sound like","can i hear it","hear example"].contains(Command.normal(input))
    }
}
