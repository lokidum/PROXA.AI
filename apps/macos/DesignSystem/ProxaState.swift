import SwiftUI

enum ProxaState: String, CaseIterable, Identifiable {
    case idle, listening, transcribing, thinking, researching, driving
    case working, waiting, stuck, done, paused, offline
    var id: String { rawValue }
    var label: String {
        switch self {
        case .idle: "Ready"
        case .listening: "Listening"
        case .transcribing: "Transcribing"
        case .thinking: "Thinking"
        case .researching: "Researching"
        case .driving: "Driving"
        case .working: "Working"
        case .waiting: "Your call"
        case .stuck: "Needs help"
        case .done: "Done"
        case .paused: "Paused"
        case .offline: "Offline"
        }
    }

    var tint: Color {
        switch self {
        case .listening: .proxaSeaGlass
        case .transcribing, .researching: MarkPalette.cyan
        case .waiting, .stuck: MarkPalette.honey
        case .done: MarkPalette.aqua
        case .paused: MarkPalette.haze
        case .offline: MarkPalette.slate
        default: .proxaBlue
        }
    }

    var settles: Bool { self == .paused || self == .offline || self == .stuck || self == .done }
}

enum MarkPalette {
    static let ink = Color.proxaInk
    static let haze = Color(.sRGB, red:155/255, green:184/255, blue:245/255)
    static let honey = Color(.sRGB, red:230/255, green:164/255, blue:71/255)
    static let cyan = Color(.sRGB, red:56/255, green:189/255, blue:248/255)
    static let aqua = Color(.sRGB, red:45/255, green:212/255, blue:191/255)
    static let slate = Color(.sRGB, red:158/255, green:172/255, blue:193/255)
}

extension ProxaState {
    var edge: Color {
        switch self {
        case .idle, .driving, .thinking, .working: MarkPalette.cyan
        case .listening, .researching, .done: MarkPalette.aqua
        case .transcribing, .paused: .proxaBlue
        case .waiting, .stuck: .proxaDarkHoney
        case .offline: MarkPalette.slate
        }
    }
}
