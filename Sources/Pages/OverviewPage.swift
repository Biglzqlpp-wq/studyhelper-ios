import SwiftUI

// MARK: - 主页 5 大 PRTS 多态工作空间（不同空间拥有彻底不同的排版骨架、视觉色系与专属工具）

enum HomeLayoutMode: String, CaseIterable, Identifiable {
    case overview = "overview"
    case nightStudy        = "night"     // 沉浸自习室：居中超大防烂尾计时 + 固定攻关横幅 + 纯净作业轴
    case drillReview       = "drill"     // 提分攻坚台：顶部固定攻关目标台 + 2×3 提分工具矩阵 + 横滑复盘带
    case dataBoard         = "data"      // 战情数据舱：首屏全宽 8 视图高清坐标 + 态势条 + 隐性滑坡预警
    case morningRecite     = "recite"    // 早读背诵馆：暖纸琥珀护眼大字排版 + 挖空/生词/语音复盘

    case recovery = "recovery"
    var id: String { rawValue }

    var code: String {
        switch self {
        case .overview: return "OVERVIEW"
        case .nightStudy:        return "NIGHT"
        case .drillReview:       return "DRILL"
        case .dataBoard:         return "TELEMETRY"
        case .morningRecite:     return "RECITE"
        case .recovery:          return "REST"
        }
    }

    var title: String {
        switch self {
        case .overview: return "总览"
        case .nightStudy:        return "专注自习"
        case .drillReview:       return "提分攻坚"
        case .dataBoard:         return "数据看板"
        case .morningRecite:     return "早读背诵"
        case .recovery:          return "课间休整"
        }
    }

    var icon: String {
        switch self {
        case .overview: return "rectangle.3.group"
        case .nightStudy:        return "moon.stars.fill"
        case .drillReview:       return "target"
        case .dataBoard:         return "chart.xyaxis.line"
        case .morningRecite:     return "book.pages.fill"
        case .recovery:          return "cup.and.saucer.fill"
        }
    }

    var accent: Color {
        switch self {
        case .overview: return DS.Palette.accent
        case .nightStudy:        return DS.Palette.accent
        case .drillReview:       return DS.Palette.brass
        case .dataBoard:         return Color(hex: 0x5BA4E6)
        case .morningRecite:     return Color(hex: 0xE8B058)
        case .recovery:          return DS.Palette.brass
        }
    }

    var subtitle: String {
        switch self {
        case .overview: return "今天的安排与数据"
        case .nightStudy:        return "专注计时 · 今晚计划"
        case .drillReview:       return "主攻考点 · 练习工具"
        case .dataBoard:         return "学科趋势 · 成绩变化"
        case .morningRecite:     return "拍书挖空 · 真题生词"
        case .recovery:          return "呼吸 · 休息 · 返回学习"
        }
    }
}

