import SwiftUI

/// 主页：第一屏给一个明确动作，往下才是数据与入口。
///
/// 主按钮优先级：进行中的计时 → 今日待完成任务 → 每日三题 → 今日词汇。
struct OverviewPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

    /// 快捷入口默认只露 4 个主要入口，其余收进「更多入口」。
    @State private var showAllEntries = false

    private static let primaryEntryCount = 4

    private var visibleEntries: [QuickEntry] {
        showAllEntries
            ? QuickEntry.allCases
            : Array(QuickEntry.allCases.prefix(Self.primaryEntryCount))
    }

    private var tasks: [PlanTask] { store.todayTasks() }
    private var doneTasks: [PlanTask] { tasks.filter { store.status(for: $0.id) == "done" } }
    private var pendingTasks: [PlanTask] { tasks.filter { store.status(for: $0.id) != "done" } }
    private var runningTask: PlanTask? { tasks.first { store.status(for: $0.id) == "running" } }
    private var totalMinutes: Int { tasks.compactMap(\.plannedMinutes).reduce(0, +) }
    private var spentMinutes: Int {
        tasks.reduce(0) { $0 + store.timer(for: $1.id).elapsedMs / 60_000 }
    }

    private var vocab: VocabState { VocabState(raw: store.rawValue(forKey: "ios.vocab")) }
    private var dueCount: Int { vocab.dueWords().count }

    private var dailyState: DailyThreeState? {
        let state = DailyThreePersistence.load(store: store)
        return state?.dateKey == DailyThreeSupport.todayKey() ? state : nil
    }

    private var dailySubject: String {
        dailyState?.subject ?? DailyThreeSupport.preferredSubject(store: store)
    }

    private var actionKind: TodayActionCard.Action {
        if runningTask != nil { return .timer }
        if !pendingTasks.isEmpty { return .overdue }
        return .daily3
    }

    private var actionTitle: String {
        switch actionKind {
        case .timer:
            return runningTask?.name ?? "继续当前专注"
        case .overdue:
            return pendingTasks.first?.name ?? "完成最近的任务"
        case .vocab:
            return "从今天的 \(dailyNew) 个词开始"
        case .daily3:
            return dailyState?.completed == true
                ? "今日三题已完成 · \(dailyState?.correctCount ?? 0)/3"
                : "\(dailySubject) 3 题 · 6 分钟"
        }
    }

    private var actionHint: String {
        switch actionKind {
        case .timer:
            return "计时还在走，回去把它收尾。"
        case .overdue:
            let remain = pendingTasks.count
            return "今天还有 \(remain) 个任务没完成，先做排在最前面的这个。"
        case .vocab:
            return dueCount > 0
                ? "有 \(dueCount) 个词到期，先复习再学新的。"
                : "今天没有任务，背词就是最小的一步。"
        case .daily3:
            return dailyState?.completed == true
                ? "三题已收工。错题会按间隔复习再次出现，今天先到这里。"
                : "今天没有任务，用三道薄弱题保持手感；离线也能用本地缓存。"
        }
    }

    private var actionPrimary: String {
        switch actionKind {
        case .timer: return "继续计时"
        case .overdue: return "开始专注"
        case .vocab: return "开始今日词汇"
        case .daily3: return dailyState?.completed == true ? "查看今日总结" : "开始每日三题"
        }
    }

    private var dailyNew: Int {
        VocabSettings.dailyNewWords(from: store.rawValue(forKey: "ios.settings"))
    }

    var body: some View {
        LSPage(no: "01", en: "TODAY OS", title: "今日行动中枢",
               subtitle: "四种工作方式随心切换 · 全量核心引擎支持本机离线运行。",
               sideTop: headDate, sideBottom: headWeekday, back: false) {

            TodayOSInlineBanner()

            HomeHeader(streak: vocab.streak, line: headerLine)

            TodayActionCard(action: actionKind,
                            title: actionTitle,
                            hint: actionHint,
                            primary: actionPrimary)

            DailyQuoteCard()

            VocabHomeCard()

            ReviewHomeCard()

            TimeHomeCard()

            HomeSuggestionCard()

            StudyAdviceCard()

            LSSection(index: "01", title: "快捷入口",
                      trailing: "\(visibleEntries.count)/\(QuickEntry.allCases.count)")

            // 显式两列排版：LazyVGrid 在外层按高度测量时容易裁掉最后一行。
            VStack(spacing: 8) {
                ForEach(Array(stride(from: 0, to: visibleEntries.count, by: 2)), id: \.self) { start in
                    HStack(alignment: .top, spacing: 8) {
                        QuickLink(entry: visibleEntries[start])
                        if start + 1 < visibleEntries.count {
                            QuickLink(entry: visibleEntries[start + 1])
                        } else {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            if QuickEntry.allCases.count > Self.primaryEntryCount {
                LSExpandRow(title: "更多入口",
                            count: showAllEntries ? nil : QuickEntry.allCases.count - Self.primaryEntryCount,
                            expanded: showAllEntries) {
                    withAnimation(.easeOut(duration: 0.18)) { showAllEntries.toggle() }
                }
                .padding(.horizontal, 2)
            }

            LSSection(index: "02", title: "今日任务", trailing: "完成 \(doneTasks.count)/\(tasks.count)")

            VStack(spacing: 8) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                          spacing: 8) {
                    LSKPI(label: "PLAN / 计划时长", value: "\(totalMinutes)", unit: "分钟")
                    LSKPI(label: "FOCUS / 已专注", value: "\(spentMinutes)", unit: "分钟", hot: true)
                }

                DSCard(padding: 12) {
                    if tasks.isEmpty {
                        EmptyStateView(icon: "tray",
                                       title: "今天还没有任务",
                                       message: store.hasData
                                       ? "去日历加一个，或在电脑端排好计划后同步。"
                                       : "首次使用请先同步电脑端数据。")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(tasks) { task in
                                TaskSummaryRow(task: task, status: store.status(for: task.id))
                            }
                        }
                    }
                }
            }

            SyncStatusCard()
        }
        .refreshable { await sync.syncNow(reason: "refresh") }
        .onAppear {
            // 每次进入刷新一次：主页按当前存档重算，不做额外缓存。
            if store.hasData { Task { await sync.syncNow(reason: "home-appear") } }
        }
    }

    private var headerLine: String {
        var parts: [String] = []
        if tasks.isEmpty {
            parts.append("今天还没有任务")
        } else {
            parts.append("今日 \(tasks.count) 个任务")
            if !pendingTasks.isEmpty { parts.append("剩 \(pendingTasks.count) 个") }
        }
        if dueCount > 0 { parts.append("\(dueCount) 个词待复习") }
        let todayEvents = CalendarData.load(store).filter { $0.dayKey == EventDate.dayKey(Date()) }
        if !todayEvents.isEmpty { parts.append("\(todayEvents.count) 个日程") }
        return parts.joined(separator: " · ")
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
        case "running": out.append(("进行中", DS.Palette.accent))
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

// MARK: - 快捷入口

/// 入口清单集中在一处：新增入口只要加一个 case，排版会自动多出一行。
private enum QuickEntry: String, CaseIterable, Identifiable {
    case vocab
    case timer
    case calendar
    case exam
    case listening
    case mistake
    case plan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vocab: return "每日学习"
        case .timer: return "计时器"
        case .calendar: return "日历"
        case .exam: return "试卷工坊"
        case .listening: return "英语精听"
        case .mistake: return "错题本"
        case .plan: return "计划"
        }
    }

    var en: String {
        switch self {
        case .vocab: return "VOCAB"
        case .timer: return "TIMER"
        case .calendar: return "CALENDAR"
        case .exam: return "EXAM"
        case .listening: return "LISTEN"
        case .mistake: return "MISTAKE"
        case .plan: return "PLAN"
        }
    }

    var icon: String {
        switch self {
        case .vocab: return "character.book.closed"
        case .timer: return "timer"
        case .calendar: return "calendar"
        case .exam: return "doc.text.magnifyingglass"
        case .listening: return "headphones"
        case .mistake: return "exclamationmark.bubble"
        case .plan: return "list.bullet.clipboard"
        }
    }

    @ViewBuilder
    var destination: some View {
        switch self {
        case .vocab: VocabPage()
        case .timer: TimerPage()
        case .calendar: CalendarPage()
        case .exam: ExamWorkshopPage()
        case .listening: ListeningPage()
        case .mistake: MistakeBookPage()
        case .plan: PlanPage()
        }
    }
}

private struct QuickLink: View {
    let entry: QuickEntry

    var body: some View {
        NavigationLink {
            entry.destination
        } label: {
            HStack(spacing: 8) {
                LSIconBadge(systemName: entry.icon, size: 22, tint: DS.Palette.text3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(entry.en)
                        .font(.system(size: 6.5, weight: .medium, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(DS.Palette.text5)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text("›")
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.text5)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .background(DS.Palette.card)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}
