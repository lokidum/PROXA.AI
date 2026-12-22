import Foundation

/// The web map check (core/WebMap.swift) and the blind scroll rule for windows not confirmed ordinary, on values only.
func checkWebMapsAndBlindScroll() {
    checkWebMaps()
    checkBlindScroll()
}

private func checkWebMaps() {
    let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
    typealias E = WebMap.Element
    let cases: [(String, [E], String?, Bool, Bool)] = [
        ("a map role", [E(role: "AXMap")], nil, false, true),
        ("an application subrole alone is a rich editor, not a map", [E(role: "AXGroup"), E(role: "AXGroup", subrole: "AXWebApplication")], nil, false, false),
        ("a canvas alone is not a map", [E(role: "AXImage", tag: "canvas", frame: CGRect(x: 0, y: 0, width: 900, height: 700))], nil, false, false),
        ("an application subrole and a canvas agree", [E(role: "AXImage", tag: "canvas", frame: CGRect(x: 0, y: 0, width: 600, height: 400)),
                                                        E(role: "AXGroup", subrole: "AXWebApplication")], nil, false, true),
        ("an application subrole and a canvas tag in capitals", [E(role: "AXGroup", tag: "CANVAS", frame: CGRect(x: 0, y: 0, width: 1000, height: 400)),
                                                                 E(role: "AXGroup", subrole: "AXLandmarkApplication")], nil, false, true),
        ("near miss: an application subrole and a small canvas", [E(role: "AXImage", tag: "canvas", frame: CGRect(x: 0, y: 0, width: 300, height: 300)),
                                                                   E(role: "AXGroup", subrole: "AXWebApplication")], nil, false, false),
        ("near miss: a big image that is not a canvas", [E(role: "AXImage", tag: "img", frame: area), E(role: "AXGroup", subrole: "AXWebApplication")], nil, false, false),
        ("a Leaflet container", [E(role: "AXImage", tag: "img"), E(role: "AXGroup", tag: "div", classes: ["leaflet-container", "leaflet-touch"])], nil, false, true),
        ("a Mapbox map in one class string", [E(role: "AXGroup", classes: ["mapboxgl-map mapboxgl-interactive"])], nil, false, true),
        ("a MapLibre map", [E(role: "AXGroup", classes: ["MAPLIBREGL-MAP"])], nil, false, true),
        ("a Google Maps embed", [E(role: "AXGroup", classes: ["gm-style"])], nil, false, true),
        ("an OpenLayers viewport", [E(role: "AXGroup", classes: ["ol-viewport"])], nil, false, true),
        ("near miss: a class that only mentions a map", [E(role: "AXGroup", classes: ["sitemap", "leaflet-container-x", "gm-styles"])], nil, false, false),

        // The reviewer's probe rows, in a window not confirmed ordinary unless named.
        ("probe: Leaflet image tiles with no class are not seen", [E(role: "AXImage", tag: "img", frame: CGRect(x: 0, y: 0, width: 256, height: 256)),
                                                                   E(role: "AXGroup", tag: "div", frame: CGRect(x: 100, y: 100, width: 600, height: 400))], nil, false, false),
        ("probe: the same Leaflet tiles with the library class", [E(role: "AXImage", tag: "img", frame: CGRect(x: 0, y: 0, width: 256, height: 256)),
                                                                  E(role: "AXGroup", tag: "div", frame: CGRect(x: 100, y: 100, width: 600, height: 400),
                                                                    classes: ["leaflet-container"])], nil, false, true),
        ("probe: a Google embed canvas over 45 percent, alone", [E(role: "AXGroup", tag: "canvas", frame: CGRect(x: 0, y: 0, width: 600, height: 600))], nil, false, false),
        ("probe: the same canvas inside gm-style", [E(role: "AXGroup", tag: "canvas", frame: CGRect(x: 0, y: 0, width: 600, height: 600)),
                                                    E(role: "AXGroup", classes: ["gm-style"])], nil, false, true),
        ("probe: a Map label in an unconfirmed window is not read", [E(role: "AXGroup", tag: "div", frame: area, labels: ["Map"])], nil, false, false),
        ("probe: a Map label in a confirmed window", [E(role: "AXGroup", tag: "div", frame: area, labels: ["Map"])], nil, true, true),
        ("probe: a full viewport hero canvas", [E(role: "AXGroup", tag: "canvas", frame: area)], nil, false, false),
        ("probe: a document page canvas", [E(role: "AXGroup", tag: "CANVAS", frame: CGRect(x: 92, y: 50, width: 816, height: 700))], nil, false, false),
        ("probe: a role=application editor", [E(role: "AXGroup", subrole: "AXWebApplication", frame: area)], nil, false, false),
        ("probe: a video", [E(role: "AXGroup", tag: "video", frame: area)], nil, false, false),
        ("probe: a chart canvas over 40 percent", [E(role: "AXImage", tag: "canvas", frame: CGRect(x: 0, y: 0, width: 800, height: 400))], nil, false, false),
        ("probe: a canvas with no frame", [E(role: "AXGroup", tag: "canvas", frame: nil)], nil, false, false),
        ("a Map label in an ordinary window", [E(role: "AXGroup", labels: ["Map"])], nil, true, true),
        ("a map label is not read in an unconfirmed window", [E(role: "AXGroup", labels: ["Map"])], nil, false, false),
        ("a German Karte label", [E(role: "AXGroup", labels: ["Interaktive Karte"])], nil, true, true),
        ("a Japanese map label", [E(role: "AXGroup", labels: ["地図を表示"])], nil, true, true),
        ("a role description", [E(role: "AXGroup", labels: ["map"])], nil, true, true),
        ("near miss: sitemap", [E(role: "AXGroup", labels: ["Sitemap"])], nil, true, false),
        ("near miss: mapping", [E(role: "AXGroup", labels: ["Mapping your career"])], nil, true, false),
        ("near miss: Kartenzahlung", [E(role: "AXGroup", labels: ["Kartenzahlung"])], nil, true, false),
        ("a known map host", [E(role: "AXGroup")], "https://www.google.com/maps/place/Sydney", true, true),
        ("a known map host is not read in an unconfirmed window", [E(role: "AXGroup")], "https://maps.apple.com/", false, false),
        ("near miss: a look-alike path", [E(role: "AXGroup")], "https://www.google.com/mapsfoo", true, false),
        ("near miss: a look-alike host", [E(role: "AXGroup")], "https://maps.google.com.example.net/", true, false),
        ("near miss: http", [E(role: "AXGroup")], "http://maps.apple.com/", true, false),
        ("near miss: plain content", [E(role: "AXStaticText"), E(role: "AXGroup")], "https://www.example.com/", true, false),
        ("an Apple MapKit JS map", [E(role: "AXGroup", classes: ["mk-map-view mk-disable-all-gestures"])], nil, false, true),
        ("an ArcGIS map view", [E(role: "AXGroup", classes: ["esri-view", "esri-view-surface"])], nil, false, true),
        ("near miss: a class that only starts like MapKit", [E(role: "AXGroup", classes: ["mk-map-view-x", "esri-viewer"])], nil, false, false),
    ]
    for (name, chain, address, confirmed, expected) in cases {
        let found = WebMap.refuses(chain: chain, area: area, address: address, confirmedOrdinary: confirmed)
        check(found == expected, "web map: " + name)
    }
    check(WebMap.sentence.contains("map") && !WebMap.sentence.contains("%"), "a fixed map sentence")
    // The spoken reason says what was seen. A canvas-dominant page (Sheets, Figma, Canva) is not called a map.
    let canvasPage = [E(role: "AXImage", tag: "canvas", frame: CGRect(x: 0, y: 0, width: 900, height: 600)),
                      E(role: "AXGroup", subrole: "AXWebApplication")]
    let reasons: [(String, [E], String?, Bool, WebMap.Refusal?)] = [
        ("a canvas-dominant page", canvasPage, nil, false, .canvas),
        ("a canvas-dominant page in a confirmed window", canvasPage, "https://docs.google.com/spreadsheets/d/x", true, .canvas),
        ("a map class wins over the canvas", canvasPage + [E(role: "AXGroup", classes: ["gm-style"])], nil, false, .map),
        ("a map role", [E(role: "AXMap")], nil, false, .map),
        ("a map host in a confirmed window", canvasPage, "https://www.google.com/maps", true, .map),
        ("plain content", [E(role: "AXGroup")], nil, true, nil),
    ]
    for (name, chain, address, confirmed, expected) in reasons {
        let found = WebMap.refusal(chain: chain, area: area, address: address, confirmedOrdinary: confirmed)
        check(found == expected, "web map reason: " + name)
    }
    check(WebMap.Refusal.canvas.sentence == "This page is a canvas, so I will not scroll it to the end.", "the canvas sentence")
    check(!WebMap.Refusal.canvas.sentence.contains("map") && WebMap.Refusal.map.sentence == WebMap.sentence,
          "the canvas sentence does not call the page a map")
}

private func checkBlindScroll() {
    check(ScrollEnd.readsWebPosition(.notPrivate), "a confirmed window has its position read")
    check(!ScrollEnd.readsWebPosition(.unknown), "an unknown window scrolls blind")
    check(!ScrollEnd.readsWebPosition(.privateWindow), "a private window scrolls blind")
    var run = ScrollEnd.Run(edge: .bottom)
    var step = run.start(.none)
    var sent = 0
    while case .again = step {
        sent += 1
        step = run.after(.none, elapsed: 0.1)
    }
    check(sent == ScrollEnd.blindScrolls && step == .done(.unconfirmed), "a blind run sends a fixed few events")
    check(ScrollEnd.blindScrolls <= 8, "the blind count is small")
    let line = ScrollEnd.unreadWindow(.top)
    check(line.contains("can’t confirm") && line.hasSuffix("top."), "the blind sentence is fixed and says it can't confirm")
}
