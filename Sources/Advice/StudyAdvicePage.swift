import SwiftUI

// MARK: - 学习攻略页

struct StudyAdvicePage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var placement: PlacementStore
    @EnvironmentObject private var review: ReviewStore

    @State private var pulling = false

    /// 直接用当前数据算，首帧就有内容；不再依赖 onAppear 里写入的 @State。
    private var report: StudyAdviceReport {
        StudyAdviceEngine.build(store: store,
                                placement: placement.doc,
                                review: review.doc)
    }

    var body: some View {
        LSPage(no: "17", en: "ADVICE", title: "学习攻略",
               subtitle: "成绩、错题、记忆强度、停学天数综合排序，结论带数字。",
               sideTop: placement.canGenerateAdvice ? report.confidence : "—",
               sideBottom: "4 SIGNALS") {
            if placement.canGenerateAdvice {
                conclusionCard(report)
                priorityCard(report)
                stagesCard(report)
                actionsCard(report)
                Text("排序权重：\(report.formula)。置信度 \(report.confidence)；考试：\(report.examLabel)。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            } else {
                needDataCard
            }
        }
        .onAppear {
            placement.prepare(store: store, sync: sync, auth: auth)
            review.prepare(store: store)
            // 本地没有足够成绩时，从服务端补拉一次（换机/重装后本地可能为空）
            if !placement.canGenerateAdvice {
                Task { await pullPlacement() }
            }
        }
    }

    private func pullPlacement() async {
        guard !pulling else { return }
        pulling = true
        defer { pulling = false }
        await placement.syncNow()
        review.prepare(store: store)
    }

    private var needDataCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                LSCardHeader(kicker: "NEED DATA / 还差一点",
                             tag: pulling ? "同步中" : "\(placement.completedSubjects.count)/7")
                Text("至少填 3 科成绩，且包含语文/数学/英语之一，才会按数据排序。现在填的是 \(placement.completedSubjects.joined(separator: "、"))。")
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(3)
                if pulling {
                    HStack(spacing: DS.Spacing.sm) {
                        ProgressView()
                        Text("正在从服务端同步成绩…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                }
                NavigationLink {
                    PlacementPage()
                        .environmentObject(store)
                        .environmentObject(sync)
                        .environmentObject(auth)
                        .environmentObject(placement)
                } label: {
                    Text("去填成绩").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))
                if !pulling {
                    Button("从服务端同步成绩") {
                        Task { await pullPlacement() }
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
                Button("稍后 7 天再提示") { placement.snooze() }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    private func conclusionCard(_ report: StudyAdviceReport) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack {
                    LSCardHeader(kicker: "CONCLUSION / 结论", tag: "置信度 \(report.confidence)")
                    Spacer()
                }
                Text(report.conclusion)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .lineSpacing(4)
                HStack(spacing: DS.Spacing.sm) {
                    LSKPI(label: "DAILY / 每日投入", value: "\(report.dailyMinutes)", unit: "分钟", hot: true)
                    LSKPI(label: "EXAM / 距考试", value: "\(report.daysToExam)", unit: "天")
                }
            }
        }
    }

    private func priorityCard(_ report: StudyAdviceReport) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            LSSection(index: "01", title: "优先科目", trailing: "TOP 3")
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    ForEach(report.subjects.sorted { $0.risk > $1.risk }) { item in
                        HStack(spacing: DS.Spacing.sm) {
                            Text(item.subject)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.subject(item.subject))
                                .frame(width: 36, alignment: .leading)
                            LSProgressBar(value: min(1, item.risk),
                                          tint: item.hasScore ? DS.Palette.subject(item.subject) : DS.Palette.text5,
                                          height: 4)
                            Text(item.hasScore ? "\(Int((item.ratio * 100).rounded()))%" : "—")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text2)
                                .frame(width: 38, alignment: .trailing)
                            Text("错 \(item.wrong7)")
                                .font(DS.Typography.label)
                                .foregroundStyle(item.wrong7 > 0 ? DS.Palette.danger : DS.Palette.text4)
                                .frame(width: 38, alignment: .trailing)
                            Text("强 \(item.strength)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                                .frame(width: 42, alignment: .trailing)
                        }
                    }
                    Text("风险 = 0.45×(1−得分率) + 0.25×近 7 天错题 + 0.20×(1−记忆强度) + 0.10×停学天数。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }
        }
    }

    private func stagesCard(_ report: StudyAdviceReport) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            LSSection(index: "02", title: "分阶段攻略", trailing: "\(report.stages.count) 段")
            ForEach(report.stages) { stage in
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        HStack {
                            Text(stage.title)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                            Spacer()
                            Text(stage.window)
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.accent)
                        }
                        Text(stage.focus)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                        ForEach(Array(stage.items.enumerated()), id: \.offset) { index, item in
                            HStack(alignment: .top, spacing: DS.Spacing.tight) {
                                Text("\(index + 1).")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                                Text(item)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                    .lineSpacing(3)
                            }
                        }
                    }
                }
            }
        }
    }

    private func actionsCard(_ report: StudyAdviceReport) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            LSSection(index: "03", title: "今日动作")
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    ForEach(Array(report.actions.enumerated()), id: \.offset) { index, item in
                        HStack(alignment: .top, spacing: DS.Spacing.tight) {
                            Text(String(format: "%02d", index + 1))
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.accent)
                            Text(item)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                                .lineSpacing(3)
                        }
                    }
                    NavigationLink {
                        ReviewPage()
                    } label: {
                        Text("去复习到期考点").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
            }
        }
    }
}

