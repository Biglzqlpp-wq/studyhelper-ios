import SwiftUI

/// 数据页：睡眠与科目用时都来自主存档（随 `/api/save` 同步到云端）。
/// 任务热力、成绩曲线、错题分布按 P3 逐项补。
struct DataPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var review: ReviewStore
    @EnvironmentObject private var placement: PlacementStore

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

    private var subjectTotals: [SubjectTotal] {
        SubjectTimeData.summary(store, days: 7)
    }

    private var hasSubjectData: Bool {
        subjectTotals.contains { $0.minutes > 0 }
    }

    private var subjectUsage: [SubjectUsage] {
        let totals = subjectTotals
        let minutes = Dictionary(uniqueKeysWithValues: totals.map { ($0.subject, $0.minutes) })
        let peak = max(1, totals.map(\.minutes).max() ?? 0)
        return SubjectTimeData.subjects.map { name in
            let value = minutes[name] ?? 0
            return SubjectUsage(name: name,
                                minutes: value,
                                ratio: Double(value) / Double(peak),
                                color: DS.Palette.subject(name))
        }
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
                            Text("数据源：云端存档 rev \(store.rev)")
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

            LSSection(index: "01", title: "七科用时", trailing: hasSubjectData ? "近 7 天" : "待接入")

            DSCard {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(subjectUsage) { item in
                        VStack(spacing: 5) {
                            HStack {
                                Text(item.name)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                Spacer()
                                Text(item.minutes > 0 ? "\(item.minutes) 分" : "— 分")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(item.minutes > 0 ? DS.Palette.text3 : DS.Palette.text5)
                            }
                            LSProgressBar(value: item.ratio, tint: item.color, height: 3)
                        }
                    }
                    if !hasSubjectData {
                        Text("任务计时或手动记录后自动汇总；数据随主存档同步到云端。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text5)
                            .lineSpacing(3)
                            .padding(.top, 2)
                    }
                }
            }

            LSSection(index: "02", title: "考点复习与成绩", trailing: "SM-2")

            DSCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        LSKPI(label: "STRENGTH / 记忆强度", value: "\(review.averageStrength)", hot: review.averageStrength > 0)
                        LSKPI(label: "DUE / 今日到期",
                              value: "\(ReviewEngine.todayDueCount(review.doc, today: ReviewDate.key()))")
                    }
                    HStack(spacing: 8) {
                        LSKPI(label: "REVIEW / 复习目标", value: "\(review.doc.targets.count)")
                        LSKPI(label: "SCORE / 已填科目", value: "\(placement.completedSubjects.count)/7")
                    }
                    if !review.aggregateRetention(days: 14).isEmpty {
                        ReviewSparkline(values: review.aggregateRetention(days: 14), height: 44)
                    }

                    // 三个次级入口保持单行；趋势页合并模拟卷与已有成绩档案。
                    HStack(spacing: 8) {
                        NavigationLink {
                            ReviewDataPage()
                        } label: {
                            Text("复习数据").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                        NavigationLink {
                            PrivacyGate {
                                ExamScorePage()
                                    .environmentObject(store)
                                    .environmentObject(sync)
                                    .environmentObject(placement)
                            }
                        } label: {
                            Text("成绩趋势")
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                        NavigationLink {
                            StudyAdvicePage()
                                .environmentObject(store)
                                .environmentObject(sync)
                                .environmentObject(review)
                        } label: {
                            Text(placement.canGenerateAdvice ? "学习攻略" : "补填成绩")
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    }
                }
            }

            LSSection(index: "03", title: "数据状态")

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    kv("主存档版本", "rev \(store.rev)")
                    kv("本地状态", store.isDirty ? "有未同步改动" : "已同步",
                       tint: store.isDirty ? DS.Palette.warning : DS.Palette.success)
                    kv("云端同步", sync.statusText,
                       tint: sync.lastError == nil ? DS.Palette.success : DS.Palette.danger, last: true)
                    if let lastError = store.lastError {
                        Text(lastError)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .padding(.top, 8)
                    }
                    if let syncError = sync.lastError {
                        Text("同步失败：\(syncError)")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .lineSpacing(3)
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
    let minutes: Int
    let ratio: Double
    let color: Color

    var id: String { name }
}