/// 首页：支持 5 种布局原地切换的「今天」主页
struct OverviewPage: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @ObservedObject private var os = TodayOSStore.shared
    @ObservedObject private var plannerV3 = LocalPlannerV3Store.shared
    @ObservedObject private var core = TodayOSCoreMonitor.shared
    @ObservedObject private var pacer = HomeworkPacerStore.shared
    @ObservedObject private var countdown = ExamCountdownStore.shared
    @ObservedObject private var slipStore = ScoreSlipStore.shared
    @ObservedObject private var raidStore = KnowledgeRaidStore.shared
    @ObservedObject private var ideaStore = IdeaSparkStore.shared
    @ObservedObject private var relaxStore = RelaxSanctuaryStore.shared
    @ObservedObject private var ledgerSummary = PersonalLedgerSummaryStore.shared
    @ObservedObject private var deepEngine = TodayDeepIntelligenceEngine.shared

    @State private var homeModeRaw = HomeLayoutMode.overview.rawValue
    @AppStorage(AppSettingKey.studyTone) private var studyTone = StudyTone.night
    @AppStorage("todayos.ios.hideHomeBalance") private var hideHomeBalance = false
    @AppStorage("todayos.v2.onboarding.done") private var onboardingDone = false

    @State private var showStandaloneBili: Bool = false
    @State private var showOnboardingSheet: Bool = false
    @State private var showWeeklyDigestModal: Bool = false
    @State private var lastHomeAppearSyncAt: Date = .distantPast

    @State private var swapIndex: Int = 0
    @State private var showAllTasks: Bool = false
    @State private var taskToComplete: PlanTask?
    @State private var showStatusSheet: Bool = false
    @State private var showLightenSheet: Bool = false
    @State private var showRescheduleSheet: Bool = false
    @State private var quickFirst: String?
    @State private var quickReason: String = ""
    @ObservedObject private var quickFlow = AppFlowCoordinator.shared
    @State private var adviceMinute = -1
    private var localAdviceKey: String {
        [store.spaceID, String(store.dataVersion), plannerV3.energy.rawValue, String(plannerV3.budgetMinutes),
         plannerV3.lockedTaskIDs.sorted().joined(separator: ","), homeModeRaw].joined(separator: "|")
    }
    private func refreshQuickFirst() {
        BodyConditionStore.shared.activate(spaceID: store.spaceID)
        if let best = TodayButlerPlanner.next(tasks: pendingTasks, in: store, budget: plannerV3.budgetMinutes).recommendation,
           let hit = pendingTasks.first(where: { $0.stableId == best.candidate.id }) {
            quickFirst = hit.id
            quickReason = best.reasons.prefix(2).joined(separator: " · ")
            return
        }
        quickReason = ""
        let result = QuickWeekEngine.run(store: store, minutes: plannerV3.budgetMinutes, light: false,
                                         options: .read(store.spaceFileToken))
        quickFirst = pendingTasks.first(where: { store.timer(for: $0.id).isRunning })?.id
        if quickFirst == nil, let result, let first = result.week.days.first?.plan.first {
            quickFirst = result.task(first)?.id
        }
    }
    @State private var showWeeklyPoster: Bool = false
    @State private var showIdeaSheet: Bool = false
    @State private var showRaidSheet: Bool = false
    @State private var activeRelaxSite: RelaxSiteItem? = nil
    @State private var relaxCategory: RelaxSiteCategory? = nil
    @State private var showAddRelaxBox: Bool = false
    @State private var newRelaxCategory: RelaxSiteCategory = .anime
    @State private var newRelaxName: String = ""
    @State private var newRelaxUrl: String = ""
    @State private var newRelaxDesc: String = ""

    // 15 分钟温柔充电闹钟
    @State private var relaxClockActive: Bool = false
    @State private var relaxClockRemainSec: Int = 0
    @State private var restDeadline = Date()
    @State private var readingDeadline = Date()
    @State private var readingMinutes = 5
    @State private var readingPaused = false
    @State private var analyticsWeek: StudioWeek?
    @State private var moreHome = false

    // 0.40s PRTS 工作空间过场重载遮罩
    @State private var switchingToMode: HomeLayoutMode? = nil
    @State private var switchProgress: CGFloat = 0

    @State private var reschedulePreview: ReschedulePreviewV3?
    @State private var previewBusy: Bool = false
    @State private var previewTicket = UUID()

    @State private var quickDrillChoice: Int = Calendar.current.component(.hour, from: Date()) < 14 ? 0 : 1

    // 5 分钟轻量启动计时
    @State private var start5Active: Bool = false
    @State private var start5SecLeft: Int = 300
    @State private var start5DoneSheet: Bool = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var mode: HomeLayoutMode {
        HomeLayoutMode(rawValue: homeModeRaw) ?? .overview
    }

    private var tasks: [PlanTask] { store.todayTasks() }
    private var doneTasks: [PlanTask] { tasks.filter { store.status(for: $0.id) == "done" } }
    private var pendingTasks: [PlanTask] {
        tasks.filter { !$0.markedComplete && !["done","stopped"].contains(store.status(for:$0.id)) }
    }
    private var readingTask: PlanTask? {
        pendingTasks.first { task in
            let text = task.name + (task.type ?? "")
            return ["英语","语文","背诵","单词","朗读","默写","早读","古诗"].contains(where: { text.contains($0) })
        }
    }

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
        let first = pendingTasks.first(where: { $0.id == quickFirst })
        let activePending = first.map { candidate in [candidate] + pendingTasks.filter { $0.id != candidate.id } } ?? pendingTasks
        let heroTask: PlanTask? = activePending.isEmpty || (first == nil && swapIndex == 0) ? nil : activePending[swapIndex % activePending.count]
        let pendingMinutes = pacer.pendingItems.isEmpty
            ? plannerV3.totalPendingMinutes(tasks: tasks, store: store)
            : pacer.remainingMinutes

        LSPage(no: "01", en: mode.code, title: mode == .overview ? greeting : mode.title,
               sideTop: headDate, sideBottom: headWeekday, back: false) {

            if mode == .overview {
                OverviewSummary(pendingMinutes: pendingMinutes,
                                openGuide: { showOnboardingSheet = true }, openWeek: { showWeeklyDigestModal = true })
                NextReminderLink(compact: true)
            }
            // 4. 工作视图横滑切换栏（唯一入口，与下方主内容无缝联动）
            SectionTopBar(
                scopeKey: "home_workspace",
                items: HomeLayoutMode.allCases.map {
                    SectionTopBarItem(id: $0.rawValue, title: $0.title, icon: $0.icon)
                },
                selectedID: $homeModeRaw
            )

            // 根据不同工作空间渲染彻底不同骨架、配色与侧重点的专属 UI
            switch mode {
            case .overview:
                DailyPracticeBar(space: store.spaceID).id(store.spaceID)
                ExamSprintHomeBanner()
                OverviewDetails()
                DailyQuoteCard(compact: true)
            case .nightStudy:
                let next = pendingTasks.first(where:{ store.timer(for:$0.id).isRunning }) ?? heroTask ?? pendingTasks.first
                nightStudyLayout(heroTask:next,pendingMinutes:pendingMinutes)
            case .drillReview:
                let history = store.completionHistory()
                if history.ai > 0 {
                    NavigationLink { CompletionReviewPage() } label: {
                        Label("本周使用 AI 辅助 \(history.ai) 次 · 选一道独立复练",systemImage:"pencil.and.list.clipboard")
                            .frame(maxWidth:.infinity)
                    }.buttonStyle(LSButtonStyle(kind:.ghost))
                }
                drillReviewLayout(heroTask: heroTask, pendingMinutes: pendingMinutes)
            case .dataBoard:
                if let week = analyticsWeek {
                    DSCard {
                        VStack(alignment:.leading,spacing:12) {
                            Text("近七天 · 本机学习记录").font(DS.Typography.cardTitle)
                            StudyTrend(week:week)
                            Text(store.completionHistory().summary).font(DS.Typography.label).foregroundStyle(DS.Palette.brass)
                            Button("打开本周速览") { showWeeklyDigestModal = true }.buttonStyle(LSButtonStyle(kind:.ghost))
                        }
                    }
                }
                dataBoardLayout(pendingCount: max(pendingTasks.count, pacer.pendingItems.count), pendingMinutes: pendingMinutes)
            case .morningRecite:
                morningReciteLayout(heroTask:readingTask)
            case .recovery:
                recoverySanctuaryLayout()
            }
            if mode != .overview && mode != .recovery {
                DisclosureGroup("其他状态与快捷操作",isExpanded:$moreHome) {
                    supplementalHome(heroTask:heroTask,pendingMinutes:pendingMinutes)
                }.tint(DS.Palette.brass)
            }
        }
        .task(id:homeModeRaw + String(store.dataVersion) + store.spaceFileToken) {
            guard mode == .dataBoard else { return }
            analyticsWeek = try? StudySchedule.week(store)
        }
        .onChange(of:homeModeRaw) { _,_ in moreHome = false }
        .overlay {
            if let target = switchingToMode {
                workspaceReloadVeil(target: target)
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $showWeeklyDigestModal) {
            StudyWeekPeek().onAppear { WeeklyDigestTracker.markShown(store.spaceFileToken) }
        }
        .fullScreenCover(isPresented: $showOnboardingSheet) {
            OnboardingFlowView()
                .studyToneColorScheme()
        }
        .task(id: localAdviceKey) { swapIndex = 0; refreshQuickFirst() }
        .onChange(of: quickFlow.activeSheet) { _, sheet in
            if sheet == nil { refreshQuickFirst() }
        }
        .animation(.easeInOut(duration: 0.2), value: homeModeRaw)
        .onChange(of: store.spaceID) { _, _ in
            homeModeRaw = "overview"; analyticsWeek = nil
            previewTicket = UUID()
            previewBusy = false
            reschedulePreview = nil
            showLightenSheet = false
            showRescheduleSheet = false
            relaxClockActive=false; start5Active=false; readingPaused=false; start5DoneSheet=false
            switchingToMode=nil; showWeeklyDigestModal=false; showIdeaSheet=false; showRaidSheet=false
        }
        .refreshable {
            async let headlines: Void = NewsStore.shared.refresh(NewsStore.front, manual: true)
            await sync.syncNow(reason: "refresh")
            await headlines
            await core.refreshCoreStatus(sync: sync)
        }
        .onAppear {
            ledgerSummary.reload(spaceID: store.spaceID)
            deepEngine.recompute(store: store)
            let now = Date()
            if now.timeIntervalSince(lastHomeAppearSyncAt) >= 30 {
                lastHomeAppearSyncAt = now
                if store.hasData { Task { await sync.syncNow(reason: "home-appear") } }
                Task { await core.refreshCoreStatus(sync: sync) }
                Task {
                    await deepEngine.probePushedBooks(sync: sync)
                    await TodayHandoffManager.shared.syncBrainAndPull(store: store, sync: sync)
                }
            }
            if !onboardingDone {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if !onboardingDone { showOnboardingSheet = true }
                }
            } else if [1,7].contains(Calendar.current.component(.weekday, from: Date())),
                      WeeklyDigestTracker.shouldShowThisWeek(store.spaceFileToken),
                      StudyStudioStore.shared.active == nil, ((try? StudySchedule.week(store).total) ?? 0) > 0 {
                let owner = store.spaceFileToken
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                    if owner == store.spaceFileToken && mode == .overview && !showOnboardingSheet &&
                        !showWeeklyDigestModal && !showStatusSheet && quickFlow.activeSheet == nil &&
                        AppRouter.shared.reminder == nil && AppRouter.shared.route == nil &&
                        StudyStudioStore.shared.active == nil && !store.allTasks().contains(where:{ store.timer(for:$0.id).isRunning }) {
                        showWeeklyDigestModal = true
                    }
                }
            }
        }
        .onChange(of: store.spaceID) { _, newSpace in
            ledgerSummary.reload(spaceID: newSpace)
        }
        .onReceive(NotificationCenter.default.publisher(for: .personalLedgerDidUpdate)) { _ in
            ledgerSummary.reload(spaceID: store.spaceID)
        }
        .fullScreenCover(isPresented: $showStandaloneBili) {
            BiliNativePage(showCloseButton: true)
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .onReceive(ticker) { date in
            // 仅在真正开启倒计时或跨分钟时才更新状态，彻底消除首页空转卡顿
            let minute = Int(date.timeIntervalSince1970 / 60)
            if adviceMinute != minute {
                adviceMinute = minute
                if quickFlow.activeSheet == nil { refreshQuickFirst() }
            }
            if start5Active {
                start5SecLeft = max(0,Int(ceil(readingDeadline.timeIntervalSince(date))))
                if start5SecLeft == 0 {
                    start5Active = false
                    DSHaptics.success()
                    os.logAction(mode:"5min",task:"早读",durationMin:readingMinutes,outcome:"done")
                    start5DoneSheet = mode == .morningRecite
                }
            }
            if relaxClockActive {
                relaxClockRemainSec = max(0,Int(ceil(restDeadline.timeIntervalSince(date))))
                if relaxClockRemainSec == 0 { relaxClockActive=false; DSHaptics.success() }
            }
        }
        .confirmationDialog("这轮早读结束了，接下来？", isPresented: $start5DoneSheet, titleVisibility: .visible) {
            Button("顺手延长 10 分钟继续学") {
                os.logAction(mode: "extend", task: "延长学习", durationMin: 10, outcome: "extended", restarted: true)
                start5SecLeft = 600
                readingMinutes = 10
                readingDeadline = Date().addingTimeInterval(600)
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
        .sheet(isPresented: $showLightenSheet, onDismiss: {
            previewTicket = UUID()
            previewBusy = false
            if let preview = reschedulePreview, plannerV3.isCurrent(preview, in: store) {
                showRescheduleSheet = true
            }
        }) {
            lightenWorkloadSheet
        }
        .sheet(isPresented: $showWeeklyPoster) {
            WeeklyEvidencePosterSheet()
        }
        .sheet(isPresented: $showIdeaSheet) {
            IdeaSparkSheet()
        }
        .sheet(isPresented: $showRaidSheet) {
            KnowledgeRaidManagerSheet()
        }
        .fullScreenCover(item: $activeRelaxSite) { site in
            if let url = URL(string: site.url), BiliLink.allows(url) {
                BiliPlayer(space: store.spaceID, start: url).studyToneColorScheme()
            } else {
                RelaxAdBlockBrowserSheet(site: site)
            }
        }
        .sheet(isPresented: $showRescheduleSheet, onDismiss: { reschedulePreview = nil }) {
            if let preview = reschedulePreview, preview.owner == store.spaceID {
                ReschedulePreviewSheet(preview: preview) {
                    plannerV3.applyReschedule(preview, store: store)
                    showRescheduleSheet = false
                }
            }
        }
    }

    // MARK: - 白狼星轨氛围头卡（结合定制插画，不遮挡核心信息）

    private var starWolfHeroBannerCard: some View {
        let isDay = colorScheme == .light
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                FourPointStarShape()
                    .fill(DS.Palette.accent)
                    .frame(width: 8, height: 8)
                Text("TODAY OS · \(mode.code)")
                    .font(DS.Typography.label)
                    .tracking(2.0)
                    .foregroundStyle(isDay ? DS.Palette.brass : Color(hex: 0xDFC286))
            }
            Text(mode.title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(isDay ? DS.Palette.text1 : Color.white)
            Text(mode.subtitle)
                .font(.caption)
                .foregroundStyle(isDay ? DS.Palette.text2 : Color(hex: 0xC9D4E3))
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        .background {
            Color.clear
                .overlay {
                    Image(isDay ? "StarWolfHeroBannerDay" : "StarWolfHeroBanner")
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: isDay
                            ? [
                                Color(hex: 0xF7FAFD, opacity: 0.96),
                                Color(hex: 0xF7FAFD, opacity: 0.72),
                                Color(hex: 0xF7FAFD, opacity: 0.08)
                            ]
                            : [
                                Color(hex: 0x0A0F18, opacity: 0.92),
                                Color(hex: 0x0A0F18, opacity: 0.62),
                                Color(hex: 0x0A0F18, opacity: 0.10)
                            ],
                        startPoint: .leading, endPoint: .trailing
                    )
                }
                .allowsHitTesting(false)
        }
        .clipShape(CutCornerShape(cut: DS.Radius.cut))
        .contentShape(CutCornerShape(cut: DS.Radius.cut))
        .overlay {
            CutCornerShape(cut: DS.Radius.cut)
                .stroke(DS.Palette.cold.opacity(isDay ? 0.28 : 0.32), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) { CornerTick() }
        .shadow(color: isDay ? Color(hex: 0x0F1C2E, opacity: 0.08) : Color.black.opacity(0.28), radius: 10, x: 0, y: 4)
    }

    // MARK: - 顶部极简人话栏 + 4 态主页模式切换条

    /// 主页总余额 + 独立记账本 / 原生 B 站双入口条
    private var homeBalanceAndQuickAppsBar: some View {
        HStack(spacing: 10) {
            // 左侧：我的总余额卡片（点击主区域直达独立记账本，右上角独立眼睛按钮防手势冲突）
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "yensign.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    Text("我的总余额")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DS.Palette.text2)
                    Spacer(minLength: 4)
                    Button {
                        DSHaptics.tap()
                        hideHomeBalance.toggle()
                    } label: {
                        Image(systemName: hideHomeBalance ? "eye.slash" : "eye")
                            .font(.caption2)
                            .foregroundStyle(DS.Palette.text3)
                            .frame(width: 26, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                NavigationLink {
                    PersonalLedgerPage()
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(hideHomeBalance ? "¥ ****" : PersonalLedgerSummaryStore.formatYuan(ledgerSummary.totalCents))
                            .font(.system(size: 20, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)

                        HStack(spacing: 6) {
                            if ledgerSummary.platforms.isEmpty {
                                Text("点击记账本记下第一笔")
                                    .font(.system(size: 10))
                                    .foregroundStyle(DS.Palette.text3)
                            } else {
                                let topTwo = ledgerSummary.platforms.prefix(2)
                                Text(topTwo.map { p in
                                    hideHomeBalance ? "\(p.name) ***" : "\(p.name) \(PersonalLedgerSummaryStore.formatYuan(p.cents))"
                                }.joined(separator: " · "))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(DS.Palette.text3)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Text("独立页 ›")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(DS.Palette.brass)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(DS.Palette.cold.opacity(0.24), lineWidth: 1))
            .overlay(alignment: .leading) {
                Rectangle().fill(DS.Palette.brass).frame(width: 3)
            }

            // 右侧：独立原生 B 站入口卡
            Button {
                DSHaptics.tap()
                showStandaloneBili = true
            } label: {
                VStack(spacing: 6) {
                    ZStack {
                        FourPointStarShape()
                            .fill(DS.Palette.accent.opacity(0.18))
                            .frame(width: 34, height: 34)
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(DS.Palette.accent)
                    }
                    Text("B 站")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text("原生排行")
                        .font(.system(size: 9))
                        .foregroundStyle(DS.Palette.text3)
                }
                .frame(width: 82)
                .frame(maxHeight: .infinity)
                .padding(.vertical, 10)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.32), lineWidth: 1))
                .overlay(alignment: .top) {
                    Rectangle().fill(DS.Palette.accent).frame(height: 2)
                }
            }
            .buttonStyle(.plain)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 首页合并式核心数据仪表卡（今日完成度 + 心流就绪度 + 我的总余额，融合星狼氛围底纹）
    private func supplementalHome(heroTask: PlanTask?, pendingMinutes: Int) -> some View {
        VStack(spacing:12) {
            // 1. 每日名句紧贴「晚上好 / 上午好」正下方

            // 2. 核心数据总览卡（今日进度 + 心流就绪度 + 我的总余额，融合星狼氛围底纹）
            homeDataDashboardCard(pendingMinutes: pendingMinutes)
            HStack(spacing: 12) {
                NavigationLink { TimerPage(initialMode:"evening") } label: {
                    Label("晚自习", systemImage: "moon.stars").frame(maxWidth:.infinity)
                }.buttonStyle(LSButtonStyle(kind:.ghost))
                Button { showWeeklyDigestModal = true } label: {
                    Label("周报", systemImage: "chart.bar").frame(maxWidth:.infinity)
                }.buttonStyle(LSButtonStyle(kind:.ghost))
            }

            // 3. 首选行动引导与高频快捷栏（精简重复入口，只在需要时展示接力/预警）
            if !quickReason.isEmpty, let hero = heroTask {
                Button {
                    DSHaptics.tap()
                    quickFlow.activeSheet = .pocketAdvisor
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(DS.Palette.brass)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("此刻首选：\(hero.name)")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(DS.Palette.text1)
                                .lineLimit(1)
                            Text(quickReason)
                                .font(.system(size: 11))
                                .foregroundStyle(DS.Palette.text3)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text("开干 ›")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(DS.Palette.brass)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(DS.Palette.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(DS.Palette.brass.opacity(0.34), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            topStatusAndActionsBar

            // 按需浮现：跨端接力 / 连续引导 / 消费提醒（无事不占位）
            HandoffContinuityStrip()
            if let relay = deepEngine.continuityRelay {
                Button {
                    DSHaptics.light()
                    IndustrialNavState.shared.sidebarRoute = relay.route
                } label: {
                    HStack(spacing: 8) {
                        Text(relay.badge)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6).padding(.vertical, 2.5)
                            .background(DS.Palette.brass)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        Text(relay.title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(relay.actionLabel) ›")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(DS.Palette.accent)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(DS.Palette.accentSoft)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(DS.Palette.accent.opacity(0.35), lineWidth: 0.9)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if let warn = deepEngine.impulseSpendWarning {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(DS.Palette.warning)
                    Text(warn)
                        .font(.system(size: 11.5))
                        .foregroundStyle(DS.Palette.text2)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(DS.Palette.warning.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

        }
    }

    private func homeDataDashboardCard(pendingMinutes: Int) -> some View {
        let isDay = (colorScheme == .light)
        let total = tasks.count
        let done = doneTasks.count
        let ratio = total > 0 ? Double(done) / Double(total) : 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                // 左：今日任务进度与心流状态
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text("心流 \(deepEngine.readiness.score)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(deepEngine.readiness.score >= 70 ? DS.Palette.success : DS.Palette.warning)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        Text(deepEngine.readiness.band)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                            .lineLimit(1)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(total == 0 ? "0/0" : "\(done)/\(total)")
                            .font(.system(size: 20, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                        Text(pendingMinutes > 0 ? "剩约 \(pendingMinutes) 分" : "今日已清零")
                            .font(.system(size: 11))
                            .foregroundStyle(isDay ? Color(hex: 0x3B5066) : Color.white.opacity(0.75))
                            .lineLimit(1)
                    }

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill((isDay ? Color.black : Color.white).opacity(0.12))
                            Capsule()
                                .fill(DS.Palette.accent)
                                .frame(width: max(6, g.size.width * ratio))
                        }
                    }
                    .frame(height: 5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(DS.Palette.separator)
                    .frame(width: 1, height: 52)

                // 右：我的总余额（带隐私眼，点击直达独立记账本）
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Image(systemName: "yensign.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DS.Palette.brass)
                        Text("总余额")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isDay ? Color(hex: 0x3B5066) : Color.white.opacity(0.78))
                        Spacer(minLength: 2)
                        Button {
                            DSHaptics.tap()
                            hideHomeBalance.toggle()
                        } label: {
                            Image(systemName: hideHomeBalance ? "eye.slash" : "eye")
                                .font(.system(size: 11))
                                .foregroundStyle(DS.Palette.text3)
                                .frame(width: 24, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    NavigationLink {
                        PersonalLedgerPage()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(hideHomeBalance ? "¥ ****" : PersonalLedgerSummaryStore.formatYuan(ledgerSummary.totalCents))
                                .font(.system(size: 18, weight: .bold, design: .monospaced).monospacedDigit())
                                .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Text("记账本 ›")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(DS.Palette.brass)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .frame(width: 124, alignment: .leading)
            }

            if !deepEngine.readiness.recommendationHint.isEmpty {
                Text(deepEngine.readiness.recommendationHint)
                    .font(.system(size: 11))
                    .foregroundStyle(isDay ? Color(hex: 0x3B5066) : Color.white.opacity(0.76))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Color.clear
                .overlay {
                    Image(isDay ? "StarWolfHeroBannerDay" : "StarWolfHeroBanner")
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: isDay
                            ? [Color(hex: 0xF7FAFD, opacity: 0.94), Color(hex: 0xF7FAFD, opacity: 0.84), Color(hex: 0xF7FAFD, opacity: 0.68)]
                            : [Color(hex: 0x0A0F18, opacity: 0.92), Color(hex: 0x0A0F18, opacity: 0.78), Color(hex: 0x0A0F18, opacity: 0.60)],
                        startPoint: .leading, endPoint: .trailing
                    )
                }
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(DS.Palette.cold.opacity(isDay ? 0.28 : 0.34), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var topStatusAndActionsBar: some View {
        HStack(spacing: 4) {
            Button {
                DSHaptics.tap()
                quickFlow.activeSheet = .pocketAdvisor
            } label: {
                Label("学习助手", systemImage: "location.north.circle")
                    .foregroundStyle(DS.Palette.brass)
                    .frame(maxWidth: .infinity, minHeight: 42)
            }
            Button {
                DSHaptics.tap()
                quickFlow.activeSheet = .schoolCheckIn
            } label: {
                Label("在校完成", systemImage: "checklist")
                    .frame(maxWidth: .infinity, minHeight: 42)
            }
            Button {
                DSHaptics.tap()
                studyTone = studyTone == .day ? .night : .day
            } label: {
                Image(systemName: studyTone == .day ? "sun.max.fill" : "moon.stars.fill")
                    .foregroundStyle(studyTone == .day ? DS.Palette.brass : DS.Palette.text2)
                    .frame(minWidth: 42, minHeight: 42)
            }
            .accessibilityLabel(studyTone == .day ? "当前日间模式，点按切换夜间" : "当前夜间模式，点按切换日间")
            Menu {
                Button { studyTone = .day } label: { Label("日间模式", systemImage: studyTone == .day ? "checkmark" : "sun.max") }
                Button { studyTone = .night } label: { Label("夜间模式", systemImage: studyTone == .night ? "checkmark" : "moon.stars") }
                Button { studyTone = .system } label: { Label("跟随系统", systemImage: studyTone == .system ? "checkmark" : "circle.lefthalf.filled") }
                Divider()
                Button { quickFlow.openSearch() } label: { Label("搜公式", systemImage: "magnifyingglass") }
                Button { showIdeaSheet = true } label: { Label("灵感 · \(ideaStore.items.count)", systemImage: "sparkles") }
                Button { quickFlow.activeSheet = .quickLedger } label: { Label("快速记账", systemImage: "wallet.pass") }
                Button { quickFlow.activeSheet = .quickInbox } label: { Label("闪电入箱", systemImage: "bolt.fill") }
                Divider()
                Button { quickFlow.activeSheet = .qrPair } label: {
                    Label(core.status.isNodeV3 ? "电脑已连接" : "扫码连电脑", systemImage: "qrcode.viewfinder")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(minWidth: 42, minHeight: 42)
                    .overlay(alignment: .topTrailing) {
                        Circle().fill(core.status.isNodeV3 ? DS.Palette.success : DS.Palette.text3)
                            .frame(width: 6, height: 6).padding(7)
                    }
            }
            .accessibilityLabel("更多快捷操作")
        }
        .buttonStyle(.plain)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(DS.Palette.text1)
        .background(DS.Palette.card)
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.Palette.separator, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func triggerWorkspaceSwitch(_ target: HomeLayoutMode) {
        guard target != mode else { return }
        DSHaptics.tap()
        switchingToMode = target
        switchProgress = 0.08
        withAnimation(.easeOut(duration: 0.30)) {
            switchProgress = 1.0
        }
        let identity = store.spaceFileToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            guard identity == store.spaceFileToken && switchingToMode == target else { return }
            homeModeRaw = target.rawValue
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.40) {
            withAnimation(.easeOut(duration: 0.14)) {
                switchingToMode = nil
            }
        }
    }

    private func workspaceReloadVeil(target: HomeLayoutMode) -> some View {
        ZStack {
            DS.Palette.canvas.opacity(0.95).ignoresSafeArea()
            VStack(spacing: 12) {
                Text("WORKSPACE // \(target.code)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(target.accent)
                Text("正在载入「\(target.title)」")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(DS.Palette.text1)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(DS.Palette.separator)
                        Rectangle()
                            .fill(target.accent)
                            .frame(width: geo.size.width * switchProgress)
                    }
                }
                .frame(width: 210, height: 3)
                Text(target.subtitle)
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text3)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
        }
    }

    // =========================================================================
    // 模式 1：🌙 晚自习（超大居中作业计时盘 + 纯净单列任务时间轴，无坐标图无杂项）
    // =========================================================================

    private func nightStudyLayout(heroTask: PlanTask?, pendingMinutes: Int) -> some View {
        let activeHW = pacer.activeItem
        return VStack(spacing: 14) {
            // 顶部联动显示当前锁定的固定攻关靶点
            if let raid = raidStore.lockedItem {
                Button {
                    DSHaptics.tap()
                    showRaidSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "target")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(DS.Palette.brass)
                        Text("主攻 · \(raid.subject)｜\(raid.topic)")
                            .font(DS.Typography.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                        Spacer()
                        Text("\(raid.doneRounds)/\(raid.targetRounds)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.brass)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            // 居中超大晚自习防烂尾计时仪表盘
            DSHeroCard(accent: DS.Palette.accent) {
                VStack(spacing: 12) {
                    Text(activeHW != nil ? "晚自习防烂尾 · \(activeHW!.subject)" : "晚自习专注计时")
                        .font(DS.Typography.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)

                    Text(activeHW != nil
                         ? String(format: "%02d:%02d", activeHW!.elapsedSeconds / 60, activeHW!.elapsedSeconds % 60)
                         : "\(pendingMinutes)m")
                        .font(.system(size: 46, weight: .bold, design: .monospaced))
                        .foregroundStyle(DS.Palette.text1)

                    Text(activeHW != nil
                         ? "\(activeHW!.title) · 今晚预计 \(pacer.predictedFinishTimeString) 全部写完"
                         : (heroTask?.name ?? "把今晚要完成的第一件事写下来"))
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text2)
                        .multilineTextAlignment(.center)

                    if let hw = activeHW {
                        HStack(spacing: 8) {
                            Button {
                                DSHaptics.tap()
                                pacer.startOrToggleTimer(for: hw.id)
                            } label: {
                                Label(pacer.isRunning ? "暂停计时" : "开始写这一科", systemImage: pacer.isRunning ? "pause.fill" : "play.fill")
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))

                            Button("标星跳过") {
                                DSHaptics.tap()
                                pacer.starAndSkipToNext(hw.id)
                            }
                            .frame(minHeight: 46)
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Button("写完了") {
                                pacer.completeItem(hw.id)
                            }
                            .frame(minHeight: 46)
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    } else if let next = heroTask {
                        let state = store.timer(for:next.id)
                        if !state.note.isEmpty {
                            Text("上次停在 " + state.note).font(DS.Typography.small).foregroundStyle(DS.Palette.brass)
                        }
                        NavigationLink { TimerPage(initialTaskID:next.id) } label: {
                            Label(state.isRunning ? "回到计时" : "打开这项任务",systemImage:"timer").frame(maxWidth:.infinity)
                        }.buttonStyle(LSButtonStyle())
                        NavigationLink { TimerPage(initialMode:"evening") } label: {
                            Text("按空档安排整晚").frame(maxWidth:.infinity)
                        }.buttonStyle(LSButtonStyle(kind:.ghost))
                    } else {
                        NavigationLink {
                            AddTaskSheet(defaultDate:TaskDate.taskKey(for:Date()))
                        } label: {
                            Label("安排任务、长期目标或作业", systemImage: "plus.circle.fill")
                                .font(DS.Typography.bodyStrong)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    }
                }
                .frame(maxWidth: .infinity)
            }

            // 纯净单列今晚任务轴
            tonightTasksCard

            // 底部温和双辅助：扣桌专注 + 写不完顺延
            HStack(spacing: 8) {
                Button {
                    DSHaptics.tap()
                    AppFlowCoordinator.shared.activeSheet = .faceDownFocus
                } label: {
                    Label("扣桌自动计时", systemImage: "iphone.gen3")
                        .font(DS.Typography.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))

                Button {
                    DSHaptics.tap()
                    showLightenSheet = true
                } label: {
                    Label("写不完了？帮我顺延", systemImage: "slider.horizontal.3")
                        .font(DS.Typography.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    // =========================================================================
    // 模式 2：🎯 刷题复盘（首屏顶部直接 2×3 提分工具矩阵 + 横滑复盘带 + 底部倒数）
    // =========================================================================

    private func drillReviewLayout(heroTask: PlanTask?, pendingMinutes: Int) -> some View {
        VStack(spacing: 14) {
            // 顶部：固定攻关知识点目标台
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("PINNED RAID // 固定攻关知识点")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.brass)
                        Spacer()
                        Button {
                            DSHaptics.tap()
                            showRaidSheet = true
                        } label: {
                            Text("设定/切换 (\(raidStore.items.count)) ›")
                                .font(DS.Typography.small.weight(.semibold))
                                .foregroundStyle(DS.Palette.brass)
                        }
                        .buttonStyle(.plain)
                    }

                    if let raid = raidStore.lockedItem {
                        HStack(alignment: .firstTextBaseline) {
                            Text("[\(raid.subject)] \(raid.topic)")
                                .font(DS.Typography.cardTitle)
                                .foregroundStyle(DS.Palette.text1)
                            Spacer()
                            Text("\(raid.doneRounds)/\(raid.targetRounds) 轮")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(DS.Palette.brass)
                        }

                        if !raid.note.isEmpty {
                            Text(raid.note)
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text3)
                                .lineLimit(2)
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(DS.Palette.separator)
                                Rectangle().fill(DS.Palette.brass).frame(width: geo.size.width * raid.progressRatio)
                            }
                        }
                        .frame(height: 4)

                        HStack(spacing: 8) {
                            Button {
                                DSHaptics.success()
                                raidStore.incrementRound(id: raid.id)
                            } label: {
                                Label("攻关打卡 +1", systemImage: "checkmark.circle.fill")
                                    .font(DS.Typography.caption.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 38)
                            }
                            .buttonStyle(LSButtonStyle(kind: .primary))

                            Button {
                                triggerWorkspaceSwitch(.nightStudy)
                            } label: {
                                Text("进自习室攻关 ›")
                                    .font(DS.Typography.caption.weight(.semibold))
                                    .frame(minHeight: 38)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    } else {
                        Button {
                            DSHaptics.tap()
                            showRaidSheet = true
                        } label: {
                            Label("设定你的第一个固定攻关知识点", systemImage: "plus.circle")
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }
            }
            .overlay(Rectangle().frame(width: 3).foregroundStyle(DS.Palette.brass), alignment: .leading)

            // 首屏高频实用 6 宫格（零滚动直接用）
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

            // 中段横滑深度提分专列（与晚自习纵向完全不同的横滑布局）
            VStack(alignment: .leading, spacing: 8) {
                Text("考后与作文专项")
                    .font(DS.Typography.sectionTitle)
                    .foregroundStyle(DS.Palette.text2)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        horizontalFocusPill(title: "作文外科手术", sub: "改 3 句 + 换冷门事例", icon: "wand.and.stars", tint: Color(hex: 0x5BA4E6)) {
                            EssayUpgradeSheet()
                        }
                        horizontalFocusPill(title: "纸笔静默考场", sub: "无声双震分段提醒", icon: "stopwatch", tint: DS.Palette.brass) {
                            PaperExamSimPage()
                        }
                        horizontalFocusPill(title: "薄弱知识点", sub: "四态诊断不误染红", icon: "waveform.path.ecg", tint: DS.Palette.success) {
                            LiveKnowledgeStatusPage()
                        }
                    }
                }
            }

            // 独立单推 2 分钟速记卡
            singleDailyQuickDrillCard

            // 底部精简倒数与作业提醒条
            NavigationLink {
                ExamCountdownPlannerPage()
            } label: {
                HStack {
                    Image(systemName: "calendar.badge.clock")
                        .foregroundStyle(DS.Palette.warning)
                    Text("\(countdown.examName) 倒数 \(countdown.daysRemaining) 天 · 今晚待办约 \(pendingMinutes)m")
                        .font(DS.Typography.caption.weight(.semibold))
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    Text("排期 ›")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.brass)
                }
                .padding(12)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    // =========================================================================
    // 模式 3：📊 数据看板（首屏超大 8 视图可切换坐标图 + 滑坡提醒 + 战略 3 联卡）
    // =========================================================================

    private func dataBoardLayout(pendingCount: Int, pendingMinutes: Int) -> some View {
        let slides = slipStore.hiddenSlideSubjects()
        return VStack(spacing: 14) {
            // 首屏直接放大 8 视图可切换学情坐标大卡（核心视觉焦点）
            StudyCurvesCardView(allowFullScreenLink: true, chartHeight: 245)

            // 3 格紧凑全局态势条（放在坐标图下方，与晚自习/刷题完全不同位置）
            HStack(spacing: 8) {
                metricStripTile(title: "今晚作业", value: pendingCount == 0 ? "已清零" : "剩 \(pendingCount) 项", sub: "约 \(pendingMinutes)m", tint: DS.Palette.brass)
                metricStripTile(title: "已录考试", value: "\(slipStore.records.count) 次", sub: "加密存档", tint: Color(hex: 0x5BA4E6))
                metricStripTile(title: countdown.examName, value: "倒数 \(countdown.daysRemaining) 天", sub: "冲刺节点", tint: DS.Palette.success)
            }

            // 隐性滑坡温和预警（有数据时自动高亮）
            if !slides.isEmpty {
                DSCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("学科隐性滑坡提醒")
                            .font(DS.Typography.caption.weight(.bold))
                            .foregroundStyle(DS.Palette.warning)
                        ForEach(slides.prefix(2), id: \.subject) { s in
                            Text("• \(s.subject) 近 3 次得分率回落 \(Int(s.drop))%，建议本周优先安排 18 分钟短卷巩固。")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text2)
                        }
                    }
                }
            }

            // 战略 3 联操作卡
            HStack(spacing: 8) {
                NavigationLink {
                    ScoreSlipScanPage()
                } label: {
                    compactActionTile(icon: "camera.viewfinder", title: "拍成绩条", tint: DS.Palette.brass)
                }
                .buttonStyle(.plain)

                NavigationLink {
                    ExamCountdownPlannerPage()
                } label: {
                    compactActionTile(icon: "calendar.badge.clock", title: "倒推排期", tint: Color(hex: 0x5BA4E6))
                }
                .buttonStyle(.plain)

                Button {
                    DSHaptics.tap()
                    showWeeklyPoster = true
                } label: {
                    compactActionTile(icon: "photo.badge.arrow.down", title: "隐分周报图", tint: DS.Palette.success)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // =========================================================================
    // 模式 4：📖 早读背诵馆（暖纸琥珀护眼大字排版 · 挖空/生词/语音复盘）
    // =========================================================================

    private func morningReciteLayout(heroTask: PlanTask?) -> some View {
        VStack(spacing: 16) {
            singleDailyQuickDrillCard

            // 2 张大字早读专属卡
            HStack(spacing: 10) {
                toolTile(icon: "rectangle.and.pencil.and.ellipsis", title: "拍书挖空默写", subtitle: "古诗文/政史地秒遮罩", tint: Color(hex: 0xE8B058)) {
                    ClozeRecitePage()
                }
                toolTile(icon: "character.book.closed", title: "真题高频生词", subtitle: "熟词生义早读过一遍", tint: DS.Palette.brass) {
                    RealExamVocabPage()
                }
            }

            // 柔和 5 分钟起步 + 60 秒呼吸 / 闭眼听口播
            DSHeroCard(accent: Color(hex: 0xE8B058)) {
                VStack(spacing: 12) {
                    Text("早读稳稳过一遍，不赶进度零压迫")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(Color(hex: 0xE8B058))

                    if start5Active || readingPaused {
                        ProgressView(value:Double(readingMinutes*60-start5SecLeft),total:Double(readingMinutes*60)).tint(DS.Palette.brass)
                        Text(String(format: "%02d:%02d", start5SecLeft / 60, start5SecLeft % 60))
                            .font(DS.Typography.numericLarge)
                            .foregroundStyle(DS.Palette.text1)
                        HStack(spacing: 8) {
                            Button("提前结束") {
                                start5Active = false
                                readingPaused = false
                                let used = max(0,readingMinutes*60-start5SecLeft)
                                if used >= 60 { os.logAction(mode:"5min",task:"早读",durationMin:used/60,outcome:"early_stop") }
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .buttonStyle(LSButtonStyle(kind: .primary))

                            Button(readingPaused ? "继续" : "暂停") {
                                if readingPaused {
                                    readingDeadline = Date().addingTimeInterval(Double(start5SecLeft))
                                } else {
                                    start5SecLeft = max(0,Int(ceil(readingDeadline.timeIntervalSinceNow)))
                                }
                                readingPaused.toggle()
                                start5Active = !readingPaused
                            }
                                .frame(minHeight: 46)
                                .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    } else {
                        Text(heroTask?.name ?? "背 3 个真题生词或默写 1 段必背古诗就够了")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text2)
                            .multilineTextAlignment(.center)

                        Button {
                            DSHaptics.tap()
                            begin5MinStart(taskName: heroTask?.name ?? "早读 5 分钟起步")
                        } label: {
                            Label("轻轻开始 5 分钟早读", systemImage: "play.fill")
                                .font(DS.Typography.bodyStrong)
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))

                        HStack(spacing: 8) {
                            Button {
                                DSHaptics.tap()
                                AppFlowCoordinator.shared.activeSheet = .breathCalm
                            } label: {
                                Label("60 秒呼吸", systemImage: "wind")
                                    .font(DS.Typography.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 42)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))

                            Button {
                                DSHaptics.tap()
                                AppFlowCoordinator.shared.activeSheet = .audioReview
                            } label: {
                                Label("闭眼听口播", systemImage: "headphones")
                                    .font(DS.Typography.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 42)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 4)
    }

    // =========================================================================
    // 模式 5：🌿 休整护航站（柔绿静谧 · 正版番剧/QQ音乐内置去广告观影仓 + 灵感墙）
    // =========================================================================

    private func recoverySanctuaryLayout() -> some View {
        let filteredSites = relaxStore.sites.filter { relaxCategory == nil || $0.category == relaxCategory }

        return VStack(spacing: 14) {
            // 顶部护航头卡：15 分钟温柔充电闹钟 + 去广告状态
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("RECOVERY SANCTUARY // 休整护航站")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(DS.Palette.success)
                            Text("已隐藏倒计时与作业压力 · 安心充会儿电")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text2)
                        }
                        Spacer()
                        if relaxClockActive {
                            Text(String(format: "%02d:%02d", relaxClockRemainSec / 60, relaxClockRemainSec % 60))
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .foregroundStyle(DS.Palette.success)
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            DSHaptics.tap()
                            if relaxClockActive {
                                relaxClockActive = false
                                relaxClockRemainSec = 0
                            } else {
                                restDeadline = Date().addingTimeInterval(900)
                                relaxClockRemainSec = 15 * 60
                                relaxClockActive = true
                            }
                        } label: {
                            Label(relaxClockActive ? "停止充电闹钟" : "15 分钟温柔闹钟", systemImage: "timer")
                                .font(DS.Typography.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 38)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        Button {
                            DSHaptics.tap()
                            showAddRelaxBox.toggle()
                        } label: {
                            Label("添加站点", systemImage: "plus")
                                .font(DS.Typography.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 38)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                    }
                }
            }
            .overlay(Rectangle().frame(width: 3).foregroundStyle(DS.Palette.success), alignment: .leading)

            // 添加自定义站点表单（展开时显示）
            if showAddRelaxBox {
                DSCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(RelaxSiteCategory.allCases) { cat in
                                    let active = newRelaxCategory == cat
                                    Button {
                                        DSHaptics.tap()
                                        newRelaxCategory = cat
                                    } label: {
                                        Text(cat.label)
                                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                            .foregroundStyle(active ? Color.black : DS.Palette.text2)
                                            .padding(.horizontal, 9)
                                            .frame(height: 28)
                                            .background(active ? DS.Palette.success : DS.Palette.canvas)
                                            .overlay(Rectangle().stroke(active ? DS.Palette.success : DS.Palette.separator, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        TextField("名称（如：我常看的番剧站 / QQ音乐歌单）", text: $newRelaxName)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text1)
                            .padding(9)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        TextField("网址（如：https://...）", text: $newRelaxUrl)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text1)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(9)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        TextField("备注（可选）", text: $newRelaxDesc)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text1)
                            .padding(9)
                            .background(DS.Palette.canvas)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        HStack(spacing: 8) {
                            Button("保存并启用内置去广告") {
                                guard !newRelaxName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                      !newRelaxUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                                DSHaptics.success()
                                relaxStore.add(category: newRelaxCategory, name: newRelaxName, url: newRelaxUrl, desc: newRelaxDesc)
                                newRelaxName = ""
                                newRelaxUrl = ""
                                newRelaxDesc = ""
                                showAddRelaxBox = false
                            }
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .buttonStyle(LSButtonStyle(kind: .primary))

                            Button("取消") { showAddRelaxBox = false }
                                .frame(minHeight: 38)
                                .buttonStyle(LSButtonStyle(kind: .ghost))
                        }
                    }
                }
            }

            // 分类筛选胶囊
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    relaxCategoryPill(title: "全部 (\(relaxStore.sites.count))", active: relaxCategory == nil) {
                        relaxCategory = nil
                    }
                    ForEach(RelaxSiteCategory.allCases) { cat in
                        relaxCategoryPill(title: cat.label, active: relaxCategory == cat) {
                            relaxCategory = cat
                        }
                    }
                }
            }

            // 2 列高质感充电站卡片网格（点击直接进内置三层去广告护航观影仓）
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(filteredSites) { site in
                    Button {
                        DSHaptics.tap()
                        activeRelaxSite = site
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(site.category.badgeText)
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(DS.Palette.success)
                                Spacer()
                                Image(systemName: relaxStore.adBlockEnabled ? "shield.checkered" : "arrow.up.right")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(DS.Palette.success.opacity(0.85))
                            }
                            Text(site.name)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                                .lineLimit(1)
                            Text(site.desc)
                                .font(.system(size: 11))
                                .foregroundStyle(DS.Palette.text3)
                                .lineLimit(2)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            relaxStore.remove(id: site.id)
                        } label: {
                            Label("删除该站点", systemImage: "trash")
                        }
                    }
                }
            }

            // 底部灵感速记入口卡 + 回到自习室
            Button {
                DSHaptics.tap()
                showIdeaSheet = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(DS.Palette.brass)
                        .frame(width: 34, height: 34)
                        .background(DS.Palette.brass.opacity(0.14))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("灵感速记墙（已存 \(ideaStore.items.count) 条）")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                        Text("看番听歌冒出的金句、顿悟或奇思妙想，随手记一笔")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DS.Palette.brass)
                }
                .padding(12)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.4), lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                triggerWorkspaceSwitch(.nightStudy)
            } label: {
                Label("充好电了 → 切回「沉浸自习室」轻轻起步", systemImage: "moon.stars.fill")
                    .font(DS.Typography.bodyStrong)
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
        }
    }

    private func relaxCategoryPill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            DSHaptics.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color.black : DS.Palette.text2)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(active ? DS.Palette.success : DS.Palette.card)
                .overlay(Rectangle().stroke(active ? DS.Palette.success : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 复用基础组件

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

    private func compactActionTile(icon: String, title: String, tint: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(DS.Typography.caption.weight(.semibold))
                .foregroundStyle(DS.Palette.text1)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(DS.Palette.card)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private func horizontalFocusPill<Dest: View>(title: String, sub: String, icon: String, tint: Color, @ViewBuilder dest: () -> Dest) -> some View {
        NavigationLink(destination: dest()) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.14))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                    Text(sub)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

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

    private var tonightTasksCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("今晚作业与计划（\(doneTasks.count)/\(tasks.count)）")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    NavigationLink {
                        AddTaskSheet(defaultDate:TaskDate.taskKey(for:Date()))
                    } label: {
                        Text("+ 加任务")
                            .font(DS.Typography.small.weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                    }
                    .buttonStyle(.plain)
                }

                if tasks.isEmpty {
                    Text("今天还没安排任务，点「加任务」添加。")
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Palette.text3)
                } else {
                    let limit = showAllTasks ? tasks.count : 4
                    ForEach(Array(tasks.prefix(limit))) { task in
                        let st = store.status(for: task.id)
                        let locked = plannerV3.isLocked(task.id)
                        HStack(spacing: 6) {
                            Button {
                                DSHaptics.tap()
                                if st == "done" { store.toggleTaskDone(task) }
                                else if store.timer(for:task.id).isRunning || st == "stopped" {
                                    GlobalToastCenter.shared.show("请在计时器核对当前状态")
                                } else { taskToComplete = task }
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

                    if tasks.count > 4 {
                        Button(showAllTasks ? "收起多余任务" : "展开其余 \(tasks.count - 4) 项任务") {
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
        .confirmationDialog("这项任务是否用了 AI 辅助？",
                            isPresented:Binding(get:{ taskToComplete != nil },set:{ if !$0 { taskToComplete=nil } }),
                            titleVisibility:.visible,presenting:taskToComplete) { task in
            CompletionChoices { mode in
                let timer = store.timer(for:task.id)
                if !timer.isRunning { store.finishTask(task,status:"done",elapsedMs:timer.elapsedMs,assisted:mode) }
            }
        }
        .onChange(of:store.spaceID) { _,_ in taskToComplete=nil }
    }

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

    private var lightenWorkloadSheet: some View {
        NavigationStack {
            LSPage(no: "EASE", en: "LIGHTEN", title: "写不完了？帮我减负",
                   subtitle: "先预览，再决定把哪些任务顺延到明天。",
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
                            let ticket = UUID(), owner = store.spaceID
                            previewTicket = ticket
                            Task {
                                guard previewTicket == ticket, owner == store.spaceID else { return }
                                let result = await plannerV3.previewReschedule(tasks: tasks, store: store, sync: sync)
                                guard previewTicket == ticket, owner == store.spaceID, showLightenSheet else { return }
                                previewBusy = false
                                guard let result else {
                                    GlobalToastCenter.shared.show("任务已变化或有重名，请核对今日计划。", isError: true)
                                    return
                                }
                                reschedulePreview = result
                                showLightenSheet = false
                            }
                        } label: {
                            Text(previewBusy ? "测算中…" : "查看今晚顺延方案（先预览再确认）")
                                .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                        .disabled(previewBusy || pendingTasks.isEmpty)

                        if plannerV3.canUndo(in: store) {
                            Button("一键撤销上次顺延") {
                                if plannerV3.undoLastReschedule(store: store) { showLightenSheet = false }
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
        .studyToneColorScheme()
    }

    private func begin5MinStart(taskName: String) {
        start5SecLeft = 300
        readingMinutes = 5
        readingPaused = false
        readingDeadline = Date().addingTimeInterval(300)
        start5Active = true
        os.logAction(mode: "5min", task: taskName, durationMin: 5, outcome: "started")
    }
}

// MARK: - 顶部模式与状态展开面板（主观自评与健康数据明确分界）

struct TodayStatusSheet: View {
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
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
        .preferredColorScheme(tone.scheme)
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
