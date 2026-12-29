import SwiftUI

// MARK: - #11 古诗文高危易错字专项狙击 + 手写框现写核对 + 10 分钟 A4 默写纸（100% 端侧离线）

struct PoetryTrapItem: Identifiable, Equatable {
    let id: String
    let title: String
    let sentenceWithBlank: String
    let answerChar: String
    let trapWrongChar: String
    let memoryTip: String
}

struct PoetryTrapDrillPage: View {
    static let bank: [PoetryTrapItem] = [
        .init(id: "p1", title: "《赤壁赋》", sentenceWithBlank: "客有吹洞【＿】者，倚歌而和之", answerChar: "箫", trapWrongChar: "萧", memoryTip: "竹字头「箫」是乐器，草字头「萧」是萧条/姓氏"),
        .init(id: "p2", title: "《赤壁赋》", sentenceWithBlank: "寄蜉蝣于天地，渺【＿】海之一粟", answerChar: "沧", trapWrongChar: "苍", memoryTip: "三点水「沧」海（大海），草字头「苍」天/白发苍苍"),
        .init(id: "p3", title: "《劝学》", sentenceWithBlank: "故不积【＿】步，无以至千里", answerChar: "跬", trapWrongChar: "硅/桂", memoryTip: "足字旁「跬」步（半步），与脚步有关"),
        .init(id: "p4", title: "《劝学》", sentenceWithBlank: "假舟【＿】者，非能水也，而绝江河", answerChar: "楫", trapWrongChar: "揖/辑", memoryTip: "木字旁「楫」是船桨；提手旁「揖」是作揖"),
        .init(id: "p5", title: "《阿房宫赋》", sentenceWithBlank: "廊腰缦回，檐牙高【＿】", answerChar: "啄", trapWrongChar: "琢", memoryTip: "口字旁「啄」如鸟嘴向上啄，不是王字旁雕琢"),
        .init(id: "p6", title: "《阿房宫赋》", sentenceWithBlank: "鼎铛玉石，金块珠【＿】", answerChar: "砾", trapWrongChar: "烁", memoryTip: "石字旁「砾」是小石子，不是火字旁闪烁"),
        .init(id: "p7", title: "《琵琶行》", sentenceWithBlank: "曲终收拨当心画，四弦一声如裂【＿】", answerChar: "帛", trapWrongChar: "锦/绵", memoryTip: "「裂帛」指撕裂丝绸，下为巾字底"),
        .init(id: "p8", title: "《琵琶行》", sentenceWithBlank: "座中泣下谁最多？江州司马青衫【＿】", answerChar: "湿", trapWrongChar: "温", memoryTip: "泪水打「湿」青衫，考场极易手滑写成温"),
        .init(id: "p9", title: "《离骚》", sentenceWithBlank: "唯草木之零落兮，恐美人之迟【＿】", answerChar: "暮", trapWrongChar: "幕/慕", memoryTip: "日字底「暮」指日落/晚年，不是巾字底幕布"),
        .init(id: "p10", title: "《师说》", sentenceWithBlank: "吾师道也，夫庸知其年之先后生于吾乎？（无【＿】长少）", answerChar: "贵", trapWrongChar: "遗", memoryTip: "是「无贵无贱，无长无少」"),
        .init(id: "p11", title: "《登高》", sentenceWithBlank: "艰难苦恨繁霜【＿】，潦倒新停浊酒杯", answerChar: "鬓", trapWrongChar: "滨/宾", memoryTip: "髟字头「鬓」指鬓角白发，切勿漏写内部笔画"),
        .init(id: "p12", title: "《锦瑟》", sentenceWithBlank: "此情可待成追忆，只是当时已【＿】然", answerChar: "惘", trapWrongChar: "罔/茫", memoryTip: "竖心旁「惘」然指惆怅迷惘"),
        .init(id: "p13", title: "《永遇乐》", sentenceWithBlank: "舞榭歌台，风流总被雨打风吹去（斜阳草树，寻常巷【＿】）", answerChar: "陌", trapWrongChar: "佰", memoryTip: "左耳旁「陌」指道路街巷"),
        .init(id: "p14", title: "《念奴娇》", sentenceWithBlank: "羽扇纶巾，谈笑间，【＿】橹灰飞烟灭", answerChar: "樯", trapWrongChar: "墙/强", memoryTip: "木字旁「樯」橹指战船桅杆和船桨"),
        .init(id: "p15", title: "《逍遥游》", sentenceWithBlank: "且夫水之积也不厚，则其负大舟也无力。覆杯水于坳堂之上，则芥为之舟（置杯焉则【＿】）", answerChar: "胶", trapWrongChar: "校", memoryTip: "「胶」通粘住、搁浅"),
        .init(id: "p16", title: "《蜀道难》", sentenceWithBlank: "飞湍瀑流争喧【＿】，砯崖转石万壑雷", answerChar: "豗", trapWrongChar: "灰/喧", memoryTip: "「豗」（huī）冲击轰鸣，注意右边是豕字"),
        .init(id: "p17", title: "《登泰山记》", sentenceWithBlank: "苍山负雪，明烛天南。望晚日照城郭，汶水、徂徕如画，而半山居雾若【＿】然", answerChar: "带", trapWrongChar: "戴", memoryTip: "像衣带一样「若带然」"),
        .init(id: "p18", title: "《兰亭集序》", sentenceWithBlank: "虽无丝竹管弦之盛，一【＿】一咏，亦足以畅叙幽情", answerChar: "觞", trapWrongChar: "殇", memoryTip: "角字旁「觞」是酒杯，歹字旁「殇」是死亡！")
    ]

