import ActivityKit
import SwiftUI
import WidgetKit

@main
struct StudyHelperWidgetBundle: WidgetBundle {
    var body: some Widget {
        FocusLiveActivityWidget()
        ExamLiveActivityWidget()
        PlanScheduleLiveActivityWidget()
        StudySummaryWidget()
        StudyDeskWidget()
        WeekendBoardWidget()
        DailyCardWidget()
        QuickLaunchWidget()
        StudyFocusControl()
        StudyCompleteTaskControl()
        StudyDailyThreeControl()
        StudyReviewControl()
        StudyQuickNoteControl()
    }
}

/// 主屏 / 锁屏学习摘要：任务、词汇、错题、高考倒计时。
struct StudySummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StudyHelperStudySummary", provider: StudySummaryProvider()) { entry in
            StudySummaryView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("学习摘要")
        .description("查看今日任务、待复习词、到期错题和高考倒计时。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
        .contentMarginsDisabled()
    }
}

private struct StudySummaryEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

private struct StudySummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> StudySummaryEntry {
        StudySummaryEntry(date: Date(), snapshot: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (StudySummaryEntry) -> Void) {
        completion(StudySummaryEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StudySummaryEntry>) -> Void) {
        let snapshot = WidgetSnapshotStore.load()
        let now = Date()
        let dates = [now, now.addingTimeInterval(900), now.addingTimeInterval(1800), now.addingTimeInterval(2700)]
        let entries = dates.map { StudySummaryEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(900))))
    }
}

