import Foundation

/// Whether the element under the pointer in a web page is a map, checked before the first wheel event and before
/// each later one of "scroll to the top" or "scroll to the bottom". A wheel over a map pans or zooms the map
/// instead of scrolling the page, so the run is refused with a fixed sentence. Decisions only: native code reads the
/// chain of elements from the one under the pointer up to its web area and asks this type.
///
/// What is used, and when:
/// - Always, in every window (structure only, never text, and none of it needs a confirmed window): map roles, the
///   class names of the common map libraries (Leaflet, Mapbox, MapLibre, Google Maps, OpenLayers, MapKit JS, ArcGIS) from
///   `AXDOMClassList`, and two weak signals that refuse only together: an application subrole and a canvas covering
///   at least a quarter of the web area. A page can only use the class names to make Proxa refuse.
/// - Only in a window confirmed not private (core/PrivateWindow.swift): the role description and label words for
///   "map" in several languages, and the known map hosts. In a private or unknown window native code reads no label
///   or address for this check, and this type ignores any it is given.
///
/// An application subrole alone (a rich editor) or a canvas alone (a hero animation, a document page, a chart) is
/// not a map. Both together are a canvas-dominant page (a web map drawn on a canvas, but also Google Sheets, Figma or
/// Canva), where a wheel pans the canvas rather than the page: the run is refused with its own sentence, which says
/// the page is a canvas rather than a map. Known limit: a map with no map role, no library class and only one weak signal, in a window that is
/// not confirmed ordinary, is not seen; the run then ends after the fixed blind count.
enum WebMap {
    struct Element: Equatable, Sendable {
        var role = ""
        var subrole = ""
        /// The DOM tag the browser publishes, lower or upper case.
        var tag = ""
        var frame: CGRect?
        /// Role description, description and title. Read only in a window confirmed not private.
        var labels: [String] = []
        /// `AXDOMClassList`. Page-authored, so used only to refuse.
        var classes: [String] = []

        init(role: String = "", subrole: String = "", tag: String = "", frame: CGRect? = nil, labels: [String] = [],
             classes: [String] = []) {
            self.role = role
            self.subrole = subrole
            self.tag = tag
            self.frame = frame
            self.labels = labels
            self.classes = classes
        }
    }

    static let sentence = "This looks like a map. A wheel here would move the map, not the page, so I did not scroll."
    static let canvasSentence = "This page is a canvas, so I will not scroll it to the end."

    /// Why a run is refused: a map (a map role, a map library class, or in a confirmed window a map label or host),
    /// or a canvas-dominant page (an application subrole and a big canvas together).
    enum Refusal: Equatable, Sendable {
        case map, canvas

        var sentence: String { self == .map ? WebMap.sentence : WebMap.canvasSentence }
    }

    static let mapRoles: Set<String> = ["AXMap", "AXMapView"]
    /// ARIA role="application" and similar widgets that take the wheel themselves.
    static let applicationSubroles: Set<String> = ["AXWebApplication", "AXApplicationGroup", "AXLandmarkApplication", "AXApplication"]

    /// Root classes of the common web map libraries (Leaflet, Mapbox, MapLibre, Google Maps, OpenLayers, Apple
    /// MapKit JS, the ArcGIS Maps SDK), matched as whole class names in any case.
    static let mapClasses: Set<String> = ["leaflet-container", "mapboxgl-map", "maplibregl-map", "gm-style", "ol-viewport",
                                          "mk-map-view", "esri-view"]

