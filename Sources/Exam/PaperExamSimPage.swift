import SwiftUI

// MARK: - #4 纸笔兼容考场复盘（静默 Taptic 双震分段 + 绝不捏造逐题耗时 + 同步 /api/v3/examsim/submit）

struct PaperExamSection: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var minutes: Int
}

struct PaperExamRecordV3: Codable, Identifiable, Equatable {
    let id: String
    let subject: String
    let title: String
    let plannedMinutes: Int
    let actualMinutes: Int
    let scoreText: String
    let skippedNotes: String
    let stuckNotes: String
    let finishMode: String // "on_time" | "early" | "overtime"
    let createdAt: String
}

struct PaperExamSimPage: View {
    @EnvironmentObject private var sync: SyncEngine

    private let subjects = ["数学", "物理", "化学", "语文", "英语", "生物"]

    @State private var stepIndex: Int = 0 // 0 设分段 -> 1 静默计时 -> 2 真实交卷复盘
    @State private var subject: String = "数学"
    @State private var examTitle: String = "数学纸笔限时模拟"
    @State private var sections: [PaperExamSection] = [
        PaperExamSection(name: "选择 + 填空", minutes: 40),
        PaperExamSection(name: "前 3 道解答题", minutes: 35),
        PaperExamSection(name: "压轴解答 + 检查", minutes: 45)
    ]

    // 计时运行态
    @State private var running = false
    @State private var elapsedSeconds = 0
    @State private var currentSectionIdx = 0
    @State private var sectionElapsed = 0
    @State private var pulsedSections: Set<Int> = []
    @State private var tickerTask: Task<Void, Never>?

    // 交卷真实观察（严禁捏造逐题耗时）
    @State private var scoreText: String = ""
    @State private var skippedNotes: String = ""
    @State private var stuckNotes: String = ""
    @State private var finishMode: String = "on_time"
    @State private var history: [PaperExamRecordV3] = []
    @State private var saving = false

    private let storageKey = "todayos.examsim.records.v3"

    private var totalPlannedMinutes: Int {
        sections.reduce(0) { $0 + max(1, $1.minutes) }
    }

