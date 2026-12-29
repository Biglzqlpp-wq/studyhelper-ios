import SwiftUI

/// 试卷工坊：按科目取题 → 勾选 → 组卷 → 查看 / 导出 PDF。
/// 数据全部来自 Windows 主站的 /api/exam/*，失败一律显式提示，不再静默。
struct ExamWorkshopPage: View {
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var store = ExamWorkshopStore()
    @State private var confirmClear = false
    @EnvironmentObject private var local: LocalStore
    @ObservedObject private var studio = StudyStudioStore.shared
    @State private var showTimed = false
    @State private var timedNotice = ""

    var body: some View {
        LSPage(no: "04", en: "EXAM", title: "试卷工坊",
               subtitle: "按科目取题、选题组卷、查看与导出。",
               sideTop: store.sideTopText,
               sideBottom: store.sideBottomText) {

            statusCard

            if let errorText = store.errorText {
                ErrorBanner(message: errorText, onRetry: { Task { await reload() } })
            }
            if let notice = store.notice {
                noticeBanner(notice)
            }

            // .idle 是首帧（.task 还没开始跑）：同样按加载中处理，避免先闪一下「题库还是空的」。
            if store.loadState == .loading || store.loadState == .idle {
                loadingCard
            } else {
                subjectSection
                timedPractice
                smartSection
                bankSection
                historySection
            }
        }
        .task {
            guard store.loadState == .idle else { return }
            await reload()
        }
        .sheet(isPresented: $showTimed) { StudioSheet(target: .timer("drill")) }
        .sheet(item: $store.viewingPaper) { paper in
            ExamPaperSheet(paper: paper, offlineAnswers: store.viewingOfflineAnswers)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            toolbar
        }
        .confirmationDialog("清空已选题目？",
                            isPresented: $confirmClear,
                            titleVisibility: .visible) {
            Button("清空已选", role: .destructive) {
                store.clearSelection()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("已选的 \(store.selectedIDs.count) 道题会全部取消，题库本身不受影响。")
        }
    }

    // MARK: - 概览

    private var statusCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "EXAM BANK / 题库",
                             tag: store.loadState == .loading ? "LOADING" : (store.isOfflineBank ? "LOCAL OFFLINE" : "SERVER"))
                LSStatStrip(items: [
                    .init(value: "\(store.bankCount)", label: "题目总数"),
                    .init(value: "\(store.subjects.count)", label: "可组科目"),
                    .init(value: "\(store.papers.count)", label: "历史试卷", hot: true)
                ])
                Text(store.connectionText)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                HStack(spacing: DS.Spacing.sm) {
                    Text(store.hotSyncText.isEmpty
                         ? "本机离线缓存：\(LocalExamBank.shared.allQuestions().count) 题"
                         : store.hotSyncText)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                    Spacer()
                    if !store.isOfflineBank {
                        Button(store.hotSyncing ? "热同步中…" : "热同步题库") {
                            Task { await store.triggerHotSync() }
                        }
                        .disabled(store.hotSyncing)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.brass)
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var loadingCard: some View {
        DSCard {
            HStack(spacing: DS.Spacing.control) {
                ProgressView().tint(DS.Palette.accent)
                Text("正在连接服务端读取题库…")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var timedPractice: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Button {
                    let selected = store.bank.filter { store.selectedIDs.contains($0.id) }
                    let subject = store.selectedSubject.isEmpty ? "数学" : store.selectedSubject
                    if !store.selectedIDs.isEmpty && selected.count != store.selectedIDs.count {
                        timedNotice = "有已选题不在本页，请核对筛选条件。"
                        return
                    }
                    let available = selected.isEmpty ? nil : selected
                    let started = studio.bank(subject: subject, count: selected.isEmpty ? 5 : min(20,selected.count),
                                              paper: available, store: local)
                    timedNotice = started ? "" : studio.notice
                    showTimed = started
                } label: {
                    Label(store.selectedIDs.isEmpty ? "按科目限时练题" : "已选题逐题计时 · 最多 20 题", systemImage: "timer")
                        .frame(maxWidth:.infinity)
                }.buttonStyle(LSButtonStyle(kind:.ghost))
                if !timedNotice.isEmpty {
                    Text(timedNotice).font(.footnote).foregroundStyle(DS.Palette.warning)
                }
            }
        }
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            Image(systemName: "checkmark.seal")
                .font(DS.Typography.micro)
                .foregroundStyle(DS.Palette.success)
            Text(text)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(DS.Spacing.control)
        .background(DS.Palette.success.opacity(0.07))
        .overlay(Rectangle().stroke(DS.Palette.success.opacity(0.30), lineWidth: 1))
    }

    // MARK: - 科目

    private var subjectSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "01", title: "选择科目", trailing: "\(store.subjects.count)")
            if store.subjects.isEmpty {
                EmptyStateView(icon: "tray",
                               title: "题库还是空的",
                               message: "先在电脑端「试卷工坊」导入或抓取题目，再回到这里组卷。")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(store.subjects) { subject in
                            Button {
                                Task { await store.selectSubject(subject.name) }
                            } label: {
                                Chip(text: "\(subject.name) \(subject.count)",
                                     tint: store.selectedSubject == subject.name
                                        ? DS.Palette.accent
                                        : DS.Palette.text3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, DS.Spacing.xxs)
                }
            }
        }
    }

    // MARK: - 智能组卷

    private var smartSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "02", title: "智能组卷", trailing: store.smartTotalText)
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    LSCardHeader(kicker: "SMART PAPER / 考点配比", tag: store.smartModeTag)
                    Text("按考点、题型、难度配比从题库选题；空考点明确标注「题目待补」，不会拿别科题硬凑。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)

                    blueprintChips

                    if store.selectedBlueprintID.isEmpty {
                        typeCountRows
                        difficultyChips
                        pointScopeButton
                    } else if let blueprint = store.selectedBlueprint {
                        blueprintSummary(blueprint)
                    }

                    aiRow
                    smartComposeButton
                }
            }

            if let report = store.smartReport {
                smartReportCard(report)
            }
        }
        .sheet(isPresented: $store.showPointPicker) {
            ExamPointPickerSheet(store: store)
        }
    }

    private var blueprintChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                Button {
                    store.selectedBlueprintID = ""
                } label: {
                    Chip(text: "自定义配比",
                         tint: store.selectedBlueprintID.isEmpty ? DS.Palette.accent : DS.Palette.text3)
                }
                .buttonStyle(.plain)

                ForEach(store.blueprints) { blueprint in
                    Button {
                        store.selectedBlueprintID = blueprint.id
                    } label: {
                        Chip(text: blueprint.name,
                             tint: store.selectedBlueprintID == blueprint.id
                                ? DS.Palette.accent
                                : DS.Palette.text3)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var typeCountRows: some View {
        VStack(spacing: DS.Spacing.tight) {
            countRow("单项选择", $store.singleCount, range: 0...20)
            countRow("填空题", $store.fillCount, range: 0...10)
            countRow("解答题", $store.solveCount, range: 0...15)
        }
    }

    private func countRow(_ title: String,
                          _ value: Binding<Int>,
                          range: ClosedRange<Int>) -> some View {
        HStack(spacing: DS.Spacing.control) {
            Text(title)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
            Spacer(minLength: 0)
            Button {
                if value.wrappedValue > range.lowerBound { value.wrappedValue -= 1 }
            } label: {
                Image(systemName: "minus")
                    .font(DS.Typography.micro.weight(.bold))
                    .foregroundStyle(DS.Palette.text3)
                    .frame(width: 26, height: 24)
                    .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Text("\(value.wrappedValue)")
                .font(DS.Typography.numericSmall)
                .foregroundStyle(DS.Palette.text1)
                .frame(width: 28)

            Button {
                if value.wrappedValue < range.upperBound { value.wrappedValue += 1 }
            } label: {
                Image(systemName: "plus")
                    .font(DS.Typography.micro.weight(.bold))
                    .foregroundStyle(DS.Palette.text3)
                    .frame(width: 26, height: 24)
                    .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var difficultyChips: some View {
        HStack(spacing: DS.Spacing.tight) {
            Text("难度")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
            Spacer(minLength: 0)
            ForEach(Array(ExamWorkshopStore.difficultyPresets.enumerated()), id: \.offset) { index, title in
                Button {
                    store.difficultyPreset = index
                } label: {
                    Chip(text: title,
                         tint: store.difficultyPreset == index ? DS.Palette.accent : DS.Palette.text3)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func blueprintSummary(_ blueprint: ExamBlueprint) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text("\(blueprint.count) 题 · \(blueprint.minutes) 分钟 · 目标 \(blueprint.totalScore) 分")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text2)
            Text("题型与难度按蓝图固定；某个考点缺题时逐级放宽，并在报告里写明。")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text5)
        }
    }

    private var pointScopeButton: some View {
        Button {
            Task { await store.preparePointPicker() }
        } label: {
            HStack(spacing: DS.Spacing.sm) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("考点范围")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                    Text(store.pointScopeText)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                Spacer(minLength: 0)
                if store.pointsLoading {
                    ProgressView().tint(DS.Palette.accent)
                } else {
                    Image(systemName: "chevron.right")
                        .font(DS.Typography.micro.weight(.bold))
                        .foregroundStyle(DS.Palette.text5)
                }
            }
            .padding(DS.Spacing.control)
            .studyPanel(DS.Palette.card3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var aiRow: some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("AI 增强")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text2)
                Text("AI 只决定考点顺序与难度权重，不出题、不改题干；不可用时自动降级本地算法。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
            Spacer(minLength: 4)
            HStack(spacing: DS.Spacing.xs) {
                Button {
                    store.aiEnabled = true
                } label: {
                    Chip(text: "开启", tint: store.aiEnabled ? DS.Palette.success : DS.Palette.text3)
                }
                .buttonStyle(.plain)
                Button {
                    store.aiEnabled = false
                } label: {
                    Chip(text: "关闭", tint: store.aiEnabled ? DS.Palette.text3 : DS.Palette.cold)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var smartComposeButton: some View {
        Button {
            Task { await store.composeSmart() }
        } label: {
            HStack {
                Text(store.smartComposing ? "智能组卷中…" : "生成智能卷")
                Spacer()
                Text(store.smartTotalText)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(LSButtonStyle())
        .disabled(store.smartComposing || store.smartTotal < 1 || store.loadState != .ready)
        .opacity(store.smartComposing || store.smartTotal < 1 ? 0.45 : 1)
    }

    private func smartReportCard(_ report: ExamSmartReport) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "REPORT / 组卷报告",
                             tag: "\(report.filled)/\(report.requested)")
                LSStatStrip(items: [
                    .init(value: "\(report.filled)", label: "实出题", hot: true),
                    .init(value: "\(report.coverageCount)", label: "覆盖考点"),
                    .init(value: "\(report.emptyCount)", label: "空考点")
                ])
                HStack(spacing: DS.Spacing.xs) {
                    Chip(text: aiTagText,
                         tint: (store.smartAI?.used ?? false) ? DS.Palette.success : DS.Palette.cold)
                    if let relaxed = report.relaxed,
                       relaxed.difficulty + relaxed.type + relaxed.unassigned > 0 {
                        Chip(text: "放宽 \(relaxed.difficulty + relaxed.type + relaxed.unassigned)",
                             tint: DS.Palette.warning)
                    }
                    if report.reviewSkipped > 0 {
                        Chip(text: "待审跳过 \(report.reviewSkipped)", tint: DS.Palette.warning)
                    }
                }
                if let blueprint = report.blueprint, !blueprint.name.isEmpty {
                    Text("蓝图：\(blueprint.name) · 目标 \(blueprint.totalScore) 分"
                         + (blueprint.widened > 0 ? " · 跨考点补齐 \(blueprint.widened) 题" : ""))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                if !report.coverage.isEmpty {
                    Text("覆盖：" + report.coverage.prefix(6)
                        .map { "\($0.name)(\($0.count))" }
                        .joined(separator: " · "))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                        .lineLimit(3)
                }
                if !report.emptyPoints.isEmpty {
                    Text("题目待补：" + report.emptyPoints.prefix(8).map(\.name).joined(separator: "、")
                         + (report.emptyCount > 8 ? " 等 \(report.emptyCount) 个考点" : ""))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.warning)
                        .lineLimit(4)
                }
            }
        }
    }

    private var aiTagText: String {
        (store.smartAI?.used ?? false) ? "AI 选题" : "本地算法"
    }

    // MARK: - 题目

    private var bankSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "03", title: "题库选题", trailing: "已选 \(store.selectedIDs.count)")

            if store.bankLoading {
                DSCard {
                    HStack(spacing: DS.Spacing.control) {
                        ProgressView().tint(DS.Palette.accent)
                        Text("正在读取「\(store.selectedSubject)」题目…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
            } else if store.selectedSubject.isEmpty {
                EmptyStateView(icon: "hand.tap", title: "先选一个科目", message: "上方科目条里选一个，题目会加载到这里。")
            } else if store.bank.isEmpty {
                EmptyStateView(icon: "tray", title: "这个科目还没有题",
                               message: "题库里「\(store.selectedSubject)」暂时没有可用的题，换一科或在电脑端补题。")
            } else {
                DSCard(padding: DS.Spacing.md) {
                    VStack(spacing: 0) {
                        ForEach(store.bank) { question in
                            bankRow(question)
                        }
                    }
                }
                Text("当前展示 \(store.bank.count) 道题；勾选后点下方「选题组卷」。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func bankRow(_ question: ExamQuestion) -> some View {
        let selected = store.selectedIDs.contains(question.id)
        return Button {
            store.toggle(question.id)
        } label: {
            HStack(alignment: .top, spacing: DS.Spacing.sm) {
                ZStack {
                    Rectangle()
                        .fill(selected ? DS.Palette.accent : .clear)
                        .overlay(Rectangle().stroke(
                            selected ? DS.Palette.accent : DS.Palette.hairline,
                            lineWidth: 1))
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 14, height: 14)
                .padding(.top, DS.Spacing.xxs)

                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text(question.stem)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    HStack(spacing: DS.Spacing.xs) {
                        Chip(text: question.typeLabel,
                             tint: question.type == "single" ? DS.Palette.cold : DS.Palette.text3)
                        if let first = question.knowledge.first {
                            Chip(text: first)
                        }
                        if !question.hasAnswer {
                            Chip(text: "缺答案", tint: DS.Palette.warning)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, DS.Spacing.sm)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.separator).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 底部工具条

    private var toolbar: some View {
        LSToolbar {
            LSToolbarInfo(
                text: "已选 \(store.selectedIDs.count) 题",
                note: store.selectedSubject.isEmpty
                    ? "先选科目再勾题"
                    : "\(store.selectedSubject) · 题库 \(store.bank.count) 道",
                hot: !store.selectedIDs.isEmpty
            )
        } actions: {
            LSToolbarIconButton(icon: "trash",
                                title: "清空",
                                role: .danger,
                                disabled: store.selectedIDs.isEmpty || store.composing) {
                confirmClear = true
            }
            Button {
                Task { await store.compose() }
            } label: {
                Text(store.composing ? "组卷中…" : "选题组卷")
            }
            .buttonStyle(LSToolbarPrimaryButtonStyle())
            .disabled(store.selectedIDs.isEmpty || store.composing)
            .opacity(store.selectedIDs.isEmpty ? 0.4 : 1)
        }
    }

    // MARK: - 历史

    private var historySection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "04", title: "历史试卷", trailing: "\(store.papers.count)")

            if store.papers.isEmpty {
                EmptyStateView(icon: "doc.text", title: "还没有历史试卷",
                               message: "第一次组卷成功后，这里会出现可再次查看与导出的试卷。")
            } else {
                DSCard(padding: DS.Spacing.md) {
                    VStack(spacing: 0) {
                        ForEach(store.papers) { paper in
                            historyRow(paper)
                        }
                    }
                }
            }
        }
    }

    private func historyRow(_ paper: ExamState.PaperRow) -> some View {
        Button {
            Task { await store.openPaper(paper) }
        } label: {
            HStack(alignment: .center, spacing: DS.Spacing.sm) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(paper.title)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(store.metaLine(paper))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                Spacer(minLength: 4)
                if store.loadingPaperID == paper.id {
                    ProgressView().tint(DS.Palette.accent)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xxs) {
                        Text("\(paper.totalScore)")
                            .font(DS.Typography.numericSmall)
                            .foregroundStyle(DS.Palette.success)
                        Text("分")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
            }
            .padding(.vertical, DS.Spacing.sm)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.separator).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func reload() async {
        let client = await sync.activeClient()
        await store.loadOverview(client: client)
    }
}

// MARK: - 状态

@MainActor
final class ExamWorkshopStore: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case ready
        case failed(String)
    }

    @Published private(set) var loadState: LoadState = .idle
    @Published private(set) var subjects: [ExamState.Subject] = []
    @Published private(set) var papers: [ExamState.PaperRow] = []
    @Published private(set) var bankCount = 0
    @Published private(set) var bank: [ExamQuestion] = []
    @Published private(set) var bankLoading = false
    @Published private(set) var isOfflineBank = false
    @Published private(set) var hotSyncing = false
    @Published private(set) var hotSyncText: String = ""
    @Published var viewingOfflineAnswers: [String: OfflineAnswerKey]? = nil
    @Published private(set) var composing = false
    @Published private(set) var loadingPaperID: String?
    @Published private(set) var errorText: String?
    @Published private(set) var notice: String?
    @Published var selectedSubject: String = ""
    @Published var selectedIDs: Set<String> = []
    @Published var viewingPaper: ExamPaper?

    // 智能组卷
    @Published var singleCount = 6
    @Published var fillCount = 2
    @Published var solveCount = 4
    @Published var difficultyPreset = 1
    @Published var aiEnabled = true
    @Published private(set) var blueprints: [ExamBlueprint] = []
    @Published var selectedBlueprintID = ""
    @Published private(set) var points: [ExamPointOverview.Row] = []
    @Published private(set) var pointsLoading = false
    @Published var selectedPointIDs: Set<String> = []
    @Published var showPointPicker = false
    @Published private(set) var smartComposing = false
    @Published private(set) var smartReport: ExamSmartReport?
    @Published private(set) var smartAI: ExamSmartAI?

    static let difficultyPresets = ["基础为主", "均衡", "拔高为主"]

    private var client: APIClient?

    var selectedBlueprint: ExamBlueprint? {
        blueprints.first { $0.id == selectedBlueprintID }
    }

    var smartTotal: Int {
        if let blueprint = selectedBlueprint { return blueprint.count }
        return singleCount + fillCount + solveCount
    }

    var smartTotalText: String { "\(smartTotal) 题" }

    var smartModeTag: String { selectedBlueprintID.isEmpty ? "按配比" : "按蓝图" }

    var pointScopeText: String {
        selectedPointIDs.isEmpty ? "全科考点（推荐）" : "已选 \(selectedPointIDs.count) 个考点"
    }

    private static let subjectOrder = ["数学", "物理", "化学", "生物", "语文", "英语", "政治", "历史", "地理", "通用技术"]

    var sideTopText: String {
        bankCount > 0 ? "\(bankCount) 题" : "EXAM"
    }

    var sideBottomText: String {
        papers.isEmpty ? "待组卷" : "\(papers.count) 份历史"
    }

    var connectionText: String {
        if isOfflineBank {
            return "本机离线题库（\(bankCount) 题 · 断网可组卷判分）"
        }
        guard let client else { return "本机离线题库模式" }
        let host = client.baseURL.host ?? client.baseURL.absoluteString
        return "服务端：\(host) · 用户：\(client.user)"
    }

    private func activateLocalOfflineBank(hint: String?) {
        let all = LocalExamBank.shared.allQuestions()
        isOfflineBank = true
        bankCount = all.count
        subjects = LocalExamBank.shared.subjects(order: Self.subjectOrder)
        if selectedSubject.isEmpty || !subjects.contains(where: { $0.name == selectedSubject }) {
            selectedSubject = subjects.first?.name ?? ""
        }
        bank = selectedSubject.isEmpty ? [] : LocalExamBank.shared.questions(subject: selectedSubject)
        loadState = .ready
        errorText = nil
        notice = hint ?? "已切换为本机离线题库（共 \(all.count) 题，六科 L1–L5 断网可用）。"
    }

    func loadOverview(client: APIClient?) async {
        guard let client else {
            activateLocalOfflineBank(hint: "当前未连电脑服务端，已自动启用本机离线题库（断网可组卷判分）。")
            return
        }
        self.client = client
        loadState = .loading
        errorText = nil
        notice = nil
        do {
            let state = try await client.examState()
            isOfflineBank = false
            bankCount = state.bankCount
            subjects = state.subjects
                .filter { $0.count > 0 }
                .sorted { lhs, rhs in
                    let li = Self.subjectOrder.firstIndex(of: lhs.name) ?? 99
                    let ri = Self.subjectOrder.firstIndex(of: rhs.name) ?? 99
                    return li == ri ? lhs.name < rhs.name : li < ri
                }
            papers = state.papers
            if selectedSubject.isEmpty || !subjects.contains(where: { $0.name == selectedSubject }) {
                selectedSubject = subjects.first?.name ?? ""
            }
            loadState = .ready
            if !selectedSubject.isEmpty {
                await loadBank()
                await loadBlueprints()
            }
            Task { await self.triggerHotSync() }
        } catch {
            activateLocalOfflineBank(hint: "服务端暂不可达，已无缝切换为本机离线题库（断网可组卷判分）。")
        }
    }

    func triggerHotSync() async {
        guard let client, !hotSyncing else { return }
        let subs = subjects.map(\.name)
        guard !subs.isEmpty else { return }
        hotSyncing = true
        hotSyncText = "正在热同步服务端题库到本机…"
        let total = await LocalExamBank.shared.hotSyncFromServer(client: client, subjects: subs)
        hotSyncing = false
        hotSyncText = "已热同步至本机离线库（共 \(total) 题 · 断网可用）"
    }

    func selectSubject(_ name: String) async {
        guard name != selectedSubject || bank.isEmpty else { return }
        selectedSubject = name
        selectedIDs = []
        bank = []
        notice = nil
        resetSmartState()
        await loadBank()
        await loadBlueprints()
    }

    private func resetSmartState() {
        points = []
        selectedPointIDs = []
        selectedBlueprintID = ""
        smartReport = nil
        smartAI = nil
    }

    func loadBank() async {
        guard !selectedSubject.isEmpty else { return }
        if isOfflineBank || client == nil {
            bank = LocalExamBank.shared.questions(subject: selectedSubject)
            selectedIDs = selectedIDs.intersection(Set(bank.map(\.id)))
            return
        }
        guard let client else { return }
        bankLoading = true
        errorText = nil
        defer { bankLoading = false }
        do {
            let response = try await client.examBank(subject: selectedSubject, limit: 100)
            bank = response.rows.filter { !$0.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            selectedIDs = selectedIDs.intersection(Set(bank.map(\.id)))
        } catch {
            bank = LocalExamBank.shared.questions(subject: selectedSubject)
            isOfflineBank = true
            notice = "已切换为本机离线题库加载「\(selectedSubject)」（\(bank.count) 题）。"
        }
    }

    // MARK: - 智能组卷

    func loadBlueprints() async {
        guard let client, !selectedSubject.isEmpty else { return }
        do {
            let response = try await client.examBlueprints(subject: selectedSubject)
            blueprints = response.rows
            if !selectedBlueprintID.isEmpty
                && !blueprints.contains(where: { $0.id == selectedBlueprintID }) {
                selectedBlueprintID = ""
            }
        } catch {
            blueprints = []
            selectedBlueprintID = ""
        }
    }

    func preparePointPicker() async {
        if points.isEmpty { await loadPoints() }
        showPointPicker = true
    }

    func loadPoints() async {
        guard let client, !selectedSubject.isEmpty else { return }
        pointsLoading = true
        defer { pointsLoading = false }
        do {
            let overview = try await client.examPoints(subject: selectedSubject)
            points = overview.points
            selectedPointIDs = selectedPointIDs.intersection(Set(points.map(\.id)))
        } catch {
            points = []
            errorText = "考点加载失败：\(Self.describe(error))"
        }
    }

    func togglePoint(_ id: String) {
        if selectedPointIDs.contains(id) {
            selectedPointIDs.remove(id)
        } else {
            selectedPointIDs.insert(id)
        }
    }

    func clearPoints() {
        selectedPointIDs.removeAll()
    }

    func composeSmart() async {
        guard !selectedSubject.isEmpty else {
            errorText = "先选一个科目再智能组卷。"
            return
        }
        guard smartTotal > 0 else {
            errorText = "题量至少 1 道。"
            return
        }
        if isOfflineBank || client == nil {
            if let built = LocalExamBank.shared.composeOffline(
                subject: selectedSubject,
                singleCount: singleCount,
                fillCount: fillCount,
                solveCount: solveCount,
                difficultyPreset: difficultyPreset,
                title: "\(selectedSubject) · 本地智能组卷"
            ) {
                viewingOfflineAnswers = built.answers
                viewingPaper = built.paper
                notice = "已在本机离线生成：\(built.paper.title) · \(built.paper.questionCount) 题 / \(built.paper.totalScore ?? 0) 分"
            } else {
                errorText = "本机离线题库中暂无「\(selectedSubject)」题目。"
            }
            return
        }
        guard let client else { return }

        smartComposing = true
        errorText = nil
        notice = nil
        defer { smartComposing = false }

        var spec: [String: Any] = [
            "ai": aiEnabled ? "auto" : "off",
            "seed": Int.random(in: 1...999_999)
        ]
        if !selectedBlueprintID.isEmpty {
            spec["subject"] = selectedSubject
            spec["blueprintId"] = selectedBlueprintID
        } else {
            spec["subject"] = selectedSubject
            spec["count"] = smartTotal
            spec["types"] = ["single": singleCount, "fill": fillCount, "solve": solveCount]
            spec["difficulty"] = difficultyWeights()
            if !selectedPointIDs.isEmpty {
                spec["points"] = Array(selectedPointIDs).sorted()
            }
        }

        do {
            let response = try await client.examSmart(spec: spec)
            smartReport = response.report
            smartAI = response.ai
            guard let paper = response.paper else {
                errorText = "智能组卷失败：服务端没有返回试卷。"
                return
            }
            viewingPaper = paper
            if let report = response.report, report.filled < report.requested {
                notice = "题库可用题不足：要 \(report.requested) 题，实到 \(report.filled) 题；"
                    + "\(report.emptyCount) 个空考点已标「题目待补」。"
            } else {
                notice = "已生成：\(paper.title) · \(paper.questionCount) 题 / \(paper.totalScore ?? 0) 分"
            }
            await refreshPapers(using: client)
        } catch {
            errorText = "智能组卷失败：\(Self.describe(error))"
        }
    }

    private func difficultyWeights() -> [String: Int] {
        switch difficultyPreset {
        case 0: return ["easy": 5, "medium": 4, "hard": 1]
        case 2: return ["easy": 2, "medium": 4, "hard": 4]
        default: return ["easy": 3, "medium": 5, "hard": 2]
        }
    }

    func toggle(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    func clearSelection() {
        selectedIDs.removeAll()
    }

    func compose() async {
        let picked = bank.filter { selectedIDs.contains($0.id) }
        guard !picked.isEmpty else {
            errorText = "先勾选至少一道题再组卷。"
            return
        }
        if isOfflineBank || client == nil {
            if let built = LocalExamBank.shared.composeOffline(
                subject: selectedSubject,
                pickedIDs: picked.map(\.id),
                title: "\(selectedSubject) · 本地选题组卷"
            ) {
                viewingOfflineAnswers = built.answers
                viewingPaper = built.paper
                selectedIDs.removeAll()
                notice = "已在本机离线组卷：\(built.paper.title) · \(built.paper.questionCount) 题 / \(built.paper.totalScore ?? 0) 分"
            }
            return
        }
        guard let client else { return }

        composing = true
        errorText = nil
        notice = nil
        defer { composing = false }

        var types: [String] = []
        for question in picked {
            let type = question.type ?? (question.options.isEmpty ? "solve" : "single")
            if !types.contains(type) { types.append(type) }
        }

        let title = "\(selectedSubject) · 选题组卷"
        do {
            let response = try await client.examGenerate(
                subject: selectedSubject,
                questionIDs: picked.map(\.id),
                types: types,
                title: title,
                perScore: 5,
                minutes: max(15, picked.count * 3)
            )
            guard let paper = response.paper else {
                errorText = "组卷失败：服务端没有返回试卷。"
                return
            }
            viewingPaper = paper
            selectedIDs.removeAll()
            notice = "已组卷：\(paper.title) · \(paper.questionCount) 题 / \(paper.totalScore ?? 0) 分"
                + (response.note.map { "（\($0)）" } ?? "")
            await refreshPapers(using: client)
        } catch {
            errorText = "组卷失败：\(Self.describe(error))"
        }
    }

    func openPaper(_ row: ExamState.PaperRow) async {
        guard let client else {
            errorText = "还没有连接服务端，先重试连接。"
            return
        }
        guard loadingPaperID == nil else { return }
        loadingPaperID = row.id
        errorText = nil
        defer { loadingPaperID = nil }
        do {
            viewingPaper = try await client.examPaper(id: row.id)
        } catch {
            errorText = "试卷打开失败：\(Self.describe(error))"
        }
    }

    func metaLine(_ paper: ExamState.PaperRow) -> String {
        var parts: [String] = []
        if !paper.subject.isEmpty { parts.append(paper.subject) }
        if !paper.created.isEmpty { parts.append(paper.created.replacingOccurrences(of: "T", with: " ")) }
        parts.append("\(paper.count) 题")
        parts.append("\(paper.totalScore) 分")
        return parts.joined(separator: " · ")
    }

    private func refreshPapers(using client: APIClient) async {
        guard let state = try? await client.examState() else { return }
        papers = state.papers
        bankCount = state.bankCount
    }

    static func describe(_ error: Error) -> String {
        if let api = error as? APIError {
            return api.localizedDescription
        }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain || ns.domain == NSPOSIXErrorDomain {
            let failure = APIClient.classify(ns)
            return "\(failure.title)。\(failure.advice)"
        }
        return error.localizedDescription
    }
}

// MARK: - 考点多选

private struct ExamPointPickerSheet: View {
    @ObservedObject var store: ExamWorkshopStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    HStack(spacing: DS.Spacing.sm) {
                        Text(store.pointScopeText)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                        Spacer(minLength: 0)
                        Button("清空") { store.clearPoints() }
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                            .buttonStyle(.plain)
                    }

                    if store.pointsLoading {
                        HStack(spacing: DS.Spacing.sm) {
                            ProgressView().tint(DS.Palette.accent)
                            Text("正在读取考点…")
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                        }
                        .padding(.top, DS.Spacing.airy)
                    } else if store.points.isEmpty {
                        EmptyStateView(icon: "tray",
                                       title: "这个科目还没有考点底座",
                                       message: "可以先用全科题库组卷；补齐考点后会在这里出现。")
                    } else {
                        DSCard(padding: DS.Spacing.md) {
                            VStack(spacing: 0) {
                                ForEach(store.points) { point in
                                    pointRow(point)
                                }
                            }
                        }
                        Text("不选任何考点 = 全科范围（推荐）；选了就只在所选考点内选题。")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
                .padding(DS.Spacing.md)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("选择考点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func pointRow(_ point: ExamPointOverview.Row) -> some View {
        let selected = store.selectedPointIDs.contains(point.id)
        return Button {
            store.togglePoint(point.id)
        } label: {
            HStack(alignment: .top, spacing: DS.Spacing.sm) {
                ZStack {
                    Rectangle()
                        .fill(selected ? DS.Palette.accent : .clear)
                        .overlay(Rectangle().stroke(
                            selected ? DS.Palette.accent : DS.Palette.hairline,
                            lineWidth: 1))
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 14, height: 14)
                .padding(.top, DS.Spacing.xxs)

                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(point.name)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                        .multilineTextAlignment(.leading)
                    if !point.chapterName.isEmpty {
                        Text(point.chapterName)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
                Spacer(minLength: 4)
                Chip(text: point.empty ? "题目待补" : "\(point.count) 题",
                     tint: point.empty ? DS.Palette.warning : DS.Palette.text3)
            }
            .padding(.vertical, DS.Spacing.sm)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.separator).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
    }
}
