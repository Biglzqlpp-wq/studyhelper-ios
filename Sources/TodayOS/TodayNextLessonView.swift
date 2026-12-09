import SwiftUI
import AVFoundation

// =========================================================================
// Today OS 4.0 · 移动端行动引导 + 离线微课/纯音频通勤 + 随堂训练 + 独立记账
// 单手拇指热区（≥44pt）、零羞辱文案、CNY 法币与学习积分严格隔离
// =========================================================================

private enum NextScene: String, CaseIterable, Identifiable {
    case deep = "家庭深度"
    case transit = "通勤学习"
    case morning = "晨间预热"
    case school = "在校准备"
    case sprint = "考前冲刺"
    case recovery = "低精力恢复"

    var id: String { rawValue }
    var duration: String {
        switch self {
        case .deep: return "预计 18 分钟"
        case .transit: return "预计 8 分钟"
        case .morning: return "预计 6 分钟"
        case .school: return "预计 10 分钟"
        case .sprint: return "预计 20 分钟"
        case .recovery: return "预计 3 分钟"
        }
    }
    var taskTitle: String {
        switch self {
        case .deep: return "物理微课：斜面静摩擦力临界角推导"
        case .transit: return "纯音频通勤：物理/化学易错点 5 讲"
        case .morning: return "英语高频熟词僻义与长难句速览"
        case .school: return "核对今日 A4 靶向短卷（3 题独立验证）"
        case .sprint: return "限时 20 分钟：受力分析高频失分 4 题"
        case .recovery: return "翻看 1 张 30 秒速览卡，今晚安心早休"
        }
    }
    var why: String {
        switch self {
        case .deep: return "近 14 天独立正确率 50% 且临近月考，先看动态推导再做 1 题收益最高。"
        case .transit: return "无需盯屏幕，支持锁屏与纯听模式，到站自动记住断点。"
        case .morning: return "早晨记忆提取效率高，短时主动回忆不占出门时间。"
        case .school: return "校内禁用手机，提前确认纸面验证题，放学拍照回传。"
        case .sprint: return "不重学全章，直接验证 4 个高频临界条件稳住基础分。"
        case .recovery: return "精力偏低时保住节奏比硬撑更重要，其余任务已温和顺延。"
        }
    }
    var nextStep: String {
        switch self {
        case .deep: return "完成后解锁 2 道同类变式验证题"
        case .transit: return "到家后做 1 道随堂判断确认吸收"
        case .morning: return "出门前装入今日纸单"
        case .school: return "放学后拍照录入学习收件箱"
        case .sprint: return "对照公式卡复核 2 分钟"
        case .recovery: return "合上手机保证睡眠，无任何惩罚"
        }
    }
}

private struct MicroLessonItem: Identifiable {
    let id: String
    let subject: String
    let title: String
    let teacher: String
    let spokenScript: String
    let quick30s: [String]
    let questionPrompt: String
    let options: [String]
    let answerIndex: Int
    let explanation: String
}

