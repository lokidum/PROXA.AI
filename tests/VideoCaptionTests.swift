func checkVideoCaption() {
    check(VideoCaption.spoken("Add text Available now starting at one second ending at two seconds",duration:3)?.end == 2,"explicit time labels")
    check(VideoCaption.spoken("Caption My song from 1 until 2 seconds",duration:3)?.start == 1,"alternate interval")
    check(VideoCaption.spoken("Add texts available now from one to 2 seconds",duration:3) == VideoCaption(text:"available now",start:1,end:2),"speech plural and mixed numeral forms")
    let desired = VideoCaption(text:"Available now",start:0.5,end:1.5)
    for text in ["Add text Available now from 0.5 to 1.5 seconds", "Proxa, caption Available now from zero point five to one point five seconds.", "Add caption Available now from 0.5 seconds to 1.5 seconds"] {
        check(VideoCaption.spoken(text,duration:3) == desired,"video caption timing")
    }
    check(VideoCaption.spoken("caption From me to you from one to three",duration:3)?.text == "From me to you","preserve caption case")
    check(VideoCaption.seconds("twenty-five") == 25,"spoken seconds")
    check(VideoCaption.checked("Hi",start:"0.2",end:"0.3",duration:1) != nil,"100 ms decimal cue")
    check(VideoCaption.seconds("twenty-one point five") == 21.5,"spoken compound decimals")
    check(VideoCaption.seconds("1-") == nil && VideoCaption.seconds("2 point -5") == nil,"malformed time")
    for bad in ["caption hi from -1 to 1","add text hi from two to one","caption hi from 0 to 4", "caption hi from 1 to 1", "open chrome", "send email","stop","caption hi from zero to nan","caption hi from 0 to 1 and save","caption from 0 to 1"] {
        check(VideoCaption.spoken(bad,duration:3) == nil,"reject invalid video input")
    }
    check(VideoCaption.checked(String(repeating:"a",count:81),start:"1",end:"2",duration:3) == nil,"caption bound")
    check(VideoCaption.checked("Hi",start:"0",end:"1",duration:.infinity) == nil,"indefinite media")
    check(VideoCaption.opensStudio("Caption a video.") && !VideoCaption.opensStudio("Teach me to caption a video"),"exact studio entry")
}

func checkVideoEdit() {
    for value in [91.0/30,152.0/24,59.94] {
        check(VideoCaption.seconds(String(value)) == value,"fractional video duration round trip")
    }
    let first = VideoCaption(text:"One",start:1,end:1.5)
    let second = VideoCaption(text:"Two",start:1.5,end:2)
    func valid(_ cues:[VideoCaption],_ start:Double = 1,_ end:Double = 2,_ gain:Double = 0.2) -> Bool {
        VideoEdit(start:start,end:end,captions:cues,music:nil,gain:gain).isValid(duration:3)
    }
    check(valid([first,second]) && valid([]),"adjacent captions and trim only")
    check(!valid([first,first]) && !valid([second,first]),"reject overlapping or unordered cues")
    check(!valid([first],1.01) && !valid([second],1,1.99),"trim cannot lose a caption")
    check(!valid([],-1) && !valid([],1,3.1) && !valid([],1,1.01),"trim limits")
    check(!valid([],.nan) && !valid([],1,.infinity) && !valid([],1,2,.nan) && !valid([],1,2,1.01),"finite timeline and gain")
    let many = (0..<13).map { VideoCaption(text:"Label",start:Double($0)/10,end:Double($0+1)/10) }
    check(!valid(many,0) && valid(Array(many.prefix(12)),0),"bounded timeline")
    check(VideoInstruction.parse("Trim from one to two seconds",duration:3) == .trim(1,2),"spoken trim")
    check(VideoInstruction.parse("Proxa music volume twenty five percent",duration:3) == .volume(25),"spoken music gain")
    check(VideoInstruction.parse("music volume 100%",duration:3) == .volume(100),"full gain")
    check(VideoInstruction.parse("replace caption One from 1 to 1.5",duration:3) == .caption(first,replace:true),"explicit replacement")
    for raw in ["trim from 2 to 1","trim from 0 to 5","music volume 101","save copy","open mail","add music from Downloads","trim from 1 to 2 and share"] {
        check(VideoInstruction.parse(raw,duration:3) == nil,"isolated video grammar")
    }
}