    static func mapClass(_ element: Element) -> Bool {
        for entry in element.classes {
            for name in entry.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
                if mapClasses.contains(name.lowercased()) { return true }
            }
        }
        return false
    }

    /// "Map" as a whole word in several languages, folded (lower case, no accents).
    static let mapWords: Set<String> = [
        "map", "maps", "karte", "karten", "carte", "cartes", "mapa", "mapas", "mappa", "mappe", "kaart", "kartta",
        "karta", "kart", "harita", "peta", "bản đồ", "ban do", "карта", "карты", "мапа", "χαρτης", "מפה", "خريطة",
        "नक्शा", "मानचित्र", "แผนที่", "地图", "地圖", "地図", "지도", "térkép", "terkep", "hartă", "harta", "zemljevid",
        "mapka", "mapy"
    ]

    /// Hosts, with an optional path prefix, whose pages are maps. Consulted only in a window confirmed not private.
    static let knownHosts: [(host: String, path: String)] = [
        ("maps.google.com", ""), ("www.google.com", "/maps"), ("google.com", "/maps"), ("maps.apple.com", ""),
        ("beta.maps.apple.com", ""), ("www.openstreetmap.org", ""), ("openstreetmap.org", ""), ("www.bing.com", "/maps"),
        ("wego.here.com", ""), ("www.here.com", "/maps"), ("www.waze.com", "/live-map"), ("www.mapquest.com", ""),
        ("yandex.com", "/maps"), ("yandex.ru", "/maps"), ("map.baidu.com", ""), ("map.naver.com", ""),
        ("www.google.com.au", "/maps"), ("www.google.co.uk", "/maps"), ("earth.google.com", ""),
    ]

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
    }

    /// Thai, Lao and the scripts from U+3000 up (Chinese, Japanese, Korean) are matched anywhere.
    private static func unspaced(_ word: String) -> Bool {
        word.unicodeScalars.contains { scalar in
            let v: UInt32 = scalar.value
            let thaiOrLao: Bool = v >= 0x0E00 && v <= 0x0EFF
            return thaiOrLao || v >= 0x3000
        }
    }

    /// A label that names a map: one of the words as a whole word, or anywhere in scripts without spaces.
    static func namesMap(_ label: String) -> Bool {
        let folded = fold(label)
        guard !folded.isEmpty, folded.utf8.count <= 400 else { return false }
        let words = Set(folded.split { !$0.isLetter }.map(String.init))
        for word in mapWords {
            let plain = fold(word)
            if plain.contains(" ") {
                if folded.contains(plain) { return true }
            } else if words.contains(plain) {
                return true
            } else if unspaced(plain), folded.contains(plain) {
                return true
            }
        }
        return false
    }

    /// Whether an https address is on a known map host.
    static func knownHost(_ address: String) -> Bool {
        guard let parts = URLComponents(string: address), parts.scheme?.lowercased() == "https",
              let host = parts.host?.lowercased() else { return false }
        let path = parts.path.lowercased()
        for entry in knownHosts where entry.host == host {
            if entry.path.isEmpty || path == entry.path || path.hasPrefix(entry.path + "/") { return true }
        }
        return false
    }

    /// A canvas covering at least a quarter of the web area. Weak: it refuses only with an application subrole.
    static func bigCanvas(_ element: Element, area: CGRect?) -> Bool {
        guard element.tag.lowercased() == "canvas", let frame = element.frame, let area,
              area.width > 0, area.height > 0 else { return false }
        let shared = frame.intersection(area)
        guard !shared.isNull else { return false }
        let covered: Double = Double(shared.width) * Double(shared.height)
        let whole: Double = Double(area.width) * Double(area.height)
        return covered * 4 >= whole
    }

    /// True when the wheel must not be sent. `chain` runs from the element under the pointer up to its web area.
    static func refuses(chain: [Element], area: CGRect?, address: String?, confirmedOrdinary: Bool) -> Bool {
        refusal(chain: chain, area: area, address: address, confirmedOrdinary: confirmedOrdinary) != nil
    }

    /// Why the wheel must not be sent, or nil when it may be.
    static func refusal(chain: [Element], area: CGRect?, address: String?, confirmedOrdinary: Bool) -> Refusal? {
        var application = false
        var canvas = false
        for element in chain {
            if mapRoles.contains(element.role) || mapRoles.contains(element.subrole) { return .map }
            if mapClass(element) { return .map }
            if applicationSubroles.contains(element.subrole) || applicationSubroles.contains(element.role) { application = true }
            if bigCanvas(element, area: area) { canvas = true }
        }
        if confirmedOrdinary {
            for element in chain where element.labels.contains(where: namesMap) { return .map }
            if let address, knownHost(address) { return .map }
        }
        return application && canvas ? .canvas : nil
    }
}