    @State private var index: Int = 0
    @State private var strokes: [[CGPoint]] = []
    @State private var activeStroke: [CGPoint] = []
    @State private var revealed: Bool = false
    @State private var masteredIDs: Set<String> = []
    @State private var wrongIDs: Set<String> = []
    @State private var exportedPDFURL: URL?

    private var current: PoetryTrapItem {
        Self.bank[index % Self.bank.count]
    }

    var body: some View {
        LSPage(no: "POEM", en: "TRAP CHAR", title: "古诗高危易错字狙击",
               subtitle: "专考每篇最容易写错偏旁丢 2 分的字，先在手写框真写一遍再掀开核对。",
               sideTop: "\(index + 1)/\(Self.bank.count)", sideBottom: "已稳 \(masteredIDs.count)", back: true) {

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    HStack {
                        Text(current.title)
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        Text("易误写：\(current.trapWrongChar)")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.danger)
                            .opacity(revealed ? 1 : 0)
                    }

                    Text(current.sentenceWithBlank)
                        .font(DS.Typography.headline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                        .lineSpacing(6)

                    // 手写练字田字格
                    ZStack {
                        Rectangle().fill(DS.Palette.canvas)
                        // 田字辅助虚线
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: 80))
                            p.addLine(to: CGPoint(x: 600, y: 80))
                        }
                        .stroke(DS.Palette.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                        Canvas { ctx, _ in
                            for st in strokes + (activeStroke.isEmpty ? [] : [activeStroke]) where st.count > 1 {
                                var p = Path()
                                p.move(to: st[0])
                                for pt in st.dropFirst() { p.addLine(to: pt) }
                                ctx.stroke(p, with: .color(DS.Palette.text1), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { activeStroke.append($0.location) }
                                .onEnded { _ in
                                    if activeStroke.count > 1 { strokes.append(activeStroke) }
                                    activeStroke = []
                                }
                        )

                        if strokes.isEmpty && activeStroke.isEmpty {
                            Text("用手指在这里先写一遍这个字")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text4)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(height: 160)
                    .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))

                    HStack(spacing: DS.Spacing.sm) {
                        Button("重写") {
                            strokes.removeAll()
                            activeStroke.removeAll()
                        }
                        .frame(minHeight: 42)
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        Button(revealed ? "已核对答案" : "核对标准字形") {
                            DSHaptics.tap()
                            revealed = true
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    }

                    if revealed {
                        HStack(spacing: DS.Spacing.md) {
                            Text(current.answerChar)
                                .font(.system(size: 46, weight: .bold))
                                .foregroundStyle(DS.Palette.success)
                                .frame(width: 72, height: 72)
                                .background(DS.Palette.success.opacity(0.12))
                                .overlay(Rectangle().stroke(DS.Palette.success.opacity(0.55), lineWidth: 1))

                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                Text("易混陷阱：常错写成「\(current.trapWrongChar)」")
                                    .font(DS.Typography.caption.weight(.bold))
                                    .foregroundStyle(DS.Palette.warning)
                                Text(current.memoryTip)
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text2)
                            }
                        }
                        .padding(DS.Spacing.control)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.card3)

