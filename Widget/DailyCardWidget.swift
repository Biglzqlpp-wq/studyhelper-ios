import SwiftUI
import WidgetKit

/// 锁屏每日一卡：公式 / 易错点 / 单词，每天轮换。
/// 点击由系统打开 App 的每日卡全文页（Widget 本身不能展开）。
struct DailyCardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StudyHelperDailyCard", provider: DailyCardProvider()) { entry in
            DailyCardWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("每日一卡")
        .description("锁屏上每天轮换一条公式、易错点或单词，内容来自你的错题与笔记。")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct DailyCardEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

private struct DailyCardProvider: TimelineProvider {
    func placeholder(in context: Context) -> DailyCardEntry {
        DailyCardEntry(date: Date(), snapshot: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (DailyCardEntry) -> Void) {
        completion(DailyCardEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DailyCardEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load()
        let next = Calendar.current.nextDate(after: now,
                                             matching: DateComponents(hour: 0, minute: 5),
                                             matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
        let entry = DailyCardEntry(date: now, snapshot: snapshot)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

private struct DailyCardWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    private var kindTitle: String {
        switch snapshot.dailyCardKind {
        case "formula": return "公式"
        case "word": return "单词"
        case "tip": return "易错点"
        default: return "每日一卡"
        }
    }

    private var icon: String {
        switch snapshot.dailyCardKind {
        case "formula": return "function"
        case "word": return "textformat.abc"
        default: return "exclamationmark.triangle"
        }
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: icon)
                            .font(.system(size: 12, weight: .semibold))
                        Text(kindTitle)
                            .font(.system(size: 7, weight: .bold))
                    }
                }
            case .accessoryInline:
                Text("\(kindTitle) · \(snapshot.dailyCardTitle)")
            default:
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: icon)
                            .font(.system(size: 9, weight: .semibold))
                        Text(kindTitle.uppercased())
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                        Spacer(minLength: 0)
                        Text("TAP")
                            .font(.system(size: 7, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Text(snapshot.dailyCardTitle.isEmpty ? "打开 App 生成今日卡片" : snapshot.dailyCardTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(snapshot.dailyCardBody.isEmpty ? "公式 / 易错点 / 单词每天轮换" : snapshot.dailyCardBody)
                        .font(.system(size: 9))
                        .lineLimit(2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(SystemDeepLink.dailyCard.url)
    }
}