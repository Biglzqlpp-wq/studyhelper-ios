import SwiftUI
import UIKit

struct EssayDeskTools: View {
    let kind: EssayKind
    let append: (String) -> Void
    @EnvironmentObject private var store: LocalStore
    @StateObject private var memo = MemoStore.shared
    @State private var open = false
    @State private var file: URL?
    @State private var error = ""
    private var kit: EssayKit { EssayKit.kit(kind) }

    var body: some View {
        DSCard(padding:DS.Spacing.md) {
            VStack(alignment:.leading,spacing:DS.Spacing.md) {
                HStack {
                    Button("提纲与词库",systemImage:open ? "chevron.up" : "chevron.down") {
                        open.toggle()
                        if open { memo.activate(store) }
                    }
                    Spacer()
                    if let file {
                        ShareLink(item:file) { Label("导出 A4",systemImage:"square.and.arrow.up") }
                    } else {
                        Button("生成 A4",systemImage:"doc") {
                            do { file = try EssayBlankPaper.make(chinese:kind == .chinese) }
                            catch { self.error = "无法生成用纸，请检查可用空间。" }
                        }
                    }
                }.font(.subheadline.weight(.medium))
                if !error.isEmpty { Text(error).font(.footnote) }
                if open {
                    Text(kit.outline).font(.subheadline)
                    Button("在文末添加提纲") { append(kit.outline) }
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack {
                            ForEach(kit.words,id:\.self) { word in
                                Button(word) { append(word) }.buttonStyle(.bordered)
                            }
                        }
                    }
                    let materials = memo.book.list.filter { !$0.archived && $0.folder == "作文素材" }
                    if !materials.isEmpty {
                        Menu("从备忘录追加素材",systemImage:"note.text") {
                            ForEach(materials) { n in Button(n.title) { append(n.text) } }
                        }
                    }
                }
            }
        }
        .onChange(of:kind) { _,_ in file = nil; error = "" }
        .onChange(of:store.spaceID) { _,_ in open = false; memo.activate(store) }
    }
}

private enum EssayBlankPaper {
    static func make(chinese: Bool) throws -> URL {
        let title = chinese ? "语文议论文 · 800 格" : "英语写作 · 四线三格"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(chinese ? "TodayOS-Chinese-A4.pdf" : "TodayOS-English-A4.pdf")
        let bounds = CGRect(x:0,y:0,width:595.28,height:841.89)
        try UIGraphicsPDFRenderer(bounds:bounds).writePDF(to:url) { context in
            context.beginPage()
            (title as NSString).draw(at:CGPoint(x:42,y:40),withAttributes:[
                .font:UIFont.boldSystemFont(ofSize:16), .foregroundColor:UIColor.black])
            let cg = context.cgContext
            cg.setLineWidth(0.5)
            cg.setStrokeColor(UIColor(white:0.28,alpha:1).cgColor)
            if chinese {
                for j in 0..<32 {
                    let top = 84 + CGFloat(j) * 22
                    cg.stroke(CGRect(x:42,y:top,width:510,height:19.5))
                    for i in 1..<25 {
                        let x = 42 + CGFloat(i) * 20.4
                        cg.move(to:CGPoint(x:x,y:top)); cg.addLine(to:CGPoint(x:x,y:top+19.5))
                    }
                    cg.strokePath()
                }
            } else {
                for j in 0..<15 {
                    for i in 0..<4 {
                        let y = CGFloat(84+j*47+i*10)
                        cg.setLineDash(phase:0,lengths:i == 1 || i == 2 ? [3,2] : [])
                        cg.move(to:CGPoint(x:42,y:y)); cg.addLine(to:CGPoint(x:552,y:y)); cg.strokePath()
                    }
                }
            }
        }
        return url
    }
}

struct EssayCoaching: View {
    let entry: EssayEntry
    private var kit: EssayKit { EssayKit.kit(entry.category) }
    var body: some View {
        DSCard(padding:DS.Layout.gutter) {
            VStack(alignment:.leading,spacing:DS.Spacing.md) {
                LSCardHeader(kicker:"逐段复核",tag:"段落")
                ForEach(kit.paragraphs(entry)) { row in
                    Text("\(row.id+1) · "+row.lead).font(.subheadline.bold())
                    Text(row.cue).font(.subheadline)
                    if !row.before.isEmpty && !row.after.isEmpty {
                        Text(row.before).foregroundStyle(DS.Palette.danger).strikethrough()
                        Text(row.after).foregroundStyle(DS.Palette.success)
                    }
                }
                Divider()
                Text("升格示例").font(.headline)
                ForEach(kit.samples,id:\.self) { Text($0).font(.subheadline) }
                Text("教材素材与写法").font(.headline)
                ForEach(kit.material,id:\.self) { Text($0).font(.subheadline) }
            }.textSelection(.enabled)
        }
    }
}

struct EssayRevisionChanges: View {
    let entry: EssayEntry
    let revisions: [EssayRevision]
    @State private var selected = -1
    var body: some View {
        DSCard(padding:DS.Spacing.md) {
            VStack(alignment:.leading,spacing:DS.Spacing.sm) {
                let index = revisions.indices.contains(selected) ? selected : revisions.count-1
                if revisions.indices.contains(index) {
                    let result = EssayKit.comparison(entry,revisions[index].text)
                    Picker("对比一稿",selection:Binding(get:{index},set:{selected = $0})) {
                        ForEach(revisions.indices,id:\.self) { i in Text("改稿 \(i+1)").tag(i) }
                    }
                    Text("同一规则待核项　\(result.before) → \(result.after)").font(.headline)
                    ForEach(result.edits.indices,id:\.self) { i in
                        let removed = result.edits[i].hasPrefix("−")
                        Text(result.edits[i]).font(.subheadline).strikethrough(removed)
                            .foregroundStyle(removed ? DS.Palette.danger : DS.Palette.success)
                    }
                    if result.edits.isEmpty { Text("段落没有变化。") }
                }
            }
        }
    }
}