                        HStack(spacing: DS.Spacing.sm) {
                            Button("写错了，待会儿重考") {
                                DSHaptics.tap()
                                wrongIDs.insert(current.id)
                                nextQuestion()
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Button("完全写对 · 下一字") {
                                DSHaptics.success()
                                masteredIDs.insert(current.id)
                                wrongIDs.remove(current.id)
                                nextQuestion()
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    }
                }
            }

            if let exportedPDFURL {
                ShareLink(item: exportedPDFURL) {
                    Label("分享 / 打印 10 分钟古诗易错字默写纸 PDF", systemImage: "paperplane.circle.fill")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.success)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(DS.Palette.success.opacity(0.14))
                        .overlay(Rectangle().stroke(DS.Palette.success.opacity(0.5), lineWidth: 1))
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StickyBottomActionBar(
                primaryTitle: "导出 10 分钟易错字 A4 默写纸",
                primaryIcon: "printer.fill",
                primaryAction: { exportWorksheet() },
                secondaryTitle: "随机抽一字",
                secondaryAction: {
                    index = Int.random(in: 0..<Self.bank.count)
                    strokes.removeAll()
                    revealed = false
                }
            )
        }
    }

    private func nextQuestion() {
        index = (index + 1) % Self.bank.count
        strokes.removeAll()
        activeStroke.removeAll()
        revealed = false
    }

    private func exportWorksheet() {
        var rows = ""
        var ans = ""
        for (i, item) in Self.bank.enumerated() {
            rows += "<div style='margin-bottom:10px;font-size:14px;'>\(i + 1). \(item.title) \(item.sentenceWithBlank)</div>"
            ans += "(\(i + 1)) <b>\(item.answerChar)</b>（防写 \(item.trapWrongChar)） ｜ "
        }
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, "PingFang SC", sans-serif; color:#111; padding:14px; line-height:1.9; }
        h1 { font-size:18px; border-bottom:2px solid #111; padding-bottom:6px; margin-bottom:12px; }
        .ans { margin-top:20px; border-top:1.5px dashed #555; padding-top:10px; font-size:12px; color:#333; }
        </style></head><body>
        <h1>考前 10 分钟古诗文高危易错字专项默写纸</h1>
        \(rows)
        <div class="ans"><b>核对答案与防错提醒：</b><br/>\(ans)</div>
        </body></html>
        """
        let doc = StudyPrintDocument(kind: .recitation, title: "古诗易错字默写纸", subtitle: "18 高频字", html: html, itemCount: Self.bank.count, estimatedPages: 1)
        if let data = StudyPrintService.pdfData(from: doc),
           let url = StudyPrintService.writeTemporary(data, title: "古诗易错字默写纸") {
            exportedPDFURL = url
            GlobalToastCenter.shared.show("A4 古诗易错字默写纸已生成")
        }
    }
}