private let NEXT_LESSONS: [MicroLessonItem] = [
    MicroLessonItem(
        id: "phy-incline",
        subject: "物理",
        title: "斜面静摩擦力与临界角推导",
        teacher: "林致远 · 沉稳启发",
        spokenScript: "先别急着背结论。我们把沿斜面向下的重力分力 m g 乘以正弦 theta，和最大静摩擦力 mu 乘以 m g 乘以余弦 theta 放在一起比较。两边消去 m g，问题就变成比较正切 theta 和 mu 的大小。当倾角 37 度时，正切 37 度等于 0.75，大于摩擦因数 0.5，物块将沿斜面匀加速下滑，加速度等于 2 米每二次方秒。",
        quick30s: [
            "正交分解：N = mg cosθ，G₁ = mg sinθ",
            "最大静摩擦上限：f_max = μmg cosθ",
            "临界判据：tan θ > μ 即加速下滑，与质量 m 无关"
        ],
        questionPrompt: "质量为 m 的物块轻放在 θ=37°（tan37°=0.75）、μ=0.5 的固定斜面上，物块将如何运动？",
        options: ["A. 保持静止，f = 0.6mg", "B. 沿斜面匀加速下滑，a = 2 m/s²", "C. 沿斜面匀速下滑，a = 0"],
        answerIndex: 1,
        explanation: "tan 37° = 0.75 > μ = 0.5，下滑分力大于最大静摩擦；a = g(sin37° − μcos37°) = 2 m/s²。"
    ),
    MicroLessonItem(
        id: "math-deriv",
        subject: "数学",
        title: "三次函数导数与极值判别",
        teacher: "苏清晏 · 清晰利落",
        spokenScript: "求导等于零只是极值点的必要条件，不是充分条件。对 f x 等于 x 的三次方减 3 x 求导，得到 3 倍的 x 加 1 乘以 x 减 1。在负 1 左侧导数大于零、右侧小于零，所以 x 等于负 1 是极大值点，极大值为 2。",
        quick30s: [
            "f'(x) = 3x² − 3 = 3(x + 1)(x − 1)",
            "单调增区间 (-∞, -1) 与 (1, +∞)，减区间 (-1, 1)",
            "极大值 f(-1) = 2，极小值 f(1) = -2"
        ],
        questionPrompt: "函数 f(x) = x³ − 3x 的极小值点与极小值分别是？",
        options: ["A. x = -1，极小值 2", "B. x = 1，极小值 -2", "C. x = 0，极小值 0"],
        answerIndex: 1,
        explanation: "在 x = 1 左侧 f'(x) < 0，右侧 f'(x) > 0，故 x = 1 处取得极小值 f(1) = -2。"
    ),
    MicroLessonItem(
        id: "chem-cl2",
        subject: "化学",
        title: "实验室制取氯气与除杂顺序",
        teacher: "周明远 · 严谨实验",
        spokenScript: "实验室用二氧化锰与浓盐酸共热制取氯气，必须先通过饱和食盐水除去氯化氢气体，再通过浓硫酸干燥，最后用氢氧化钠溶液吸收尾气。如果先干燥再除杂，气体经过水溶液会重新带入水蒸气。",
        quick30s: [
            "MnO₂ + 4HCl(浓) ==△== MnCl₂ + Cl₂↑ + 2H₂O",
            "除杂顺序：饱和食盐水(除HCl) → 浓硫酸(干燥)",
            "尾气吸收：Cl₂ + 2OH⁻ = Cl⁻ + ClO⁻ + H₂O"
        ],
        questionPrompt: "制取纯净干燥的 Cl₂ 时，洗气瓶的正确连接顺序是？",
        options: ["A. 浓硫酸 → 饱和食盐水", "B. 饱和食盐水 → 浓硫酸", "C. 氢氧化钠溶液 → 浓硫酸"],
        answerIndex: 1,
        explanation: "必须先用饱和食盐水除 HCl，再用浓硫酸吸水干燥；NaOH 会直接吸收 Cl₂ 不能用于除杂。"
    )
]

private final class OfflineSpeechPlayer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var isSpeaking = false
    private let synth = AVSpeechSynthesizer()

    override init() {
        super.init()
        synth.delegate = self
    }

    func toggle(text: String, rate: Float) {
        if synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
            isSpeaking = false
            return
        }
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        u.rate = rate
        isSpeaking = true
        synth.speak(u)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.isSpeaking = false }
    }
}

struct TodayNextLessonView: View {
    @StateObject private var speech = OfflineSpeechPlayer()
    @State private var activeTab: Int = 0 // 0 行动微课, 1 随堂训练, 2 快速记账
    @State private var scene: NextScene = .deep
    @State private var lessonIdx: Int = 0
    @State private var audioOnly: Bool = false
    @State private var speechRate: Float = AVSpeechUtteranceDefaultSpeechRate

