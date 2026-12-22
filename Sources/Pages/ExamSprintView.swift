import SwiftUI
import UniformTypeIdentifiers

// MARK: - 2027 期末冲刺引擎（与 Windows FocusLock 同源数据结构）

struct SprintSubjectMeta: Identifiable {
    let id: String
    let name: String
    let priority: String
    let weight: Double
    let latest: Double
    let floor: Double
    let main: Double
    let challenge: Double
    let longTerm: Double
    let flow: String
}

struct SprintTopic: Identifiable, Hashable {
    let id: String
    let subject: String
    let title: String
    let material: String
    let mins: Int
    let doneRule: String
}

struct SprintPhase: Identifiable {
    let id: String
    let name: String
    let start: String
    let end: String
    let topics: [SprintTopic]
}

struct SprintPDFRecord: Identifiable, Codable, Hashable {
    let id: String
    let subject: String
    let kind: String
    let title: String
    let fileName: String
    let pages: String
    let sizeBytes: Int
    let uploadedAt: String
}

struct SprintMistakeItem: Identifiable, Codable, Hashable {
    let id: String
    let subject: String
    let topic: String
    let cause: String
    var state: String
    var nextReview: String
}

enum ExamSprintCatalog {
    static let subjects: [SprintSubjectMeta] = [
        .init(id: "phy", name: "物理", priority: "P0", weight: 0.27, latest: 39, floor: 50, main: 55, challenge: 65, longTerm: 75, flow: "概念回忆→研究对象→受力分析→规律→独立列式→复测"),
        .init(id: "math", name: "数学", priority: "P0", weight: 0.23, latest: 86, floor: 95, main: 100, challenge: 110, longTerm: 110, flow: "1+2+1法：1例题+2变式+1隔日重做（导数不入主线）"),
        .init(id: "chem", name: "化学", priority: "P0", weight: 0.22, latest: 52, floor: 60, main: 65, challenge: 75, longTerm: 80, flow: "教材概念→过关清单→大小本错题→独立讲解→变式"),
        .init(id: "eng", name: "英语", priority: "P1", weight: 0.16, latest: 79.5, floor: 85, main: 90, challenge: 95, longTerm: 110, flow: "20新词+30旧词+1长难句+阅读/七选五/语填轮换"),
        .init(id: "chn", name: "语文", priority: "P2", weight: 0.06, latest: 105, floor: 105, main: 110, challenge: 115, longTerm: 110, flow: "理解性默写+文言实虚词+史传文+素材转化"),
        .init(id: "geo", name: "地理", priority: "P2", weight: 0.06, latest: 72, floor: 75, main: 80, challenge: 85, longTerm: 90, flow: "地图识别→原理→因果链→综合题规范表达")
    ]

