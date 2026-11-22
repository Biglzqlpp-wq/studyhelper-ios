import SwiftUI

struct OverviewPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine

    private var tasks: [PlanTask] { store.todayTasks() }
    private var doneTasks: [PlanTask] { tasks.filter { store.status(for: $0.id) == "done" } }
    private var totalMinutes: Int { tasks.compactMap(\.plannedMinutes).reduce(0, +) }
    private var spentMinutes: Int {
        tasks.reduce(0) { $0 + store.timer(for: $1.id).elapsedMs / 60_000 }
    }

    private var currentTask: PlanTask? {
        tasks.first { store.status(for: $0.id) == "running" }
            ?? tasks.first { store.status(for: $0.id) != "done" }
            ?? tasks.first
    }

    var body: some View {
        LSPage(no: "01", en: "OVERVIEW", title: "今日作战",
               subtitle: "把今天该做的事，按顺序推进。",
               sideTop: headDate, sideBottom: headWeekday, back: false) {

            if let task = currentTask {
                hero(task)
            } else {
                DSCard {
                    VStack(alignment: .leading, spacing: 10) {
                        LSCardHeader(kicker: "CURRENT OPERATION / 当前任务")
                        Text("今天还没有任务")
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.text1)
                        Text(store.hasData
                             ? "去计划页添加，或在电脑端排好计划后同步。"
                             : "首次使用请先同步电脑端数据。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                        NavigationLink {
                            PlanPage()
                        } label: {
                            Text("打开计划")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                }
            }

            SyncStatusCard()

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                      spacing: 8) {
                LSKPI(label: "TODAY / 今日任务", value: "\(tasks.count)", unit: "项")
                LSKPI(label: "DONE / 已完成", value: "\(doneTasks.count)", unit: "项")
                LSKPI(label: "PLAN / 计划时长", value: "\(totalMinutes)", unit: "分钟")
                LSKPI(label: "FOCUS / 今日专注", value: "\(spentMinutes)", unit: "分钟", hot: true)
            }

            LSSection(index: "01", title: "今日任务", trailing: "全部 \(tasks.count)")

            DSCard(padding: 12) {
                if tasks.isEmpty {
                    EmptyStateView(icon: "tray",
                                   title: "今天还没有任务",
                                   message: store.hasData
                                   ? "去计划页添加，或在电脑端排好计划后同步。"
                                   : "首次使用请先同步电脑端数据。")
                } else {
                    VStack(spacing: 0) {
                        ForEach(tasks) { task in
                            TaskSummaryRow(task: task, status: store.status(for: task.id))
                        }
                    }
                }
            }

            LSSection(index: "02", title: "快捷入口",
                      trailing: String(format: "%02d", QuickEntry.allCases.count))

            // 不用 LazyVGrid：它在外层容器按可用高度测量时只保证第一行完整，
            // 第二行容易被裁掉或点不到。这里显式排版成行，行高由内容决定。
            VStack(spacing: 8) {
                ForEach(Array(stride(from: 0, to: QuickEntry.allCases.count, by: 2)), id: \.self) { start in
                    HStack(alignment: .top, spacing: 8) {
                        QuickLink(entry: QuickEntry.allCases[start])
                        if start + 1 < QuickEntry.allCases.count {
                            QuickLink(entry: QuickEntry.allCases[start + 1])
                        } else {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 6)
        }
        .refreshable { await sync.syncNow(reason: "refresh") }
    }

    // MARK: - 主任务卡

    @ViewBuilder
    private func hero(_ task: PlanTask) -> some View {
        let status = store.status(for: task.id)
        let timer = store.timer(for: task.id)
        let elapsedMS = timer.elapsedMs(now: Date())
        let elapsedMin = elapsedMS / 60_000
        let planned = max(1, task.plannedMinutes ?? 45)
        let progress = min(1, Double(elapsedMin) / Double(planned))

        DSCard {
            ZStack(alignment: .bottomTrailing) {
                Text("Ω")
                    .font(.system(size: 112, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.028))
                    .offset(x: 14, y: 34)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        Rectangle()
                            .fill(DS.Palette.accent)
                            .frame(width: 4, height: 4)
                            .rotationEffect(.degrees(45))
                        Text("CURRENT OPERATION / 当前任务")
                            .font(DS.Typography.label)
                            .tracking(1.8)
                            .foregroundStyle(DS.Palette.text4)
                    }

                    Text(task.name)
                        .font(DS.Typography.heroTitle)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)

                    HStack(spacing: 5) {
                        if !task.slot.isEmpty { Chip(text: "SLOT \(task.slot)") }
                        Chip(text: "PLAN \(planned)m")
                        Chip(text: status == "running" ? "FOCUS \(elapsedMin)m" : "FOCUS 未开始",
                             tint: status == "running" ? DS.Palette.accent : DS.Palette.text3)
                    }

                    VStack(spacing: 6) {
                        LSProgressBar(value: progress)
                        LSProgressMeta(left: "已专注 \(elapsedMin) / \(planned) 分",
                                       right: "\(Int(progress * 100))%")
                    }
                    .padding(.top, 2)

                    HStack(spacing: 8) {
                        NavigationLink {
                            TimerPage()
                        } label: {
                            HStack(spacing: 6) {
                                Text(status == "running" ? "继续专注" : "开始专注")
                                Text("START")
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())

                        NavigationLink {
                            PlanPage()
                        } label: {
                            Text("查看计划 ›")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                    .padding(.top, 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - 日期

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

/// 入口清单集中在一处：新增入口只要加一个 case，排版会自动多出一行，
/// 不会因为写死条数把后面的入口挤掉。
private enum QuickEntry: String, CaseIterable, Identifiable {
    case timer
    case plan
    case survey
    case mistake

    var id: String { rawValue }

    var title: String {
        switch self {
        case .timer: return "计时器"
        case .plan: return "计划"
        case .survey: return "每日问卷"
        case .mistake: return "错题本"
        }
    }

    var en: String {
        switch self {
        case .timer: return "TIMER"
        case .plan: return "PLAN"
        case .survey: return "SURVEY"
        case .mistake: return "MISTAKE"
        }
    }

    var icon: String {
        switch self {
        case .timer: return "timer"
        case .plan: return "calendar"
        case .survey: return "list.bullet.clipboard"
        case .mistake: return "exclamationmark.bubble"
        }
    }

    @ViewBuilder
    var destination: some View {
        switch self {
        case .timer: TimerPage()
        case .plan: PlanPage()
        case .survey: SurveyPage()
        case .mistake: MistakeBookPage()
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