    // 随堂训练 + 幂等积分
    @State private var selectedOpt: Int? = nil
    @State private var submitted: Bool = false
    @AppStorage("todayos.ios.next.rewardPoints") private var rewardPoints: Int = 15
    @AppStorage("todayos.ios.next.gradedIds") private var gradedIdsRaw: String = ""

    // 独立法币快速记账（与学习积分彻底隔离）
    @AppStorage("todayos.ios.next.expenseCents") private var expenseCents: Int = 3850
    @State private var expenseYuanText: String = "12.50"
    @State private var expenseNote: String = "A4 错题卷打印"
    @State private var financeToast: String = ""

    private var lesson: MicroLessonItem { NEXT_LESSONS[lessonIdx] }

    var body: some View {
        LSPage(no: "4.0", en: "NEXT-GEN", title: "行动与微课",
               subtitle: "单手直达：现在做什么、为什么做、离线纯听与法币隔离记账。",
               sideTop: "积分 \(rewardPoints)", sideBottom: "OFFLINE", back: true) {

            // 顶部分段切换（零拥挤，单手易点）
            Picker("功能区", selection: $activeTab) {
                Text("行动与微课").tag(0)
                Text("随堂训练").tag(1)
                Text("法币记账").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.bottom, 4)

            if activeTab == 0 {
                actionAndLessonSection
            } else if activeTab == 1 {
                trainingSection
            } else {
                financeSection
            }
        }
        .onDisappear { speech.stop() }
    }

    // MARK: - 1. 行动引导 + 离线微课与纯音频通勤
    private var actionAndLessonSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(NextScene.allCases) { s in
                        Button {
                            scene = s
                        } label: {
                            Text(s.rawValue)
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(scene == s ? DS.Palette.accent : DS.Palette.card3)
                                .foregroundStyle(scene == s ? Color.white : DS.Palette.text2)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(scene.rawValue)
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        Text(scene.duration)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(DS.Palette.success)
                    }
                    Text(scene.taskTitle)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text("为什么推荐：\(scene.why)")
                        .font(.system(size: 13))
                        .foregroundStyle(DS.Palette.text2)
                    Text("完成后下一步：\(scene.nextStep)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DS.Palette.brass)
                }
            }

