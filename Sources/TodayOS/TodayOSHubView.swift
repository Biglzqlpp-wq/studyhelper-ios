import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// =========================================================================
// Today OS 2.1 — iOS 首页 4 合 1 引导卡 + 全量离线中枢（100% 离线可用）
// =========================================================================

struct TodayOSInlineBanner: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var os = TodayOSStore.shared

    @State private var swapIndex: Int = 0
    @State private var assistPrompt: String = ""
    @State private var assistFeedback: String = ""
    @State private var assistBusy: Bool = false
    @State private var assistRequest = UUID()
    @State private var showFullCenter: Bool = false
    @State private var start5Active: Bool = false
    @State private var start5SecLeft: Int = 300
    @State private var start5DoneSheet: Bool = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let ev = os.evaluateState()
        let dec = os.computeDecision(tasks: store.todayTasks())
        let pool = dec.core + dec.optional
        let nextPick = pool.isEmpty ? nil : pool[swapIndex % pool.count]

        VStack(alignment: .leading, spacing: DS.Spacing.control) {
            // 1. 欢迎回来无内疚重启横幅
            if os.showReturnBanner {
                DSCard(padding: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("欢迎回来 · 不用补完过去所有计划")
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.success)
                        Text("距离上次打开已过去 \(os.daysSinceLastVisit) 天，历史记录已安全保留，从今天的一个 5 分钟小步重新开始。")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text2)
                        HStack(spacing: DS.Spacing.sm) {
                            Button("5 分钟轻量重启") {
                                os.showReturnBanner = false
                                begin5MinStart(taskName: nextPick?.name ?? "5 分钟轻量启动")
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                            Button("知道了") { os.showReturnBanner = false }
                                .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }
            }

            // 2. 4 合 1 工作方式切换条
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "TODAY OS 2.1 · WORKSTYLE", tag: dec.scene.label)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(TodayWorkstyle.allCases) { ws in
                                let on = os.workstyle == ws
                                Button(ws.title) { os.setWorkstyle(ws) }
                                    .font(.system(size: 11.5, weight: on ? .bold : .medium))
                                    .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                                    .background(on ? DS.Palette.accent : DS.Palette.card3)
                                    .foregroundStyle(on ? Color.white : DS.Palette.text2)
                            }
                        }
                    }

                    // 状态条
                    HStack(spacing: DS.Spacing.sm) {
                        Text(ev.active.label)
                            .font(DS.Typography.micro.weight(.bold))
                            .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xxs)
                            .background(DS.Palette.accentSoft)
                            .foregroundStyle(DS.Palette.brass)
                        Text(ev.why)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(2)
                    }

                    // 私人助理输入栏（③ 模式展开）
                    if os.workstyle == .assist {
                        HStack(spacing: DS.Spacing.tight) {
                            TextField("说需求：如今晚剩25分钟、物理作业没写…", text: $assistPrompt)
                                .textFieldStyle(.plain)
                                .font(DS.Typography.body)
                                .padding(DS.Spacing.sm)
                                .background(DS.Palette.canvas)
                                .foregroundStyle(DS.Palette.text1)
                            Button(assistBusy ? "思考中…" : "安排") {
                                let q = assistPrompt
                                assistPrompt = ""
                                assistBusy = true
                                let hint = "本地规则保底：先做「\(nextPick?.name ?? "5 分钟基础题")」（预算 \(dec.budget) 分钟，23:00 前收笔）。"
                                let owner = store.spaceID, request = UUID()
                                assistRequest = request
                                Task {
                                    guard owner == store.spaceID, request == assistRequest else { return }
                                    let res = await os.askDeepSeekDirect(space: owner, role: .planner, question: q, fallbackHint: hint)
                                    guard owner == store.spaceID, request == assistRequest else { return }
                                    assistFeedback = res.text
                                    assistBusy = false
                                }
                            }
                            .disabled(assistBusy)
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        }
                        if !assistFeedback.isEmpty {
                            Text(assistFeedback).font(DS.Typography.caption).foregroundStyle(DS.Palette.brass)
                        }
                    }

                    // 5 分钟轻量倒计时条
                    if start5Active {
                        HStack {
                            Text("5 分钟轻量启动中 · 剩余 \(start5SecLeft / 60):\(String(format: "%02d", start5SecLeft % 60))")
                                .font(DS.Typography.small.monospaced().weight(.bold))
                                .foregroundStyle(DS.Palette.success)
                            Spacer()
                            Button("完成/提前结束") {
                                start5Active = false
                                os.logAction(mode: "5min", task: nextPick?.name ?? "轻量启动", durationMin: max(1, (300 - start5SecLeft) / 60), outcome: "done")
                                start5DoneSheet = true
                            }
                            .font(DS.Typography.micro.weight(.semibold))
                            .foregroundStyle(DS.Palette.brass)
                        }
                        .padding(DS.Spacing.sm).background(DS.Palette.canvas)
                    }

                    // 唯一优先任务 + 不知道下一步做什么
                    if let pk = nextPick {
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Text("推荐下一步：\(pk.name)")
                                .font(DS.Typography.caption.weight(.bold))
                                .foregroundStyle(DS.Palette.text1)
                            Text("约 \(pk.planMin) 分钟 · \(pk.reason)（\(pk.source)）")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text3)
                        }
                        .padding(DS.Spacing.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.canvas)
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        Button("5 分钟轻量启动") {
                            begin5MinStart(taskName: nextPick?.name ?? "5 分钟轻量启动")
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))

                        if os.workstyle == .suggest {
                            Button("换一个") { swapIndex += 1 }
                                .buttonStyle(LSButtonStyle(kind: .ghost))
                        }

                        NavigationLink {
                            TodayOSFullCenterView()
                        } label: {
                            Text(os.workstyle == .workbench ? "工作台全量中心 ›" : "状态/决策/手表 ›")
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }
                }
            }
        }
        .onChange(of: store.spaceID) { _, _ in
            assistPrompt = ""; assistFeedback = ""; assistBusy = false; assistRequest = UUID()
        }
        .onReceive(timer) { _ in
            guard start5Active else { return }
            if start5SecLeft > 0 { start5SecLeft -= 1 }
            else {
                start5Active = false
                os.logAction(mode: "5min", task: "5 分钟轻量启动", durationMin: 5, outcome: "done")
                start5DoneSheet = true
            }
        }
        .confirmationDialog("这一小步完成了，接下来？", isPresented: $start5DoneSheet, titleVisibility: .visible) {
            Button("延长 10 分钟继续学") {
                os.logAction(mode: "extend", task: "延长学习", durationMin: 10, outcome: "extended", restarted: true)
                start5SecLeft = 600; start5Active = true
            }
            Button("换下一个推荐任务") { swapIndex += 1 }
            Button("进入休息（不扣分）") { os.logAction(mode: "rest", task: "主动休息", durationMin: 5, outcome: "rest") }
            Button("暂时结束", role: .cancel) { }
        }
    }

    private func begin5MinStart(taskName: String) {
        start5SecLeft = 300
        start5Active = true
        os.logAction(mode: "5min", task: taskName, durationMin: 5, outcome: "started")
    }
}