private struct StudySummaryView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    private let background = Color(red: 0.035, green: 0.045, blue: 0.06)
    private let card = Color(red: 0.075, green: 0.09, blue: 0.12)
    private let accent = Color(red: 0.96, green: 0.58, blue: 0.25)
    private let mint = Color(red: 0.36, green: 0.84, blue: 0.67)

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .accessoryCircular:
                circularView
            case .accessoryRectangular:
                rectangularView
            case .accessoryInline:
                Text(inlineText)
            default:
                mediumView
            }
        }
        .foregroundStyle(.white)
        .containerBackground(background, for: .widget)
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Image(systemName: "checklist")
                    .font(.system(size: 10, weight: .bold))
                Text("今日任务")
                    .font(.system(size: 10, weight: .semibold))
                Spacer(minLength: 0)
                Text("\(snapshot.todayDone)/\(snapshot.todayTotal)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
            }
            ProgressView(value: snapshot.taskProgress)
                .tint(accent)

            HStack(spacing: 8) {
                compactMetric(value: "\(snapshot.dueVocabCount)", label: "待复习词", color: mint)
                compactMetric(value: "\(snapshot.dueMistakeCount)", label: "错题到期", color: accent)
            }

            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Image(systemName: "flag.checkered")
                    .font(.system(size: 9))
                Text("高考还有 \(snapshot.gaokaoDays) 天")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
        .padding(4)
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("学习摘要")
                        .font(.system(size: 13, weight: .bold))
                    Text(snapshot.hasData ? dateLabel : "打开 App 同步一次数据")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer(minLength: 0)
                Text("\(snapshot.gaokaoDays) 天")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(accent)
            }

            HStack(spacing: 8) {
                metricCard(title: "今日任务",
                           value: "\(snapshot.todayDone)/\(snapshot.todayTotal)",
                           subtitle: taskSubtitle,
                           progress: snapshot.taskProgress,
                           color: accent)
                metricCard(title: "待复习词",
                           value: "\(snapshot.dueVocabCount)",
                           subtitle: snapshot.dueVocabCount > 0 ? "今天清掉" : "已经清空",
                           color: mint)
                metricCard(title: "错题到期",
                           value: "\(snapshot.dueMistakeCount)",
                           subtitle: snapshot.dueMistakeCount > 0 ? "按考点复习" : "今天没有",
                           color: Color(red: 0.98, green: 0.42, blue: 0.48))
            }

            HStack(spacing: 6) {
                Image(systemName: "flag.checkered")
                    .font(.system(size: 9))
                    .foregroundStyle(accent)
                Text("高考还有 \(snapshot.gaokaoDays) 天")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                Spacer(minLength: 0)
                Text(snapshot.nextTaskName.isEmpty ? "今天任务已清" : "下一项：\(snapshot.nextTaskName)")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
        }
        .padding(4)
    }

    private var circularView: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.18), lineWidth: 4)
            Circle()
                .trim(from: 0, to: snapshot.taskProgress)
                .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 1) {
                Text("\(snapshot.todayDone)")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text("/\(snapshot.todayTotal)")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "checklist").font(.system(size: 10))
                Text("任务 \(snapshot.todayDone)/\(snapshot.todayTotal)")
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                Text("高考 \(snapshot.gaokaoDays) 天")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(accent)
            }
            HStack(spacing: 10) {
                Text("词 \(snapshot.dueVocabCount)")
                Text("错题 \(snapshot.dueMistakeCount)")
            }
            .font(.system(size: 10))
            .foregroundStyle(.white.opacity(0.7))
        }
    }

    private func compactMetric(value: String, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            Text(label)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metricCard(title: String, value: String, subtitle: String,
                            progress: Double? = nil, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            Text(subtitle)
                .font(.system(size: 8))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
            if let progress {
                ProgressView(value: progress).tint(color)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card.opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var taskSubtitle: String {
        if snapshot.todayTotal == 0 { return "今天还没排" }
        return snapshot.todayDone == snapshot.todayTotal ? "全部完成" : "还剩 \(snapshot.todayTotal - snapshot.todayDone) 项"
    }

    private var dateLabel: String {
        guard snapshot.dateKey.count >= 10 else { return "学习摘要" }
        return String(snapshot.dateKey.suffix(5)).replacingOccurrences(of: "-", with: " / ")
    }

    private var inlineText: String {
        "任务 \(snapshot.todayDone)/\(snapshot.todayTotal) · 词 \(snapshot.dueVocabCount) · 错题 \(snapshot.dueMistakeCount) · 高考 \(snapshot.gaokaoDays) 天"
    }
}

/// 专注计时实时活动：锁屏卡片 + 灵动岛（展开 / 紧凑 / 最小）。
struct FocusLiveActivityWidget: Widget {
    private let accent = Color(red: 0.82, green: 0.25, blue: 0.22)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            VStack(spacing: 8) {
                HStack(alignment: .center, spacing: 12) {
                    Rectangle()
                        .fill(accent)
                        .frame(width: 3, height: 34)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(context.attributes.title)
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(context.attributes.subject) · \(context.attributes.totalMinutes) 分钟")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }

                    Spacer(minLength: 4)

                    CountdownLabel(endAt: context.state.endAt,
                                   paused: context.state.paused,
                                   pausedRemaining: context.state.pausedRemaining,
                                   size: 22)
                }

                // 锁屏直接暂停 / 继续 / 结束并结算。
                FocusLiveActivityButtons(paused: context.state.paused)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .activityBackgroundTint(Color(red: 0.045, green: 0.05, blue: 0.06))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Rectangle()
                            .fill(accent)
                            .frame(width: 2, height: 14)
                        Text(context.attributes.subject)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountdownLabel(endAt: context.state.endAt,
                                   paused: context.state.paused,
                                   pausedRemaining: context.state.pausedRemaining,
                                   size: 16,
                                   maxWidth: 96)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        Text(context.state.paused ? "已暂停 · 点继续恢复计时" : "专注进行中，切后台不会中断")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        FocusLiveActivityButtons(paused: context.state.paused)
                    }
                }
            } compactLeading: {
                Rectangle()
                    .fill(accent)
                    .frame(width: 3, height: 12)
            } compactTrailing: {
                // 紧凑尾部可用宽度约 44–50pt（各机型接近）；
                // 最坏要容纳 "10:59:59" / 三位数小时，11pt 圆体 + 50pt 上限留足缩放下限。
                CountdownLabel(endAt: context.state.endAt,
                               paused: context.state.paused,
                               pausedRemaining: context.state.pausedRemaining,
                               size: 11,
                               maxWidth: 50,
                               compactStyle: true)
            } minimal: {
                // 最小态只有约 22pt 圆区，放图标；字号收小避免顶到岛边。
                Image(systemName: "timer")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 22, height: 22)
            }
            .keylineTint(accent)
        }
    }
}

