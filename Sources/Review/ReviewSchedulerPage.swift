import SwiftUI

// MARK: - 智能复习（双端同步）
//
// 手机只领 device=mobile 的内容：单词、古诗文等背诵类。
// 计算 / 推导类大题由电脑端领取，同一内容当天不会两端重复出现。

struct ReviewSchedulerPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var review: ReviewStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @StateObject private var scheduler = ReviewSchedulerStore()
    @State private var weeklyMessage = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    statusCard
                    kpiRow
                    actionRow
                    claimedList
                    reminderCard
                    weeklyCard
                }
                .padding(DS.Spacing.lg)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("智能复习")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    // MARK: - 组件

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            Text(scheduler.available ? "服务端调度已连接" : "服务端调度未启用")
                .font(.headline)
                .foregroundStyle(scheduler.available ? Color.primary : Color.orange)
            Text(scheduler.message.isEmpty ? "正在读取…" : scheduler.message)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(scheduler.pushWindowOpen
                 ? "当前在推送时段，提醒会正常送达"
                 : "当前静默，下次推送 \(scheduler.nextPushWindow.isEmpty ? "—" : scheduler.nextPushWindow)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.md)
        .background(cardBackground)
    }

    private var kpiRow: some View {
        HStack(spacing: DS.Spacing.control) {
            kpi("手机待复习", "\(scheduler.mobileDue)", "背诵类")
            kpi("电脑待复习", "\(scheduler.desktopDue)", "推演类")
            kpi("平均掌握度", "\(scheduler.averageMastery)", "SM-2")
        }
    }

    private func kpi(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded))
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(sub).font(DS.Typography.micro).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.md)
        .background(cardBackground)
    }

    private var actionRow: some View {
        HStack(spacing: DS.Spacing.control) {
            Button {
                Task { await scheduler.claimMobile() }
            } label: {
                Text(scheduler.loading ? "读取中…" : "领取今日手机复习")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Spacing.control)
            }
            .buttonStyle(.borderedProminent)
            .disabled(scheduler.loading)

            Button {
                Task {
                    await scheduler.refresh()
                    await scheduler.registerLocalContent(points: localPoints, words: localWords)
                    await scheduler.refresh()
                }
            } label: {
                Text("同步本机")
                    .font(.subheadline)
                    .padding(.vertical, DS.Spacing.control)
                    .padding(.horizontal, DS.Layout.gutter)
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var claimedList: some View {
        VStack(alignment: .leading, spacing: 0) {
            if scheduler.claimed.isEmpty {
                Text("今天手机端没有到期内容。计算与推导类内容会留给电脑端。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(DS.Spacing.md)
            } else {
                ForEach(scheduler.claimed) { item in
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(item.name).font(.subheadline.weight(.semibold))
                                Text("\(item.kindLabel)\(item.subject.isEmpty ? "" : " · " + item.subject)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("掌握 \(max(0, min(100, item.mastery)))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(max(0, min(100, item.mastery))), total: 100)
                            .tint(.orange)
                        HStack(spacing: DS.Spacing.sm) {
                            gradeButton(item, .again)
                            gradeButton(item, .hard)
                            gradeButton(item, .good)
                        }
                    }
                    .padding(DS.Spacing.md)
                    Divider()
                }
            }
        }
        .background(cardBackground)
    }

    private func gradeButton(_ item: ReviewServerItem, _ grade: ReviewGrade) -> some View {
        Button {
            Task { await scheduler.grade(item, grade) }
        } label: {
            Text(grade.title)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.tight)
        }
        .buttonStyle(.bordered)
        .tint(grade.tint)
    }

    private var reminderCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("放学时段提醒").font(.subheadline.weight(.semibold))
            Text("只在设定的放学后 / 周末白天推送；其他时间静默，且始终只排一条待发提醒，不会堆积。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(scheduler.reminderText).font(.caption2).foregroundStyle(.secondary)
            Button {
                Task { await scheduler.scheduleWindowReminder() }
            } label: {
                Text("按当前内容排一条时段提醒")
                    .font(.caption.weight(.semibold))
                    .padding(.vertical, DS.Spacing.sm)
                    .padding(.horizontal, DS.Spacing.md)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.md)
        .background(cardBackground)
    }

    private var weeklyCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("学情周报").font(.subheadline.weight(.semibold))
            Text("每周日晚统计本周错题的科目 / 考点 / 错因分布与复习完成率，生成 PDF 推到手机。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !weeklyMessage.isEmpty {
                Text(weeklyMessage).font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: DS.Spacing.control) {
                Button {
                    Task { await generateWeekly() }
                } label: {
                    Text("立即生成")
                        .font(.caption.weight(.semibold))
                        .padding(.vertical, DS.Spacing.sm)
                        .padding(.horizontal, DS.Spacing.md)
                }
                .buttonStyle(.bordered)

                Button {
                    Task { await openLatestWeekly() }
                } label: {
                    Text("打开最近一期")
                        .font(.caption)
                        .padding(.vertical, DS.Spacing.sm)
                        .padding(.horizontal, DS.Spacing.md)
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.md)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: DS.Layout.inset, style: .continuous)
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
    }

    // MARK: - 数据

    private var localPoints: [(key: String, name: String, subject: String)] {
        review.doc.targets.values.map { target in
            (key: target.key, name: target.name, subject: target.subject)
        }
    }

    private var localWords: [String] {
        guard let raw = store.rawValue(forKey: "ios.vocab") as? [String: Any],
              let words = raw["words"] as? [String: Any] else { return [] }
        return Array(words.keys).sorted()
    }

    // MARK: - 动作

    private func load() async {
        review.prepare(store: store)
        guard let endpoint = await sync.examEndpoint() else {
            scheduler.configure(nil)
            return
        }
        let client = APIClient(baseURL: endpoint.baseURL,
                               user: endpoint.user,
                               token: endpoint.token,
                               probePath: "api/ping")
        scheduler.configure(client)
        await scheduler.refresh()
        await scheduler.registerLocalContent(points: localPoints, words: localWords)
        await scheduler.refresh()
        await scheduler.scheduleWindowReminder()
    }

    private func generateWeekly() async {
        guard let endpoint = await sync.examEndpoint() else {
            weeklyMessage = "连不上服务端"
            return
        }
        let client = APIClient(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
        do {
            try await client.reviewWeeklyRun()
            weeklyMessage = "周报已开始生成，约 10 秒后可打开"
        } catch {
            weeklyMessage = "生成失败：\(error.localizedDescription)"
        }
    }

    private func openLatestWeekly() async {
        guard let endpoint = await sync.examEndpoint() else {
            weeklyMessage = "连不上服务端"
            return
        }
        let client = APIClient(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
        do {
            let latest = try await client.reviewWeeklyLatest()
            guard latest.exists, let report = latest.report, report.hasPdf else {
                weeklyMessage = "还没有可打开的报告，先点「立即生成」"
                return
            }
            if let url = client.reviewWeeklyPDFURL(week: report.week) {
                weeklyMessage = "正在打开 \(report.week) 周报"
                openURL(url)
            }
        } catch {
            weeklyMessage = "读取周报失败：\(error.localizedDescription)"
        }
    }
}