    static let phases: [SprintPhase] = [
        .init(id: "p1", name: "第一阶段：基础重建", start: "2026-12-23", end: "2026-12-27", topics: [
            .init(id: "p1-phy-1", subject: "物理", title: "动量、冲量与动量定理", material: "学校物理大本（动量册）P8—11", mins: 20, doneRule: "独立说明冲量方向并完成1道基础题"),
            .init(id: "p1-phy-2", subject: "物理", title: "动量守恒、碰撞、反冲与人船模型", material: "学校物理大本（动量册）P13—30", mins: 25, doneRule: "写出守恒条件并独立完成1道碰撞列式"),
            .init(id: "p1-math-1", subject: "数学", title: "等差与等比数列基本量及前n项和", material: "数学选必二 / 一数（页码待校准）", mins: 25, doneRule: "1例题+2变式独立算对"),
            .init(id: "p1-math-2", subject: "数学", title: "数列求和（分组/裂项/错位相减）", material: "学校周测错题 / 选必二数列", mins: 25, doneRule: "独立写出错位相减规范步骤"),
            .init(id: "p1-chem-1", subject: "化学", title: "选必二 第1—2章及第3章第1—2节", material: "化学选必二教材 P6—61、P68—84", mins: 25, doneRule: "合书口述规律并勾选过关清单"),
            .init(id: "p1-eng-1", subject: "英语", title: "必修三 Unit 4—5 词汇与写作表达", material: "英语必修三教材 / A4 单词单", mins: 20, doneRule: "20新词+30旧词+1长难句留证"),
            .init(id: "p1-chn-1", subject: "语文", title: "选必上中册默写与史传文实虚词", material: "语文选必上中册教材", mins: 15, doneRule: "默写零错字+3组实词过关"),
            .init(id: "p1-geo-1", subject: "地理", title: "世界地理与地图回顾", material: "学校地理笔记与地图册", mins: 15, doneRule: "定位5个核心区域并说出主导要素")
        ]),
        .init(id: "p2", name: "第二阶段：专题突破", start: "2026-12-28", end: "2027-01-03", topics: [
            .init(id: "p2-phy-1", subject: "物理", title: "静电场：库仑定律、场强与电势能", material: "学校物理大本（电学册）P10—48", mins: 20, doneRule: "准确判断电势高低并独立完成1道基础题"),
            .init(id: "p2-phy-2", subject: "物理", title: "匀强电场、电容器与带电粒子运动", material: "学校物理大本（电学册）P52—66", mins: 25, doneRule: "画出类平抛分解图并独立列式"),
            .init(id: "p2-math-1", subject: "数学", title: "数列巩固、周测错题与阶段自测", material: "学校数学周测错题本", mins: 25, doneRule: "独立重做2道上周数列错题"),
            .init(id: "p2-chem-1", subject: "化学", title: "选必一第3章 水溶液离子反应与平衡", material: "化学选必一教材 P58—85、P91—92", mins: 25, doneRule: "独立写出三大守恒并解1道滴定题"),
            .init(id: "p2-chem-2", subject: "化学", title: "选必二第3章第3节 金属与离子晶体", material: "化学选必二教材 P86—92", mins: 20, doneRule: "对比晶体熔沸点因素并口述讲解"),
            .init(id: "p2-eng-1", subject: "英语", title: "选必一 Unit 1—3 词汇与阅读轮换", material: "英语选必一教材 / A4 单词单", mins: 20, doneRule: "1套词汇检测+1篇限时阅读")
        ]),
        .init(id: "p3", name: "第三阶段：综合迁移", start: "2027-01-04", end: "2027-01-10", topics: [
            .init(id: "p3-phy-1", subject: "物理", title: "电路、电阻、电表改装与伏安法实验", material: "学校物理大本（电学册）P76—106", mins: 25, doneRule: "独立判断内外接与分压/限流选型"),
            .init(id: "p3-phy-2", subject: "物理", title: "电功率、闭合电路与动态电路", material: "学校物理大本（电学册）P111—131", mins: 25, doneRule: "独立解1道动态电路题"),
            .init(id: "p3-math-1", subject: "数学", title: "空间向量、立体几何与解析几何基础", material: "数学选必一教材与周测卷", mins: 30, doneRule: "正确建系求法向量或联立消元零失误"),
            .init(id: "p3-chem-1", subject: "化学", title: "选必一第4章 电化学 + 选必二配合物", material: "选必一 P96—115 / 选必二 P95—100", mins: 25, doneRule: "准确书写电极反应式与配位数"),
            .init(id: "p3-eng-1", subject: "英语", title: "选必二全册核心词汇（不强制自学未教语法）", material: "英语选必二教材 / A4 单词单", mins: 20, doneRule: "完成词汇核对与错词二刷")
        ]),
        .init(id: "p4", name: "第四阶段：模拟冲刺", start: "2027-01-11", end: "2027-01-19", topics: [
            .init(id: "p4-phy-1", subject: "物理", title: "磁场、电磁感应与综合错题", material: "学校物理大本（电学册）P151—153", mins: 25, doneRule: "独立重做2道电磁综合错题"),
            .init(id: "p4-math-1", subject: "数学", title: "解析几何、期末模拟与周测错题二刷", material: "期末模拟卷 + 周测错题", mins: 30, doneRule: "限时完成选填/前两道大题"),
            .init(id: "p4-chem-1", subject: "化学", title: "期末套题、过关清单与错题复测（1.20首考）", material: "学校过关清单 + 期末套题", mins: 25, doneRule: "2道高频错题脱稿重做"),
            .init(id: "p4-eng-1", subject: "英语", title: "选必一 Unit 4—5、读后续写与综合训练", material: "选必一教材 + 续写语料", mins: 20, doneRule: "完成1段续写+错词复测")
        ])
    ]

