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
            .init(id: "p1-phy-1", subject: "物理", title: "动量、冲量与动量定理", material: "学校物理大本（动量册）P8—11 · 小本 P138–139", mins: 20, doneRule: "独立说明冲量方向并完成1道基础题"),
            .init(id: "p1-phy-2", subject: "物理", title: "动量守恒、碰撞、反冲与人船模型", material: "学校物理大本（动量册）P13—30 · 小本 P146、150–153", mins: 25, doneRule: "写出守恒条件并独立完成1道碰撞列式"),
            .init(id: "p1-math-1", subject: "数学", title: "等差与等比数列基本量及前n项和", material: "数学选必二 / 一数（页码待校准）", mins: 25, doneRule: "1例题+2变式独立算对"),
            .init(id: "p1-math-2", subject: "数学", title: "数列求和（分组/裂项/错位相减）", material: "学校周测错题 / 选必二数列", mins: 25, doneRule: "独立写出错位相减规范步骤"),
            .init(id: "p1-chem-1", subject: "化学", title: "选必二 第1—2章及第3章第1—2节", material: "化学选必二教材 P6—61、P68—84", mins: 25, doneRule: "合书口述规律并勾选过关清单"),
            .init(id: "p1-eng-1", subject: "英语", title: "必修三 Unit 4—5 词汇与写作表达", material: "英语必修三教材 / A4 单词单", mins: 20, doneRule: "20新词+30旧词+1长难句留证"),
            .init(id: "p1-chn-1", subject: "语文", title: "选必上中册默写与史传文实虚词", material: "语文选必上中册教材", mins: 15, doneRule: "默写零错字+3组实词过关"),
            .init(id: "p1-geo-1", subject: "地理", title: "世界地理与地图回顾", material: "学校地理笔记与地图册", mins: 15, doneRule: "定位5个核心区域并说出主导要素")
        ]),
        .init(id: "p2", name: "第二阶段：专题突破", start: "2026-12-28", end: "2027-01-03", topics: [
            .init(id: "p2-phy-1", subject: "物理", title: "静电场：库仑定律、场强与电势能", material: "学校物理大本（电学册）P10—48 · 小本 P183、188–193、196", mins: 20, doneRule: "准确判断电势高低并独立完成1道基础题"),
            .init(id: "p2-phy-2", subject: "物理", title: "匀强电场、电容器与带电粒子运动", material: "学校物理大本（电学册）P52—66 · 小本 P202–205", mins: 25, doneRule: "画出类平抛分解图并独立列式"),
            .init(id: "p2-math-1", subject: "数学", title: "数列巩固、周测错题与阶段自测", material: "学校数学周测错题本", mins: 25, doneRule: "独立重做2道上周数列错题"),
            .init(id: "p2-chem-1", subject: "化学", title: "选必一第3章 水溶液离子反应与平衡", material: "化学选必一教材 P58—85、P91—92", mins: 25, doneRule: "独立写出三大守恒并解1道滴定题"),
            .init(id: "p2-chem-2", subject: "化学", title: "选必二第3章第3节 金属与离子晶体", material: "化学选必二教材 P86—92", mins: 20, doneRule: "对比晶体熔沸点因素并口述讲解"),
            .init(id: "p2-eng-1", subject: "英语", title: "选必一 Unit 1—3 词汇与阅读轮换", material: "英语选必一教材 / A4 单词单", mins: 20, doneRule: "1套词汇检测+1篇限时阅读")
        ]),
        .init(id: "p3", name: "第三阶段：综合迁移", start: "2027-01-04", end: "2027-01-10", topics: [
            .init(id: "p3-phy-1", subject: "物理", title: "电路、电阻、电表改装与伏安法实验", material: "学校物理大本（电学册）P76—106", mins: 25, doneRule: "独立判断内外接与分压/限流选型"),
            .init(id: "p3-phy-2", subject: "物理", title: "电功率、闭合电路与动态电路", material: "学校物理大本（电学册）P111—131 · 小本 P224–227、230", mins: 25, doneRule: "独立解1道动态电路题"),
            .init(id: "p3-math-1", subject: "数学", title: "空间向量、立体几何与解析几何基础", material: "数学选必一教材与周测卷", mins: 30, doneRule: "正确建系求法向量或联立消元零失误"),
            .init(id: "p3-chem-1", subject: "化学", title: "选必一第4章 电化学 + 选必二配合物", material: "选必一 P96—115 / 选必二 P95—100", mins: 25, doneRule: "准确书写电极反应式与配位数"),
            .init(id: "p3-eng-1", subject: "英语", title: "选必二全册核心词汇（不强制自学未教语法）", material: "英语选必二教材 / A4 单词单", mins: 20, doneRule: "完成词汇核对与错词二刷")
        ]),
        .init(id: "p4", name: "第四阶段：模拟冲刺", start: "2027-01-11", end: "2027-01-19", topics: [
            .init(id: "p4-phy-1", subject: "物理", title: "磁场、电磁感应与综合错题", material: "学校物理大本（电学册）P151—153 · 小本 P237–239", mins: 25, doneRule: "独立重做2道电磁综合错题"),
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

    static let defaultExamDates: [String: String] = ["化学": "2027-01-20"]

    static func todayDayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    static func daysBetween(_ fromIso: String, _ toIso: String) -> Int? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(secondsFromGMT: 0)
        guard let a = f.date(from: fromIso), let b = f.date(from: toIso) else { return nil }
        return Int(round(b.timeIntervalSince(a) / 86_400.0))
    }

    static func daysToChemExam(examDates: [String: String] = defaultExamDates) -> Int {
        let today = todayDayKey()
        let upcoming = examDates.values.compactMap { daysBetween(today, $0) }.filter { $0 >= 0 }
        return upcoming.min() ?? max(0, daysBetween(today, "2027-01-19") ?? 28)
    }

    static func currentPhase(today: String = todayDayKey()) -> SprintPhase {
        if let hit = phases.first(where: { today >= $0.start && today <= $0.end }) { return hit }
        return today < phases[0].start ? phases[0] : phases[phases.count - 1]
    }

    static func computeGapNorm(for subject: String) -> Double {
        let sm = subjects.first(where: { $0.name == subject }) ?? subjects[0]
        let full: Double = ["语文", "数学", "英语"].contains(subject) ? 150.0 : 100.0
        let targetDelta = min(1.0, max(0.0, ((sm.main - sm.latest) / full) * 4.0))
        let rateDeficit = min(1.0, max(0.0, 1.0 - sm.latest / full))
        return min(1.0, max(0.0, 0.60 * targetDelta + 0.40 * rateDeficit))
    }

    static func recommendCore(
        budget: Int,
        mastery: [String: String],
        mistakes: [SprintMistakeItem] = [],
        examDates: [String: String] = defaultExamDates,
        today: String = todayDayKey()
    ) -> [SprintTopic] {
        let ph = currentPhase(today: today)
        let ranked = ph.topics
            .filter { !($0.subject == "数学" && $0.title.contains("导数")) }
            .sorted { a, b in
                score(a, mastery: mastery, mistakes: mistakes, examDates: examDates, today: today, budget: budget) >
                score(b, mastery: mastery, mistakes: mistakes, examDates: examDates, today: today, budget: budget)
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

    /// 与 Windows/服务端 `today-scorer.js` 完全同源的归一化单次分差评分（总分 0..100）
    static func score(
        _ t: SprintTopic,
        mastery: [String: String],
        mistakes: [SprintMistakeItem] = [],
        examDates: [String: String] = defaultExamDates,
        today: String = todayDayKey(),
        budget: Int = 85
    ) -> Double {
        if t.subject == "数学" && t.title.contains("导数") { return 0 }
        let m = mastery[t.id] ?? "none"
        let (p, conf): (Double, Double) = {
            switch m {
            case "delayed_ok": return (0.88, 0.82)
            case "independent": return (0.72, 0.65)
            case "learning": return (0.50, 0.25)
            default: return (0.50, 0.0) // 缺数据保持中性先验，绝不扣减掌握度
            }
        }()
        let weaknessNorm = min(1.0, max(0.0, (1.0 - p) * (0.35 + 0.65 * conf)))
        let gapNorm = computeGapNorm(for: t.subject)

        let dueList = mistakes.filter {
            $0.subject == t.subject && $0.state != "DELAYED_REVIEW_PASSED" && ($0.nextReview.isEmpty || $0.nextReview <= today)
        }
        let maxOverdue = dueList.compactMap { daysBetween($0.nextReview, today) }.map { max(0, $0) }.max() ?? 0
        let retention = maxOverdue > 0 ? pow(0.9, Double(maxOverdue) / 2.5) : (dueList.isEmpty ? 1.0 : 0.82)
        let reviewNorm = min(1.0, max(0.0, 0.50 * min(1.0, Double(dueList.count) / 3.0) + 0.35 * (1.0 - retention)))

        let inPhase = currentPhase(today: today).topics.contains(where: { $0.id == t.id })
        let phaseNorm = inPhase ? 1.0 : 0.28

        var examNorm = 0.0
        if let exDate = examDates[t.subject], let dLeft = daysBetween(today, exDate), dLeft >= 0 {
            examNorm = min(1.0, max(0.0, 1.0 - Double(dLeft) / 28.0))
            if dLeft <= 3 && reviewNorm > 0.25 { examNorm = min(1.0, examNorm + 0.25) }
        }
        let fitAdjust: Double = t.mins > budget ? -10.0 : (budget <= 40 && t.mins <= 25 ? 4.0 : 0.0)
        let raw = 28.0 * weaknessNorm + 22.0 * gapNorm + 20.0 * reviewNorm + 16.0 * phaseNorm + 14.0 * examNorm + fitAdjust
        return min(100.0, max(0.0, (raw * 10.0).rounded() / 10.0))
    }

    static func pickWeakestFallback(today: String = todayDayKey()) -> SprintTopic {
        let weakest = subjects.max(by: { computeGapNorm(for: $0.name) < computeGapNorm(for: $1.name) }) ?? subjects[0]
        let rule: String = {
            switch weakest.name {
            case "物理": return "合书默写 3 条核心公式并画 1 道基础题受力草图"
            case "数学": return "挑 1 道典型例题独立写出前 3 步关键变形"
            case "化学": return "合书口述 3 条核心反应条件/守恒关系并勾选清单"
            case "英语": return "快刷 10 个核心高频词 + 朗读 1 个重点句型"
            default: return "10 分钟回顾本节 2 个核心概念并做 1 道基础题"
            }
        }()
        return SprintTopic(
            id: "fallback-\(weakest.id)-\(today)",
            subject: weakest.name,
            title: "10 分钟低门槛保底 · \(weakest.name)核心快刷（替代保底不加负）",
            material: "\(weakest.name)过关清单 / 核心公式卡片",
            mins: 10,
            doneRule: rule
        )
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
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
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
    private var coreTasks: [SprintTopic] { ExamSprintCatalog.recommendCore(budget: budget, mastery: mastery, mistakes: mistakes) }
    private var fallbackTask: SprintTopic { ExamSprintCatalog.pickWeakestFallback() }

    var body: some View {
        LSPage(
            no: "01S",
            en: "EXAM SPRINT",
            title: "2027 期末冲刺",
            subtitle: "距 1.20 化学期末 \(ExamSprintCatalog.daysToChemExam()) 天 · \(phase.name) · 基准 433.5 → 主攻 500",
            sideTop: "28 DAYS",
            sideBottom: "\(budget) MIN"
        ) {
            DisclosureGroup("老师原始计划·已核验") {
                Text("数学（《高二上期数学期末复习计划》）\n- **考试范围**：选择性必修第一册全本，选择性必修第二册数列部分（注：导数仅标注“好班建议导数教学”，平行班复习数列板块，不作为基础主线）。\n- **时间安排**：\n  - `12.21—12.25`：数列章末教学（好班导数）\n  - `12.28—12.31`：平行班数列板块复习（好班导数）\n  - `1.4—1.8`：立体几何板块复习，解析几何板块复习\n  - `1.11—1.15`：解析几何板块复习，期末模拟试卷\n  - `1.18`：期末模拟试卷\n- **老师要求**：利用好所有周测试卷，改错，巩固知识，查漏补缺。\n\n## 2. 物理（《高二上物理期末复习计划》）\n- **节奏建议**：每天约 20 分钟；借助思维导图与知识清单，先过概念再练典型题；当天做错的题即时标记，留待第四周综合阶段复盘。\n- **第一周 `12.21–12.27` · 动量（选必一）**：\n  - 基础概念：动量/冲量/动量定理（大本 P8-11 例1、学以致用1/2、随堂3/4、小本 P138-139 7、素养7）；动量守恒（大本 P13-15 例1/2、随堂4、小本 P150 1、P151 6）；碰撞（大本 P22-25 归纳总结、小本 P146 3/5/6、P152-153 13/6）；反冲与人船模型（大本 P28-30、小本 P150 3）。\n  - 专题突破：弹簧模型、子弹打木块、滑板模型、四分之一光滑圆弧模型（大本 P24 例2、小本 P151 5、小本 P152 2/4/5、大本 P32-35 学以致用1/2、随堂2/4）。\n  - 实验专项：验证动量守恒定律（大本 P16-21）。\n- **第二周 `12.28–1.3` · 静电场及其应用、静电场中的能量**：\n  - 基础概念：电荷守恒/三种起电（大本 P6）；库仑定律（大本 P10 例2、P12-15 例1/2/3）；电场强度与叠加（大本 P20,23 例2、小本 P183 2/3）；电场线（大本 P17 2、P21-22）；静电感应与平衡导体；电场力做功、电势、电势能、电势差（大本 P39 例2、P45 例1、P47-48）；匀强电场（大本 P52-54）；电容器（大本 P59-60）；带电粒子在电场中的运动（大本 P63-66、小本 P203-205 2、素养1/5/拓展）。\n  - 专题突破：等量同种/异种点电荷连线与中垂线（小本 P188-190 4、P191-193 2/4、P196 素养5、大本 P31 例2）；常见图像（大本 P70-72）；重力与电场力复合场（大本 P70-71、小本 P203、大本 P31-42 例3/4）；交变电场。\n  - 实验专项：电容器充放电实验（大本 P56 归纳总结、例1、小本 P202 素养6）。\n- **第三周 `1.4–1.10` · 电路及其应用、电能与能量守恒定律**：\n  - 基础概念：电流微观表达式（大本 P76-78）；电阻定律与欧姆定律（大本 P81-85）；串并联/电表改装/伏安法/滑动变阻器（大本 P96-100）；电功电功率/非纯电阻电路（大本 P111-113）；闭合电路欧姆定律/U-I图像/电源功率与效率（大本 P117-121、小本 P224-227 7）。\n  - 专题突破：闭合电路动态分析与含容电路（大本 P129-131、小本 P230 2/4）。\n  - 实验专项：① 电压表/电流表/螺旋测微器/游标卡尺读数（大本 P86-88）；② 测金属电阻率（大本 P88-91）；③ 多用电表（大本 P101-106）；④ 测电源电动势和内阻（大本 P122-128）；⑤ 多种方法测电阻（大本 P92-93）。\n- **第四周 `1.11–1.18` · 电磁感应与电磁波初步·综合冲刺**：\n  - 基础概念：磁感应特点/右手螺旋定则（小本 P237-239 5/6/7、素养6）；磁感应强度 B 与磁通量 Φ（大本 P151-153）；感应电流条件、自感、电磁振荡与电磁波常识；模拟冲刺与查漏补缺。\n\n## 3. 化学（《高二上期期末化学复习计划建议》）\n- **考试说明**：`2027年1月20日 09:00–11:35`（四选二）；范围：选必1 第三、四章；选必2 第一、二、三章；题型：`14个选择题 + 4个大题`（14×3分 + 58分 = 100分）。\n- **周计划**：\n  - 第一周 `12.21–12.27`：选必2 第一、二章（教材 P6-61 笔记 + 过关清单 + 大小本错题）+ 第三章第1、2节（教材 P68-84 笔记 + 清单 + 大小本错题）。\n  - 第二周 `12.28–1.3`：选必1 第三章《水溶液中的离子反应与平衡》（教材 P58-85、P91-92）+ 选必2 第三章第3节《金属晶体与离子晶体》（教材 P86-92）。\n  - 第三周 `1.4–1.10`：选必1 第四章《化学反应与电能》（教材 P96-115）+ 选必2 第三章第4节《配合物与超分子》（教材 P95-100）。\n  - 第四周 `1.11–1.18`：期末套题训练 + 套题错题再看再重做 + 查漏补缺 + 过关清单再过手。\n\n## 4. 地理（《高二上期 地理 期末复习计划.xlsx》）\n- **考试说明**：范围 `选择性必修1 + 世界地理分区`；题型：`15个选择题 + 3个综合题`（15×3分 + 55分 = 100分）。\n- **精准复习排期（按老师表格顺序：第1章 → 第2章 → 第4章 → 第5章 → 第3章）**：\n  - `1.5–1.6`：第一章 地球的运动（1.1 自转/公转/黄赤交角/太阳直射点回归运动；1.2 昼夜交替/时差/地转偏向力/昼夜长短/正午太阳高度/太阳视运动/四季五带）+ 第一章复习题 1.5 晚 1-2 页、1.6 3-4 页。\n  - `1.7–1.8`：第二章 地表形态的塑造（2.1 内外力作用/岩石圈物质循环；2.2 褶皱/断层/板块/山地交通；2.3 河流侵蚀与堆积地貌/聚落选址）+ 第二章复习题。\n  - `1.11–1.12`：第四章 水的运动（4.1 陆地水体/河流5种补给/水文水系特征；4.2 洋流/三大洋“8-0”分布/北印度洋季风洋流；4.3 海气相互作用/厄尔尼诺与拉尼娜对太平洋两岸及我国冬夏影响）+ 第四章复习题。\n  - `1.13–1.14`：第五章 自然环境的整体性与差异性（5.1 整体性、生产与稳定功能；5.2 纬度/经度/垂直/地方性分异规律、雪线林线）+ 第五章复习题。\n  - `1.15–1.16`：第三章 大气的运动（3.1 锋面/气旋反气旋/锋面气旋；3.2 三圈环流/六风七带/南亚东亚季风；3.3 全球气候类型）+ 第三章复习题。\n\n## 5. 语文（《高二上期语文期末复习安排》）\n- **核心策略**：以默写保底，以文言文拉分，以单元主题串通阅读与写作。\n- **周计划**：\n  - 第一周 `12.21–12.27` 默写扫尾与文言文筑基：早读 15 分钟理解性默写（上册：《〈论语〉十二章》《无衣》《春江花月夜》《将进酒》《江城子》；中册：《屈原列传》《过秦论》《五代史伶官传序》《燕歌行》《李凭箜篌引》《锦瑟》《书愤》）；每天 10 个课内实词；通读《屈原列传》《过秦论》。\n  - 第二周 `12.28–1.3` 单元主题串讲与阅读专项：诸子百家与史传文打通（思想主张—课文原句—史传例证对照表）；外国小说《大卫·科波菲尔》《老人与海》《百年孤独》；“逻辑的力量”（偷换概念、以偏概全、虚假两难、诉诸情感 4 种谬误）。\n  - 第三周 `1.4–1.10` 写作素材转化与真题演练：每主题准备 150 字“教材例证段”；两次完整限时模拟卷（检验教材素材使用率≥2处）；中册 4 首古诗词手法辨识与情感定位。\n  - 第四周 `1.11–1.18` 回归课本与考前保温：默写错字本翻三遍（重点同音异形字与通假字，如“赢粮而景从”“皭然泥而不滓者也”），考前三天不做新默写题；翻两册书“单元学习任务”（简答题原型）。\n\n## 6. 英语（《高二上期 期末 英语 复习计划》）\n- **考试范围**：选择性必修一、二全册（实际教学内容：必修三 Unit 4–5 + 选择性必修一全册）。\n- **考试题型**：高考题型（听力 + 阅读含七选五 + 完型填空 + 语法填空 + 小作文 + 读后续写）。\n- **周计划**：\n  - 第一周 `12.21–12.27`：必修三 Unit 4、5 词汇 + 语法 + 写作文章结构及常用表达\n  - 第二周 `12.28–1.3`：选择性必修一 Unit 1、2、3 词汇 + 语法 + 写作表达\n  - 第三周 `1.4–1.10`：自己过一遍选择性必修二全册 5 个单元单词（记住不多不焦虑，重在综合能力测试）\n  - 第四周 `1.11–1.18`：选择性必修一 Unit 4、5 + 读后续写写作方法；每天适当做题保持手感（重点七选五与语法填空）。\n").font(.callout).textSelection(.enabled)
            }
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
            .onReceive(NotificationCenter.default.publisher(for: WristData.received)) { event in
                guard event.object as? String == store.spaceID,
                      let data=UserDefaults.standard.data(forKey:defaultsPrefix+"mistakes"),
                      let rows=try? JSONDecoder().decode([SprintMistakeItem].self,from:data) else {return}
                mistakes=rows
            }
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
        VStack(spacing: DS.Spacing.md) {
            if let top = coreTasks.first {
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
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
                                .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    Text("自主生成今日任务组（3 核心 + 1 保底）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)

                    HStack(spacing: DS.Spacing.sm) {
                        ForEach([(30, "保底30分"), (85, "正常85分"), (195, "周末195分")], id: \.0) { pair in
                            let on = budget == pair.0
                            Button(pair.1) { budget = pair.0 }
                                .font(.caption.weight(on ? .bold : .medium))
                                .foregroundStyle(on ? Color.black : DS.Palette.text2)
                                .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                                .background(on ? DS.Palette.brass : DS.Palette.card3)
                                .clipShape(Capsule())
                        }
                    }

                    ForEach(coreTasks) { t in
                        HStack(spacing: DS.Spacing.sm) {
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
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
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("[保底 · \(fallbackTask.subject)] \(fallbackTask.title)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DS.Palette.text2)
                            Text(fallbackTask.doneRule)
                                .font(.caption2)
                                .foregroundStyle(DS.Palette.text3)
                        }
                        Spacer()
                        Button("＋保底") {
                            writePlanTask(subject: fallbackTask.subject, title: fallbackTask.title, mins: fallbackTask.mins, slot: "晚上", floor: fallbackTask.doneRule)
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.text2)
                    }
                    .padding(DS.Spacing.sm)
                    .background(DS.Palette.card3.opacity(0.75))
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))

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
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)
                }
            }

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text("自定义生成单条冲刺任务")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    HStack(spacing: DS.Spacing.sm) {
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
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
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
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Tab 1 - 上传教材 / 教辅 PDF

    private var pdfSection: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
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
                        .font(.caption).padding(DS.Spacing.sm).background(DS.Palette.card3).clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    TextField("页码范围备注（可选，如 P8—30）", text: $pdfPages)
                        .font(.caption).padding(DS.Spacing.sm).background(DS.Palette.card3).clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))

                    Button {
                        showPdfPicker = true
                    } label: {
                        Label("从文件选择并上传教材 PDF", systemImage: "doc.badge.plus")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .foregroundStyle(.white)
                            .background(DS.Palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)
                }
            }

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    Text("已导入的教材 PDF（\(pdfs.count) 份）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    if pdfs.isEmpty {
                        Text("暂未导入教材 PDF。支持从微信/文件/iCloud 导入各科 PDF 教材或讲义。")
                            .font(.caption).foregroundStyle(DS.Palette.text3)
                    } else {
                        ForEach(pdfs) { item in
                            HStack(spacing: DS.Spacing.sm) {
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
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
                            .padding(DS.Spacing.sm)
                            .background(DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                        }
                    }
                }
            }
        }
    }

    // MARK: Tab 2 - 成绩基准 433.5 与双目标

    private var scoresSection: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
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
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        HStack {
                            Text("\(s.name) [\(s.priority) · \(Int(s.weight * 100))%]")
                                .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text1)
                            Spacer()
                            Text("现 \(String(format: "%.1f", s.latest)) → 主攻 \(Int(s.main)) / 长期 \(Int(s.longTerm))")
                                .font(.caption.monospaced()).foregroundStyle(DS.Palette.brass)
                        }
                        Text(s.flow).font(.caption2).foregroundStyle(DS.Palette.text3)
                    }
                    .padding(DS.Spacing.sm)
                    .background(DS.Palette.card3)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                }
            }
        }
    }

    // MARK: Tab 3 - 28天计划 & 错题闭环

    private var phasesAndMistakesSection: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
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
                        .font(.caption).padding(DS.Spacing.sm).background(DS.Palette.card3).clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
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
                            .foregroundStyle(.white).background(DS.Palette.accent).clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                    .buttonStyle(.plain)

                    ForEach($mistakes) { $m in
                        HStack {
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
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
                        .padding(DS.Spacing.tight).background(DS.Palette.card3).clipShape(RoundedRectangle(cornerRadius: DS.Layout.control))
                    }
                }
            }

            ForEach(ExamSprintCatalog.phases) { p in
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("\(p.name)（\(p.start) ~ \(p.end)）")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(p.id == phase.id ? DS.Palette.brass : DS.Palette.text2)
                        ForEach(p.topics) { t in
                            let st = mastery[t.id] ?? "none"
                            HStack {
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text("[\(t.subject)] \(t.title)").font(.caption.weight(.semibold)).foregroundStyle(DS.Palette.text1)
                                    Text(t.material).font(.caption2).foregroundStyle(DS.Palette.text3)
                                }
                                Spacer()
                                Button(masteryLabel(st)) {
                                    mastery[t.id] = nextMastery(st)
                                    saveLocal()
                                }
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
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