    var body: some View {
        LSPage(no: "SIM", en: "PAPER EXAM", title: "纸笔限时考场",
               subtitle: "静默双震分段提醒切题，交卷仅记录你真实观察到的情况，绝不捏造逐题耗时。",
               sideTop: "\(totalPlannedMinutes)M", sideBottom: subject, back: true) {

            FlowStepHeader(
                steps: ["设大题分段", "静默双震计时", "真实交卷复盘"],
                currentIndex: stepIndex,
                accent: DS.Palette.brass
            ) { idx in
                if !running { stepIndex = idx }
            }

            if stepIndex == 0 {
                setupSectionsView
            } else if stepIndex == 1 {
                liveSilentTimerView
            } else {
                postExamReflectionView
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar
        }
        .onAppear {
            loadHistory()
        }
        .onDisappear {
            stopTimer()
        }
    }

    // MARK: - Step 1: 分段配置

    private var setupSectionsView: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "EXAM · 科目与试卷名", tag: "\(totalPlannedMinutes) 分钟")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(subjects, id: \.self) { sub in
                                Button(sub) {
                                    DSHaptics.tap()
                                    subject = sub
                                    examTitle = "\(sub)纸笔限时模拟"
                                }
                                .font(.system(size: 12, weight: subject == sub ? .bold : .medium))
                                .foregroundStyle(subject == sub ? Color.white : DS.Palette.text2)
                                .padding(.horizontal, DS.Spacing.md)
                                .padding(.vertical, DS.Spacing.tight)
                                .background(subject == sub ? DS.Palette.subject(sub) : DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            }
                        }
                    }

                    TextField("本场名称", text: $examTitle)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "SECTIONS · Taptic 静默双震节点", tag: "\(sections.count) 段")
                    Text("每到一个分段结束点，手机仅触发两次清晰震动提醒切大题，绝不出声打扰自习室。")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)

                    ForEach(sections.indices, id: \.self) { idx in
                        HStack(spacing: DS.Spacing.sm) {
                            TextField("分段名称", text: $sections[idx].name)
                                .font(DS.Typography.body)
                                .padding(DS.Spacing.sm)
                                .background(DS.Palette.canvas)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            Stepper("\(sections[idx].minutes)m", value: $sections[idx].minutes, in: 5...120, step: 5)
                                .font(DS.Typography.caption)
                                .frame(width: 136)
                        }
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        Button("测试双震手感") {
                            TodayOSHapticsEngine.shared.playExamSectionDoublePulse()
                            GlobalToastCenter.shared.show("已触发纸笔考场分段静默双震")
                        }
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        Button("新增一段") {
                            sections.append(PaperExamSection(name: "检查收尾", minutes: 10))
                        }
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }
            }

            if !history.isEmpty {
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        LSCardHeader(kicker: "RECENT · 最近考场实录", tag: "\(history.count)")
                        ForEach(history.prefix(3)) { row in
                            HStack {
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text("\(row.subject) · \(row.title)")
                                        .font(DS.Typography.bodyStrong)
                                        .foregroundStyle(DS.Palette.text1)
                                    Text("实考 \(row.actualMinutes)m / 计划 \(row.plannedMinutes)m · 得分 \(row.scoreText.isEmpty ? "未填" : row.scoreText)")
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text3)
                                }
                                Spacer()
                            }
                            .padding(.vertical, DS.Spacing.xxs)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Step 2: 静默分段计时大屏

    private var liveSilentTimerView: some View {
        let activeSec = sections.indices.contains(currentSectionIdx) ? sections[currentSectionIdx] : nil
        let targetSec = (activeSec?.minutes ?? 30) * 60
        let remain = max(0, targetSec - sectionElapsed)

        return VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Spacing.airy) {
                VStack(spacing: DS.Spacing.md) {
                    Text(activeSec?.name ?? "考场进行中")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.brass)
                    Text(formatMMSS(remain))
                        .font(.system(size: 52, weight: .bold, design: .monospaced))
                        .foregroundStyle(remain == 0 ? DS.Palette.warning : DS.Palette.text1)
                    Text("本场累计已用 \(formatMMSS(elapsedSeconds)) · 桌宠已自动静音")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)

                    HStack(spacing: DS.Spacing.control) {
                        Button(running ? "暂停" : "继续") {
                            if running { stopTimer() } else { startTimer() }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        if currentSectionIdx + 1 < sections.count {
                            Button("手动切下一段") {
                                advanceSection()
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    LSCardHeader(kicker: "TIMELINE · 分段进度", tag: "\(currentSectionIdx + 1)/\(sections.count)")
                    ForEach(Array(sections.enumerated()), id: \.element.id) { idx, sec in
                        HStack {
                            Image(systemName: idx < currentSectionIdx ? "checkmark.circle.fill" : (idx == currentSectionIdx ? "record.circle" : "circle"))
                                .foregroundStyle(idx < currentSectionIdx ? DS.Palette.success : (idx == currentSectionIdx ? DS.Palette.brass : DS.Palette.text4))
                            Text(sec.name)
                                .font(DS.Typography.body)
                                .foregroundStyle(idx == currentSectionIdx ? DS.Palette.text1 : DS.Palette.text3)
                            Spacer()
                            Text("\(sec.minutes) 分钟")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        .padding(.vertical, DS.Spacing.xxs)
                    }
                }
            }
        }
    }

    // MARK: - Step 3: 真实交卷复盘（绝不捏造逐题耗时）

    private var postExamReflectionView: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "TRUTH ONLY · 真实交卷观察", tag: "实考 \(max(1, elapsedSeconds / 60))m")
                    Text("只填你纸笔做卷时真实观察到的现象，系统绝不编造每道题的伪精确秒数。")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)

                    HStack(spacing: DS.Spacing.tight) {
                        modeChip("提前交卷", code: "early")
                        modeChip("准点完成", code: "on_time")
                        modeChip("略有超时", code: "overtime")
                    }

                    TextField("自估或批改得分（可选，如 118/150）", text: $scoreText)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    TextField("哪些题主动跳过了？（如 第8题、第11题）", text: $skippedNotes)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    TextField("哪里卡壳超时？（如 导数第(2)问分类讨论）", text: $stuckNotes)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.control)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }
        }
    }

    private func modeChip(_ title: String, code: String) -> some View {
        let on = finishMode == code
        return Button(title) {
            DSHaptics.tap()
            finishMode = code
        }
        .font(DS.Typography.caption.weight(on ? .bold : .medium))
        .foregroundStyle(on ? Color.black : DS.Palette.text2)
        .frame(maxWidth: .infinity, minHeight: 38)
        .background(on ? DS.Palette.brass : DS.Palette.card3)
        .overlay(Rectangle().stroke(on ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
    }

    private var bottomBar: some View {
        let title: String = {
            switch stepIndex {
            case 0: return "开始静默双震考场计时"
            case 1: return "交卷并进入真实复盘"
            default: return saving ? "保存中…" : "保存记录并转入拍卷复盘"
            }
        }()
        return StickyBottomActionBar(
            primaryTitle: title,
            primaryIcon: stepIndex == 0 ? "play.fill" : "checkmark.circle.fill",
            primaryBusy: saving,
            primaryAction: {
                if stepIndex == 0 {
                    elapsedSeconds = 0
                    currentSectionIdx = 0
                    sectionElapsed = 0
                    pulsedSections.removeAll()
                    stepIndex = 1
                    startTimer()
                } else if stepIndex == 1 {
                    stopTimer()
                    stepIndex = 2
                } else {
                    submitReflection()
                }
            },
            secondaryTitle: stepIndex == 2 ? "仅保存不跳页" : nil,
            secondaryAction: stepIndex == 2 ? { submitReflection(openReviewAfter: false) } : nil
        )
    }

    private func startTimer() {
        stopTimer()
        running = true
        GeminiPetStore.shared.setFocusSilence(true)
        tickerTask = Task { @MainActor in
            while !Task.isCancelled && running {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled && running else { break }
                elapsedSeconds += 1
                sectionElapsed += 1
                if sections.indices.contains(currentSectionIdx) {
                    let target = max(1, sections[currentSectionIdx].minutes) * 60
                    if sectionElapsed >= target && !pulsedSections.contains(currentSectionIdx) {
                        pulsedSections.insert(currentSectionIdx)
                        TodayOSHapticsEngine.shared.playExamSectionDoublePulse()
                        if currentSectionIdx + 1 < sections.count {
                            currentSectionIdx += 1
                            sectionElapsed = 0
                        }
                    }
                }
            }
        }
    }

    private func stopTimer() {
        running = false
        tickerTask?.cancel()
        tickerTask = nil
        GeminiPetStore.shared.setFocusSilence(false)
    }

    private func advanceSection() {
        if currentSectionIdx + 1 < sections.count {
            currentSectionIdx += 1
            sectionElapsed = 0
            TodayOSHapticsEngine.shared.playExamSectionDoublePulse()
        }
    }

    private func submitReflection(openReviewAfter: Bool = true) {
        saving = true
        let actualMin = max(1, elapsedSeconds / 60)
        let rec = PaperExamRecordV3(
            id: UUID().uuidString.lowercased(),
            subject: subject,
            title: examTitle,
            plannedMinutes: totalPlannedMinutes,
            actualMinutes: actualMin,
            scoreText: scoreText,
            skippedNotes: skippedNotes,
            stuckNotes: stuckNotes,
            finishMode: finishMode,
            createdAt: LearningEventV1.isoTimestamp()
        )
        history.insert(rec, at: 0)
        if let d = try? JSONEncoder().encode(Array(history.prefix(25))) {
            UserDefaults.standard.set(d, forKey: storageKey)
        }

        Task {
            let body: [String: Any] = [
                "subject": rec.subject,
                "title": rec.title,
                "plannedMinutes": rec.plannedMinutes,
                "actualMinutes": rec.actualMinutes,
                "scoreText": rec.scoreText,
                "skippedNotes": rec.skippedNotes,
                "stuckNotes": rec.stuckNotes,
                "finishMode": rec.finishMode,
                "paperMode": true
            ]
            _ = await TodayOSCoreMonitor.postJSON(path: "api/v3/examsim/submit", body: body, sync: sync, timeout: 5)
            saving = false
            GlobalToastCenter.shared.show("考场实录已保存（无伪造逐题耗时）")
            if openReviewAfter {
                AppRouter.shared.present(.examReview)
            } else {
                stepIndex = 0
            }
        }
    }

    private func loadHistory() {
        if let d = UserDefaults.standard.data(forKey: storageKey),
           let list = try? JSONDecoder().decode([PaperExamRecordV3].self, from: d) {
            history = list
        }
    }

    private func formatMMSS(_ sec: Int) -> String {
        String(format: "%02d:%02d", sec / 60, sec % 60)
    }
}

// MARK: - #22 考前 10 分钟口袋急救屏（全离线大字号 · 0 题海 · 0 分数排名 · 0 焦虑）

struct ExamEmergencyKitSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var reviewStore = ExamReviewV3Store.shared

    private let subjects = ["数学", "物理", "化学", "语文", "英语", "生物"]
    @State private var subject: String = "数学"

    private let coreFormulas: [String: [(String, String)]] = [
        "数学": [
            ("定义域优先", "对数真数 > 0、分母 ≠ 0、偶次根式 ≥ 0，求导/化简第一步先写定义域！"),
            ("解析几何直线设法", "设 x = my + t 可避免斜率不存在漏讨论；联立先验 Δ > 0。"),
            ("均值不等式三条件", "一正、二定、三相等，取等条件一定要代回验证。")
        ],
        "物理": [
            ("受力分析顺序", "一重二弹三摩擦，再看电场磁场安培力，画完立刻正交分解。"),
            ("动能定理避坑", "合外力做功 = ΔEk，注意摩擦力做功看路程不是位移。"),
            ("带电粒子磁场", "找圆心两步：作速度垂线 + 弦中垂线，半径 R = mv / (qB)。")
        ],
        "化学": [
            ("阿伏加德罗常数陷阱", "标况下水/SO3/苯不是气体；弱电解质电离与盐类水解会改变微粒数。"),
            ("离子方程式", "强酸强碱可溶盐拆，弱酸弱碱沉淀气体氧化物单质绝不拆。"),
            ("平衡移动", "勒夏特列只削弱不抵消，注意恒容充惰性气体平衡不移动。")
        ],
        "语文": [
            ("现代文客观题", "先划「绝对化/偷换概念/强加因果/未然当已然」四类高频设错词。"),
            ("文言文翻译", "留人名地名官职，补省略主语宾语，直译字字落实再润色。"),
            ("作文审题立意", "先找二元关系关键词，开头 120 字内亮明中心论点，绝不跑题。")
        ],
        "英语": [
            ("阅读细节题", "回原文定位同义替换，警惕原词照搬但偷换主语或范围的干扰项。"),
            ("语法填空动词", "先判断句子有无谓语：有谓语考虑非谓语（主动 ing / 被动 ed / 目的 to do）。"),
            ("读后续写", "紧扣所给两段首句，前段写冲突推进，后段回扣主题升华，字数宁多 10 词不欠。")
        ],
        "生物": [
            ("光合与呼吸区分", "看清纵坐标是「净光合（CO2 吸收）」还是「总光合（CO2 固定）」。"),
            ("遗传系谱图", "无中生有为隐性，有中生无为显性；伴 X 隐性母病子必病、女病父必病。"),
            ("实验设计原则", "对照原则、单一变量原则、等量且适宜，结论要紧扣因变量表述。")
        ]
    ]

    var body: some View {
        NavigationStack {
            LSPage(no: "SOS", en: "PRE-EXAM 10M", title: "考前 10 分钟口袋急救",
                   subtitle: "进考场前最后看 3 分钟：只看高频失因警钟与 3 条保命公式，不刷题不焦虑。",
                   sideTop: "OFFLINE", sideBottom: subject, back: false) {

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(subjects, id: \.self) { sub in
                            Button(sub) {
                                DSHaptics.tap()
                                subject = sub
                            }
                            .font(.system(size: 13, weight: subject == sub ? .bold : .medium))
                            .foregroundStyle(subject == sub ? Color.white : DS.Palette.text2)
                            .padding(.horizontal, DS.Layout.gutter)
                            .padding(.vertical, DS.Spacing.sm)
                            .background(subject == sub ? DS.Palette.subject(sub) : DS.Palette.card3)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                    }
                }

                // 1. 最近真实 Top 5 失因警钟
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: "ALARM · 你最近最容易掉进的坑", tag: "TOP 5")
                        let reasons = reviewStore.topRecentReasons(subject: subject, limit: 5)
                        if reasons.isEmpty {
                            Text("1. 审题慢 3 秒，圈出「不正确 / 取值范围 / 单位」\n2. 算完反代特值检验 1 遍\n3. 遇到 3 分钟没思路的题立刻标记跳过，先把会拿的分全攥手里")
                                .font(DS.Typography.reading)
                                .foregroundStyle(DS.Palette.text1)
                                .lineSpacing(6)
                        } else {
                            ForEach(Array(reasons.enumerated()), id: \.offset) { idx, item in
                                HStack {
                                    Text("\(idx + 1). \(item.tag)")
                                        .font(DS.Typography.body.weight(.semibold))
                                        .foregroundStyle(DS.Palette.warning)
                                    Spacer()
                                    Text("近期出现 \(item.count) 次")
                                        .font(DS.Typography.caption)
                                        .foregroundStyle(DS.Palette.text3)
                                }
                                .padding(.vertical, DS.Spacing.xxs)
                            }
                        }
                    }
                }

                // 2. 3 条核心防踩坑公式
                DSCard(padding: DS.Layout.gutter) {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        LSCardHeader(kicker: "CORE · \(subject)考前 3 条保命铁律", tag: "3 RULES")
                        ForEach(coreFormulas[subject] ?? [], id: \.0) { title, body in
                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                Text("▪ \(title)")
                                    .font(DS.Typography.body.weight(.bold))
                                    .foregroundStyle(DS.Palette.brass)
                                Text(body)
                                    .font(DS.Typography.reading)
                                    .foregroundStyle(DS.Palette.text1)
                                    .lineSpacing(4)
                            }
                            .padding(.vertical, DS.Spacing.xxs)
                        }
                    }
                }

                // 3. 稳心率呼吸引导
                Button {
                    DSHaptics.tap()
                    dismiss()
                    AppFlowCoordinator.shared.activeSheet = .breathCalm
                } label: {
                    Label("闭眼做 60 秒 4-6 呼吸稳心态，然后收好手机进考场", systemImage: "wind")
                        .font(DS.Typography.bodyStrong)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("进考场，加油") { dismiss() }
                        .foregroundStyle(DS.Palette.success)
                }
            }
        }
        .studyToneColorScheme()
    }
}