/// 整卷模拟考实时活动：锁屏与灵动岛显示同一截止时间。
struct ExamLiveActivityWidget: Widget {
    private let accent = Color(red: 0.96, green: 0.58, blue: 0.25)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ExamActivityAttributes.self) { context in
            HStack(alignment: .center, spacing: 12) {
                Rectangle()
                    .fill(accent)
                    .frame(width: 3, height: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text("模拟考")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                    Text(context.attributes.title)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(context.attributes.subject) · \(context.attributes.totalMinutes) 分钟")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                CountdownLabel(endAt: context.state.endAt,
                               paused: context.state.paused,
                               pausedRemaining: context.state.pausedRemaining,
                               size: 22)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .activityBackgroundTint(Color(red: 0.045, green: 0.05, blue: 0.06))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Rectangle().fill(accent).frame(width: 2, height: 14)
                        Text(context.attributes.subject)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountdownLabel(endAt: context.state.endAt,
                                   paused: context.state.paused,
                                   pausedRemaining: context.state.pausedRemaining,
                                   size: 16,
                                   maxWidth: 96)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text("模拟考")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.paused ? "已暂停 · 回到 App 继续" : "切后台倒计时继续 · 到点后回 App 自动交卷")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } compactLeading: {
                Rectangle().fill(accent).frame(width: 3, height: 12)
            } compactTrailing: {
                CountdownLabel(endAt: context.state.endAt,
                               paused: context.state.paused,
                               pausedRemaining: context.state.pausedRemaining,
                               size: 11,
                               maxWidth: 50,
                               compactStyle: true)
            } minimal: {
                Image(systemName: "pencil.and.scribble")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 22, height: 22)
            }
            .keylineTint(accent)
        }
    }
}

/// 用户选定的计划日程：锁屏与灵动岛显示距离固定开始时间的剩余量。
struct PlanScheduleLiveActivityWidget: Widget {
    private let accent = Color(red: 0.72, green: 0.78, blue: 0.84)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlanScheduleActivityAttributes.self) { context in
            HStack(alignment: .center, spacing: 12) {
                Rectangle().fill(accent).frame(width: 3, height: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text("日程倒计时")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                    Text(context.attributes.title)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(context.attributes.subject) · \(context.attributes.totalMinutes) 分钟")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                CountdownLabel(endAt: context.attributes.startAt,
                               paused: false,
                               pausedRemaining: nil,
                               size: 21,
                               endedText: "已开始")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .activityBackgroundTint(Color(red: 0.045, green: 0.05, blue: 0.06))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Rectangle().fill(accent).frame(width: 2, height: 14)
                        Text(context.attributes.subject)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountdownLabel(endAt: context.attributes.startAt,
                                   paused: false,
                                   pausedRemaining: nil,
                                   size: 16,
                                   maxWidth: 96,
                                   endedText: "开始")
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("到点后由提醒与专注活动接管")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            } compactLeading: {
                Rectangle().fill(accent).frame(width: 3, height: 12)
            } compactTrailing: {
                CountdownLabel(endAt: context.attributes.startAt,
                               paused: false,
                               pausedRemaining: nil,
                               size: 11,
                               maxWidth: 50,
                               compactStyle: true,
                               endedText: "开始")
            } minimal: {
                Image(systemName: "calendar")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 22, height: 22)
            }
            .keylineTint(accent)
        }
    }
}

/// 倒计时文本：运行中交给系统自更新，暂停时显示静态剩余时间。
/// - maxWidth: 显式宽度上限，防止长文本被容器挤压后溢出岛形 / 卡片。
/// - compactStyle: 紧凑态专用，圆体 + 更低的缩放下限，优先保证不截断。
private struct CountdownLabel: View {
    let endAt: Date?
    let paused: Bool
    let pausedRemaining: Int?
    let size: CGFloat
    var maxWidth: CGFloat? = nil
    var compactStyle: Bool = false
    var endedText: String? = nil

    var body: some View {
        Group {
            if paused, let pausedRemaining {
                Text(text(pausedRemaining))
            } else if let endAt {
                let now = Date()
                if endAt <= now, let endedText {
                    Text(endedText)
                } else {
                    let upper = endAt > now ? endAt : now
                    Text(timerInterval: now...upper, countsDown: true)
                }
            } else {
                Text("—")
            }
        }
        .font(.system(size: size,
                      weight: .semibold,
                      design: compactStyle ? .rounded : .monospaced))
        .monospacedDigit()
        .foregroundStyle(.white)
        .lineLimit(1)
        .allowsTightening(true)
        // 紧凑态最坏 "10:59:59"（8 字符）在 11pt 下约 53pt，超出 50pt 上限时靠缩放下限兜底。
        .minimumScaleFactor(compactStyle ? 0.6 : 0.72)
        .frame(maxWidth: maxWidth, alignment: .trailing)
        .layoutPriority(1)
    }

    /// 小时优先：100 分钟显示成 `1:40:00` 而不是 `100:00`，最长 8 字符。
    private func text(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, sec)
        }
        return String(format: "%02d:%02d", m, sec)
    }
}
