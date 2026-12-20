import Foundation

@main struct ControlGoalCheck {
    static func main() async {
        guard TaskMatcher.available else { print("Local model unavailable"); exit(2) }
        let cases = [
            ("make the sound louder", ["crop", "volume", "rotate"], 2),
            ("cut off the edges of this photo", ["rotate", "zoom", "crop"], 3),
            ("turn the picture sideways", ["rotate", "sharpen", "crop"], 1),
            ("make the music quieter", ["crop", "rotate", "zoom"], 0),
            ("change the size", ["font size", "page size", "colour"], 0)
        ]
        var misses = 0
        for (task,labels,expected) in cases {
            let start = ContinuousClock.now
            let id = await TaskMatcher.control(task,labels)
            print(task,id,expected,start.duration(to:.now))
            if id != expected { misses += 1 }
        }
        if misses > 0 { exit(1) }
    }
}
