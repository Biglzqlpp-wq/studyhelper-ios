import SwiftUI

/// 首页：一卡一事 · 丰富有料但不迷路的黄金 5 层「今天」主页
/// - 顶栏：极简人话连接态 + 搜索 / 记一笔 + 3 格全局数字仪表条
/// - 独立卡 1（全屏唯一高亮主卡）：现在先做这一件事（晚自习防烂尾耗时器 / 5 分钟轻量起步）
/// - 独立区 2：常用提分 6 宫格（旧卷洗白与黑板 / 拍书挖空 / 3 阶点拨与查错 / 极速对答案 / 真题生词 / 考后出短卷）
/// - 独立卡 3：今晚作业清单（纯粹只管今晚任务，绝不混塞其他栏）
/// - 独立卡 4：今日 2 分钟速记（每次只推 1 项明确速记，不让选择困难发作）
/// - 独立卡 5：8 视图可切换学情坐标大卡（提分四象限 / 成绩 / 位次 / 作业耗时 / 正确率 / 掌握 / 精力效率 / 失因）
struct OverviewPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var os = TodayOSStore.shared
    @ObservedObject private var plannerV3 = LocalPlannerV3Store.shared
    @ObservedObject private var core = TodayOSCoreMonitor.shared
    @ObservedObject private var pacer = HomeworkPacerStore.shared
    @ObservedObject private var countdown = ExamCountdownStore.shared

    @State private var swapIndex: Int = 0
    @State private var showAllTasks: Bool = false
    @State private var showStatusSheet: Bool = false
    @State private var showLightenSheet: Bool = false
    @State private var showRescheduleSheet: Bool = false
    @State private var reschedulePreview: ReschedulePreviewV3?
    @State private var previewBusy: Bool = false

    // 今日 2 分钟速记单推轮换（0: 古诗高危易错字  1: 理化生一字之差）
    @State private var quickDrillChoice: Int = Calendar.current.component(.hour, from: Date()) < 14 ? 0 : 1

    // 5 分钟轻量启动计时
    @State private var start5Active: Bool = false
    @State private var start5SecLeft: Int = 300
    @State private var start5DoneSheet: Bool = false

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
        let activePending = pendingTasks
        let heroTask: PlanTask? = activePending.isEmpty ? nil : activePending[swapIndex % activePending.count]
        let pendingMinutes = pacer.pendingItems.isEmpty
            ? plannerV3.totalPendingMinutes(tasks: tasks, store: store)
            : pacer.remainingMinutes

        LSPage(no: "01", en: "TODAY", title: greeting,
               subtitle: core.status.isNodeV3 ? "已连接电脑端，双机数据实时同步" : "本机离线全功能可用，随时安心学习",
               sideTop: headDate, sideBottom: headWeekday, back: false) {

            // =================================================================
            // 第 1 层：极简人话顶栏 + 3 格全局数字仪表条
            // =================================================================
            topStatusAndActionsBar

            globalMetricsStrip(pendingCount: max(pendingTasks.count, pacer.pendingItems.count), pendingMinutes: pendingMinutes)

            // =================================================================
            // 独立卡 1：现在先做这一件事（全屏唯一高亮主卡，彻底治手足无措）
            // =================================================================
            heroActionCard(heroTask: heroTask, activePendingCount: activePending.count)

            // =================================================================
            // 独立区 2：常用提分 6 宫格（纯净 2×3，一眼看懂直接用）
            // =================================================================
            VStack(alignment: .leading, spacing: 10) {
                Text("常用提分工具")
                    .font(DS.Typography.sectionTitle)
                    .foregroundStyle(DS.Palette.text2)
                    .padding(.top, 4)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    toolTile(icon: "sparkles.rectangle.stack", title: "旧卷洗白/黑板", subtitle: "去手写与黑板变白纸", tint: DS.Palette.accent) {
                        PaperWashCleanPage()
                    }
                    toolTile(icon: "rectangle.and.pencil.and.ellipsis", title: "拍书自动挖空", subtitle: "提纲秒变默写纸", tint: DS.Palette.brass) {
                        ClozeRecitePage()
                    }
                    toolTile(icon: "lightbulb.fill", title: "3 阶点拨/查错", subtitle: "不剧透与找算错行", tint: DS.Palette.warning) {
                        SocraticTutorPage()
                    }
                    toolTile(icon: "checkmark.square.fill", title: "10 秒对答案", subtitle: "极速涂卡判分复盘", tint: DS.Palette.success) {
                        QuickAnswerSheetGraderPage()
                    }
                    toolTile(icon: "character.book.closed", title: "真题生词本", subtitle: "熟词生义入复习", tint: Color(hex: 0x5BA4E6)) {
                        RealExamVocabPage()
                    }
                    toolTile(icon: "doc.text.magnifyingglass", title: "考后 18 分短卷", subtitle: "靶向巩固与换皮题", tint: Color(hex: 0xC878E8)) {
                        ExamReviewV3Page()
                    }
                }
            }

            // =================================================================
            // 独立卡 3：今晚作业清单（纯粹只管今晚任务，绝不混塞其他功能）
            // =================================================================
            tonightTasksCard

            // =================================================================
            // 独立卡 4：今日 2 分钟速记（单推 1 项，彻底告别选择困难）
            // =================================================================
            singleDailyQuickDrillCard

            // =================================================================
            // 独立卡 5：全维度 8 视图可切换学情坐标大卡
            // =================================================================
            StudyCurvesCardView(allowFullScreenLink: true, chartHeight: 195)
        }
        .refreshable {
            await sync.syncNow(reason: "refresh")
            await core.refreshCoreStatus(sync: sync)
        }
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
        .confirmationDialog("这 5 分钟启动完成了，接下来？", isPresented: $start5DoneSheet, titleVisibility: .visible) {
            Button("顺手延长 10 分钟继续学") {
                os.logAction(mode: "extend", task: "延长学习", durationMin: 10, outcome: "extended", restarted: true)
                start5SecLeft = 600
                start5Active = true
            }
            Button("换下一项任务") { swapIndex += 1 }
            Button("正常收笔休息（不扣分）") {
                os.logAction(mode: "rest", task: "主动休息", durationMin: 5, outcome: "rest")
            }
            Button("关闭", role: .cancel) { }
        }
        .sheet(isPresented: $showStatusSheet) {
            TodayStatusSheet()
                .environmentObject(store)
                .environmentObject(sync)
        }
        .sheet(isPresented: $showLightenSheet) {
            lightenWorkloadSheet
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

    // MARK: - 第 1 层：顶栏人话行 & 3 格数字条

    private var topStatusAndActionsBar: some View {
        HStack(spacing: 8) {
            Button {
                DSHaptics.tap()
                AppFlowCoordinator.shared.activeSheet = .qrPair
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(core.status.isNodeV3 ? DS.Palette.success : DS.Palette.text3)
                        .frame(width: 8, height: 8)
                    Text(core.status.isNodeV3 ? "已连电脑" : "离线可用")
                        .font(DS.Typography.caption.weight(.semibold))
                        .foregroundStyle(DS.Palette.text1)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                DSHaptics.tap()
                AppFlowCoordinator.shared.openSearch()
            } label: {
                Label("搜公式", systemImage: "magnifyingglass")
                    .font(DS.Typography.caption.weight(.semibold))
                    .foregroundStyle(DS.Palette.text1)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                DSHaptics.tap()
                AppFlowCoordinator.shared.activeSheet = .quickInbox
            } label: {
                Label("记一笔", systemImage: "bolt.fill")
                    .font(DS.Typography.caption.weight(.semibold))
                    .foregroundStyle(DS.Palette.brass)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private func globalMetricsStrip(pendingCount: Int, pendingMinutes: Int) -> some View {
        HStack(spacing: 8) {
            NavigationLink {
                HomeworkPacerPage()
            } label: {
                metricStripTile(
                    title: "今晚作业",
                    value: pendingCount == 0 ? "已清零" : "剩 \(pendingCount) 项",
                    sub: pendingCount == 0 ? "轻松收工" : "约 \(pendingMinutes)m",
                    tint: pendingCount == 0 ? DS.Palette.success : DS.Palette.brass
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                ReviewPage()
            } label: {
                metricStripTile(
                    title: "今天该复习",
                    value: "到期点",
                    sub: "点击直达",
                    tint: DS.Palette.text1
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                ExamCountdownPlannerPage()
            } label: {
                metricStripTile(
                    title: countdown.examName,
                    value: "倒数 \(countdown.daysRemaining) 天",
                    sub: "倒推排期 ›",
                    tint: countdown.daysRemaining <= 7 ? DS.Palette.warning : DS.Palette.success
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func metricStripTile(title: String, value: String, sub: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(tint)
                .lineLimit(1)
            Text(sub)
                .font(.system(size: 10.5))
                .foregroundStyle(DS.Palette.text4)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    // MARK: - 独立卡 1：现在先做这一件事（唯一高亮主卡）

    private func heroActionCard(heroTask: PlanTask?, activePendingCount: Int) -> some View {
        let activeHW = pacer.activeItem
        return DSHeroCard(accent: DS.Palette.accent) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text(activeHW != nil ? "★ 现在先做这一件事 · 晚自习防烂尾" : "★ 现在先做这一件事")
                        .font(DS.Typography.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    Spacer()
                    if activeHW != nil {
                        Text("预计 \(pacer.predictedFinishTimeString) 写完")
                            .font(DS.Typography.small.weight(.semibold))
                            .foregroundStyle(DS.Palette.success)
                    } else if let m = heroTask?.plannedMinutes {
                        Text("约 \(m) 分钟")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }

                if start5Active {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(String(format: "%02d:%02d", start5SecLeft / 60, start5SecLeft % 60))
                            .font(DS.Typography.numericLarge)
                            .foregroundStyle(DS.Palette.brass)
                        Text(heroTask?.name ?? "5 分钟轻量启动")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(2)
                        Spacer()
                    }
                    HStack(spacing: 8) {
                        Button("这一步完成了") {
                            DSHaptics.success()
                            start5Active = false
                            os.logAction(mode: "5min", task: heroTask?.name ?? "5 分钟启动", durationMin: 5, outcome: "done")
                            if let t = heroTask { store.toggleTaskDone(t) }
                            start5DoneSheet = true
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .buttonStyle(LSButtonStyle(kind: .primary))

                        Button("先暂停") { start5Active = false }
                            .frame(minHeight: 46)
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                } else if let hw = activeHW {
                    Text("\(hw.subject) · \(hw.title)")
                        .font(DS.Typography.heroTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Text("预估 \(hw.estimatedMinutes) 分钟 · 已计时 \(hw.elapsedSeconds / 60) 分钟（超时 10 分钟提醒标星跳过）")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)

                    NavigationLink {
                        HomeworkPacerPage()
                    } label: {
                        Label(pacer.isRunning ? "回到晚自习计时中…" : "立即开始计时（防熬夜烂尾）", systemImage: "play.fill")
                            .font(DS.Typography.bodyStrong)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(LSButtonStyle(kind: .primary))
                } else {
                    Text(heroTask?.name ?? "今晚还没有排入作业，先花 15 秒录一下今晚各科作业吧")
                        .font(DS.Typography.heroTitle)
                        .foregroundStyle(DS.Palette.text1)
                        .fixedSize(horizontal: false, vertical: true)

                    if let t = heroTask {
                        Button {
                            DSHaptics.tap()
                            begin5MinStart(taskName: t.name)
                        } label: {
                            Label("立即 5 分钟起步（写起来就不累了）", systemImage: "play.fill")
                                .font(DS.Typography.bodyStrong)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    } else {
                        NavigationLink {
                            HomeworkPacerPage()
                        } label: {
                            Label("15 秒录入今晚作业（算几点写完）", systemImage: "plus.circle.fill")
                                .font(DS.Typography.bodyStrong)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    }
                }

                // 主卡底部只留 2 个清清爽爽的小辅助链
                HStack {
                    if activePendingCount > 1 {
                        Button("换一项 ›") {
                            DSHaptics.tap()
                            swapIndex += 1
                        }
                        .font(DS.Typography.small.weight(.semibold))
                        .foregroundStyle(DS.Palette.text2)
                        .buttonStyle(.plain)
                    } else {
                        Button("扣桌专注 ›") {
                            DSHaptics.tap()
                            AppFlowCoordinator.shared.activeSheet = .faceDownFocus
                        }
                        .font(DS.Typography.small.weight(.semibold))
                        .foregroundStyle(DS.Palette.text2)
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Button("写不完了？帮我顺延 ›") {
                        DSHaptics.tap()
                        showLightenSheet = true
                    }
                    .font(DS.Typography.small.weight(.semibold))
                    .foregroundStyle(DS.Palette.brass)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 独立区 2：常用提分 6 宫格单元格

    private func toolTile<Dest: View>(icon: String,
                                      title: String,
                                      subtitle: String,
                                      tint: Color,
                                      @ViewBuilder dest: () -> Dest) -> some View {
        NavigationLink(destination: dest()) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.14))
                    .overlay(Rectangle().stroke(tint.opacity(0.4), lineWidth: 1))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(DS.Palette.text3)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 独立卡 3：今晚作业清单（只管任务，绝不混杂其他功能）

    private var tonightTasksCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("今晚作业与计划（\(doneTasks.count)/\(tasks.count)）")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    NavigationLink {
                        HomeworkPacerPage()
                    } label: {
                        Text("+ 录作业")
                            .font(DS.Typography.small.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                    }
                    .buttonStyle(.plain)
                }

                if tasks.isEmpty {
                    Text("今天暂无排入任务，点右上角「+ 录作业」15 秒录入今晚作业。")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)
                } else {
                    let limit = showAllTasks ? tasks.count : 3
                    ForEach(Array(tasks.prefix(limit))) { task in
                        let st = store.status(for: task.id)
                        let locked = plannerV3.isLocked(task.id)
                        HStack(spacing: 6) {
                            Button {
                                DSHaptics.tap()
                                store.toggleTaskDone(task)
                            } label: {
                                TaskSummaryRow(task: task, status: st)
                                    .padding(.vertical, 4)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if st != "done" {
                                Button {
                                    DSHaptics.tap()
                                    plannerV3.toggleLock(task.id)
                                    GlobalToastCenter.shared.show(locked ? "已解锁任务" : "已锁定（🔒），顺延减负时绝不动它")
                                } label: {
                                    Image(systemName: locked ? "lock.fill" : "lock.open")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(locked ? DS.Palette.brass : DS.Palette.text4)
                                        .frame(width: 36, height: 40)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }

                    if tasks.count > 3 {
                        Button(showAllTasks ? "收起多余任务" : "展开其余 \(tasks.count - 3) 项任务") {
                            DSHaptics.tap()
                            showAllTasks.toggle()
                        }
                        .font(DS.Typography.small.weight(.semibold))
                        .foregroundStyle(DS.Palette.text3)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                    }
                }
            }
        }
    }

    // MARK: - 独立卡 4：今日 2 分钟速记（只推 1 项明确选项，绝不让人选择困难）

    private var singleDailyQuickDrillCard: some View {
        let isPoetry = quickDrillChoice % 2 == 0
        return DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("今日 2 分钟速记")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    Button("换一类 ›") {
                        DSHaptics.tap()
                        quickDrillChoice += 1
                    }
                    .font(DS.Typography.small.weight(.semibold))
                    .foregroundStyle(DS.Palette.text3)
                    .buttonStyle(.plain)
                }

                Text(isPoetry ? "古诗高危易错字 · 5 题（约 2 分钟）" : "理化生「一字之差」概念陷阱 · 10 题（约 2 分钟）")
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.brass)

                Text(isPoetry ? "手写核对最爱写错偏旁白丢 2 分的高频字。" : "专杀基础选择题文字坑，5 秒一题即错即纠。")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text3)

                NavigationLink {
                    if isPoetry {
                        PoetryTrapDrillPage()
                    } else {
                        TrapJudgeFlashPage()
                    }
                } label: {
                    Label("开始这 2 分钟", systemImage: "bolt.circle.fill")
                        .font(DS.Typography.bodyStrong)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    // MARK: - 「写不完了？帮我顺延」精简减负弹窗（平时不吵主页视线）

    private var lightenWorkloadSheet: some View {
        NavigationStack {
            LSPage(no: "EASE", en: "LIGHTEN", title: "写不完了？帮我减负",
                   subtitle: "选一下你今晚的状态，系统把非锁定任务顺延到明天，随时可以一键撤销。",
                   sideTop: "\(plannerV3.budgetMinutes)m", sideBottom: "UNDOABLE", back: false) {

                DSCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("你今晚的状态")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                        HStack(spacing: 8) {
                            ForEach(EnergyLevelV3.allCases) { level in
                                let on = plannerV3.energy == level
                                Button(level.shortLabel) {
                                    DSHaptics.tap()
                                    plannerV3.selectEnergy(level)
                                }
                                .font(DS.Typography.caption.weight(on ? .bold : .medium))
                                .foregroundStyle(on ? Color.black : DS.Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(on ? level.tint : DS.Palette.card3)
                                .overlay(Rectangle().stroke(on ? level.tint : DS.Palette.separator, lineWidth: 1))
                            }
                        }

                        Button {
                            DSHaptics.tap()
                            previewBusy = true
                            Task {
                                let p = await plannerV3.previewReschedule(tasks: tasks, store: store, sync: sync)
                                reschedulePreview = p
                                previewBusy = false
                                showLightenSheet = false
                                showRescheduleSheet = true
                            }
                        } label: {
                            Text(previewBusy ? "测算中…" : "查看今晚顺延方案（先预览再确认）")
                                .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                        .disabled(previewBusy || pendingTasks.isEmpty)

                        if plannerV3.canUndo {
                            Button("一键撤销上次顺延") {
                                Task {
                                    _ = await plannerV3.undoLastReschedule(store: store, sync: sync)
                                    showLightenSheet = false
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }

                        Button {
                            showLightenSheet = false
                            AppFlowCoordinator.shared.activeSheet = .breathCalm
                        } label: {
                            Label("有点烦躁？先闭眼做 60 秒 4-6 触觉呼吸", systemImage: "wind")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showLightenSheet = false }
                        .foregroundStyle(DS.Palette.brass)
                }
            }
        }
        .preferredColorScheme(.dark)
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
            Text("工作方式")
                .font(DS.Typography.caption.weight(.bold))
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
                                .font(DS.Typography.small)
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
            Text("今日状态")
                .font(DS.Typography.caption.weight(.bold))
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
            Text("睡眠参考")
                .font(DS.Typography.caption.weight(.bold))
                .foregroundStyle(DS.Palette.text3)
            if let h = os.healthSnap {
                let sleepStr = h.sleepHours.map { String(format: "%.1fh", $0) } ?? "—"
                let hrStr = h.hr.map { "\(Int($0)) bpm" } ?? "—"
                Text("最近同步：\(h.syncedAt) · 睡眠 \(sleepStr) · 心率 \(hrStr)")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text2)
            } else {
                Text("当前依据你的手动选择与真实作业记录安排。")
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
            Text("同步状态")
                .font(DS.Typography.caption.weight(.bold))
                .foregroundStyle(DS.Palette.text3)
            Text("本机离线全功能可用（当前存档版本 \(store.rev)）。")
                .font(DS.Typography.caption)
                .foregroundStyle(DS.Palette.text2)
            Button {
                Task { await sync.syncNow(reason: "status-sheet") }
            } label: {
                Text("立即与电脑同步（\(sync.channelText)）")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
        }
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
        case "done": return "已完成"
        case "running": return "进行中"
        default: return nil
        }
    }
}
