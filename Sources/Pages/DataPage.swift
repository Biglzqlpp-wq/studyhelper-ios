import SwiftUI

/// 数据页：睡眠来自本机 `sleep-Fxerly.json`（HealthKit 或导入）。
/// 任务热力、成绩曲线、错题分布按 P3 逐项补。
struct DataPage: View {
    @EnvironmentObject private var store: LocalStore

    private var recentSleep: [SleepEntry] {
        Array(store.sleepEntries().prefix(7)).reversed()
    }

    private var maxHours: Double {
        max(8, recentSleep.map(\.hours).max() ?? 8)
    }

    private var averageHours: Double {
        guard !recentSleep.isEmpty else { return 0 }
        return recentSleep.map(\.hours).reduce(0, +) / Double(recentSleep.count)
    }

    private var lowNights: Int {
        recentSleep.filter { $0.hours < 6.5 }.count
    }

    private var subjectUsage: [SubjectUsage] {
        [
            SubjectUsage(name: "数学", ratio: 0.42, color: DS.Palette.subject("数学")),
            SubjectUsage(name: "物理", ratio: 0.31, color: DS.Palette.subject("物理")),
            SubjectUsage(name: "英语", ratio: 0.22, color: DS.Palette.subject("英语")),
            SubjectUsage(name: "化学", ratio: 0.16, color: DS.Palette.subject("化学")),
            SubjectUsage(name: "语文", ratio: 0.12, color: DS.Palette.subject("语文")),
            SubjectUsage(name: "地理", ratio: 0.06, color: DS.Palette.subject("地理"))
        ]
    }

    var body: some View {
        LSPage(no: "14", en: "STATS", title: "数据",
               subtitle: "只看能改变行动的数字。",
               sideTop: "WEEK 47",
               sideBottom: String(format: "%.1fh", averageHours)) {

            DSCard {
                VStack(alignment: .leading, spacing: 10) {
                    LSCardHeader(kicker: "SLEEP / 最近 7 天睡眠", tag: "小时")

                    if recentSleep.isEmpty {
                        EmptyStateView(icon: "bed.double",
                                       title: "还没有睡眠数据",
                                       message: "在「我的 → 健康」里连接 Apple 健康，或导入健康 App 导出的 XML。")
                    } else {
                        HStack(alignment: .bottom, spacing: 7) {
                            ForEach(recentSleep, id: \.date) { entry in
                                sleepBar(entry)
                            }
                        }
                        .frame(height: 128)
                        .padding(.top, 6)

                        HStack {
                            Text("低于 6.5 小时标红")
                            Spacer()
                            Text("数据源：本机存档")
                        }
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                    }
                }
            }

            LSStatStrip(items: [
                .init(value: String(format: "%.1f", averageHours), label: "平均睡眠"),
                .init(value: "\(lowNights)", label: "不足 6.5h", hot: lowNights > 0),
                .init(value: "\(store.rev)", label: "存档 rev")
            ])

            LSSection(index: "01", title: "六科用时", trailing: "待接入")

            DSCard {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(subjectUsage) { item in
                        VStack(spacing: 5) {
                            HStack {
                                Text(item.name)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                Spacer()
                                Text("— 分")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            LSProgressBar(value: item.ratio, tint: item.color, height: 3)
                        }
                    }
                    Text("六科用时需要任务计时回写归档；当前存档只含睡眠数据，接入后自动显示。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                        .padding(.top, 2)
                }
            }

            LSSection(index: "02", title: "数据状态")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("主存档版本", "rev \(store.rev)")
                    kv("本地状态", store.isDirty ? "有未同步改动" : "已同步",
                       tint: store.isDirty ? DS.Palette.warning : DS.Palette.success, last: true)
                    if let lastError = store.lastError {
                        Text(lastError)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .padding(.top, 8)
                    }
                }
            }
        }
    }

    private func sleepBar(_ entry: SleepEntry) -> some View {
        let low = entry.hours < 6.5
        let ratio = min(1, entry.hours / maxHours)
        return VStack(spacing: 5) {
            Text(String(format: "%.1f", entry.hours))
                .font(.system(size: 7, weight: .medium, design: .monospaced))
                .foregroundStyle(low ? DS.Palette.danger : DS.Palette.text4)
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.03))
                    Rectangle()
                        .fill(low ? DS.Palette.danger : DS.Palette.cold)
                        .frame(height: max(2, geo.size.height * ratio))
                        .shadow(color: low ? DS.Palette.danger.opacity(0.3) : .clear, radius: 5)
                }
            }
            Text(dayLabel(entry.date))
                .font(.system(size: 7, weight: .medium, design: .monospaced))
                .foregroundStyle(DS.Palette.text5)
        }
        .frame(maxWidth: .infinity)
    }

    private func dayLabel(_ date: String) -> String {
        date.split(separator: "-").last.map(String.init) ?? date
    }

    private func kv(_ key: String, _ value: String,
                    tint: Color = DS.Palette.text2, last: Bool = false) -> some View {
        HStack {
            Text(key)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
            Spacer()
            Text(value)
                .font(DS.Typography.label)
                .foregroundStyle(tint)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(DS.Palette.separator).frame(height: 1).opacity(0.5)
            }
        }
    }
}

private struct SubjectUsage: Identifiable {
    let name: String
    let ratio: Double
    let color: Color

    var id: String { name }
}
