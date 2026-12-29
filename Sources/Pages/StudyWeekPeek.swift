import SwiftUI

enum StudioDestination: Identifiable {
    case week, report, mistakes, geo(Int?, Int?, Bool), review(String), timer(String)

    var id: String {
        switch self {
        case .week: return "week"
        case .report: return "report"
        case .mistakes: return "mistakes"
        case let .geo(i, q, review): return "geo-\(i ?? -1)-\(q ?? -1)-\(review)"
        case let .review(id): return "review-" + id
        case let .timer(mode): return "timer-" + mode
        }
    }
}

struct StudioSheet: View {
    let target: StudioDestination
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: LocalStore

    var body: some View {
        Group {
            switch target {
            case .week: StudyWeekPeek()
            case .report: WeeklyEvidencePosterSheet()
            case let .geo(i, q, again): GeoMapPage(initialTopic: i, reviewErrors: again, initialQuestion: q)
            case .mistakes: NavigationStack {
                MistakeBookPage().toolbar { close }
            }
            case let .review(id): StudioReviewPage(recordID: id)
            case let .timer(mode): NavigationStack {
                TimerPage(initialMode: mode).toolbar { close }
            }
            }
        }
        .id(store.spaceFileToken)
    }
    private var close: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
    }
}

struct StudioWeekGraph: View {
    let week: StudioWeek
    private let labels = ["一","二","三","四","五","六","日"]

    var body: some View {
        let peak = max(60_000, week.days.map(\.ms).max() ?? 0)
        HStack(alignment: .bottom, spacing: DS.Spacing.xs) {
            ForEach(Array(week.days.enumerated()), id: \.offset) { index, day in
                let today = day.date == week.today
                VStack(spacing: DS.Spacing.tight) {
                    Text(day.future ? " " : day.ms == 0 ? "—" : day.ms < 60_000 ? "<1" : "\(day.ms / 60_000)")
                        .font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        Rectangle().fill(today ? DS.Palette.success : DS.Palette.brass)
                            .frame(width: 15, height: day.ms > 0 ? max(3, CGFloat(day.ms) / CGFloat(peak) * 52) : 0)
                    }.frame(height: 52, alignment: .bottom)
                    Text(labels[index]).font(.caption.weight(today ? .bold : .regular))
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(day.future ? DS.Palette.text4 : DS.Palette.text2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("周" + labels[index] + "，" + (day.future ? "未到" : day.ms == 0 ? "无记录" : StudioSession.shortTime(day.ms)))
            }
        }
    }
}

struct StudioDashboard: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var studio = StudyStudioStore.shared
    @State private var week: StudioWeek?
    let open: () -> Void

    var body: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack {
                    Text("本周进度").font(.headline)
                    Spacer()
                    Button("周报  ›", action: open).buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                }
                if let week {
                    HStack {
                        stat("本周有效", StudioSession.shortTime(week.total))
                        stat("逐题打点", "\(week.attempts) 题")
                        stat("待复习", "\(week.due) 题")
                    }
                    StudioWeekGraph(week: week)
                } else {
                    Text("请重新打开计时器以载入统计。").font(.footnote).foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .onAppear { refresh() }
        .onChange(of: store.dataVersion) { _, _ in refresh() }
        .onChange(of: studio.snapshot.records.first?.id) { _, _ in refresh() }
        .onChange(of: store.spaceID) { _, _ in refresh() }
    }

    private func refresh() { week = try? StudySchedule.week(store) }
    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(value).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
            Text(title).font(.caption2).foregroundStyle(DS.Palette.text3)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StudyWeekPeek: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var studio = StudyStudioStore.shared
    @State private var week: StudioWeek?
    @State private var destination: StudioDestination?
    @State private var applied = false
    @State private var showStrategy = false
    @State private var reviewCompletions = false

