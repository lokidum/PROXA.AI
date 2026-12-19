import Foundation

/// Each entry identifies a single public article, never a whole product or a version match.
enum PublisherGuide: String, CaseIterable, Sendable {
    case iMovie, finalCut, ableton, audacity, calc, blender, flStudio, vsCode

    var title: String {
        switch self {
        case .blender: "Blender 5.0 · Edit strips"
        case .flStudio: "FL Studio · Channel Rack"
        case .vsCode: "VS Code · User interface"
        case .iMovie: "iMovie · Trim clips"
        case .finalCut: "Final Cut Pro · Ripple edits"
        case .ableton: "Ableton Live 12 · Record clips"
        case .audacity: "Audacity · Record and export"
        case .calc: "LibreOffice Calc · SUM"
        }
    }

    var url: URL {
        let address: String = switch self {
        case .blender: "https://docs.blender.org/manual/en/5.0/video_editing/edit/montage/editing.html"
        case .flStudio: "https://www.image-line.com/fl-studio-learning-content/fl-studio-online-manual/html/channelrack.htm"
        case .vsCode: "https://code.visualstudio.com/docs/editing/getting-started/userinterface.md"
        case .iMovie: "https://support.apple.com/en-au/guide/imovie/movf8b8fc9b2/mac"
        case .finalCut: "https://support.apple.com/en-au/guide/final-cut-pro/ver9847ec25/mac"
        case .ableton: "https://www.ableton.com/en/live-manual/12/recording-new-clips/"
        case .audacity: "https://manual.audacityteam.org/man/basic_recording_editing_and_exporting.html"
        case .calc: "https://help.libreoffice.org/latest/en-GB/text/scalc/01/func_sum.html?DbPAR=CALC"
        }
        return URL(string:address)!
    }

    var marker:String {
        switch self {
        case .blender: "strip"
        case .flStudio: "channel"
        case .vsCode: "palette"
        case .iMovie: "trim"
        case .finalCut: "ripple"
        case .ableton, .audacity: "recording"
        case .calc: "SUM"
        }
    }

    static func match(_ product:String) -> Self? {
        switch product.lowercased() {
        case "blender","blender 5.0": .blender
        case "fl studio","f l studio": .flStudio
        case "code","vs code","visual studio code": .vsCode
        case "imovie","i movie": .iMovie
        case "final cut","final cut pro": .finalCut
        case "ableton","ableton live","ableton live 12","live 12": .ableton
        case "audacity": .audacity
        case "libreoffice calc","libre office calc": .calc
        default: nil
        }
    }
}

extension PublisherGuide {
    /// Allow a fixed publisher request only when the task belongs to that article.
    func covers(_ question:String) -> Bool {
        let terms = Set(question.lowercased().split { !$0.isLetter }.map(String.init))
        let topic:Set<String> = switch self {
        case .blender: ["strip","strips","sequencer"]
        case .flStudio: ["rack","sequencer","channel","channels"]
        case .vsCode: ["palette","explorer","minimap","sidebar","breadcrumbs","tabs"]
        case .iMovie: ["trim","trimming","shorten"]
        case .finalCut: ["ripple","trimming","trim"]
        case .ableton: ["record","recording","clips","overdub","overdubbing"]
        case .audacity: ["record","recording","export","exporting","microphone"]
        case .calc: ["sum","total"]
        }
        return !terms.isDisjoint(with:topic)
    }
}
