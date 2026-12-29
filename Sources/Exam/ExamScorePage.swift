import SwiftUI

private enum ScoreRecordSource: String {
    case mock
    case manual
    case paper

    var label: String {
        switch self {
        case .mock: return "模拟卷"
        case .manual: return "手动录入"
        case .paper: return "卷面成绩"
        }
    }
}

private struct ScoreTimelineEntry: Identifiable, Equatable {
    let source: ScoreRecordSource
    let id: String
    let name: String
    let subject: String
    let score: Double
    let full: Double
    let date: String
    let at: String
    let archive: ExamScoreEntry?

    var identity: String { "\(source.rawValue):\(id)" }
    var sortKey: String { date + "\u{0}" + at + "\u{0}" + id }
    var sourceLabel: String { source.label }

    init(archive: ExamScoreEntry) {
        source = .mock
        id = archive.id
        name = archive.name
        subject = archive.subject
        score = archive.score
        full = archive.full
        date = archive.date
        at = archive.at
        self.archive = archive
    }

    init(placement: PlacementRecord) {
        source = placement.source == "paper" ? .paper : .manual
        id = placement.id
        name = placement.examName
        subject = placement.subject
        score = placement.score
        full = placement.fullScore
        date = placement.sortKey
        at = placement.updatedAt
        archive = nil
    }

    func scaledScore(to subjectFull: Double) -> Double {
        guard full > 0 else { return 0 }
        return min(subjectFull, max(0, score / full * subjectFull))
    }
}