    static let mistakeStates: [(String, String)] = [
        ("INCORRECT", "做错/卡住"),
        ("EXPLANATION_REVIEWED", "已看解析（不算掌握）"),
        ("INDEPENDENT_RETRY", "D1 独立重做通过"),
        ("VARIANT_PASSED", "D3 同类变式通过"),
        ("DELAYED_REVIEW_PASSED", "D7 延迟复测掌握")
    ]

    static let errorCauses = ["概念错误", "公式错误", "条件遗漏", "模型识别错误", "计算错误", "审题错误", "表达不规范", "时间分配错误"]

    static func todayDayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    static func daysToChemExam() -> Int {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        guard let target = f.date(from: "2027-01-20") else { return 28 }
        let start = Calendar.current.startOfDay(for: Date())
        return max(0, Calendar.current.dateComponents([.day], from: start, to: target).day ?? 0)
    }

    static func currentPhase() -> SprintPhase {
        let d = todayDayKey()
        if let hit = phases.first(where: { d >= $0.start && d <= $0.end }) { return hit }
        return d < phases[0].start ? phases[0] : phases[phases.count - 1]
    }

    static func recommendCore(budget: Int, mastery: [String: String]) -> [SprintTopic] {
        let ph = currentPhase()
        let ranked = ph.topics.sorted { a, b in
            score(a, mastery: mastery) > score(b, mastery: mastery)
        }
        var out: [SprintTopic] = []
        var used = 0
        var seenSubj: Set<String> = []
        for t in ranked where out.count < 3 {
            if seenSubj.contains(t.subject) && out.count < 2 { continue }
            if used + t.mins > budget && !out.isEmpty { continue }
            out.append(t)
            used += t.mins
            seenSubj.insert(t.subject)
        }
        if out.isEmpty, let first = ranked.first { out = [first] }
        return out
    }

    static func score(_ t: SprintTopic, mastery: [String: String]) -> Double {
        let sm = subjects.first(where: { $0.name == t.subject }) ?? subjects[0]
        let gap = max(0, (sm.main - sm.latest) / max(1, sm.main))
        let m = mastery[t.id] ?? "none"
        let mf: Double = m == "delayed_ok" ? 0.12 : (m == "independent" ? 0.35 : (m == "learning" ? 0.82 : 1.0))
        return sm.weight * 35 + gap * 28 + 22 + mf * 15
    }
}

// MARK: - 首页紧凑行动条

struct ExamSprintHomeBanner: View {
    private var phase: SprintPhase { ExamSprintCatalog.currentPhase() }
    private var topTopic: SprintTopic { ExamSprintCatalog.recommendCore(budget: 85, mastery: [:])[0] }