    var body: some View {
        VStack(spacing: DS.Spacing.md) {
            HStack {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text("WEEKLY · " + WeeklyDigestTracker.currentWeekKey)
                        .font(.caption2.monospaced().weight(.bold)).foregroundStyle(DS.Palette.brass)
                    Text("本周速览").font(.title2.bold())
                }
                Spacer()
                Button("关闭") { dismiss() }.buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
            }
            ScrollView {
                if let week { content(week) }
                else { Button("重新读取本周记录") { load() } }
            }
            HStack {
                Button("完整周报") { destination = .report }.buttonStyle(LSButtonStyle(kind: .ghost))
                Spacer()
                Button(studio.active == nil ? "安排下一段" : "继续计时") {
                    destination = .timer(studio.active?.mode ?? "evening")
                }.buttonStyle(LSButtonStyle())
            }
        }
        .padding(DS.Spacing.airy)
        .foregroundStyle(DS.Palette.text1)
        .background(DS.Palette.card)
        .presentationDetents([.height(540), .large])
        .presentationDragIndicator(.visible)
        .onAppear { studio.activate(store); load() }
        .onChange(of: store.dataVersion) { _, _ in load() }
        .onChange(of: studio.snapshot.records.first?.id) { _, _ in load() }
        .onChange(of: store.spaceID) { _, _ in dismiss() }
        .sheet(isPresented:$reviewCompletions, onDismiss:load) {
            NavigationStack { CompletionReviewPage() }.environmentObject(store)
        }
        .sheet(item: $destination, onDismiss: load) { StudioSheet(target: $0) }
    }

    private func load() { week = try? StudySchedule.week(store) }

    private func content(_ week: StudioWeek) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack {
                Text(StudioSession.shortTime(week.total)).font(.title.monospacedDigit().bold())
                Spacer()
                Text("本周完成 \(week.completed) 项").font(.subheadline)
            }
            StudioWeekGraph(week: week)
            HStack {
                Text(week.missing == 0 ? "每天都有记录" : "\(week.missing) 天无记录")
                Spacer()
                if week.prior > 0 {
                    Text(comparison(week))
                }
            }.font(.caption).foregroundStyle(DS.Palette.text3)
            Divider()
            let history = store.completionHistory()
            link(history.summary,history.ai > 0 ? "查看本周完成方式与独立复练" : "查看或补标完成方式") {
                reviewCompletions = true
            }
            if week.attempts > 0 {
                Text("逐题 \(week.attempts) 题 · 复做解决 \(week.recovered) 题 · 超时答完 \(week.slow) 题")
                    .font(.footnote).foregroundStyle(DS.Palette.text2)
            }
            if week.issues > 0 {
                link(week.retryLabel, "答错 \(week.wrong) · 卡住 \(week.stuck) · 跳过 \(week.skipped)") {
                    destination = .review(week.retry)
                }
            }
            if week.independentCount > 0 {
                link("脱离提示再做", "\(week.independentCount) 题") { destination = .review(week.independent) }
            }
            if week.due > 0 { link("到期错题", "\(week.due) 题") { destination = .mistakes } }
            if week.geo > 0 { link("地理读图再练", "\(week.geo) 题") { destination = .geo(nil, nil, true) } }
            if week.total == 0 { Text("本周暂无计时记录").font(.footnote) }
            if week.total > 0 {
                DisclosureGroup("下周建议", isExpanded: $showStrategy) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        ForEach(TodayDeepIntelligenceEngine.shared.weeklyInsights.prefix(2)) { insight in
                            Text(insight.headline).font(.footnote.weight(.medium))
                            Text(insight.detail).font(.caption).foregroundStyle(DS.Palette.text3)
                        }
                        Text("应用会将久坐提醒改为 75 分钟、娱乐提醒改为 20 分钟。运动目标按本周记录设为 15 或 30 分钟，中间档保持不变。")
                            .font(.caption).foregroundStyle(DS.Palette.text3)
                        Button(applied ? "已应用" : "应用这些设置") {
                            TodayDeepIntelligenceEngine.shared.applyWeeklyOptimizationStrategy()
                            applied = true
                        }.buttonStyle(LSButtonStyle(kind:.ghost, compact:true)).disabled(applied)
                    }.padding(.top, DS.Spacing.sm)
                }
                .tint(DS.Palette.brass).font(.subheadline)
            }
        }
    }

    private func comparison(_ w: StudioWeek) -> String {
        if w.total == w.prior { return "与上周同期相同" }
        return "比上周同期" + (w.total > w.prior ? "多 " : "少 ") + StudioSession.shortTime(abs(w.total - w.prior))
    }

    private func link(_ title: String, _ subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.subheadline.weight(.medium)).lineLimit(2)
                Spacer()
                Text(subtitle).font(.caption).foregroundStyle(DS.Palette.brass)
                Image(systemName: "chevron.right").font(.caption)
            }.frame(minHeight: 33).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