            // 离线微课与纯音频通勤播放器
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("离线微课 · 30 秒速览")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Spacer()
                        Toggle("纯音频", isOn: $audioOnly)
                            .labelsHidden()
                        Text("纯听")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.Palette.text2)
                    }

                    HStack(spacing: 8) {
                        ForEach(Array(NEXT_LESSONS.enumerated()), id: \.offset) { idx, item in
                            Button {
                                speech.stop()
                                lessonIdx = idx
                                selectedOpt = nil
                                submitted = false
                            } label: {
                                Text(item.subject)
                                    .font(.system(size: 12, weight: .bold))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(lessonIdx == idx ? DS.Palette.brass.opacity(0.22) : DS.Palette.card3)
                                    .foregroundStyle(lessonIdx == idx ? DS.Palette.brass : DS.Palette.text2)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Text("\(lesson.title)（\(lesson.teacher)）")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DS.Palette.text1)

                    if !audioOnly {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(lesson.quick30s, id: \.self) { line in
                                Text("• \(line)")
                                    .font(.system(size: 13))
                                    .foregroundStyle(DS.Palette.text2)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Text("纯音频模式已开启：屏幕零干扰，系统语音将朗读公式口语化讲稿。")
                            .font(.system(size: 13))
                            .foregroundStyle(DS.Palette.success)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.card3)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    // 底部拇指热区大按钮（≥ 46pt）
                    Button {
                        speech.toggle(text: lesson.spokenScript, rate: speechRate)
                    } label: {
                        HStack {
                            Image(systemName: speech.isSpeaking ? "stop.fill" : "play.fill")
                            Text(speech.isSpeaking ? "停止离线朗读" : "开始离线纯听讲解")
                                .font(.system(size: 15, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(DS.Palette.accent)
                        .foregroundStyle(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 2. 随堂训练与幂等积分
    private var trainingSection: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(lesson.subject) · 随堂独立训练")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    Text("累计积分 \(rewardPoints)")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(DS.Palette.success)
                }

                Text(lesson.questionPrompt)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.Palette.text1)

                ForEach(Array(lesson.options.enumerated()), id: \.offset) { idx, opt in
                    Button {
                        selectedOpt = idx
                    } label: {
                        HStack {
                            Text(opt)
                                .font(.system(size: 14))
                                .foregroundStyle(DS.Palette.text1)
                            Spacer()
                            if selectedOpt == idx {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(DS.Palette.accent)
                            }
                        }
                        .padding(12)
                        .frame(minHeight: 46)
                        .background(selectedOpt == idx ? DS.Palette.accent.opacity(0.16) : DS.Palette.card3)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    guard let pick = selectedOpt else { return }
                    submitted = true
                    let ids = Set(gradedIdsRaw.split(separator: ",").map(String.init))
                    if !ids.contains(lesson.id) {
                        rewardPoints += (pick == lesson.answerIndex ? 15 : 5)
                        gradedIdsRaw = (ids.union([lesson.id])).joined(separator: ",")
                    }
                } label: {
                    Text("提交并本地判分")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(selectedOpt == nil ? DS.Palette.card3 : DS.Palette.accent)
                        .foregroundStyle(selectedOpt == nil ? DS.Palette.text2 : Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .disabled(selectedOpt == nil)
                .buttonStyle(.plain)

                if submitted, let pick = selectedOpt {
                    let ok = pick == lesson.answerIndex
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ok ? "回答正确 · 已幂等记入学习积分" : "判断偏差 · 建议回听讲解后复核")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(ok ? DS.Palette.success : DS.Palette.warning)
                        Text("解析：\(lesson.explanation)")
                            .font(.system(size: 13))
                            .foregroundStyle(DS.Palette.text2)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Palette.card3)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    // MARK: - 3. 快速记账（CNY 法币，与学习积分彻底隔离）
    private var financeSection: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("个人快速记账（CNY）")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    Text("与学习积分独立隔离")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.Palette.brass)
                }

                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("本月累计支出（精确到分）")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.Palette.text2)
                        Text(String(format: "￥%.2f", Double(expenseCents) / 100.0))
                            .font(.system(size: 24, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.text1)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("学习积分（独立账本）")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.Palette.text2)
                        Text("\(rewardPoints) 分")
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.success)
                    }
                }
                .padding(12)
                .background(DS.Palette.card3)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                HStack(spacing: 8) {
                    ForEach([("打印 ￥5", 500), ("交通 ￥4", 400), ("文具 ￥12", 1200)], id: \.0) { label, cents in
                        Button {
                            expenseCents += cents
                            financeToast = "已记录 \(label)（离线暂存）"
                        } label: {
                            Text(label)
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(DS.Palette.card3)
                                .foregroundStyle(DS.Palette.text1)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    TextField("金额（元）", text: $expenseYuanText)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 105)
                    TextField("备注", text: $expenseNote)
                        .textFieldStyle(.roundedBorder)
                }

                Button {
                    if let val = Double(expenseYuanText), val > 0 {
                        expenseCents += Int((val * 100).rounded())
                        financeToast = String(format: "已入账 ￥%.2f · %@", val, expenseNote)
                    } else {
                        financeToast = "请输入大于 0 的金额"
                    }
                } label: {
                    Text("记一笔支出（CNY）")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(DS.Palette.accent)
                        .foregroundStyle(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)

                if !financeToast.isEmpty {
                    Text(financeToast)
                        .font(.system(size: 12))
                        .foregroundStyle(DS.Palette.success)
                }
            }
        }
    }
}
