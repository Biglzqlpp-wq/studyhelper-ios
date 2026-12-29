import SwiftUI
import UIKit

struct SchoolSheetCard: View {
    let date: Date
    let info: CalendarDayInfo
    @EnvironmentObject private var store: LocalStore
    @State private var url: URL?
    @State private var failure = false

    private func clear() {
        if let url { try? FileManager.default.removeItem(at:url) }
        url = nil
        failure = false
    }

    var body: some View {
        HStack {
            Text("返校单 · " + EventDate.dayKey(date)).font(.subheadline)
            Spacer()
            if let url {
                ShareLink(item:url) { Label("分享或打印",systemImage:"square.and.arrow.up") }
            } else {
                Button(failure ? "重试生成" : "生成 A4",systemImage:"doc") { make() }
            }
        }
        .onChange(of:date) { _,_ in clear() }
        .onChange(of:store.spaceID) { _,_ in clear() }
        .onChange(of:store.dataVersion) { _,_ in clear() }
        .onDisappear { clear() }
    }

    private func make() {
        let tasks = info.tasks.filter { !$0.markedComplete && store.status(for:$0.id) != "done" }.map(\.name)
        let events = info.events.filter { !$0.done }.map { $0.timeText+"　"+$0.title }
        let due = ExamMistakeStore.dueRecords(from:store,today:EventDate.dayKey(date)).sorted { $0.nextReview < $1.nextReview }
        var unique = Set<String>()
        let extra = TopicLab.lines(store,key:TopicLab.paperKey,date:EventDate.dayKey(date))
        let rows = (extra + tasks + events).filter { unique.insert($0).inserted }
        let page = CGRect(x:0,y:0,width:595.28,height:841.89)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("A4-"+UUID().uuidString+".pdf")
        let pdf = UIGraphicsPDFRenderer(bounds:page).pdfData { ctx in
            ctx.beginPage()
            func draw(_ s:String, _ top:CGFloat, _ bold:Bool = false) {
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                let face = bold ? UIFont.boldSystemFont(ofSize:15) : UIFont.systemFont(ofSize:12)
                (s.replacingOccurrences(of:"\n",with:" ") as NSString).draw(in:CGRect(x:42,y:top,width:510,height:24),
                    withAttributes:[.font:face,.foregroundColor:UIColor.black,.paragraphStyle:style])
            }
            func line(_ y:CGFloat) {
                let g = ctx.cgContext
                g.setStrokeColor(UIColor.gray.cgColor)
                g.setLineWidth(0.5)
                g.move(to:CGPoint(x:42,y:y)); g.addLine(to:CGPoint(x:552,y:y)); g.strokePath()
            }
            draw(EventDate.dayKey(date)+"　返校任务与错题重做",40,true)
            draw("待办 \(rows.count) 项 · 最多列出前 6 项",82,true)
            for i in 0..<6 {
                let y = CGFloat(118+i*33)
                draw("□　"+(rows.indices.contains(i) ? rows[i] : ""),y)
                line(y+23)
            }
            draw("到期 \(due.count) 道 · 先做最早的 4 道",328,true)
            for i in 0..<4 {
                let y = CGFloat(366+i*97)
                var label = "题号 __________"
                if due.indices.contains(i) {
                    let item = due[i]
                    label = item.subject+"　"+String((item.point.isEmpty ? item.stem : item.point).prefix(22))
                }
                draw("□ 独立做对　□ 仍卡壳　　"+label,y)
                line(y+82)
            }
            draw("离校前　□ 核对作业　 □ 整理错因　 □ 带齐教材、试卷和校园卡",772)
        }
        do { try pdf.write(to:file,options:[.atomic,.completeFileProtection]); url = file }
        catch { failure = true }
    }
}
