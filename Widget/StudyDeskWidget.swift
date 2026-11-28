import SwiftUI
import WidgetKit

/// StandBy / 桌面作战台：充电横放时显示当前专注、今日完成度、下一项与到期复习。
struct StudyDeskWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StudyHelperStudyDesk", provider: StudyDeskProvider()) { entry in
            StudyDeskView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("桌面作战台")
        .description("专注倒计时、今日完成度、下一项任务和到期复习；支持直接开始/暂停与完成。")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct StudyDeskEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

private struct StudyDeskProvider: TimelineProvider {
    func placeholder(in context: Context) -> StudyDeskEntry {
        StudyDeskEntry(date: Date(), snapshot: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (StudyDeskEntry) -> Void) {
        completion(StudyDeskEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StudyDeskEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load()
        let entries = [0, 15, 30, 45].map {
            StudyDeskEntry(date: now.addingTimeInterval(TimeInterval($0 * 60)), snapshot: snapshot)
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60))))
    }
}

private struct StudyDeskView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                medium
            default:
                small
            }
        }
        .foregroundStyle(WidgetSystemColor.text1)
        .containerBackground(WidgetSystemColor.background, for: .widget)
        .widgetURL(SystemDeepLink.standby.url)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                WidgetSectionLabel(text: "DESK / 作战台")
                Spacer(minLength: 0)
                Text("\(snapshot.todayDone)/\(snapshot.todayTotal)")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.accent)
            }

            if snapshot.hasFocus {
                Text(snapshot.focusTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    SystemWidgetCountdown(endAt: snapshot.focusEndAt,
                                          paused: snapshot.focusPaused,
                                          pausedRemaining: snapshot.focusPausedRemaining,
                                          size: 24)
                    Text(snapshot.focusPaused ? "PAUSE" : "\(snapshot.focusTotalMinutes)M")
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetSystemColor.text4)
                }
            } else {
                Text(snapshot.nextTaskName.isEmpty ? "今天没有待办" : snapshot.nextTaskName)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(snapshot.nextTaskTime.isEmpty ? "打开 App 排计划" : "下一项 · \(snapshot.nextTaskTime)")
                    .font(.system(size: 8))
                    .foregroundStyle(WidgetSystemColor.text3)
            }

            ProgressView(value: snapshot.taskProgress)
                .tint(WidgetSystemColor.accent)

            HStack(spacing: 4) {
                WidgetMetric(icon: "arrow.triangle.2.circlepath",
                             value: "\(snapshot.dueReviewCount)", label: "到期复习",
                             tint: WidgetSystemColor.mint)
                WidgetMetric(icon: "textformat.abc",
                             value: "\(snapshot.dueVocabCount)", label: "待复习词",
                             tint: WidgetSystemColor.brass)
                WidgetMetric(icon: "exclamationmark.bubble",
                             value: "\(snapshot.dueMistakeCount)", label: "错题",
                             tint: WidgetSystemColor.text2)
            }

            Spacer(minLength: 0)
            WidgetFocusActions(snapshot: snapshot, compact: true)
        }
        .padding(2)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    WidgetSectionLabel(text: "STUDY DESK / 作战台")
                    Spacer(minLength: 0)
                    Text(snapshot.hasFocus ? "FOCUS" : "READY")
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .foregroundStyle(snapshot.hasFocus ? WidgetSystemColor.accent : WidgetSystemColor.text4)
                }

                if snapshot.hasFocus {
                    Text(snapshot.focusTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        SystemWidgetCountdown(endAt: snapshot.focusEndAt,
                                              paused: snapshot.focusPaused,
                                              pausedRemaining: snapshot.focusPausedRemaining,
                                              size: 28)
                        Text(snapshot.focusPaused ? "已暂停" : "\(snapshot.focusTotalMinutes) 分钟")
                            .font(.system(size: 8))
                            .foregroundStyle(WidgetSystemColor.text4)
                    }
                } else {
                    Text(snapshot.nextTaskName.isEmpty ? "今天没有待办" : snapshot.nextTaskName)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                    Text(snapshot.nextTaskTime.isEmpty ? "打开 App 排今天的计划" : "下一项 · \(snapshot.nextTaskTime)")
                        .font(.system(size: 9))
                        .foregroundStyle(WidgetSystemColor.text3)
                }

                VStack(spacing: 4) {
                    ProgressView(value: snapshot.taskProgress)
                        .tint(WidgetSystemColor.accent)
                    HStack {
                        Text("完成 \(snapshot.todayDone)/\(snapshot.todayTotal)")
                        Spacer()
                        Text("到期 \(snapshot.dueReviewCount) 考点")
                    }
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.text4)
                }

                Spacer(minLength: 0)
                WidgetFocusActions(snapshot: snapshot)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 7) {
                WidgetSectionLabel(text: "DUE / 到期")
                WidgetMetric(icon: "arrow.triangle.2.circlepath",
                             value: "\(snapshot.dueReviewCount)", label: "考点复习",
                             tint: WidgetSystemColor.mint)
                WidgetMetric(icon: "3.circle",
                             value: "\(snapshot.quizDone)/3", label: "今日三题",
                             tint: WidgetSystemColor.brass)
                WidgetMetric(icon: "tray",
                             value: "\(snapshot.inboxCount)", label: "收集箱",
                             tint: WidgetSystemColor.text2)
                Spacer(minLength: 0)
                Text("高考 \(snapshot.gaokaoDays) 天")
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.accent)
            }
            .frame(width: 88, alignment: .leading)
        }
        .padding(2)
    }
}