// MARK: - 主页攻略卡

struct StudyAdviceCard: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var placement: PlacementStore
    @EnvironmentObject private var review: ReviewStore

    var body: some View {
        DSCard {
            if !placement.canGenerateAdvice {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "ADVICE / 学习攻略", tag: "待补录")
                    Text("补填至少 3 科成绩（含语文/数学/英语之一），攻略会按成绩 45%、错题 25%、记忆强度 20%、停学天数 10% 排序。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                    HStack(spacing: DS.Spacing.sm) {
                        NavigationLink {
                            PlacementPage()
                                .environmentObject(store)
                                .environmentObject(sync)
                                .environmentObject(auth)
                                .environmentObject(placement)
                        } label: {
                            Text("去填写").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary))
                        Button("稍后") { placement.snooze() }
                            .buttonStyle(LSButtonStyle(kind: .ghost))
                    }
                    if placement.hasAny {
                        Text("已填 \(placement.completedSubjects.joined(separator: "、"))，还差 \(max(0, 3 - placement.completedSubjects.count)) 科。")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
            } else {
                adviceContent
            }
        }
        .onAppear { review.prepare(store: store) }
    }

    private var adviceContent: some View {
        let report = StudyAdviceEngine.build(store: store,
                                             placement: placement.doc,
                                             review: review.doc)
        return VStack(alignment: .leading, spacing: DS.Spacing.control) {
            LSCardHeader(kicker: "ADVICE / 学习攻略", tag: "置信度 \(report.confidence)")
            Text(report.conclusion)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text2)
                .lineLimit(3)
                .lineSpacing(3)
            HStack(spacing: DS.Spacing.tight) {
                ForEach(report.prioritySubjects.prefix(2), id: \.self) { subject in
                    Chip(text: "优先 \(subject)", tint: DS.Palette.subject(subject))
                }
                Chip(text: "每日 \(report.dailyMinutes) 分钟", tint: DS.Palette.accent)
            }
            NavigationLink {
                StudyAdvicePage()
                    .environmentObject(store)
                    .environmentObject(sync)
                    .environmentObject(auth)
                    .environmentObject(placement)
                    .environmentObject(review)
            } label: {
                Text("查看攻略")
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
        }
    }
}

// MARK: - 主页复习卡

struct ReviewHomeCard: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var review: ReviewStore

    private var today: String { ReviewDate.key() }
    private var due: [ReviewTarget] { review.dueToday() }
    private var allDueCount: Int { ReviewEngine.todayDueCount(review.doc, today: today) }

    var body: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "REVIEW / 考点复习",
                             tag: review.doc.targets.isEmpty ? "未设置" : "\(allDueCount) DUE")

                if review.doc.targets.isEmpty {
                    Text("从知识网格选几个考点，按遗忘曲线排每日复习。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                } else {
                    HStack(spacing: DS.Spacing.sm) {
                        LSKPI(label: "DUE / 到期", value: "\(allDueCount)", hot: allDueCount > 0)
                        LSKPI(label: "STRENGTH / 强度", value: "\(review.averageStrength)")
                        LSKPI(label: "DONE / 今日", value: "\(review.todayDone)")
                    }
                    if !review.aggregateRetention(days: 14).isEmpty {
                        ReviewSparkline(values: review.aggregateRetention(days: 14), height: 46)
                    }
                    Text(allDueCount > 0
                         ? "今天先清 \(min(due.count, allDueCount)) 项，逾期 \(ReviewEngine.overdueCount(review.doc, today: today)) 项。"
                         : "今日已清空，明天预计 \(tomorrowCount) 项。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }

                NavigationLink {
                    ReviewPage()
                } label: {
                    Text(review.doc.targets.isEmpty ? "选择考点" : (allDueCount > 0 ? "开始复习" : "查看复习数据"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: review.doc.targets.isEmpty ? .ghost : .primary))
            }
        }
        .onAppear { review.prepare(store: store) }
    }

    private var tomorrowCount: Int {
        review.doc.targets.values.filter {
            $0.active && $0.nextDue == ReviewDate.add(today, days: 1)
        }.count
    }
}
