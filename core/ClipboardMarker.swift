import Foundation

/// The pasteboard markers Proxa uses (https://nspasteboard.org). The explicit "Copy" card writes the draft with the
/// concealed marker, so clipboard history apps that honour it do not keep dictated text. The transient marker is
/// deliberately not used: the person asked for the text so that they can paste it, and a transient item would be
/// skipped by the very tools some people paste through.
enum ClipboardMarker {
    static let concealed = "org.nspasteboard.ConcealedType"
    /// Only the type matters to the apps that read it. The value is a fixed, non-empty placeholder.
    static let concealedValue = "1"
}
