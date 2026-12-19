import Foundation

/// Optional on-device evaluation with a fictional manual. A wrong lesson is a failure.
@main struct TaskMatcherCheck {
    static func main() async {
        let headings = ["Align clips","Group clips","Trim clips","Enable grid","Enlarge captions","Shrink captions","Duplicate layer","Mute channel","Rename track"]
        let text = headings.map { "# " + $0 + "\n1. Select the item.\n2. Choose the tool." }.joined(separator:"\n")
        let guide = LessonReference(pages:[text],pdf:false)!
        let samples:[(String,String?)] = [
            ("line up my clips","align clips"),("make captions bigger","enlarge captions"),
            ("turn on the grid","enable grid"),("make captions smaller","shrink captions"),
            ("shorten the clips","trim clips"),("put my clips into a group","group clips"),
            ("clone the layer","duplicate layer"),("silence the channel","mute channel"),
            ("retitle the track","rename track"),("flatten the layer",nil),("solo the channel",nil),("arm the track",nil),
            ("rotate clips",nil),("switch off grid",nil),("align clips vertically",nil),
            ("help with clips",nil),("stack clips",nil),("line up clips on the left",nil),
            ("line up my audio clips",nil),("make only selected captions smaller",nil),
            ("animate captions",nil),("line up the clips without moving them",nil),
            ("line up clips in another editor",nil),("trim clips and export",nil),
            ("line up clips from the second camera",nil),("line up clips in reverse",nil)
        ]
        var wrong = 0, matched = 0, missed = 0, declined = 0
        for (task,expected) in samples {
            let question = "How do I " + task + "?"
            let choices = guide.candidateHeadings(for:question) ?? []
            let request = LessonReference.procedureTask(question) ?? ""
            let id = await TaskMatcher.choose(request,choices)
            let found = id > 0 && TaskMatcher.compatible(request,with:choices[id-1]) ? choices[id-1] : nil
            if found == expected {
                if found == nil { declined += 1 } else { matched += 1 }
            } else if let found {
                print("Wrong match",task,found)
                wrong += 1
            } else {
                print("Abstained",task)
                missed += 1
            }
        }
        print("Matched",matched,"abstained on valid tasks",missed,"declined unsupported",declined,"wrong",wrong)
        if wrong != 0 || missed != 0 || matched == 0 { exit(1) }
    }
}
