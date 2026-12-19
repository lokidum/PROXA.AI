import Foundation
@main enum Reachability {
    static func main() {
        for (guide,paths) in ChapterIndex.paths {
            let product = guide.title.components(separatedBy:" · ")[0]
            var exact = 0, broader = 0, mismatch = 0
            var missed = [String]()
            for path in paths {
                let pieces = path.replacingOccurrences(of:".html",with:"").split(separator:"/").map { $0.replacingOccurrences(of:"_",with:" ").replacingOccurrences(of:"-",with:" ") }
                let labels = pieces.filter { $0 != "introduction" }
                guard let last = labels.last else { continue }
                let chosen = GuideLesson.chapter(for:"What is " + last + " in " + product + "?")
                if chosen?.url == PublisherChapter(guide,path:path)?.url { exact += 1; continue }
                if chosen != nil { mismatch += 1 }
                if GuideLesson.chapter(for:"What is " + labels.joined(separator:" ") + " in " + product + "?")?.path == path { broader += 1 }
                else if missed.count < 5 { missed.append(last) }
            }
            print(guide.rawValue,paths.count,"label",exact,"context recovered",broader,"wrong bare label",mismatch,"examples",missed)
        }
    }
}
