import SwiftUI

/// 首页：Today OS 1.1 单一状态源指挥中心（极简 4 块，鼓励快进快出开始学习）。
struct OverviewPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var os = TodayOSStore.shared
    @ObservedObject private var plannerV3 = LocalPlannerV3Store.shared
    @ObservedObject private var core = TodayOSCoreMonitor.shared

    @State private var swapIndex: Int = 0
    @State private var showAllTasks: Bool = false
    @State private var showStatusSheet: Bool = false
    @State private var showDecideSheet: Bool = false
    @State private var showRescheduleSheet: Bool = false
    @State private var reschedulePreview: ReschedulePreviewV3?
    @State private var previewBusy: Bool = false

    // 5 分钟轻量启动状态
    @State private var start5Active: Bool = false
    @State private var start5SecLeft: Int = 300
    @State private var start5DoneSheet: Bool = false

    // Today OS 3.0 统一 tell_me 状态
    @State private var assistPrompt: String = ""
    @State private var assistReply: String = ""
    @State private var assistResult: TodayOSTellResult?
    @State private var assistBusy: Bool = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var tasks: [PlanTask] { store.todayTasks() }
    private var doneTasks: [PlanTask] { tasks.filter { store.status(for: $0.id) == "done" } }
    private var pendingTasks: [PlanTask] { tasks.filter { store.status(for: $0.id) != "done" } }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        if h < 11 { return "上午好" }
        if h < 14 { return "中午好" }
        if h < 18 { return "下午好" }
        return "晚上好"
    }

    private var headDate: String {
        TaskDate.taskKey(for: Date()).replacingOccurrences(of: ".", with: " / ")
    }

    private var headWeekday: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEE"
        return f.string(from: Date()).uppercased()
    }

    var body: some View {
        let ev = os.evaluateState()
        let dec = os.computeDecision(tasks: tasks)
        let activePending = pendingTasks
        let heroTask: PlanTask? = activePending.isEmpty ? nil : activePending[swapIndex % activePending.count]
        let isRecovery = ev.active == .recovery

        LSPage(no: "01", en: "TODAY", title: greeting,
               subtitle: "\(dec.scene.label) · 建议预算 \(dec.budget) 分钟",
               sideTop: headDate, sideBottom: headWeekday, back: false) {

            // 1. 顶部单一模式与双机连接状态条
            HStack(spacing: 8) {
                Button {
                    DSHaptics.tap()
                    showStatusSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(core.status.isNodeV3 ? DS.Palette.success : DS.Palette.brass)
                            .frame(width: 7, height: 7)
                        Text(plannerV3.energy.shortLabel)
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(plannerV3.energy.tint)
                        Text("·")
                            .foregroundStyle(DS.Palette.text4)
                        Text(core.status.badgeText)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text2)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("状态 ›")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.tap()
                    AppFlowCoordinator.shared.activeSheet = .qrPair
                } label: {
                    Image(systemName: core.status.isNodeV3 ? "desktopcomputer" : "qrcode.viewfinder")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(core.status.isNodeV3 ? DS.Palette.success : DS.Palette.brass)
                        .frame(width: 44, height: 44)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("扫码或寻机连接电脑")
            }

            // 1.5 Today OS 3.0 统一 tell_me 指挥框（含 #12 免弹窗 PasteButton + ?秒搜 + 可执行直达行动按钮）
            DSCard(padding: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("TELL ME · 告诉我目标，或输入 ?关键词 秒搜")
                            .font(DS.Typography.label)
                            .tracking(1.0)
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        PasteButton(payloadType: String.self) { items in
                            if let pasted = items.first?.trimmingCharacters(in: .whitespacesAndNewlines), !pasted.isEmpty {
                                assistPrompt = pasted
                                runTellMe(pasted, budget: plannerV3.budgetMinutes)
                            }
                        }
                        .labelStyle(.iconOnly)
                        .tint(DS.Palette.brass)
                    }
                    HStack(spacing: 8) {
                        TextField("如「?柯西不等式」「今晚剩 60 分钟有点累」", text: $assistPrompt)
                            .font(DS.Typography.body)
                            .padding(10)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                            .foregroundStyle(DS.Palette.text1)
                            .submitLabel(.go)
                            .onSubmit {
                                let q = assistPrompt
                                assistPrompt = ""
                                runTellMe(q, budget: plannerV3.budgetMinutes)
                            }
                        Button(assistBusy ? "…" : "分流") {
                            let q = assistPrompt
                            assistPrompt = ""
                            runTellMe(q, budget: plannerV3.budgetMinutes)
                        }
                        .disabled(assistBusy)
                        .frame(minHeight: 44)
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    }
                    if let result = assistResult {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("[\(result.executionTier)] \(result.suggestion)")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text2)
                                .fixedSize(horizontal: false, vertical: true)
                            Button {
                                DSHaptics.tap()
                                AppFlowCoordinator.shared.routeTellIntent(result.targetIntent, query: result.searchQuery)
                            } label: {
                                HStack {
                                    Text(result.actionLabel)
                                        .font(DS.Typography.caption.weight(.bold))
                                    Spacer()
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 11, weight: .bold))
                                }
                                .foregroundStyle(DS.Palette.text1)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 40)
                                .background(DS.Palette.accent.opacity(0.22))
                                .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(DS.Palette.canvas)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                }
            }

            // 1.8 Today OS 3.0 预算与精力档战情条（手动三档 + 超载预警 + 可撤销动态重排 + 呼吸减压）
            plannerV3ControlCard(pendingMinutes: plannerV3.totalPendingMinutes(tasks: tasks, store: store))

            // 2. 全屏唯一 Hero 主行动卡（欢迎回来就地替换，绝不叠两张重点卡）
            DSHeroCard(accent: os.showReturnBanner ? DS.Palette.success : DS.Palette.accent) {
                if os.showReturnBanner {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("WELCOME BACK · 恢复重启")
                            .font(DS.Typography.label)
                            .tracking(1.4)
                            .foregroundStyle(DS.Palette.success)
                        Text("欢迎回来，不用补完过去所有计划")
                            .font(DS.Typography.heroTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Text("距离上次打开已过 \(os.daysSinceLastVisit) 天，历史记录已安全保留。今天只需完成 1 个 5 分钟小步。")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                        HStack(spacing: 10) {
                            Button {
                                DSHaptics.tap()
                                os.showReturnBanner = false
                                begin5MinStart(taskName: heroTask?.name ?? "5 分钟轻量重启")
                            } label: {
                                Text("▶ 5 分钟轻量重启")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))

                            Button("知道了") {
                                os.showReturnBanner = false
                            }
                            .frame(minHeight: 44)
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(heroTask != nil ? "NEXT PRIORITY · 下一步行动" : "ALL CLEAR · 今日核心已清空")
                                .font(DS.Typography.label)
                                .tracking(1.4)
                                .foregroundStyle(DS.Palette.brass)
                            Spacer()
                            if let min = heroTask?.plannedMinutes {
                                Text("\(min) MIN")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text3)
                            }
                        }

                        if start5Active {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(String(format: "%02d:%02d", start5SecLeft / 60, start5SecLeft % 60))
                                    .font(DS.Typography.numericLarge)
                                    .foregroundStyle(DS.Palette.brass)
                                Text(heroTask?.name ?? "5 分钟轻量专注")
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                                    .lineLimit(2)
                                Spacer()
                            }
                            HStack(spacing: 10) {
                                Button("完成这一步") {
                                    DSHaptics.success()
                                    start5Active = false
                                    os.logAction(mode: "5min", task: heroTask?.name ?? "5 分钟启动", durationMin: 5, outcome: "done")
                                    if let t = heroTask { store.toggleTaskDone(t) }
                                    start5DoneSheet = true
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .buttonStyle(LSButtonStyle(kind: .primary))

                                Button("暂缓") { start5Active = false }
                                    .frame(minHeight: 44)
                                    .buttonStyle(LSButtonStyle(kind: .ghost))
                            }
                        } else {
                            Text(heroTask?.name ?? "今天的核心任务已完成，可以休息或做 3 道轻练习")
                                .font(DS.Typography.heroTitle)
                                .foregroundStyle(DS.Palette.text1)
                                .fixedSize(horizontal: false, vertical: true)

                            if let slot = heroTask?.slot, !slot.isEmpty {
                                Text("时段：\(slot) · 与下方今日清单同步")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text3)
                            }

                            HStack(spacing: 10) {
                                if let t = heroTask {
                                    Button {
                                        DSHaptics.tap()
                                        begin5MinStart(taskName: t.name)
                                    } label: {
                                        Text("▶ 立即 5 分钟起步")
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                    }
                                    .buttonStyle(LSButtonStyle(kind: .primary))

                                    if activePending.count > 1 {
                                        Button("换一个") {
                                            DSHaptics.tap()
                                            swapIndex += 1
                                        }
                                        .frame(minHeight: 44)
                                        .buttonStyle(LSButtonStyle(kind: .ghost))
                                    }
                                } else {
                                    NavigationLink {
                                        ExamWorkshopPage()
                                    } label: {
                                        Text("去试卷工坊练 3 题")
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                    }
                                    .buttonStyle(LSButtonStyle(kind: .primary))
                                }
                            }
                        }

                        // 私人助理模式内联输入
                        if os.workstyle == .assist {
                            Divider().overlay(DS.Palette.separator)
                            HStack(spacing: 8) {
                                TextField("说需求：如今晚剩 25 分钟、物理先补受力…", text: $assistPrompt)
                                    .font(DS.Typography.body)
                                    .padding(10)
                                    .background(DS.Palette.canvas)
                                    .foregroundStyle(DS.Palette.text1)
                                Button(assistBusy ? "…" : "安排") {
                                    let q = assistPrompt
                                    assistPrompt = ""
                                    assistBusy = true
                                    let hint = "先做「\(heroTask?.name ?? "5 分钟基础题")」（预算 \(dec.budget) 分钟）。"
                                    Task {
                                        let res = await os.askDeepSeekDirect(role: .planner, question: q, fallbackHint: hint)
                                        assistReply = res.text
                                        assistBusy = false
                                    }
                                }
                                .disabled(assistBusy)
                                .frame(minHeight: 44)
                                .buttonStyle(LSButtonStyle(kind: .ghost))
                            }
                            if !assistReply.isEmpty {
                                Text(assistReply)
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(DS.Palette.text2)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(DS.Palette.canvas)
                            }
                        }
                    }
                }
            }

            // 3. 今日核心清单（恢复模式仅显 1 项保底，正常显核心 3 项，其余折叠）
            LSSection(index: "01",
                      title: isRecovery ? "今日保底（低负荷模式）" : "今日核心清单",
                      trailing: "\(doneTasks.count)/\(tasks.count)")

            VStack(spacing: 0) {
                if tasks.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("今天还没有排入计划任务")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                        Text("保底建议：独立重做 1 道旧错题或默写 10 个核心词（5 分钟）。")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                } else {
                    let limit = isRecovery ? 1 : (showAllTasks ? tasks.count : 3)
                    let shown = Array(tasks.prefix(limit))
                    ForEach(shown) { task in
                        let st = store.status(for: task.id)
                        let locked = plannerV3.isLocked(task.id)
                        HStack(spacing: 6) {
                            Button {
                                DSHaptics.tap()
                                store.toggleTaskDone(task)
                            } label: {
                                TaskSummaryRow(task: task, status: st)
                                    .padding(.leading, 12)
                                    .padding(.vertical, 6)
                                    .frame(minHeight: 48)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if st != "done" {
                                Button {
                                    DSHaptics.tap()
                                    plannerV3.toggleLock(task.id)
                                    GlobalToastCenter.shared.show(locked ? "已解锁任务，重排时允许顺延" : "已锁定（🔒），动态重排时将优先保留")
                                } label: {
                                    Image(systemName: locked ? "lock.fill" : "lock.open")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(locked ? DS.Palette.brass : DS.Palette.text4)
                                        .frame(width: 40, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(locked ? "取消锁定" : "锁定必做项")
                            }
                        }
                        .background(DS.Palette.card)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                    if !isRecovery && tasks.count > 3 {
                        LSExpandRow(title: showAllTasks ? "收起多余任务" : "查看全部今日任务",
                                    count: showAllTasks ? nil : tasks.count - 3,
                                    expanded: showAllTasks) {
                            showAllTasks.toggle()
                        }
                        .padding(.horizontal, 10)
                        .background(DS.Palette.card)
                    }
                }
            }

            // 4. 低权重帮选入口（不知道做什么？底部弹 Sheet，不跳聊天）
            Button {
                DSHaptics.tap()
                showDecideSheet = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14))
                        .foregroundStyle(DS.Palette.brass)
                    Text("不知道下一步做什么？让系统帮我选")
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text2)
                    Spacer()
                    Text("DECIDE ›")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .refreshable { await sync.syncNow(reason: "refresh") }
        .onAppear {
            if store.hasData { Task { await sync.syncNow(reason: "home-appear") } }
            Task { await core.refreshCoreStatus(sync: sync) }
        }
        .onReceive(ticker) { _ in
            guard start5Active else { return }
            if start5SecLeft > 0 { start5SecLeft -= 1 }
            else {
                start5Active = false
                DSHaptics.success()
                os.logAction(mode: "5min", task: "5 分钟轻量启动", durationMin: 5, outcome: "done")
                start5DoneSheet = true
            }
        }
        .confirmationDialog("这一小步完成了，接下来？", isPresented: $start5DoneSheet, titleVisibility: .visible) {
            Button("延长 10 分钟继续学") {
                os.logAction(mode: "extend", task: "延长学习", durationMin: 10, outcome: "extended", restarted: true)
                start5SecLeft = 600
                start5Active = true
            }
            Button("换下一个任务") { swapIndex += 1 }
            Button("正常结束休息（不扣分）") {
                os.logAction(mode: "rest", task: "主动休息", durationMin: 5, outcome: "rest")
            }
            Button("关闭", role: .cancel) { }
        }
        .sheet(isPresented: $showStatusSheet) {
            TodayStatusSheet()
                .environmentObject(store)
                .environmentObject(sync)
        }
        .sheet(isPresented: $showDecideSheet) {
            TodayQuickDecideSheet(heroName: heroTask?.name ?? "独立重做 1 道旧错题", budget: dec.budget)
        }
        .sheet(isPresented: $showRescheduleSheet) {
            if let preview = reschedulePreview {
                ReschedulePreviewSheet(preview: preview) {
                    Task {
                        _ = await plannerV3.applyReschedule(preview, store: store, sync: sync)
                        showRescheduleSheet = false
                    }
                }
            }
        }
    }

    private func runTellMe(_ q: String, budget: Int) {
        assistBusy = true
        Task {
            let r = await TodayOSBrainClient.routeTellMe(text: q, sync: sync, fallbackBudget: budget)
            assistResult = r
            assistReply = "[\(r.executionTier)] \(r.suggestion)"
            assistBusy = false
            if r.targetIntent == "search", !r.searchQuery.isEmpty {
                AppFlowCoordinator.shared.openSearch(query: r.searchQuery)
            }
        }
    }

    @ViewBuilder
    private func plannerV3ControlCard(pendingMinutes: Int) -> some View {
        let overloaded = pendingMinutes > plannerV3.budgetMinutes && pendingMinutes > 0
        DSCard(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("BUDGET & ENERGY · 今日预算与精力档")
                        .font(DS.Typography.label)
                        .tracking(1.0)
                        .foregroundStyle(overloaded ? DS.Palette.warning : DS.Palette.brass)
                    Spacer()
                    Text("待办 \(pendingMinutes)m / 预算 \(plannerV3.budgetMinutes)m")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(overloaded ? DS.Palette.warning : DS.Palette.text2)
                }

                // 手动精力三档（不强绑 HealthKit）
                HStack(spacing: 6) {
                    ForEach(EnergyLevelV3.allCases) { level in
                        let selected = plannerV3.energy == level
                        Button {
                            DSHaptics.tap()
                            plannerV3.selectEnergy(level)
                        } label: {
                            Text(level.shortLabel)
                                .font(.system(size: 11.5, weight: selected ? .bold : .medium))
                                .foregroundStyle(selected ? Color.black : DS.Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(selected ? level.tint : DS.Palette.card3)
                                .overlay(Rectangle().stroke(selected ? level.tint : DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        DSHaptics.tap()
                        previewBusy = true
                        Task {
                            let p = await plannerV3.previewReschedule(tasks: tasks, store: store, sync: sync)
                            reschedulePreview = p
                            previewBusy = false
                            showRescheduleSheet = true
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: overloaded ? "exclamationmark.triangle.fill" : "slider.horizontal.3")
                            Text(previewBusy ? "测算中…" : (overloaded ? "已超载 \(pendingMinutes - plannerV3.budgetMinutes)m · 预览重排" : "预览动态重排 Diff"))
                        }
                        .font(DS.Typography.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(LSButtonStyle(kind: overloaded ? .primary : .ghost))
                    .disabled(previewBusy || pendingTasks.isEmpty)

                    if plannerV3.canUndo {
                        Button("撤销重排") {
                            DSHaptics.tap()
                            Task { _ = await plannerV3.undoLastReschedule(store: store, sync: sync) }
                        }
                        .font(DS.Typography.caption.weight(.semibold))
                        .frame(minHeight: 40)
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    } else if plannerV3.energy == .low {
                        Button {
                            DSHaptics.tap()
                            AppFlowCoordinator.shared.activeSheet = .breathCalm
                        } label: {
                            Label("60s 呼吸", systemImage: "wind")
                                .font(DS.Typography.caption.weight(.semibold))
                                .frame(minHeight: 40)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }
            }
        }
    }

    private func begin5MinStart(taskName: String) {
        start5SecLeft = 300
        start5Active = true
        os.logAction(mode: "5min", task: taskName, durationMin: 5, outcome: "started")
    }
}

// MARK: - 顶部模式与状态展开面板（主观自评与健康数据明确分界）

private struct TodayStatusSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var os = TodayOSStore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    workstyleBlock
                    subjectiveStateBlock
                    healthDataBlock
                    offlineSyncBlock
                }
                .padding(18)
            }
            .background(DS.Palette.canvas)
            .navigationTitle("状态与模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var workstyleBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("WORKSTYLE · 工作方式")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.brass)
            ForEach(TodayWorkstyle.allCases) { ws in
                let on = os.workstyle == ws
                Button {
                    DSHaptics.tap()
                    os.setWorkstyle(ws)
                } label: {
                    HStack {
                        Text(ws.title)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(on ? DS.Palette.text1 : DS.Palette.text2)
                        Spacer()
                        if on {
                            Text("当前")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(on ? DS.Palette.card3 : DS.Palette.card)
                    .overlay(Rectangle().stroke(on ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var subjectiveStateBlock: some View {
        let activeMode = os.evaluateState().active
        return VStack(alignment: .leading, spacing: 8) {
            Text("SUBJECTIVE STATE · 主观自评模式")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.brass)
            HStack(spacing: 8) {
                ForEach(StudyModeKind.allCases, id: \.rawValue) { mode in
                    let on = activeMode == mode
                    Button(mode.label) {
                        DSHaptics.tap()
                        os.saveState { $0.manualMode = mode }
                    }
                    .font(DS.Typography.caption.weight(on ? .bold : .regular))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(on ? DS.Palette.accent : DS.Palette.card)
                    .foregroundStyle(on ? Color.white : DS.Palette.text2)
                }
            }
        }
    }

    private var healthDataBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("HEALTH DATA · 已有健康数据（只读参考，非实时检测）")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text3)
            if let h = os.healthSnap {
                let sleepStr = h.sleepHours.map { String(format: "%.1fh", $0) } ?? "—"
                let hrStr = h.hr.map { "\(Int($0)) bpm" } ?? "—"
                Text("最近同步：\(h.syncedAt) · 睡眠 \(sleepStr) · 心率 \(hrStr)")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text2)
            } else {
                Text("尚未导入 Apple Watch / HealthKit 数据，当前仅依据主观自评与任务记录安排。")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text3)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private var offlineSyncBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("OFFLINE & SYNC · 离线能力与同步")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text3)
            Text("本机离线可用：任务打卡、错题重做、英语默写与本地缓存题库均可断网使用（存档 rev \(store.rev)）。")
                .font(DS.Typography.caption)
                .foregroundStyle(DS.Palette.text2)
            Button {
                Task { await sync.syncNow(reason: "status-sheet") }
            } label: {
                Text("立即同步电脑端（\(sync.channelText)）")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
        }
    }
}

// MARK: - 「不知道做什么」底部快速决策 Sheet

private struct TodayQuickDecideSheet: View {
    @Environment(\.dismiss) private var dismiss
    let heroName: String
    let budget: Int

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                DSHeroCard(accent: DS.Palette.brass) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("RECOMMENDED NEXT · 建议立刻执行")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.brass)
                        Text(heroName)
                            .font(DS.Typography.heroTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Text("预计投入 \(budget) 分钟内，先做 5 分钟即可，随时可收笔。")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }

                Text("或者直接进入以下场景：")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text3)

                VStack(spacing: 8) {
                    quickNavRow(icon: "doc.text.magnifyingglass", title: "去试卷工坊练 3 题", subtitle: "按薄弱学科快速摸底") {
                        ExamWorkshopPage()
                    }
                    quickNavRow(icon: "exclamationmark.bubble", title: "独立重做 1 道旧错题", subtitle: "保底高收益动作") {
                        MistakeBookPage()
                    }
                    quickNavRow(icon: "character.book.closed", title: "英语默写 10 个核心词", subtitle: "5 分钟碎片巩固") {
                        DictationPage()
                    }
                    quickNavRow(icon: "timer", title: "直接开启专注计时", subtitle: "配合灵动岛倒计时") {
                        FocusView()
                    }
                }
                Spacer()
            }
            .padding(18)
            .background(DS.Palette.canvas)
            .navigationTitle("帮我选下一步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func quickNavRow<Dest: View>(icon: String, title: String, subtitle: String, @ViewBuilder dest: () -> Dest) -> some View {
        NavigationLink(destination: dest()) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(DS.Palette.brass)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(DS.Typography.bodyStrong).foregroundStyle(DS.Palette.text1)
                    Text(subtitle).font(DS.Typography.small).foregroundStyle(DS.Palette.text3)
                }
                Spacer()
                Text("›").foregroundStyle(DS.Palette.text4)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 任务行

private struct TaskSummaryRow: View {
    let task: PlanTask
    let status: String

    var body: some View {
        LSTaskRow(title: task.name,
                  chips: chips,
                  state: state,
                  tail: tailText)
    }

    private var state: LSTaskState {
        switch status {
        case "done": return .done
        case "running", "paused": return .running
        default: return .todo
        }
    }

    private var chips: [(String, Color)] {
        var out: [(String, Color)] = []
        if !task.slot.isEmpty { out.append((task.slot, DS.Palette.text3)) }
        if let time = task.time, !time.isEmpty { out.append((time, DS.Palette.text3)) }
        if let minutes = task.plannedMinutes { out.append(("\(minutes)m", DS.Palette.text3)) }
        switch status {
        case "done": out.append(("已完成", DS.Palette.success))
        case "running": out.append(("进行中", DS.Palette.brass))
        case "paused": out.append(("已暂停", DS.Palette.warning))
        default: break
        }
        return out
    }

    private var tailText: String? {
        switch status {
        case "done": return "DONE"
        case "running": return "RUN"
        default: return nil
        }
    }
}
