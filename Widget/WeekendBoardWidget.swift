import SwiftUI
import WidgetKit

/// 周末学习看板：今天要打印的卷子、未刷完的薄弱专题与周末日程进度。
/// 只读 WidgetSnapshot，不直接访问主存档。
struct WeekendBoardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StudyHelperWeekendBoard", provider: WeekendBoardProvider()) { entry in
            WeekendBoardView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("周末学习看板")
        .description("待打印的卷子、薄弱专题和周末任务进度；点按进入看板勾选。")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct WeekendBoardEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

private struct WeekendBoardProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeekendBoardEntry {
        WeekendBoardEntry(date: Date(), snapshot: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (WeekendBoardEntry) -> Void) {
        completion(WeekendBoardEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeekendBoardEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load()
        completion(Timeline(entries: [WeekendBoardEntry(date: now, snapshot: snapshot)],
                            policy: .after(now.addingTimeInterval(15 * 60))))
    }
}

private struct WeekendBoardView: View {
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
        .widgetURL(SystemDeepLink.weekend.url)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                WidgetSectionLabel(text: "WEEKEND / 周末")
                Spacer(minLength: 0)
                Text(snapshot.weekendLabel.isEmpty ? "本周末" : snapshot.weekendLabel)
                    .font(.system(size: 7, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.text4)
                    .lineLimit(1)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(snapshot.printPaperCount)")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(WidgetSystemColor.accent)
                Text("张待打印")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(WidgetSystemColor.text3)
            }
            Text(snapshot.printPaperTitles.first ?? "今天没有要打印的卷子")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(WidgetSystemColor.text2)
                .lineLimit(1)

            Divider().overlay(WidgetSystemColor.hairline)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(snapshot.weakTopicCount)")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(WidgetSystemColor.mint)
                Text("个薄弱专题")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(WidgetSystemColor.text3)
            }
            Text(snapshot.weakTopicNames.first ?? "暂时没有薄弱专题")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(WidgetSystemColor.text2)
                .lineLimit(1)

            Spacer(minLength: 0)
            progressRow(compact: true)
        }
        .padding(2)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    WidgetSectionLabel(text: "PRINT / 今日打印")
                    Spacer(minLength: 0)
                    Text("\(snapshot.printPaperCount) 张")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetSystemColor.accent)
                }
                if snapshot.printPaperTitles.isEmpty {
                    Text("今天没有要打印的卷子")
                        .font(.system(size: 9))
                        .foregroundStyle(WidgetSystemColor.text4)
                } else {
                    ForEach(Array(snapshot.printPaperTitles.prefix(3).enumerated()), id: \.offset) { _, title in
                        HStack(spacing: 4) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 8))
                                .foregroundStyle(WidgetSystemColor.accent)
                            Text(title)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(WidgetSystemColor.text2)
                                .lineLimit(1)
                        }
                    }
                }

                Divider().overlay(WidgetSystemColor.hairline)

                HStack(spacing: 4) {
                    WidgetSectionLabel(text: "WEAK / 薄弱专题")
                    Spacer(minLength: 0)
                    Text("\(snapshot.weakTopicCount) 个")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetSystemColor.mint)
                }
                if snapshot.weakTopicNames.isEmpty {
                    Text("暂时没有薄弱专题")
                        .font(.system(size: 9))
                        .foregroundStyle(WidgetSystemColor.text4)
                } else {
                    ForEach(Array(snapshot.weakTopicNames.prefix(3).enumerated()), id: \.offset) { _, name in
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 8))
                                .foregroundStyle(WidgetSystemColor.mint)
                            Text(name)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(WidgetSystemColor.text2)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
                progressRow(compact: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 7) {
                WidgetSectionLabel(text: "PLAN / 周末")
                Text(snapshot.weekendLabel.isEmpty ? "周六 - 周日" : snapshot.weekendLabel)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.text2)
                    .lineLimit(1)
                ProgressView(value: weekendProgress)
                    .tint(WidgetSystemColor.accent)
                Text("完成 \(snapshot.weekendTaskDone)/\(snapshot.weekendTaskTotal)")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.text4)
                Spacer(minLength: 0)
                Text("高考 \(snapshot.gaokaoDays) 天")
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.accent)
            }
            .frame(width: 96, alignment: .leading)
        }
        .padding(2)
    }

    private func progressRow(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ProgressView(value: weekendProgress)
                .tint(WidgetSystemColor.accent)
            Text("周末任务 \(snapshot.weekendTaskDone)/\(snapshot.weekendTaskTotal)")
                .font(.system(size: compact ? 7.5 : 8, design: .monospaced))
                .foregroundStyle(WidgetSystemColor.text4)
        }
    }

    private var weekendProgress: Double {
        guard snapshot.weekendTaskTotal > 0 else { return 0 }
        return min(1, max(0, Double(snapshot.weekendTaskDone) / Double(snapshot.weekendTaskTotal)))
    }
}