/// 原生成绩趋势：所有来源统一按考试日期排序，只有模拟卷保留逐题报告。
struct ExamScorePage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var placement: PlacementStore
    @EnvironmentObject private var auth: AuthStore

    @State private var archiveEntries: [ExamScoreEntry] = []
    @State private var selectedSubject = "语文"
    @State private var goalInput = ""
    @State private var goalError: String?
    @State private var isRefreshing = false
    @State private var statusMessage: String?
    @State private var showMultiEntry = false

    var body: some View {
        LSPage(no: "14.1", en: "SCORE TREND", title: "成绩趋势",
               subtitle: "模拟卷、多科填报与卷面识别，统一时间线并支持云端同步。",
               sideTop: selectedSubject,
               sideBottom: "\(subjectRecords.count) 次") {
            HStack(spacing: DS.Spacing.sm) {
                Button {
                    showMultiEntry = true
                } label: {
                    Label("录入整次考试（多科同步）", systemImage: "plus.rectangle.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }
            subjectPicker
            latestAndGoalSection
            trendSection
            recentSection
            mockReportSection

            if let statusMessage {
                Text(statusMessage)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineSpacing(3)
            }
        }
        .onAppear(perform: reloadData)
        .onChange(of: store.dataVersion) { _, _ in reloadData() }
        .onChange(of: selectedSubject) { _, _ in reloadGoalInput() }
        .task { refreshScores() }
        .sheet(isPresented: $showMultiEntry) {
            MultiSubjectExamSheet { examName, examDate, items in
                for item in items {
                    _ = placement.addRecord(
                        subject: item.subject,
                        score: item.score,
                        fullScore: item.full,
                        examName: examName,
                        examDate: examDate,
                        source: "manual",
                        imageData: nil
                    )
                }
                showMultiEntry = false
                reloadData()
                statusMessage = "已录入「\(examName)」共 \(items.count) 科成绩，正在同步云端…"
                Task {
                    await placement.syncNow()
                    await sync.syncNow(reason: "multi-score")
                    // 若已配置 E2EE 同步密钥，同步推送整次多科成绩到加密库与 Win 端互通
                    let pass = E2EEKeychain.load(user: auth.effectiveUser)
                    if !pass.isEmpty, let client = await sync.activeClient() {
                        let now = ISO8601DateFormatter().string(from: .now)
                        let total = items.reduce(0.0) { $0 + $1.score }
                        let fullTotal = items.reduce(0.0) { $0 + $1.full }
                        let batch = MultiScoreBatch(
                            id: "exam-" + UUID().uuidString.prefix(10).lowercased(),
                            examName: examName,
                            date: examDate,
                            subjects: items,
                            total: (total * 10).rounded() / 10,
                            fullTotal: fullTotal,
                            createdAt: now,
                            updatedAt: now
                        )
                        _ = try? await E2EEVaultClient.syncNamespace("scores", localItems: [batch], client: client, passphrase: pass)
                    }
                    statusMessage = "「\(examName)」\(items.count) 科成绩已同步云端。"
                }
            }
        }
    }

    private var availableSubjects: [String] {
        var subjects = ExamScoreGoals.subjectOrder
        for entry in archiveEntries where !subjects.contains(entry.subject) {
            subjects.append(entry.subject)
        }
        return subjects
    }

    private var records: [ScoreTimelineEntry] {
        var byKey: [String: ScoreTimelineEntry] = [:]
        for entry in placement.visibleRecords {
            let record = ScoreTimelineEntry(placement: entry)
            byKey[record.identity] = record
        }
        for entry in archiveEntries {
            let record = ScoreTimelineEntry(archive: entry)
            byKey[record.identity] = record
        }
        return byKey.values.sorted { $0.sortKey > $1.sortKey }
    }

    private var subjectRecords: [ScoreTimelineEntry] {
        records.filter { $0.subject == selectedSubject }
    }

    private var chartRecords: [ScoreTimelineEntry] {
        Array(subjectRecords.filter { $0.full > 0 }.reversed().prefix(12)).reversed()
    }

    private var latest: ScoreTimelineEntry? { subjectRecords.first }
    private var subjectFull: Double { Double(ExamScoreGoals.fullMarks[selectedSubject] ?? 150) }
    private var subjectGoal: Int? {
        ExamScoreGoals.goal(selectedSubject, from: store.rawValue(forKey: ExamScoreGoals.key))
    }
    private var pendingCount: Int {
        archiveEntries.filter { $0.syncState != .synced }.count
    }
    private var latestMock: ExamScoreEntry? {
        archiveEntries.filter { $0.subject == selectedSubject }.last
    }
    private var needsNormalization: Bool {
        subjectRecords.contains { abs($0.full - subjectFull) > 0.001 }
    }

    private var subjectPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.sm) {
                ForEach(availableSubjects, id: \.self) { subject in
                    Button {
                        selectedSubject = subject
                        goalError = nil
                    } label: {
                        Text(subject)
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(subject == selectedSubject ? .white : DS.Palette.text3)
                            .padding(.horizontal, DS.Layout.gutter)
                            .padding(.vertical, DS.Spacing.sm)
                            .background {
                                CutCornerShape(cut: 7).fill(
                                    subject == selectedSubject ? DS.Palette.accent : DS.Palette.card
                                )
                            }
                            .overlay {
                                CutCornerShape(cut: 7).stroke(
                                    subject == selectedSubject ? DS.Palette.accentBright : DS.Palette.separator,
                                    lineWidth: 1
                                )
                            }
                            .clipShape(CutCornerShape(cut: 7))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("选择\(subject)成绩")
                    .accessibilityAddTraits(subject == selectedSubject ? .isSelected : [])
                }
            }
        }
    }

    private var latestAndGoalSection: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                LSCardHeader(kicker: "LATEST / 最近成绩",
                             tag: latest?.sourceLabel ?? "暂无记录")

                if let latest {
                    HStack(alignment: .top, spacing: DS.Spacing.md) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text(ExamScoreFormat.number(latest.score))
                                .font(DS.Typography.numericLarge)
                                .foregroundStyle(DS.Palette.text1)
                                .monospacedDigit()
                            Text("/ \(ExamScoreFormat.number(latest.full)) 分")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(selectedSubject)最近成绩")
                        .accessibilityValue("\(ExamScoreFormat.number(latest.score)) 分，满分 \(ExamScoreFormat.number(latest.full)) 分")

                        Rectangle()
                            .fill(DS.Palette.accent)
                            .frame(width: 2, height: 48)

                        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                            Text(latest.name.isEmpty ? "未命名考试" : latest.name)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text2)
                                .lineLimit(2)
                            Text(ExamScoreFormat.displayDate(latest.date))
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                            if let archive = latest.archive, archive.syncState != .synced {
                                Text(archive.syncState == .failed ? "同步失败，仍在本机" : "等待同步")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.warning)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    Text("还没有\(selectedSubject)成绩。完成一份可完整判分的模拟卷，或在「成绩档案」填分后，这里会出现最近成绩。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }

                Rectangle().fill(DS.Palette.separator).frame(height: 1)

                HStack(spacing: DS.Spacing.sm) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("目标分")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text2)
                        Text("按\(selectedSubject)满分 \(Int(subjectFull)) 分计")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer(minLength: 0)
                    TextField("留空", text: $goalInput)
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(DS.Palette.brass)
                        .keyboardType(.numberPad)
                        .submitLabel(.done)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 68)
                        .padding(DS.Spacing.tight)
                        .studyPanel(DS.Palette.card3)
                        .accessibilityLabel("\(selectedSubject)目标分")
                        .onSubmit(saveGoal)
                    Button("保存", action: saveGoal)
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        .accessibilityLabel("保存\(selectedSubject)目标分")
                }

                if let goalError {
                    Text(goalError)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.danger)
                }
            }
        }
    }

    private var trendSection: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "TREND / 最近 12 次", tag: chartRecords.isEmpty ? "无数据" : "\(chartRecords.count) 次")
                    Spacer(minLength: 0)
                    if isRefreshing {
                        ProgressView().controlSize(.mini).tint(DS.Palette.accent)
                    } else {
                        Button(pendingCount > 0 ? "同步 \(pendingCount)" : "同步", action: refreshScores)
                            .font(DS.Typography.label)
                            .buttonStyle(.plain)
                            .foregroundStyle(DS.Palette.accent)
                            .accessibilityLabel("同步成绩，\(pendingCount) 条待同步")
                    }
                }

                if chartRecords.isEmpty {
                    Text("完成模拟卷或录入成绩后生成趋势。不同卷面满分会按科目满分折算，目标线仍使用原始科目目标分。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                        .padding(.vertical, DS.Layout.gutter)
                } else {
                    if needsNormalization {
                        Text("按科目满分折算")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.brass)
                            .padding(.vertical, DS.Spacing.xxs)
                    }
                    ScoreTrendChart(records: chartRecords, subjectFull: subjectFull,
                                    goal: subjectGoal.map(Double.init))
                    HStack(spacing: DS.Spacing.md) {
                        trendLegend(color: DS.Palette.accent, text: "实际成绩")
                        if let goal = subjectGoal {
                            trendLegend(color: DS.Palette.brass, text: "目标 \(goal)")
                        }
                    }
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "01", title: "成绩记录", trailing: "\(subjectRecords.count) 次")
            DSCard(padding: DS.Spacing.control) {
                if subjectRecords.isEmpty {
                    Text("模拟卷交卷后自动归档；手动填分和导入的卷面成绩也会合并到这里。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                        .padding(DS.Spacing.tight)
                } else {
                    VStack(spacing: 0) {
                        ForEach(subjectRecords.prefix(20)) { record in
                            recentRow(record)
                        }
                    }
                }
            }
        }
    }

    private var mockReportSection: some View {
        Group {
            if let entry = latestMock {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSSection(index: "02", title: "最近模拟卷报告", trailing: ExamScoreFormat.displayDate(entry.date))
                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Spacing.md) {
                            Text(entry.name.isEmpty ? "未命名模拟卷" : entry.name)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text2)
                                .lineLimit(2)
                            if !entry.typeBreakdown.isEmpty {
                                breakdownBlock(title: "按题型", rows: entry.typeBreakdown)
                            }
                            if !entry.knowledgeBreakdown.isEmpty {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                                breakdownBlock(title: "按考点", rows: entry.knowledgeBreakdown)
                            }
                            if entry.typeBreakdown.isEmpty && entry.knowledgeBreakdown.isEmpty {
                                Text("这次成绩没有逐题明细。重新完成一份带判分明细的模拟卷后，可查看题型与考点表现。")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                                    .lineSpacing(3)
                            }
                        }
                    }
                }
            } else if archiveEntries.isEmpty {
                Text("模拟卷报告：只记录全部题目已判分、无缺答案的结果；主观待批或漏答结果不会生成成绩。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(3)
            }
        }
    }

    private func recentRow(_ record: ScoreTimelineEntry) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Rectangle()
                .fill(record.source == .mock ? DS.Palette.accent : DS.Palette.cold)
                .frame(width: 2, height: 30)
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(record.name.isEmpty ? "未命名考试" : record.name)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .lineLimit(1)
                Text("\(ExamScoreFormat.displayDate(record.date))  ·  \(record.sourceLabel)  ·  满分 \(ExamScoreFormat.number(record.full))")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            Text(ExamScoreFormat.number(record.score))
                .font(DS.Typography.numericSmall)
                .foregroundStyle(record.source == .mock ? DS.Palette.text1 : DS.Palette.text2)
        }
        .padding(.vertical, DS.Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(record.name)，\(record.sourceLabel)，\(ExamScoreFormat.displayDate(record.date))")
        .accessibilityValue("\(ExamScoreFormat.number(record.score)) 分，满分 \(ExamScoreFormat.number(record.full)) 分")
    }

    private func breakdownBlock(title: String, rows: [ExamScoreBreakdownRow]) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text(title)
                .font(DS.Typography.bodyStrong)
                .foregroundStyle(DS.Palette.text2)
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    HStack(spacing: DS.Spacing.sm) {
                        Text(row.label)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text("答对 \(row.correct)/\(row.total)")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                        Text("\(ExamScoreFormat.number(row.score))/\(ExamScoreFormat.number(row.full))")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text2)
                    }
                    LSProgressBar(value: row.full > 0 ? row.score / row.full : 0,
                                  tint: DS.Palette.accent, height: 2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.label)
                .accessibilityValue("答对 \(row.correct) 题，共 \(row.total) 题；得分 \(ExamScoreFormat.number(row.score))，满分 \(ExamScoreFormat.number(row.full))")
            }
        }
    }

    private func trendLegend(color: Color, text: String) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            Rectangle().fill(color).frame(width: 12, height: 2)
            Text(text)
        }
    }

    private func reloadData() {
        archiveEntries = ExamScoreArchive.visibleEntries(store: store)
        if !availableSubjects.contains(selectedSubject) {
            selectedSubject = KnowledgeSubject.allCases.first?.rawValue ?? "语文"
        }
        reloadGoalInput()
    }

    private func reloadGoalInput() {
        goalInput = subjectGoal.map(String.init) ?? ""
        goalError = nil
    }

    private func saveGoal() {
        let text = goalInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            ExamScoreGoals.setGoal(nil, subject: selectedSubject, in: store)
            goalError = nil
            return
        }
        guard let value = Int(text), value > 0, value <= Int(subjectFull) else {
            goalError = "目标分需为 1–\(Int(subjectFull)) 的整数；留空可清除目标线。"
            return
        }
        ExamScoreGoals.setGoal(value, subject: selectedSubject, in: store)
        goalError = nil
        statusMessage = "已保存\(selectedSubject)目标分 \(value)。"
    }

    @MainActor
    private func refreshScores() {
        guard !isRefreshing else { return }
        isRefreshing = true
        statusMessage = nil
        Task {
            defer { isRefreshing = false }
            guard let endpoint = await sync.examEndpoint() else {
                statusMessage = "服务暂不可达，继续显示本机成绩；可在设置中检查同步地址。"
                return
            }
            let client = APIClient(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
            let uploaded = await ExamScoreArchive.syncPending(client: client, store: store)
            await ExamScoreArchive.refresh(client: client, store: store)
            reloadData()
            statusMessage = uploaded > 0 ? "已同步 \(uploaded) 条模拟卷成绩。" : "成绩档案已刷新。"
        }
    }
}

