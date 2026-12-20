import Foundation

func checkLessonTargets() {
    typealias Targets = LessonTargets<Int>
    let frame = CGRect(x:-100,y:300,width:80,height:40)
    let centre = CGPoint(x:-60,y:320)
    let nearby = CGPoint(x:-62,y:320)
    func accessible() -> Targets {
        var map = Targets()
        map.add("Play",point:centre,node:1,frame:frame)
        return map
    }
    func optical(_ points:CGPoint...) -> Targets {
        var map = Targets()
        for point in points { map.add("Play",point:point) }
        return map
    }
    func ambiguous(_ map:Targets) {
        check(map.labels == ["Play"] && map.targets.isEmpty && map.nodes.isEmpty,
              "ambiguous lesson label retained without a target")
    }
    var single = accessible()
    single.add("Play",point:centre,node:1,frame:frame)
    single.mergeOptical(optical(nearby))
    check(single.labels == ["Play"] && single.targets["Play"] == centre && single.nodes["Play"] == 1,
          "one optical centre corroborates AX on a display with negative origin")
    single.mergeOptical(optical(nearby))
    ambiguous(single)
    for point in [centre,nearby,CGPoint.zero] {
        var duplicate = accessible()
        duplicate.add("Play",point:point,node:2,frame:frame)
        duplicate.add("Play",point:centre,node:1,frame:frame)
        duplicate.mergeOptical(optical(centre))
        ambiguous(duplicate)
        ambiguous(optical(centre,point))
        var conflict = accessible()
        conflict.mergeOptical(optical(nearby,point))
        ambiguous(conflict)
    }
    var moved = accessible()
    moved.add("Play",point:nearby,node:1,frame:frame)
    ambiguous(moved)
    var resized = accessible()
    resized.add("Play",point:centre,node:1,frame:frame.insetBy(dx:1,dy:1))
    ambiguous(resized)
    var missingFrame = Targets()
    missingFrame.add("Play",point:centre,node:1)
    missingFrame.mergeOptical(optical(centre))
    ambiguous(missingFrame)
    for point in [CGPoint.zero,CGPoint(x:frame.maxX,y:centre.y),CGPoint(x:CGFloat.nan,y:0)] {
        var map = accessible()
        map.mergeOptical(optical(point))
        ambiguous(map)
    }
    var mixed = accessible()
    var extra = Targets()
    extra.add("Trim",point:nearby)
    extra.add("Copy",point:centre)
    extra.add("Copy",point:centre)
    mixed.mergeOptical(extra)
    check(mixed.labels == ["Play","Trim","Copy"] && mixed.targets == ["Play":centre,"Trim":nearby] &&
          mixed.nodes == ["Play":1],"optical evidence cannot create AX identity or revive duplicates")
    var full = Targets()
    for index in 0..<1000 { full.add(String(index),point:centre,node:index,frame:frame) }
    check(full.labels.count == 32 && full.targets.count == 32 && full.nodes.count == 32,"bounded lesson map")
    full.add("0",point:centre,node:1001,frame:frame)
    check(full.targets["0"] == nil && full.nodes["0"] == nil,"conflict after capacity still invalidates")
    var atLimit = accessible()
    var many = Targets()
    for index in 0..<32 { many.add(String(index),point:centre) }
    atLimit.mergeOptical(many)
    check(atLimit.labels.count == 32 && atLimit.targets.count == 32,"merged maps respect label cap")
    many.add("Play",point:.zero)
    var incomplete = accessible()
    incomplete.mergeOptical(many)
    check(incomplete.targets["Play"] == nil,"truncated OCR cannot conceal an AX conflict")
}
