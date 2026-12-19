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