/// 无图表依赖的 Canvas 折线：红色菱形为成绩，黄铜虚线为科目原始目标分。
private struct ScoreTrendChart: View {
    let records: [ScoreTimelineEntry]
    let subjectFull: Double
    let goal: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack(alignment: .top, spacing: DS.Spacing.tight) {
                VStack(spacing: 0) {
                    Text(ExamScoreFormat.number(subjectFull))
                    Spacer()
                    Text("0")
                }
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
                .frame(width: 28)
                .padding(.vertical, DS.Spacing.sm)

                Canvas { context, size in
                    let left: CGFloat = 8
                    let right: CGFloat = 8
                    let top: CGFloat = 10
                    let bottom: CGFloat = 14
                    let plotWidth = max(1, size.width - left - right)
                    let plotHeight = max(1, size.height - top - bottom)

                    for fraction in [0.0, 0.5, 1.0] {
                        let y = top + plotHeight * (1 - fraction)
                        var grid = Path()
                        grid.move(to: CGPoint(x: left, y: y))
                        grid.addLine(to: CGPoint(x: size.width - right, y: y))
                        context.stroke(grid, with: .color(DS.Palette.separator), lineWidth: 1)
                    }

                    if let goal, goal > 0 {
                        let y = top + plotHeight * (1 - CGFloat(min(1, max(0, goal / subjectFull))))
                        var target = Path()
                        target.move(to: CGPoint(x: left, y: y))
                        target.addLine(to: CGPoint(x: size.width - right, y: y))
                        context.stroke(target, with: .color(DS.Palette.brass.opacity(0.85)),
                                       style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    }

                    let points = records.enumerated().map { index, record -> CGPoint in
                        let x = records.count == 1
                            ? left + plotWidth / 2
                            : left + plotWidth * CGFloat(index) / CGFloat(records.count - 1)
                        let value = record.scaledScore(to: subjectFull) / subjectFull
                        let y = top + plotHeight * (1 - CGFloat(min(1, max(0, value))))
                        return CGPoint(x: x, y: y)
                    }

                    if points.count > 1 {
                        var line = Path()
                        line.move(to: points[0])
                        for point in points.dropFirst() { line.addLine(to: point) }
                        var area = line
                        area.addLine(to: CGPoint(x: points.last!.x, y: top + plotHeight))
                        area.addLine(to: CGPoint(x: points[0].x, y: top + plotHeight))
                        area.closeSubpath()
                        context.fill(area, with: .color(DS.Palette.accent.opacity(0.08)))
                        context.stroke(line, with: .color(DS.Palette.accent), lineWidth: 1.8)
                    }

                    for (index, point) in points.enumerated() {
                        let radius: CGFloat = index == points.count - 1 ? 4 : 3
                        let diamond = Path { path in
                            path.move(to: CGPoint(x: point.x, y: point.y - radius))
                            path.addLine(to: CGPoint(x: point.x + radius, y: point.y))
                            path.addLine(to: CGPoint(x: point.x, y: point.y + radius))
                            path.addLine(to: CGPoint(x: point.x - radius, y: point.y))
                            path.closeSubpath()
                        }
                        context.fill(diamond, with: .color(index == points.count - 1 ? .white : DS.Palette.accent))
                        context.stroke(diamond, with: .color(DS.Palette.accent), lineWidth: 1)
                    }
                }
                .frame(height: 156)
            }

            HStack {
                Text(ExamScoreFormat.displayDate(records.first?.date ?? ""))
                Spacer()
                if records.count > 1 {
                    Text(ExamScoreFormat.displayDate(records.last?.date ?? ""))
                }
            }
            .font(DS.Typography.label)
            .foregroundStyle(DS.Palette.text4)
            .padding(.leading, 34)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("成绩趋势，共 \(records.count) 次，按科目满分 \(ExamScoreFormat.number(subjectFull)) 分绘制")
        .accessibilityValue(records.map {
            "\(ExamScoreFormat.displayDate($0.date)) 得分 \(ExamScoreFormat.number($0.score))，满分 \(ExamScoreFormat.number($0.full))"
        }.joined(separator: "；"))
    }
}

private enum ExamScoreFormat {
    static func number(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        if abs(value - value.rounded()) < 0.001 {
            return String(Int(value.rounded()))
        }
        return String(format: "%.1f", value)
    }

    static func displayDate(_ text: String) -> String {
        let value = String(text.prefix(10))
        guard let date = parseDate(value) else { return value.isEmpty ? "日期未填" : value }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM/dd"
        return formatter.string(from: date)
    }

    private static func parseDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)
    }
}