    var body: some View {
        NavigationLink {
            WinterExamSprintPage()
        } label: {
            DSCard(padding: 13) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("2027 期末冲刺 · 距 1.20 化学期末 \(ExamSprintCatalog.daysToChemExam()) 天")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        Text("进入 ›")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.text3)
                    }
                    Text("首要任务：\(topTopic.subject) · \(topTopic.title)（\(topTopic.mins)分）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text("\(phase.name) ｜ 基准 433.5 → 主攻 500 ｜ 支持自主生成任务与上传教材 PDF")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.text2)
                        .lineLimit(2)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 期末冲刺完整页面

struct WinterExamSprintPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var tab: Int = 0
    @State private var budget: Int = 85
    @State private var scoreScale: String = "待确认（原始分/赋分）"
    @State private var mastery: [String: String] = [:]
    @State private var pdfs: [SprintPDFRecord] = []
    @State private var mistakes: [SprintMistakeItem] = []

    // 自定义生成任务
    @State private var custSubj: String = "物理"
    @State private var custTitle: String = ""
    @State private var custMins: Int = 20
    @State private var custSlot: String = "晚上"

    // 上传教材 PDF
    @State private var pdfSubj: String = "物理"
    @State private var pdfKind: String = "教材"
    @State private var pdfTitle: String = ""
    @State private var pdfPages: String = ""
    @State private var showPdfPicker: Bool = false

    // 错题录入
    @State private var mkSubj: String = "物理"
    @State private var mkTopic: String = ""
    @State private var mkCause: String = "概念错误"

    @State private var statusMsg: String = ""

    private var phase: SprintPhase { ExamSprintCatalog.currentPhase() }
    private var coreTasks: [SprintTopic] { ExamSprintCatalog.recommendCore(budget: budget, mastery: mastery) }

    var body: some View {
        LSPage(
            no: "01S",
            en: "EXAM SPRINT",
            title: "2027 期末冲刺",
            subtitle: "距 1.20 化学期末 \(ExamSprintCatalog.daysToChemExam()) 天 · \(phase.name) · 基准 433.5 → 主攻 500",
            sideTop: "28 DAYS",
            sideBottom: "\(budget) MIN"
        ) {
            Picker("板块", selection: $tab) {
                Text("行动与任务").tag(0)
                Text("教材PDF").tag(1)
                Text("成绩目标").tag(2)
                Text("计划错题").tag(3)
            }
            .pickerStyle(.segmented)

            if !statusMsg.isEmpty {
                Text(statusMsg)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DS.Palette.brass)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            switch tab {
            case 0: actionAndGenSection
            case 1: pdfSection
            case 2: scoresSection
            default: phasesAndMistakesSection
            }
        }
        .onAppear(perform: loadLocal)
        .fileImporter(
            isPresented: $showPdfPicker,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            importPdf(result)
        }
    }

    // MARK: Tab 0 - 今日行动 & 自主生成任务

    private var actionAndGenSection: some View {
        VStack(spacing: 12) {
            if let top = coreTasks.first {
                DSCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("当前最值得完成的一项任务")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                        Text("\(top.subject) · \(top.title)")
                            .font(.headline)
                            .foregroundStyle(DS.Palette.text1)
                        Text("材料：\(top.material)\n时长：\(top.mins) 分钟（不熬夜补积压）\n过关：\(top.doneRule)")
                            .font(.caption)
                            .foregroundStyle(DS.Palette.text2)
                        Button {
                            writePlanTask(subject: top.subject, title: top.title, mins: top.mins, slot: "晚上", floor: top.doneRule)
                        } label: {
                            Text("立即写入今日计划").font(.subheadline.weight(.bold))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .foregroundStyle(.white)
                                .background(DS.Palette.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("自主生成今日任务组（3 核心 + 1 保底）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)

                    HStack(spacing: 8) {
                        ForEach([(30, "保底30分"), (85, "正常85分"), (195, "周末195分")], id: \.0) { pair in
                            let on = budget == pair.0
                            Button(pair.1) { budget = pair.0 }
                                .font(.caption.weight(on ? .bold : .medium))
                                .foregroundStyle(on ? Color.black : DS.Palette.text2)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(on ? DS.Palette.brass : DS.Palette.card3)
                                .clipShape(Capsule())
                        }
                    }

                    ForEach(coreTasks) { t in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("[\(t.subject)] \(t.title)").font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text1)
                                Text("\(t.material) · \(t.mins)分").font(.caption2).foregroundStyle(DS.Palette.text3)
                            }
                            Spacer()
                            Button("＋写入") {
                                writePlanTask(subject: t.subject, title: t.title, mins: t.mins, slot: "晚上", floor: t.doneRule)
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                        }
                        .padding(8)
                        .background(DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }

                    Button {
                        var ok = 0
                        for t in coreTasks {
                            if store.addTask(date: todayShortDate(), slot: "晚上", name: "[\(t.subject)冲刺] \(t.title)", type: "计划", subject: t.subject, minutes: t.mins, floor: t.doneRule) {
                                ok += 1
                            }
                        }
                        statusMsg = "✓ 已批量写入 \(ok)/\(coreTasks.count) 项核心任务到今日计划"
                    } label: {
                        Text("一键批量写入今日计划（\(coreTasks.count) 项）").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .foregroundStyle(Color.black)
                            .background(DS.Palette.brass)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }

            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("自定义生成单条冲刺任务")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    HStack(spacing: 8) {
                        Picker("科目", selection: $custSubj) {
                            ForEach(ExamSprintCatalog.subjects) { s in Text(s.name).tag(s.name) }
                        }
                        .pickerStyle(.menu)
                        Picker("时段", selection: $custSlot) {
                            Text("晚上").tag("晚上"); Text("上午").tag("上午"); Text("下午").tag("下午")
                        }
                        .pickerStyle(.menu)
                        Stepper("\(custMins)分", value: $custMins, in: 5...120, step: 5)
                            .font(.caption)
                    }
                    TextField("输入知识点或任务（如：动量守恒例题2道）", text: $custTitle)
                        .font(.subheadline)
                        .padding(9)
                        .background(DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    Button {
                        let t = custTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { statusMsg = "请先输入任务名称"; return }
                        writePlanTask(subject: custSubj, title: t, mins: custMins, slot: custSlot, floor: "独立完成并留证")
                        custTitle = ""
                    } label: {
                        Text("生成并写入计划").font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .foregroundStyle(.white)
                            .background(DS.Palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Tab 1 - 上传教材 / 教辅 PDF

    private var pdfSection: some View {
        VStack(spacing: 12) {
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("上传教材 / 教辅 PDF（离线持久化保存）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    HStack {
                        Picker("科目", selection: $pdfSubj) {
                            ForEach(ExamSprintCatalog.subjects) { s in Text(s.name).tag(s.name) }
                        }
                        .pickerStyle(.menu)
                        Picker("类别", selection: $pdfKind) {
                            ForEach(["教材", "学校大小本", "个人教辅", "知识过关清单", "期末试卷"], id: \.self) { k in Text(k).tag(k) }
                        }
                        .pickerStyle(.menu)
                    }
                    TextField("书名/册别（留空自动取文件名）", text: $pdfTitle)
                        .font(.caption).padding(8).background(DS.Palette.card3).clipShape(RoundedRectangle(cornerRadius: 7))
                    TextField("页码范围备注（可选，如 P8—30）", text: $pdfPages)
                        .font(.caption).padding(8).background(DS.Palette.card3).clipShape(RoundedRectangle(cornerRadius: 7))

                    Button {
                        showPdfPicker = true
                    } label: {
                        Label("从文件选择并上传教材 PDF", systemImage: "doc.badge.plus")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .foregroundStyle(.white)
                            .background(DS.Palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }
            }

            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("已导入的教材 PDF（\(pdfs.count) 份）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    if pdfs.isEmpty {
                        Text("暂未导入教材 PDF。支持从微信/文件/iCloud 导入各科 PDF 教材或讲义。")
                            .font(.caption).foregroundStyle(DS.Palette.text3)
                    } else {
                        ForEach(pdfs) { item in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("[\(item.subject)·\(item.kind)] \(item.title)")
                                        .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text1)
                                    Text("\(item.fileName) · \(max(1, item.sizeBytes / 1024)) KB · \(item.pages)")
                                        .font(.caption2).foregroundStyle(DS.Palette.text3)
                                }
                                Spacer()
                                if let url = pdfFileURL(for: item) {
                                    ShareLink(item: url) {
                                        Image(systemName: "square.and.arrow.up")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(DS.Palette.brass)
                                    }
                                }
                            }
                            .padding(8)
                            .background(DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }
        }
    }

    // MARK: Tab 2 - 成绩基准 433.5 与双目标

    private var scoresSection: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("最新实际成绩 433.5（目标非预测）")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.Palette.brass)
                Picker("物化地成绩口径", selection: $scoreScale) {
                    Text("待确认（原始分/赋分）").tag("待确认（原始分/赋分）")
                    Text("原始分口径").tag("原始分口径")
                    Text("赋分口径").tag("赋分口径")
                }
                .pickerStyle(.segmented)
                .onChange(of: scoreScale) { _, _ in saveLocal() }

                ForEach(ExamSprintCatalog.subjects) { s in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("\(s.name) [\(s.priority) · \(Int(s.weight * 100))%]")
                                .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text1)
                            Spacer()
                            Text("现 \(String(format: "%.1f", s.latest)) → 主攻 \(Int(s.main)) / 长期 \(Int(s.longTerm))")
                                .font(.caption.monospaced()).foregroundStyle(DS.Palette.brass)
                        }
                        Text(s.flow).font(.caption2).foregroundStyle(DS.Palette.text3)
                    }
                    .padding(8)
                    .background(DS.Palette.card3)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                }
            }
        }
    }

    // MARK: Tab 3 - 28天计划 & 错题闭环

    private var phasesAndMistakesSection: some View {
        VStack(spacing: 12) {
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("错题 7 态闭环（看过解析≠掌握）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    HStack {
                        Picker("科目", selection: $mkSubj) {
                            ForEach(ExamSprintCatalog.subjects) { s in Text(s.name).tag(s.name) }
                        }
                        .pickerStyle(.menu)
                        Picker("错因", selection: $mkCause) {
                            ForEach(ExamSprintCatalog.errorCauses, id: \.self) { c in Text(c).tag(c) }
                        }
                        .pickerStyle(.menu)
                    }
                    TextField("错题知识点或题号", text: $mkTopic)
                        .font(.caption).padding(8).background(DS.Palette.card3).clipShape(RoundedRectangle(cornerRadius: 7))
                    Button {
                        let t = mkTopic.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        mistakes.insert(.init(id: UUID().uuidString, subject: mkSubj, topic: t, cause: mkCause, state: "INCORRECT", nextReview: "D1 次日"), at: 0)
                        mkTopic = ""
                        saveLocal()
                        statusMsg = "✓ 已加入错题闭环，默认安排 D1 脱离答案独立重做"
                    } label: {
                        Text("加入错题闭环").font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .foregroundStyle(.white).background(DS.Palette.accent).clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)

                    ForEach($mistakes) { $m in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("[\(m.subject)] \(m.topic)").font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text1)
                                Text("\(m.cause) · \(m.nextReview)").font(.caption2).foregroundStyle(DS.Palette.text3)
                            }
                            Spacer()
                            Picker("状态", selection: $m.state) {
                                ForEach(ExamSprintCatalog.mistakeStates, id: \.0) { pair in
                                    Text(pair.1).tag(pair.0)
                                }
                            }
                            .pickerStyle(.menu)
                            .onChange(of: m.state) { _, _ in saveLocal() }
                        }
                        .padding(7).background(DS.Palette.card3).clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                }
            }

            ForEach(ExamSprintCatalog.phases) { p in
                DSCard(padding: 13) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("\(p.name)（\(p.start) ~ \(p.end)）")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(p.id == phase.id ? DS.Palette.brass : DS.Palette.text2)
                        ForEach(p.topics) { t in
                            let st = mastery[t.id] ?? "none"
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("[\(t.subject)] \(t.title)").font(.caption.weight(.semibold)).foregroundStyle(DS.Palette.text1)
                                    Text(t.material).font(.caption2).foregroundStyle(DS.Palette.text3)
                                }
                                Spacer()
                                Button(masteryLabel(st)) {
                                    mastery[t.id] = nextMastery(st)
                                    saveLocal()
                                }
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(st == "delayed_ok" ? Color.green.opacity(0.25) : DS.Palette.card3)
                                .foregroundStyle(st == "delayed_ok" ? Color.green : DS.Palette.brass)
                                .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Helpers

    private func todayShortDate() -> String {
        let f = DateFormatter()
        f.dateFormat = "M.d"
        return f.string(from: Date())
    }

    private func writePlanTask(subject: String, title: String, mins: Int, slot: String, floor: String) {
        let ok = store.addTask(
            date: todayShortDate(),
            slot: slot,
            name: "[\(subject)冲刺] \(title)",
            type: "计划",
            subject: subject,
            minutes: mins,
            floor: floor
        )
        statusMsg = ok ? "✓ 已写入今日计划：[\(subject)] \(title)（\(mins)分）" : "未写入：今日同名称任务可能已存在"
    }

    private func pdfDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("ExamSprintPDFs/\(store.spaceFileToken)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func pdfFileURL(for item: SprintPDFRecord) -> URL? {
        let url = pdfDirectory().appendingPathComponent("\(item.id).pdf")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func importPdf(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let src = urls.first else {
            statusMsg = "已取消选择 PDF"
            return
        }
        let granted = src.startAccessingSecurityScopedResource()
        defer { if granted { src.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: src)
            let id = UUID().uuidString
            let dst = pdfDirectory().appendingPathComponent("\(id).pdf")
            try data.write(to: dst, options: .atomic)
            let cleanTitle = pdfTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let rec = SprintPDFRecord(
                id: id,
                subject: pdfSubj,
                kind: pdfKind,
                title: cleanTitle.isEmpty ? src.deletingPathExtension().lastPathComponent : cleanTitle,
                fileName: src.lastPathComponent,
                pages: pdfPages.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "页码待校准" : pdfPages.trimmingCharacters(in: .whitespacesAndNewlines),
                sizeBytes: data.count,
                uploadedAt: ExamSprintCatalog.todayDayKey()
            )
            pdfs.insert(rec, at: 0)
            pdfTitle = ""
            pdfPages = ""
            saveLocal()
            statusMsg = "✓ 已保存教材 PDF《\(rec.title)》（\(max(1, data.count / 1024)) KB）"
        } catch {
            statusMsg = "导入 PDF 失败：\(error.localizedDescription)"
        }
    }

    private func masteryLabel(_ s: String) -> String {
        switch s {
        case "learning": return "学习中"
        case "independent": return "D1过关"
        case "delayed_ok": return "D7掌握"
        default: return "未开始"
        }
    }

    private func nextMastery(_ s: String) -> String {
        switch s {
        case "none": return "learning"
        case "learning": return "independent"
        case "independent": return "delayed_ok"
        default: return "none"
        }
    }

    private var defaultsPrefix: String { "todayos.examsprint.ios.\(store.spaceFileToken)." }

    private func loadLocal() {
        let ud = UserDefaults.standard
        if let sc = ud.string(forKey: defaultsPrefix + "scale") { scoreScale = sc }
        if let m = ud.dictionary(forKey: defaultsPrefix + "mastery") as? [String: String] { mastery = m }
        if let d = ud.data(forKey: defaultsPrefix + "pdfs"),
           let arr = try? JSONDecoder().decode([SprintPDFRecord].self, from: d) { pdfs = arr }
        if let d = ud.data(forKey: defaultsPrefix + "mistakes"),
           let arr = try? JSONDecoder().decode([SprintMistakeItem].self, from: d) { mistakes = arr }
    }

    private func saveLocal() {
        let ud = UserDefaults.standard
        ud.set(scoreScale, forKey: defaultsPrefix + "scale")
        ud.set(mastery, forKey: defaultsPrefix + "mastery")
        if let d = try? JSONEncoder().encode(pdfs) { ud.set(d, forKey: defaultsPrefix + "pdfs") }
        if let d = try? JSONEncoder().encode(mistakes) { ud.set(d, forKey: defaultsPrefix + "mistakes") }
    }
}
