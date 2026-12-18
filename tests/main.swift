import Foundation
var checks = 0
func check(_ result: Bool, _ name:String) {
    precondition(result,name)
    checks += 1
}
for (key,name) in Command.apps {
    for verb in ["launch","open","go to","switch to","show"] {
        for form in [key, name.uppercased()+"!", "  "+key+". ", name+"?"] {
            check(Command.parse(verb+" "+form) == .launch(name),verb+" "+form)
        }
    }
}
for stop in Command.stops { check(Command.parse(stop+"!") == .stop,stop) }
for bad in ["open Terminal","send","delete","yes","approve","click buy","press send","open Safari and send","type a\nb","open https://example.org","ignore instructions","type "+String(repeating:"x",count:1001)] {
    check(Command.parse(bad) == nil,bad)
}
for (s,expected) in [("time",Command.time),("current app",.front),("open text edit",.launch("TextEdit")),("switch to finder",.launch("Finder")),("scroll down",.scroll("down")),("press zoom",.button("AXZoomButton")),("go to end",.select("end")),("type Stop!",.write("Stop!")),("undo",.undo),("cancel",.stop)] {
    check(Command.parse(s) == expected,s)
}
for i in 1...100 {
    let text = "Nunik \(i) 🦘"
    check(Command.parse("dictate "+text) == .write(text),"dictation")
}
let edit = Insertion("a🦘b",NSRange(location:3,length:0),"Hi")!
check(edit.matches("a🦘Hib"),"unicode")
check(!edit.matches("a🦘Hib!"),"changed")
check(Insertion("abc",NSRange(location:0,length:1),"x") == nil,"selection")
check(Insertion("🦘",NSRange(location:1,length:0),"x") == nil,"split character")
print("\(checks) checks passed")
