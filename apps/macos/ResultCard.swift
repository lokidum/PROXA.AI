import SwiftUI

@MainActor struct ResultCard: View {
    let list:DriveResults
    let recording:Bool
    let requiresWake:Bool
    var hint:String? = nil
    let choose:(Int,UUID) -> Void

    var body:some View {
        let rows = list.page.rows.map { ResultContent.Row(title:$0.title,host:$0.url.host ?? "") }
        ResultContent(rows:rows,recording:recording,requiresWake:requiresWake,hint:hint,templates:list.page.isCanva) { index in
            choose(index,list.id)
        }
        .glass(24,adaptive:true)
    }
}
