import AppIntents
import SwiftUI
import WidgetKit

/// #7 桌面/锁屏 30 秒交互盲测卡（仅记录轻量唤醒 self_report，绝不伪造正式独立做题掌握度）。
struct BlindFlashcardWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "30 秒盲测卡交互"
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "动作")
    var action: String

    init() {
        self.action = "next"
    }

    init(action: String) {
        self.action = action
    }

    func perform() async throws -> some IntentResult {
        let d = SystemSharedKey.defaults
        let keyIdx = "studyhelper.widget.flashcard.idx.v1"
        let keyCount = "studyhelper.widget.flashcard.selfreport.count.v1"
        let cur = d.integer(forKey: keyIdx)
        if action == "known" || action == "fuzzy" {
            d.set(d.integer(forKey: keyCount) + 1, forKey: keyCount)
        }
        d.set((cur + 1) % 6, forKey: keyIdx)
        WidgetCenter.shared.reloadTimelines(ofKind: "StudyHelperDailyCard")
        return .result()
    }
}

/// 锁屏每日一卡 + 主屏 30 秒交互盲测卡：公式 / 易错点 / 单词，免进 App 直接盲测。
struct DailyCardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StudyHelperDailyCard", provider: DailyCardProvider()) { entry in
            DailyCardWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("每日一卡 & 30 秒盲测")
        .description("锁屏轮换每日一卡；主屏中号支持免开 App 直接点「记得 / 模糊 / 换一题」。")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline, .systemMedium])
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
            case .systemMedium:
                interactiveBlindCard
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
        .containerBackground(for: .widget) {
            family == .systemMedium ? WidgetSystemColor.background : Color.clear
        }
        .widgetURL(SystemDeepLink.dailyCard.url)
    }

    private static let blindPrompts: [(title: String, cue: String)] = [
        ("定义域优先", "对数真数、分母、偶次根式在化简求导前第一步必须先写明范围"),
        ("均值不等式", "一正、二定、三相等，取等条件一定要代回原式验证"),
        ("动能定理避坑", "合外力做功等于 ΔEk，滑动摩擦力做功乘的是相对路程"),
        ("解析几何设直线", "过 x 轴定点优先设 x = my + t，避免遗漏斜率不存在"),
        ("离子方程式拆分", "强酸强碱可溶盐拆，弱酸弱碱沉淀气体单质氧化物不拆"),
        ("英语非谓语判断", "先找句中是否已有谓语：主动 doing / 被动 done / 目的 to do")
    ]

    private var interactiveBlindCard: some View {
        let d = SystemSharedKey.defaults
        let idx = d.integer(forKey: "studyhelper.widget.flashcard.idx.v1") % Self.blindPrompts.count
        let count = d.integer(forKey: "studyhelper.widget.flashcard.selfreport.count.v1")
        let card = (idx == 0 && !snapshot.dailyCardTitle.isEmpty)
            ? (title: snapshot.dailyCardTitle, cue: snapshot.dailyCardBody)
            : Self.blindPrompts[idx]

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("30S BLIND · 课间盲测（仅轻量唤醒）")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.brass)
                Spacer()
                Text("今日 \(count) 次")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WidgetSystemColor.text3)
            }
            Text(card.title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(WidgetSystemColor.text1)
                .lineLimit(1)
            Text(card.cue)
                .font(.system(size: 11))
                .foregroundStyle(WidgetSystemColor.text2)
                .lineLimit(2)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Button(intent: BlindFlashcardWidgetIntent(action: "known")) {
                    Text("✓ 记得")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(WidgetSystemColor.mint)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                Button(intent: BlindFlashcardWidgetIntent(action: "fuzzy")) {
                    Text("? 模糊")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(WidgetSystemColor.brass)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(WidgetSystemColor.card)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                Button(intent: BlindFlashcardWidgetIntent(action: "next")) {
                    Text("换一题 ›")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(WidgetSystemColor.text2)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(WidgetSystemColor.card)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
    }
}