// =========================================================================
// 全量离线中枢（6 大分区，断网 100% 可用）
// =========================================================================
struct TodayOSFullCenterView: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var os = TodayOSStore.shared

    @State private var tab: Int = 0
    @State private var watchEndpoint: String = "https://fxerly.asia"
    @State private var watchStatus: String = "支持本机离线协同与局域网/IPv6 同步"
    @State private var manualSleep: String = ""
    @State private var manualHr: String = ""
    @State private var manualAvail: String = ""

    // 多科成绩录入
    @State private var exName: String = ""
    @State private var exType: String = "正式月考"
    @State private var exGradeRank: String = ""
    @State private var exClassRank: String = ""
    @State private var exCohort: String = ""
    @State private var subScores: [String: String] = [:]
    @State private var subScaled: [String: String] = [:]
    @State private var subGradeRanks: [String: String] = [:]
    @State private var subClassRanks: [String: String] = [:]
    @State private var scoreMsg: String = ""

    // 成长里程碑 & Life Center
    @State private var msText: String = ""
    @State private var msKind: String = "学业突破"
    @State private var lcTab: String = "edu"
    @State private var lcDraft: String = ""
    @State private var lcMsg: String = ""

    // AI 五角色 & 生成参数配置
    @State private var aiRole: AIRoleKind = .tutor
    @State private var aiPromptDraft: String = ""
    @State private var aiConfigMsg: String = ""
    @State private var aiQuestion: String = ""
    @State private var aiReply: String = ""
    @State private var aiBusy: Bool = false
    @State private var aiRequest = UUID()
    @StateObject private var answerReader = AnswerReader()

    private let subjects = ["语文", "数学", "英语", "物理", "化学", "地理"]

    var body: some View {
        LSPage(no: "2.1", en: "TODAY OS", title: "全量离线中枢",
               subtitle: "状态感知 · 决策审计 · 多科成绩 · 效果归因 · 手表协同 · 14天自评（全量本地离线可用）。",
               sideTop: "OFFLINE", sideBottom: "READY", back: true) {

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
                    tabChip("01 状态/手表", 0)
                    tabChip("02 决策/审计", 1)
                    tabChip("03 多科成绩", 2)
                    tabChip("04 归因/自评", 3)
                    tabChip("05 AI/成本", 4)
                    tabChip("06 体检/生活", 5)
                }
            }

            switch tab {
            case 0: stateAndWatchSection
            case 1: decisionAndAuditSection
            case 2: multiScoreSection
            case 3: effectivenessAndSelfEvalSection
            case 4: aiRouterSection
            default: integrityAndLifeSection
            }
        }
        .onChange(of: store.spaceID) { _, _ in
            answerReader.stop()
            aiQuestion = ""; aiReply = ""; aiBusy = false; aiRequest = UUID()
        }
        .onDisappear { answerReader.stop() }
        .onAppear {
            os.recordPageVisit("today_os_center")
            manualSleep = os.stateSnap.sleepHours.map { String($0) } ?? ""
            manualAvail = os.stateSnap.availMin.map { String($0) } ?? ""
            lcDraft = (lcTab == "private") ? os.lifePrivate : (os.lifePublic[lcTab] ?? "")
        }
    }

    private func tabChip(_ title: String, _ idx: Int) -> some View {
        let on = tab == idx
        return Button(title) { tab = idx; os.recordPageVisit("center_tab_\(idx)") }
            .font(.system(size: 11.5, weight: on ? .bold : .medium))
            .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
            .background(on ? DS.Palette.accent : DS.Palette.card3)
            .foregroundStyle(on ? Color.white : DS.Palette.text2)
    }

    // MARK: 01 状态检测 + Apple Watch 协同
    private var stateAndWatchSection: some View {
        let ev = os.evaluateState()
        return VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "STATE ENGINE · 20秒轻量检测", tag: ev.active.label)
                    Text("所有主观项均可跳过，数据缺失不视为状态差，不做临床心理诊断。").font(DS.Typography.caption).foregroundStyle(DS.Palette.text3)

                    HStack {
                        Text("精力(1-5):").font(DS.Typography.caption).foregroundStyle(DS.Palette.text2)
                        ForEach(1...5, id: \.self) { v in
                            Button("\(v)") { os.saveState { $0.energy = ($0.energy == v) ? nil : v } }
                                .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                .background(os.stateSnap.energy == v ? DS.Palette.accent : DS.Palette.card3)
                                .foregroundStyle(.white)
                        }
                    }
                    HStack {
                        Text("心情(1-5):").font(DS.Typography.caption).foregroundStyle(DS.Palette.text2)
                        ForEach(1...5, id: \.self) { v in
                            Button("\(v)") { os.saveState { $0.mood = ($0.mood == v) ? nil : v } }
                                .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                .background(os.stateSnap.mood == v ? DS.Palette.accent : DS.Palette.card3)
                                .foregroundStyle(.white)
                        }
                    }
                    HStack(spacing: DS.Spacing.sm) {
                        TextField("睡眠(h)", text: $manualSleep).keyboardType(.decimalPad)
                            .padding(DS.Spacing.tight).background(DS.Palette.canvas)
                        TextField("可用(分)", text: $manualAvail).keyboardType(.numberPad)
                            .padding(DS.Spacing.tight).background(DS.Palette.canvas)
                        Button("保存") {
                            os.saveState {
                                $0.sleepHours = Double(manualSleep)
                                $0.availMin = Int(manualAvail)
                            }
                        }.buttonStyle(LSButtonStyle(kind: .primary))
                    }
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(StudyModeKind.allCases) { m in
                            Button(m.label) { os.saveState { $0.manualMode = m } }
                                .font(DS.Typography.micro)
                                .padding(.horizontal, DS.Spacing.tight).padding(.vertical, DS.Spacing.xs)
                                .background(os.stateSnap.manualMode == m ? DS.Palette.brass : DS.Palette.card3)
                                .foregroundStyle(os.stateSnap.manualMode == m ? Color.black : DS.Palette.text2)
                        }
                    }
                    Text(ev.why).font(DS.Typography.caption).foregroundStyle(DS.Palette.brass)
                }
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "APPLE WATCH · 健康与心率协同", tag: os.healthSnap != nil ? "已同步" : "待同步")
                    TextField("Win 端地址（局域网或 https://fxerly.asia）", text: $watchEndpoint)
                        .font(DS.Typography.caption).padding(DS.Spacing.tight).background(DS.Palette.canvas)
                    HStack(spacing: DS.Spacing.sm) {
                        TextField("心率 bpm(选填)", text: $manualHr).keyboardType(.numberPad)
                            .padding(DS.Spacing.tight).background(DS.Palette.canvas)
                        Button("读取手表并协同") {
                            Task { watchStatus = await os.fetchHealthKitAndSync(endpointBase: watchEndpoint) }
                        }.buttonStyle(LSButtonStyle(kind: .primary))
                        Button("推送手动值") {
                            Task { watchStatus = await os.syncHealthToServer(endpointBase: watchEndpoint, sleepHours: Double(manualSleep), restingHr: Double(manualHr), hr: Double(manualHr), hrv: nil) }
                        }.buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                    Text(watchStatus).font(DS.Typography.caption).foregroundStyle(DS.Palette.text3)
                }
            }
        }
    }

    // MARK: 02 决策引擎 + 离线纸质单 + 审计日志
    private var decisionAndAuditSection: some View {
        let dec = os.computeDecision(tasks: store.todayTasks())
        return VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "DECISION ENGINE · 双场景与保护", tag: "BUDGET \(dec.budget)m")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(StudySceneKind.allCases) { sc in
                                Button(sc.label) {
                                    os.scenePref = sc
                                    UserDefaults.standard.set(sc.rawValue, forKey: "fx.ios.scene.v1")
                                }
                                .font(DS.Typography.micro)
                                .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                .background(os.scenePref == sc ? DS.Palette.accent : DS.Palette.card3)
                                .foregroundStyle(.white)
                            }
                        }
                    }
                    Text("\(dec.scene.label)（\(dec.sceneWhy)）· 核心 \(dec.core.count) 项，可选 \(dec.optional.count) 项")
                        .font(DS.Typography.caption).foregroundStyle(DS.Palette.brass)

                    ForEach(dec.core) { it in
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            HStack {
                                Text(it.name).font(DS.Typography.small.weight(.semibold)).foregroundStyle(DS.Palette.text1)
                                Spacer()
                                Text("P=\(String(format: "%.2f", it.priority))·\(it.confidence)").font(DS.Typography.micro.monospaced()).foregroundStyle(DS.Palette.brass)
                            }
                            Text("\(it.subject) · \(it.planMin)分 · \(it.reason)｜\(it.factorsText)").font(DS.Typography.caption).foregroundStyle(DS.Palette.text3)
                            HStack(spacing: DS.Spacing.sm) {
                                Button("延后") { os.overrideTask(id: it.id, action: "deferred", name: it.name) }.font(DS.Typography.micro)
                                Button("跳过") { os.overrideTask(id: it.id, action: "skipped", name: it.name) }.font(DS.Typography.micro)
                                Button("完成补录") {
                                    os.overrideTask(id: it.id, action: "done", name: it.name)
                                    os.recordLearningEvent(type: "independent_correct", subject: it.subject, result: "correct", assisted: false)
                                }.font(DS.Typography.micro).foregroundStyle(DS.Palette.success)
                            }
                        }
                        .padding(DS.Spacing.sm).background(DS.Palette.canvas)
                    }

                    Button("复制离线纸质手写清单") {
                        let lines = ["【Today OS 离线纸质单 \(TodayOSStore.todayKey())】"] + dec.core.map { "[ ] \($0.name) (\($0.planMin)分)" }
                        #if canImport(UIKit)
                        UIPasteboard.general.string = lines.joined(separator: "\n")
                        #endif
                        os.pushAudit(kind: "OFFLINE_SYNC", summary: "导出离线纸质清单（\(dec.core.count) 项）")
                    }.buttonStyle(LSButtonStyle(kind: .ghost))
                }
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    LSCardHeader(kicker: "AUDIT LOG · 算法决策审计", tag: "\(os.auditLogs.count) 条")
                    if os.auditLogs.isEmpty {
                        Text("暂无审计记录，操作任务后自动生成可回放日志。").font(DS.Typography.caption).foregroundStyle(DS.Palette.text3)
                    } else {
                        ForEach(os.auditLogs.prefix(8)) { log in
                            Text("[\(log.at) · \(log.kind)] \(log.summary)")
                                .font(DS.Typography.micro).foregroundStyle(DS.Palette.text2)
                        }
                    }
                }
            }
        }
    }

    // MARK: 03 多科批量成绩（含校次/班次，完全离线）
    private var multiScoreSection: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "MULTI-SCORE · 多科批量录入（校次/班次）", tag: exType)
                    TextField("考试名（如 12月月考）", text: $exName).padding(DS.Spacing.tight).background(DS.Palette.canvas)
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(["正式月考", "摸底", "模拟卷", "日常练习"], id: \.self) { t in
                            Button(t) { exType = t }
                                .font(DS.Typography.micro).padding(.horizontal, DS.Spacing.tight).padding(.vertical, DS.Spacing.xs)
                                .background(exType == t ? DS.Palette.accent : DS.Palette.card3).foregroundStyle(.white)
                        }
                    }
                    HStack(spacing: DS.Spacing.tight) {
                        TextField("总校次", text: $exGradeRank).keyboardType(.numberPad).padding(DS.Spacing.tight).background(DS.Palette.canvas)
                        TextField("总班次", text: $exClassRank).keyboardType(.numberPad).padding(DS.Spacing.tight).background(DS.Palette.canvas)
                        TextField("总人数", text: $exCohort).keyboardType(.numberPad).padding(DS.Spacing.tight).background(DS.Palette.canvas)
                    }
                    ForEach(subjects, id: \.self) { sub in
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            HStack(spacing: DS.Spacing.tight) {
                                Text(sub).frame(width: 34, alignment: .leading).foregroundStyle(DS.Palette.brass).font(DS.Typography.small.weight(.bold))
                                TextField("得分(\(sub == "语文" || sub == "数学" || sub == "英语" ? "150" : "100"))", text: Binding(
                                    get: { subScores[sub] ?? "" },
                                    set: { subScores[sub] = $0 }
                                )).keyboardType(.decimalPad).font(DS.Typography.small).padding(DS.Spacing.xs).background(DS.Palette.canvas)
                                TextField("赋分", text: Binding(
                                    get: { subScaled[sub] ?? "" },
                                    set: { subScaled[sub] = $0 }
                                )).keyboardType(.decimalPad).font(DS.Typography.small).padding(DS.Spacing.xs).background(DS.Palette.canvas)
                                TextField("科校次", text: Binding(
                                    get: { subGradeRanks[sub] ?? "" },
                                    set: { subGradeRanks[sub] = $0 }
                                )).keyboardType(.numberPad).font(DS.Typography.small).padding(DS.Spacing.xs).background(DS.Palette.canvas)
                                TextField("科班次", text: Binding(
                                    get: { subClassRanks[sub] ?? "" },
                                    set: { subClassRanks[sub] = $0 }
                                )).keyboardType(.numberPad).font(DS.Typography.small).padding(DS.Spacing.xs).background(DS.Palette.canvas)
                            }
                        }
                    }
                    Button("保存已填科目（本机离线）") {
                        guard !exName.trimmingCharacters(in: .whitespaces).isEmpty else { scoreMsg = "先填考试名"; return }
                        var batch: [MultiScoreRecord] = []
                        for sub in subjects {
                            if let raw = subScores[sub]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty, let val = Double(raw) {
                                let full: Double = (sub == "语文" || sub == "数学" || sub == "英语") ? 150 : 100
                                batch.append(MultiScoreRecord(
                                    date: TodayOSStore.todayKey(), examName: exName, examType: exType,
                                    subject: sub, score: val, scaled: Double(subScaled[sub] ?? ""), full: full,
                                    gradeRank: Int(exGradeRank), classRank: Int(exClassRank), cohort: Int(exCohort),
                                    subGradeRank: Int(subGradeRanks[sub] ?? ""), subClassRank: Int(subClassRanks[sub] ?? "")
                                ))
                            }
                        }
                        if batch.isEmpty { scoreMsg = "至少填一科得分"; return }
                        os.addScores(batch)
                        subScores = [:]; subScaled = [:]; subGradeRanks = [:]; subClassRanks = [:]
                        scoreMsg = "已离线保存 \(batch.count) 科成绩"
                    }.buttonStyle(LSButtonStyle(kind: .primary))
                    if !scoreMsg.isEmpty { Text(scoreMsg).font(DS.Typography.caption).foregroundStyle(DS.Palette.success) }
                }
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    LSCardHeader(kicker: "RECORDS · 分口径成绩档案", tag: "\(os.scores.count) 条")
                    ForEach(os.scores.prefix(15)) { sc in
                        HStack {
                            Text("[\(sc.examType)] \(sc.subject) \(sc.examName)")
                                .font(DS.Typography.small).foregroundStyle(DS.Palette.text1)
                            Spacer()
                            let gr = sc.subGradeRank ?? sc.gradeRank
                            let cr = sc.subClassRank ?? sc.classRank
                            let scTxt = sc.scaled != nil ? "\(Int(sc.score))(赋\(Int(sc.scaled!)))" : "\(Int(sc.score))"
                            Text("\(scTxt)/\(Int(sc.full))" + (gr != nil ? " 校\(gr!)" : "") + (cr != nil ? " 班\(cr!)" : ""))
                                .font(DS.Typography.micro.monospaced()).foregroundStyle(DS.Palette.brass)
                        }
                    }
                }
            }
        }
    }

    // MARK: 04 学习效果归因 + 三维成长 + 14-Day 自我评估
    private var effectivenessAndSelfEvalSection: some View {
        let evts = os.learningEvents
        let indep = evts.filter { !$0.assisted }
        let indepOk = indep.filter { $0.result == "correct" || $0.type == "spaced_correct" || $0.type == "independent_correct" }
        let startCnt = os.actionLogs.count
        let doneCnt = os.actionLogs.filter { $0.outcome == "done" || $0.outcome == "extended" }.count
        return VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "REVIEW & EFFECTIVENESS · 独立证据与归因", tag: "\(evts.count) EVENTS")
                    HStack(spacing: DS.Spacing.sm) {
                        Button("记一次独立重做答对") { os.recordLearningEvent(type: "spaced_correct", subject: "综合", result: "correct", assisted: false) }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                        Button("记一次看答案重做") { os.recordLearningEvent(type: "redo_after_answer", subject: "综合", result: "assisted", assisted: true) }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                    Text(indep.count >= 3
                         ? "独立练习样本 \(indep.count) 条 · 独立正确率 \(Int(Double(indepOk.count)/Double(indep.count)*100))%（仅相关性参考，不误判因果）"
                         : "数据不足（当前独立样本 \(indep.count) 条，少于 3 条不出结论，绝不展示虚假先验分）")
                        .font(DS.Typography.caption).foregroundStyle(DS.Palette.brass)
                }
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    LSCardHeader(kicker: "14-DAY SELF-EVALUATION · 产品自我评估", tag: "无假分")
                    Text("1. 实际学习收益：\(indep.count >= 5 ? "独立正确 \(Int(Double(indepOk.count)/Double(indep.count)*100))%" : "数据不足")").font(DS.Typography.caption)
                    Text("2. 任务启动成功率：\(startCnt >= 5 ? "\(Int(Double(doneCnt)/Double(startCnt)*100))%（\(doneCnt)/\(startCnt)）" : "数据不足")").font(DS.Typography.caption)
                    Text("3. 休息与恢复次数：\(os.actionLogs.filter { $0.outcome == "rest" }.count) 次（休息不扣分）").font(DS.Typography.caption)
                    Text("4. 成长里程碑：\(os.milestones.count) 条").font(DS.Typography.caption)
                }.foregroundStyle(DS.Palette.text2)
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "GROWTH TIMELINE · 长期成长档案", tag: "\(os.milestones.count) ITEMS")
                    HStack {
                        TextField("记录一个真实突破或兴趣成果…", text: $msText).padding(DS.Spacing.tight).background(DS.Palette.canvas)
                        Button("记入") { os.addMilestone(kind: msKind, text: msText); msText = "" }
                            .buttonStyle(LSButtonStyle(kind: .primary))
                    }
                    ForEach(os.milestones.prefix(6)) { m in
                        Text("[\(m.date) · \(m.kind)] \(m.text)").font(DS.Typography.caption).foregroundStyle(DS.Palette.text2)
                    }
                }
            }
        }
    }

    // MARK: 05 AI 五角色 + 成本与质量管理
    private var aiRouterSection: some View {
        let m = os.aiMetrics
        return DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "AI ROLES & MODEL ROUTER", tag: m.route.uppercased())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(AIRoleKind.allCases) { r in
                            Button(r.title) { aiRole = r }
                                .font(DS.Typography.micro).padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                .background(aiRole == r ? DS.Palette.accent : DS.Palette.card3).foregroundStyle(.white)
                        }
                    }
                }
                Text("今日调用 \(m.calls) · 估算 \(m.tokens) tok (¥\(String(format: "%.4f", m.costYuan))) · 降级 \(m.fallbacks) · 好评 \(m.up)/\(m.up + m.down)")
                    .font(DS.Typography.micro.monospaced()).foregroundStyle(DS.Palette.brass)
                HStack(spacing: DS.Spacing.tight) {
                    ForEach(["auto", "deepseek", "local_only"], id: \.self) { rt in
                        Button(rt == "local_only" ? "¥0 离线" : rt) { os.setAIRoute(rt) }
                            .font(DS.Typography.micro).padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                            .background(m.route == rt ? DS.Palette.brass : DS.Palette.card3)
                            .foregroundStyle(m.route == rt ? Color.black : DS.Palette.text2)
                    }
                }
                DeepSeekKeySettings(space: store.spaceID).id(store.spaceID)
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("生成参数 & 自定义规则（预设：\(os.aiGenConfig.presetName)）")
                        .font(DS.Typography.micro.weight(.semibold)).foregroundStyle(DS.Palette.brass)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(["默认学习", "长文创作", "极简直答", "自定义"], id: \.self) { pn in
                                Button(pn) {
                                    os.applyAIPreset(pn)
                                    aiPromptDraft = os.aiGenConfig.customSystemPrompt
                                    aiConfigMsg = "已切换预设：\(pn)"
                                }
                                .font(DS.Typography.micro).padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                .background(os.aiGenConfig.presetName == pn ? DS.Palette.accent : DS.Palette.card3)
                                .foregroundStyle(.white)
                            }
                        }
                    }
                    HStack(spacing: DS.Spacing.tight) {
                        Text("模型:").font(DS.Typography.micro).foregroundStyle(DS.Palette.text3)
                        ForEach(["deepseek-chat", "deepseek-reasoner"], id: \.self) { mdl in
                            Button(StudyChatOptions.label(mdl)) {
                                os.updateAIGenConfig { $0.model = mdl }
                            }
                            .font(DS.Typography.micro).padding(.horizontal, DS.Spacing.tight).padding(.vertical, DS.Spacing.xxs)
                            .background(os.aiGenConfig.model == mdl ? DS.Palette.brass : DS.Palette.card3)
                            .foregroundStyle(os.aiGenConfig.model == mdl ? Color.black : DS.Palette.text2)
                        }
                        Spacer()
                        }
                        HStack(spacing: DS.Spacing.tight) {
                        Text("上限").font(DS.Typography.micro).foregroundStyle(DS.Palette.text3)
                        ForEach([900, 2048, 4096, 8192], id: \.self) { tk in
                            Button("\(tk)") {
                                os.updateAIGenConfig { $0.maxTokens = tk }
                            }
                            .font(DS.Typography.micro.monospaced()).padding(.horizontal, DS.Spacing.xs).padding(.vertical, DS.Spacing.xxs)
                            .background(os.aiGenConfig.maxTokens == tk ? DS.Palette.brass : DS.Palette.card3)
                            .foregroundStyle(os.aiGenConfig.maxTokens == tk ? Color.black : DS.Palette.text2)
                        }
                    }
                    if os.aiGenConfig.model == StudyChatOptions.reasoning {
                        Picker("推理强度", selection: Binding(
                            get: { StudyChatOptions.effort(os.aiGenConfig.model, os.aiGenConfig.reasoningEffort) },
                            set: { value in os.updateAIGenConfig { $0.reasoningEffort = value } }
                        )) {
                            ForEach(StudyChatOptions.strengths.indices, id: \.self) { index in
                                Text("推理 " + StudyChatOptions.strengthNames[index]).tag(StudyChatOptions.strengths[index])
                            }
                        }.pickerStyle(.segmented)
                    } else {
                    HStack(spacing: DS.Spacing.sm) {
                        Text(String(format: "温度 %.1f", os.aiGenConfig.temperature))
                            .font(DS.Typography.micro.monospaced()).foregroundStyle(DS.Palette.text2).frame(width: 56, alignment: .leading)
                        Slider(value: Binding(
                            get: { os.aiGenConfig.temperature },
                            set: { val in os.updateAIGenConfig { $0.temperature = (val * 10).rounded() / 10 } }
                        ), in: 0.0...1.5, step: 0.1)
                    }
                    HStack(spacing: DS.Spacing.sm) {
                        Text(String(format: "TopP %.2f", os.aiGenConfig.topP))
                            .font(DS.Typography.micro.monospaced()).foregroundStyle(DS.Palette.text2).frame(width: 56, alignment: .leading)
                        Slider(value: Binding(
                            get: { os.aiGenConfig.topP },
                            set: { val in os.updateAIGenConfig { $0.topP = (val * 20).rounded() / 20 } }
                        ), in: 0.1...1.0, step: 0.05)
                    }
                    }
                    Toggle(isOn: Binding(
                        get: { os.aiGenConfig.overrideDefaultPrompt },
                        set: { v in os.updateAIGenConfig { $0.overrideDefaultPrompt = v; $0.presetName = "自定义" } }
                    )) {
                        Text("用自定义 System Prompt 替换默认学习人设").font(DS.Typography.micro).foregroundStyle(DS.Palette.text2)
                    }.toggleStyle(.switch)
                    TextEditor(text: $aiPromptDraft)
                        .frame(minHeight: 64, maxHeight: 110)
                        .scrollContentBackground(.hidden)
                        .background(DS.Palette.canvas)
                        .foregroundStyle(DS.Palette.text1)
                        .font(DS.Typography.micro)
                        .onAppear {
                            if aiPromptDraft.isEmpty { aiPromptDraft = os.aiGenConfig.customSystemPrompt }
                        }
                    HStack(spacing: DS.Spacing.sm) {
                        Button("保存规则") {
                            os.updateAIGenConfig {
                                $0.customSystemPrompt = aiPromptDraft
                                $0.presetName = "自定义"
                            }
                            aiConfigMsg = "已保存本机规则（上限 \(os.aiGenConfig.maxTokens) tok）"
                        }.buttonStyle(LSButtonStyle(kind: .ghost))
                        Button("重置默认") {
                            os.resetAIGenConfig()
                            aiPromptDraft = ""
                            aiConfigMsg = "已恢复默认生成参数"
                        }.buttonStyle(LSButtonStyle(kind: .ghost))
                        if !aiConfigMsg.isEmpty {
                            Text(aiConfigMsg).font(DS.Typography.micro).foregroundStyle(DS.Palette.success)
                        }
                    }
                }.padding(DS.Spacing.sm).background(DS.Palette.card3.opacity(0.45))
                HStack {
                    TextField("输入问题（自动脱敏手机号/证件号/邮箱）", text: $aiQuestion).padding(DS.Spacing.tight).background(DS.Palette.canvas)
                    Button(aiBusy ? "发送中…" : "发送") {
                        answerReader.stop()
                        let q = aiQuestion
                        aiReply = ""
                        aiQuestion = ""
                        aiBusy = true
                        let owner = store.spaceID, request = UUID()
                        aiRequest = request
                        Task {
                            guard owner == store.spaceID, request == aiRequest else { return }
                            let res = await os.askDeepSeekDirect(space: owner, role: aiRole, question: q)
                            guard owner == store.spaceID, request == aiRequest else { return }
                            aiReply = (res.isOnline ? "" : "> 本机离线回答\n\n") + res.text
                            aiBusy = false
                        }
                    }.disabled(aiBusy).buttonStyle(LSButtonStyle(kind: .primary))
                }
                if !aiReply.isEmpty {
                    StudyAnswerView(text: aiReply).padding(DS.Spacing.sm).background(DS.Palette.card3)
                        AnswerPlayback(reader: answerReader, id: aiRequest, text: aiReply)
                    HStack {
                        Button("👍 有用") { os.recordAIFeedback(up: true) }.font(DS.Typography.micro)
                        Button("👎 不太准") { os.recordAIFeedback(up: false) }.font(DS.Typography.micro)
                    }
                }
            }
        }
    }

    // MARK: 06 数据可信度中心 + Life Center（私人日记独立隔离）
    private var integrityAndLifeSection: some View {
        VStack(spacing: DS.Spacing.md) {
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    LSCardHeader(kicker: "DATA INTEGRITY CENTER · 只读体检", tag: "READ ONLY")
                    Text("• 多科成绩记录：\(os.scores.count) 条（绝不擅自改动原始记录）").font(DS.Typography.caption)
                    Text("• 知识掌握样本：\(os.learningEvents.count) 条（\(os.learningEvents.count >= 5 ? "可信" : "样本不足")）").font(DS.Typography.caption)
                    Text("• 健康协同状态：\(os.healthSnap != nil ? "已同步 \(os.healthSnap!.syncedAt)" : "待同步")").font(DS.Typography.caption)
                    Text("• 私人日记隔离：独立存储在 fx.ios.life_private.v1，不进入 AI 上下文").font(DS.Typography.caption).foregroundStyle(DS.Palette.success)
                }.foregroundStyle(DS.Palette.text2)
            }

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "LIFE CENTER · 个人成长中心", tag: lcTab == "private" ? "严格隔离" : "可选")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach([("edu", "升学事务"), ("longterm", "长期发展"), ("private", "私人记录(隔离)"), ("support", "现实支持"), ("hobby", "兴趣生活")], id: \.0) { k, lbl in
                                Button(lbl) {
                                    lcTab = k
                                    lcDraft = (k == "private") ? os.lifePrivate : (os.lifePublic[k] ?? "")
                                }
                                .font(DS.Typography.micro).padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                                .background(lcTab == k ? DS.Palette.accent : DS.Palette.card3).foregroundStyle(.white)
                            }
                        }
                    }
                    TextEditor(text: $lcDraft)
                        .frame(minHeight: 84)
                        .scrollContentBackground(.hidden)
                        .background(DS.Palette.canvas)
                        .foregroundStyle(DS.Palette.text1)
                        .font(DS.Typography.body)
                    HStack {
                        Button("保存本栏（本机离线）") {
                            os.saveLife(tab: lcTab, text: lcDraft)
                            lcMsg = lcTab == "private" ? "已隔离保存至私人区" : "已保存"
                        }.buttonStyle(LSButtonStyle(kind: .primary))
                        if !lcMsg.isEmpty { Text(lcMsg).font(DS.Typography.caption).foregroundStyle(DS.Palette.success) }
                    }
                }
            }
        }
    }
}
