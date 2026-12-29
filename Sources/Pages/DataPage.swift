import SwiftUI

/// 数据页：睡眠与科目用时都来自主存档（随 `/api/save` 同步到云端）。
/// 任务热力、成绩曲线、错题分布按 P3 逐项补。
struct DataPage: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var review: ReviewStore
    @EnvironmentObject private var placement: PlacementStore
    @ObservedObject private var bodyStore = BodyConditionStore.shared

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

            // 00 · 身体状况与健康趋势分析（与健康页 & 我的朋友圈三端实时联动）
            LSSection(index: "00", title: "身体状况与健康分析", trailing: bodyStore.entries.isEmpty ? "待记录" : "近 7 次")

            DSCard(padding: DS.Layout.gutter) {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    let isDay = (colorScheme == .light)
                    Color.clear
                        .overlay {
                            Image("StarWolfHealthBanner")
                                .resizable()
                                .scaledToFill()
                                .allowsHitTesting(false)
                        }
                        .clipped()
                        .overlay {
                            LinearGradient(
                                colors: isDay
                                    ? [Color.white.opacity(0.92), Color.white.opacity(0.64)]
                                    : [Color(hex: 0x0B131E, opacity: 0.88), Color(hex: 0x0B131E, opacity: 0.30)],
                                startPoint: .leading, endPoint: .trailing
                            )
                            .allowsHitTesting(false)
                        }
                        .frame(height: 64)
                        .overlay(alignment: .leading) {
                            HStack {
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text("HEALTH TELEMETRY")
                                        .font(DS.Typography.tag)
                                        .foregroundStyle(DS.Palette.success)
                                    Text(bodyStore.latestEntry.map { "当前：\($0.status.rawValue) · 精力 \($0.energyLevel)/10" } ?? "尚未记录今日身体状况")
                                        .font(DS.Typography.bodyStrong)
                                        .foregroundStyle(isDay ? Color(hex: 0x101926) : .white)
                                }
                                Spacer()
                                NavigationLink { HealthView() } label: {
                                    Text("去记录 ›")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Color.black)
                                        .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                                        .background(DS.Palette.success)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, DS.Spacing.md)
                        }
                        .clipShape(CutCornerShape(cut: 8))

                    if bodyStore.entries.isEmpty {
                        Text(bodyStore.healthInsight)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(3)
                    } else {
                        HStack(spacing: DS.Spacing.sm) {
                            LSKPI(label: "AVG ENERGY / 均精力",
                                  value: String(format: "%.1f", bodyStore.averageEnergy7d),
                                  hot: bodyStore.averageEnergy7d < 5.5)
                            LSKPI(label: "RECORDS / 身体记录",
                                  value: "\(bodyStore.entries.count) 条")
                        }

                        // 近 7 次精力柱状趋势
                        HStack(alignment: .bottom, spacing: DS.Spacing.sm) {
                            ForEach(Array(bodyStore.recent7Entries.reversed())) { item in
                                VStack(spacing: DS.Spacing.xs) {
                                    Text("\(item.energyLevel)")
                                        .font(DS.Typography.micro.monospaced().weight(.bold))
                                        .foregroundStyle(item.status.accentColor)
                                    Rectangle()
                                        .fill(item.status.accentColor.opacity(0.85))
                                        .frame(height: max(10, CGFloat(item.energyLevel) / 10.0 * 64))
                                    Text(String(item.dayKey.suffix(5)))
                                        .font(.system(size: 8.5, design: .monospaced))
                                        .foregroundStyle(DS.Palette.text4)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(height: 92)
                        .padding(.top, DS.Spacing.xs)

                        // 身体状态分布条
                        VStack(spacing: DS.Spacing.tight) {
                            ForEach(bodyStore.statusDistribution.prefix(4), id: \.status.id) { row in
                                HStack(spacing: DS.Spacing.sm) {
                                    Image(systemName: row.status.icon)
                                        .font(DS.Typography.micro)
                                        .foregroundStyle(row.status.accentColor)
                                        .frame(width: 14)
                                    Text(row.status.rawValue)
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text2)
                                        .frame(width: 56, alignment: .leading)
                                    LSProgressBar(value: row.ratio, tint: row.status.accentColor, height: 4)
                                    Text("\(row.count)次")
                                        .font(DS.Typography.micro.monospaced())
                                        .foregroundStyle(DS.Palette.text3)
                                        .frame(width: 28, alignment: .trailing)
                                }
                            }
                        }

                        Text(bodyStore.healthInsight)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text2)
                            .lineSpacing(3)
                            .padding(DS.Spacing.control)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DS.Palette.card3)
                            .overlay(alignment: .leading) {
                                Rectangle().fill(DS.Palette.success).frame(width: 2.5)
                            }
                    }
                }
            }
            .onAppear {
                bodyStore.activate(spaceID: store.spaceID)
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "SLEEP / 最近 7 天睡眠", tag: "小时")

                    if recentSleep.isEmpty {
                        EmptyStateView(icon: "bed.double",
                                       title: "还没有睡眠数据",
                                       message: "在「我的 → 健康」里连接 Apple 健康，或导入健康 App 导出的 XML。")
                    } else {
                        HStack(alignment: .bottom, spacing: DS.Spacing.tight) {
                            ForEach(recentSleep, id: \.date) { entry in
                                sleepBar(entry)
                            }
                        }
                        .frame(height: 128)
                        .padding(.top, DS.Spacing.tight)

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
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    ForEach(subjectUsage) { item in
                        VStack(spacing: DS.Spacing.xs) {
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
                            .padding(.top, DS.Spacing.xxs)
                    }
                }
            }

            LSSection(index: "02", title: "考点复习与成绩", trailing: "SM-2")

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    HStack(spacing: DS.Spacing.sm) {
                        LSKPI(label: "STRENGTH / 记忆强度", value: "\(review.averageStrength)", hot: review.averageStrength > 0)
                        LSKPI(label: "DUE / 今日到期",
                              value: "\(ReviewEngine.todayDueCount(review.doc, today: ReviewDate.key()))")
                    }
                    HStack(spacing: DS.Spacing.sm) {
                        LSKPI(label: "REVIEW / 复习目标", value: "\(review.doc.targets.count)")
                        LSKPI(label: "SCORE / 已填科目", value: "\(placement.completedSubjects.count)/7")
                    }
                    if !review.aggregateRetention(days: 14).isEmpty {
                        ReviewSparkline(values: review.aggregateRetention(days: 14), height: 44)
                    }

                    // 三个次级入口保持单行；趋势页合并模拟卷与已有成绩档案。
                    HStack(spacing: DS.Spacing.sm) {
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
                            .padding(.top, DS.Spacing.sm)
                    }
                    if let syncError = sync.lastError {
                        Text("同步失败：\(syncError)")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.danger)
                            .lineSpacing(3)
                            .padding(.top, DS.Spacing.sm)
                    }
                }
            }
        }
    }

    private func sleepBar(_ entry: SleepEntry) -> some View {
        let low = entry.hours < 6.5
        let ratio = min(1, entry.hours / maxHours)
        return VStack(spacing: DS.Spacing.xs) {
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
        .padding(.vertical, DS.Spacing.tight)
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
