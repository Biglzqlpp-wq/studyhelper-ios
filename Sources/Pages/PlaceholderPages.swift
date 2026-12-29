import SwiftUI

// MARK: - 09 每日问卷

/// 每日问卷：一题一屏，可连续上一题 / 下一题到底，提交即写入本地存档 `ios.survey`。
struct SurveyPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var index = 0
    @State private var draft: [String: String] = [:]
    @State private var hint: String?
    @State private var submitted: SurveyRecord?
    @State private var recent: [SurveyRecord] = []
    @State private var hadRecordToday = false

    private var questions: [SurveyQuestion] { SurveyCatalog.questions }
    private var total: Int { questions.count }
    private var current: SurveyQuestion { questions[min(max(index, 0), total - 1)] }
    private var isLast: Bool { index >= total - 1 }
    private var todayKey: String { SurveyData.todayKey() }

    var body: some View {
        LSPage(no: "09", en: "SURVEY", title: "每日问卷",
               subtitle: "一分钟，把今天收个尾。",
               sideTop: "\(min(index + 1, total)) / \(total)",
               sideBottom: hadRecordToday ? "今日已填" : "2 分钟") {

            progressRow

            if hadRecordToday && submitted == nil {
                noticeCard("今天已经填过了，继续提交会覆盖今天的记录。")
            }

            questionCard

            if let hint {
                Text(hint)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.danger)
            }

            navRow

            if let submitted {
                resultCard(submitted)
            }

            if !recent.isEmpty {
                LSSection(index: "01", title: "最近打卡", trailing: "\(recent.count) 天")
                recentCard
            }
        }
        .onAppear(perform: loadToday)
    }

    // MARK: - 进度

    private var progressRow: some View {
        VStack(spacing: DS.Spacing.tight) {
            HStack(spacing: DS.Spacing.xxs) {
                ForEach(0..<total, id: \.self) { i in
                    Rectangle()
                        .fill(i <= index ? DS.Palette.accent : Color.white.opacity(0.09))
                        .frame(height: 2)
                        .shadow(color: i <= index ? DS.Palette.accent.opacity(0.5) : .clear, radius: 4)
                }
            }
            LSProgressMeta(left: "QUESTION \(String(format: "%02d", index + 1)) / \(String(format: "%02d", total))",
                           right: questionKindLabel(current))
        }
    }

    // MARK: - 题目

    private var questionCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "QUESTION \(String(format: "%02d", index + 1)) / \(questionKindLabel(current))")
                Text(current.title)
                    .font(DS.Typography.body.weight(.bold))
                    .foregroundStyle(DS.Palette.text1)
                if let hintText = current.hint {
                    Text(hintText)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                }
                control(for: current)
            }
        }
    }

    @ViewBuilder
    private func control(for question: SurveyQuestion) -> some View {
        switch question.kind {
        case .choice:
            VStack(spacing: DS.Spacing.tight) {
                ForEach(question.options, id: \.self) { option in
                    choiceRow(option, selected: value(of: question) == option) {
                        setValue(option, for: question)
                    }
                }
            }
        case .number:
            HStack(spacing: DS.Spacing.tight) {
                TextField("0", text: textBinding(for: question))
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)
                    .font(DS.Typography.body.monospaced().weight(.medium))
                    .foregroundStyle(DS.Palette.text1)
                if let unit = question.unit {
                    Text(unit)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
            }
            .padding(DS.Spacing.control)
            .background(DS.Palette.card3.opacity(0.5))
            .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.5), lineWidth: 1))
        case .text:
            ZStack(alignment: .topLeading) {
                if value(of: question).isEmpty {
                    Text(question.placeholder ?? "简短一两句就行")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .padding(.horizontal, DS.Spacing.md)
                        .padding(.vertical, DS.Spacing.md)
                }
                TextEditor(text: textBinding(for: question))
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .scrollContentBackground(.hidden)
                    .frame(height: 66)
                    .padding(DS.Spacing.tight)
            }
            .background(DS.Palette.card3.opacity(0.5))
            .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.5), lineWidth: 1))
        }
    }

    private func choiceRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.sm) {
                ZStack {
                    Rectangle()
                        .fill(selected ? DS.Palette.accent : .clear)
                        .overlay(Rectangle().stroke(selected ? DS.Palette.accent : DS.Palette.hairline,
                                                    lineWidth: 1))
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 14, height: 14)

                Text(title)
                    .font(DS.Typography.body)
                    .foregroundStyle(selected ? DS.Palette.text1 : DS.Palette.text2)
                Spacer()
            }
            .padding(DS.Spacing.control)
            .background(selected ? DS.Palette.accentSoft : Color.white.opacity(0.015))
            .overlay {
                Rectangle().stroke(selected ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 导航

    private var navRow: some View {
        HStack(spacing: DS.Spacing.sm) {
            Button {
                goPrev()
            } label: {
                Text("上一题").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))
            .opacity(index == 0 ? 0.4 : 1)
            .disabled(index == 0)

            // 始终可点：必答题没填时给出明确提示，而不是把按钮禁成「没反应」。
            Button {
                goNext()
            } label: {
                Text(isLast ? "提交今天的打卡" : "下一题 NEXT · \(String(format: "%02d", index + 2))")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
        }
    }

    private func noticeCard(_ message: String) -> some View {
        DSCard(padding: DS.Spacing.control) {
            HStack(spacing: DS.Spacing.sm) {
                LSTag(text: "已存档", tone: .ghost)
                Text(message)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                Spacer(minLength: 0)
            }
        }
    }

    private func resultCard(_ record: SurveyRecord) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.tight) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.success)
                    Text("已提交并存档")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    Text(record.date)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                }
                Text(record.summary)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                Text("本地存档键 ios.survey · \(record.at) · 共 \(record.answers.count) 题")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        submitted = nil
                        index = 0
                    }
                } label: {
                    Text("重新填写").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    private var recentCard: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(recent.prefix(7)) { record in
                    HStack(alignment: .top, spacing: DS.Spacing.sm) {
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text(record.date)
                                .font(DS.Typography.small.monospaced().weight(.medium))
                                .foregroundStyle(DS.Palette.text2)
                            Text(record.summary)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Text(record.at.suffix(8))
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                    .padding(.vertical, DS.Spacing.sm)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    }
                }
            }
            .clipShape(Rectangle())
        }
    }

    // MARK: - 行为

    private func loadToday() {
        let existing = SurveyData.record(on: todayKey, in: store)
        if let existing {
            hadRecordToday = true
            if draft.isEmpty {
                draft = existing.answers.reduce(into: [String: String]()) { result, answer in
                    result[answer.id] = answer.value
                }
            }
        }
        recent = SurveyData.load(store)
    }

    private func value(of question: SurveyQuestion) -> String {
        (draft[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func setValue(_ value: String, for question: SurveyQuestion) {
        draft[question.id] = value
        hint = nil
    }

    private func textBinding(for question: SurveyQuestion) -> Binding<String> {
        Binding(get: { draft[question.id] ?? "" },
                set: { draft[question.id] = $0; hint = nil })
    }

    private func questionKindLabel(_ question: SurveyQuestion) -> String {
        switch question.kind {
        case .choice: return question.required ? "单选" : "单选 · 选填"
        case .number: return question.unit.map { "数字 · \($0)" } ?? "数字"
        case .text: return question.required ? "简答" : "简答 · 选填"
        }
    }

    private func goPrev() {
        guard index > 0 else { return }
        hint = nil
        withAnimation(.easeOut(duration: 0.18)) { index -= 1 }
    }

    private func goNext() {
        let question = current
        if question.required && value(of: question).isEmpty {
            hint = "第 \(index + 1) 题还没填，先答完再继续。"
            return
        }
        hint = nil
        if isLast {
            submit()
        } else {
            withAnimation(.easeOut(duration: 0.18)) { index += 1 }
        }
    }

    private func submit() {
        // 兜底：跳过中间某题时定位到第一道未答的必答题，不让提交静默失败。
        if let missing = questions.firstIndex(where: { $0.required && value(of: $0).isEmpty }) {
            index = missing
            hint = "第 \(missing + 1) 题还没填，先答完再继续。"
            return
        }

        let record = SurveyRecord(
            date: todayKey,
            at: TaskDate.stampFormatter.string(from: Date()),
            answers: questions.map { question in
                SurveyAnswer(id: question.id,
                             title: question.title,
                             value: value(of: question))
            }
        )
        SurveyData.save(record, to: store)
        submitted = record
        hadRecordToday = true
        recent = SurveyData.load(store)
        hint = nil
    }
}

// MARK: - 06 英语默写

struct DictationPage: View {
    var body: some View {
        LSPage(no: "06", en: "DICT", title: "英语默写",
               subtitle: "先过易错词，再开始整单元听写。",
               sideTop: "UNIT 05", sideBottom: "32 词") {

            DSCard {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        LSCardHeader(kicker: "UNIT 05 / 词汇表")
                        Text("Great Scientists")
                            .font(DS.Typography.reading.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                    }
                    Spacer()
                    LSTag(text: "24 / 32")
                }
                VStack(spacing: DS.Spacing.tight) {
                    LSProgressBar(value: 0.75)
                    LSProgressMeta(left: "已掌握 24 · 待复习 5 · 易错 3", right: "75%")
                }
                .padding(.top, DS.Spacing.control)
            }

            LSSection(index: "01", title: "易错词", trailing: "置顶")

            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    wordRow("characteristic", "n. 特征；adj. 典型的", "易错 ×3", DS.Palette.accent)
                    wordRow("conclude", "v. 得出结论；推断", "易错 ×2", DS.Palette.accent)
                    wordRow("analysis", "n. 分析（复数 analyses）", "易错 ×2", DS.Palette.accent)
                }
            }

            LSSection(index: "02", title: "全部词条", trailing: "32")

            DSCard(padding: DS.Spacing.md) {
                VStack(spacing: 0) {
                    wordRow("defeat", "v. 打败；n. 失败", "已掌握", DS.Palette.success)
                    wordRow("attend", "v. 出席；照料", "已掌握", DS.Palette.success)
                    wordRow("expose", "v. 暴露；使接触", "待复习", DS.Palette.warning)
                    wordRow("suspect", "v. 怀疑；n. 嫌疑人", "待复习", DS.Palette.warning)
                    wordRow("blame", "v. 责备；n. 责任", "已掌握", DS.Palette.success)
                }
            }

            Button {
                // 听写：原型阶段仅演示
            } label: {
                Text("开始听写 START · 32 词").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
        }
    }

    private func wordRow(_ word: String, _ meaning: String, _ state: String, _ tint: Color) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(word)
                    .font(DS.Typography.small.monospaced().weight(.medium))
                    .foregroundStyle(DS.Palette.text1)
                Text(meaning)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }
            Spacer()
            Chip(text: state, tint: tint)
        }
        .padding(.vertical, DS.Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }
}

// MARK: - 07 单元讲评

@MainActor
final class UnitReviewStore: ObservableObject {
    @Published private(set) var subjects: [ExamState.Subject] = []
    @Published var selectedSubject = ""
    @Published private(set) var units: [ExamUnit] = []
    @Published var selectedUnitID = ""
    @Published private(set) var detail: ExamUnitReview?
    @Published private(set) var loadingUnits = false
    @Published private(set) var loadingDetail = false
    /// 首次取数是否已经开始：首帧 .task 还没跑，用这个区分「还没取」和「取完是空」。
    @Published private(set) var started = false
    @Published private(set) var refreshing = false
    @Published private(set) var composing = false
    @Published private(set) var errorText: String?
    @Published var practicePaper: ExamPaper?

    private var client: APIClient?

    private static let subjectOrder = ["数学", "物理", "化学", "生物", "语文", "英语", "地理", "政治", "历史", "通用技术"]

    var sideTopText: String {
        if let detail { return "\(detail.unit.pointCount) 考点" }
        return selectedSubject.isEmpty ? "UNIT" : selectedSubject
    }

    var sideBottomText: String {
        if let detail { return "\(detail.mastery.attempts) 次作答" }
        return "待选单元"
    }

    var reviewSourceText: String {
        guard let detail else { return "" }
        let source = detail.review.source == "ai" ? "AI 初稿" : "本地数据讲评"
        let state = detail.review.cached ? "已缓存" : "刚生成"
        return "\(source) · \(state)"
    }

    func reload(client: APIClient?) async {
        // 先置位再判空：没有可用连接时也要把首帧的「加载中」收掉，改为显示空态 + 错误提示。
        started = true
        guard let client else {
            errorText = "还没有连接上学习助手服务，先确认手机和电脑在同一个网络。"
            return
        }
        self.client = client
        errorText = nil
        loadingUnits = true
        do {
            let state = try await client.examState()
            subjects = state.subjects
                .filter { $0.count > 0 }
                .sorted { lhs, rhs in
                    let li = Self.subjectOrder.firstIndex(of: lhs.name) ?? 99
                    let ri = Self.subjectOrder.firstIndex(of: rhs.name) ?? 99
                    return li == ri ? lhs.name < rhs.name : li < ri
                }
            if subjects.isEmpty {
                subjects = Self.subjectOrder.map { ExamState.Subject(name: $0, count: 0) }
            }
            if selectedSubject.isEmpty || !subjects.contains(where: { $0.name == selectedSubject }) {
                selectedSubject = subjects.first?.name ?? ""
            }
            loadingUnits = false
            await loadUnits()
        } catch {
            loadingUnits = false
            errorText = "科目加载失败：" + Self.describe(error)
        }
    }

    func selectSubject(_ name: String) async {
        guard name != selectedSubject else { return }
        selectedSubject = name
        selectedUnitID = ""
        detail = nil
        units = []
        await loadUnits()
    }

    func selectUnit(_ id: String) async {
        guard id != selectedUnitID else { return }
        selectedUnitID = id
        detail = nil
        await loadDetail(refresh: false)
    }

    func loadUnits() async {
        guard let client, !selectedSubject.isEmpty else { return }
        loadingUnits = true
        errorText = nil
        defer { loadingUnits = false }
        do {
            let list = try await client.examUnits(subject: selectedSubject)
            units = list.rows
            if selectedUnitID.isEmpty || !units.contains(where: { $0.id == selectedUnitID }) {
                selectedUnitID = units.first(where: { $0.hasData })?.id ?? units.first?.id ?? ""
            }
            if selectedUnitID.isEmpty {
                detail = nil
            } else {
                await loadDetail(refresh: false)
            }
        } catch {
            units = []
            detail = nil
            errorText = "单元加载失败：" + Self.describe(error)
        }
    }

    func loadDetail(refresh: Bool) async {
        guard let client, !selectedSubject.isEmpty, !selectedUnitID.isEmpty else { return }
        loadingDetail = true
        if refresh { refreshing = true }
        errorText = nil
        defer {
            loadingDetail = false
            refreshing = false
        }
        do {
            detail = try await client.examUnitReview(subject: selectedSubject,
                                                     unit: selectedUnitID,
                                                     refresh: refresh)
            if let list = try? await client.examUnits(subject: selectedSubject) {
                units = list.rows
            }
        } catch {
            errorText = "单元讲评加载失败：" + Self.describe(error)
        }
    }

    func startPractice() async {
        guard let client else {
            errorText = "还没有连接上学习助手服务。"
            return
        }
        guard let spec = detail?.recommend?.spec?.dictionary else {
            errorText = "这个单元暂时没有可抽的题。"
            return
        }
        composing = true
        errorText = nil
        defer { composing = false }
        do {
            let response = try await client.examSmart(spec: spec)
            guard let paper = response.paper else {
                errorText = "补练卷生成失败：" + (response.error ?? "服务端没有返回试卷。")
                return
            }
            practicePaper = paper
        } catch {
            errorText = "补练卷生成失败：" + Self.describe(error)
        }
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

struct UnitReviewPage: View {
    @EnvironmentObject private var localStore: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var store = UnitReviewStore()

    var body: some View {
        LSPage(no: "07", en: "UNIT", title: "单元讲评",
               subtitle: "按单元回看：讲了什么，还差什么。",
               sideTop: store.sideTopText, sideBottom: store.sideBottomText) {

            if let errorText = store.errorText {
                ErrorBanner(message: errorText) {
                    Task { await store.reload(client: await sync.activeClient()) }
                }
            }

            subjectSection

            if store.units.isEmpty && (store.loadingUnits || !store.started) {
                loadingCard("正在读取单元…")
            } else if store.units.isEmpty {
                EmptyStateView(icon: "text.book.closed",
                               title: "这个科目还没有单元数据",
                               message: "服务端会按考点图推导单元；先在电脑端补齐考点数据，再回来刷新。")
            } else {
                unitSection
            }

            if store.loadingDetail && store.detail == nil {
                loadingCard("正在汇总你的作答记录…")
            }

            if let detail = store.detail {
                reviewHeader(detail)
                knowledgeSection(detail)
                masterySection(detail)
                mistakeSection(detail)
                recommendSection(detail)
            }
        }
        .task {
            guard store.detail == nil && store.units.isEmpty && !store.loadingUnits else { return }
            await store.reload(client: await sync.activeClient())
        }
        .sheet(item: $store.practicePaper) { paper in
            ExamPracticeSheet(paper: paper, spaceID: localStore.spaceID)
        }
    }

    // MARK: - 选择科目 / 单元

    private var subjectSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSCardHeader(kicker: "SUBJECT / 科目", tag: store.selectedSubject.isEmpty ? "未选" : store.selectedSubject)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
                    ForEach(store.subjects) { subject in
                        Button {
                            Task { await store.selectSubject(subject.name) }
                        } label: {
                            Chip(text: subject.count > 0 ? "\(subject.name) \(subject.count)" : subject.name,
                                 tint: store.selectedSubject == subject.name ? DS.Palette.accent : DS.Palette.text3)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var unitSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "00", title: "选择单元", trailing: "\(store.units.count) 个")
            DSCard(padding: DS.Spacing.control) {
                VStack(spacing: 0) {
                    ForEach(store.units) { unit in
                        Button {
                            Task { await store.selectUnit(unit.id) }
                        } label: {
                            HStack(spacing: DS.Spacing.sm) {
                                Text(String(format: "%02d", unit.order))
                                    .font(DS.Typography.micro.monospaced().weight(.semibold))
                                    .foregroundStyle(store.selectedUnitID == unit.id ? DS.Palette.accent : DS.Palette.text5)
                                    .frame(width: 22, alignment: .leading)
                                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                    Text(unit.name)
                                        .font(DS.Typography.body)
                                        .foregroundStyle(store.selectedUnitID == unit.id ? DS.Palette.text1 : DS.Palette.text2)
                                        .multilineTextAlignment(.leading)
                                    Text("\(unit.pointCount) 个考点" + (unit.hasData ? " · 已答 \(unit.attempts) 题 · \(unit.accuracyText)" : " · 暂无作答"))
                                        .font(DS.Typography.label)
                                        .foregroundStyle(unit.hasData ? DS.Palette.text4 : DS.Palette.text5)
                                }
                                Spacer(minLength: 4)
                                if store.selectedUnitID == unit.id {
                                    Image(systemName: "checkmark")
                                        .font(DS.Typography.micro.weight(.bold))
                                        .foregroundStyle(DS.Palette.accent)
                                }
                            }
                            .padding(.vertical, DS.Spacing.sm)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func loadingCard(_ text: String) -> some View {
        DSCard {
            HStack(spacing: DS.Spacing.sm) {
                ProgressView().tint(DS.Palette.accent)
                Text(text)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
            }
        }
    }

    // MARK: - 讲评来源

    private func reviewHeader(_ detail: ExamUnitReview) -> some View {
        DSCard {
            HStack(spacing: DS.Spacing.sm) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text(detail.unit.name)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                    Text(store.reviewSourceText + dateSuffix(detail.review.generatedAt))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                Spacer()
                Button {
                    Task { await store.loadDetail(refresh: true) }
                } label: {
                    Label(store.refreshing ? "刷新中" : "刷新讲评",
                          systemImage: "arrow.clockwise")
                        .font(DS.Typography.label)
                        .foregroundStyle(store.refreshing ? DS.Palette.text5 : DS.Palette.accent)
                        .padding(.horizontal, DS.Spacing.sm)
                        .padding(.vertical, DS.Spacing.tight)
                        .overlay(Rectangle().stroke(store.refreshing ? DS.Palette.separator : DS.Palette.accent.opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(store.refreshing)
            }
            if !detail.review.note.isEmpty {
                Text(detail.review.note)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.warning)
                    .padding(.top, DS.Spacing.tight)
            }
        }
    }

    // MARK: - 01 知识脉络

    private func knowledgeSection(_ detail: ExamUnitReview) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "01", title: "单元知识脉络", trailing: "\(detail.knowledge.count) 考点")
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    if !detail.review.knowledge.isEmpty {
                        Text(detail.review.knowledge)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(4)
                    }
                    ForEach(detail.knowledge) { point in
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Text(point.name)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text1)
                            if !point.desc.isEmpty {
                                Text(point.desc)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text4)
                                    .lineSpacing(3)
                            }
                            if !point.pre.isEmpty {
                                Text("前置：" + point.pre.joined(separator: "、"))
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, DS.Spacing.tight)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 02 掌握度

    private func masterySection(_ detail: ExamUnitReview) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "02", title: "我的掌握度", trailing: masteryTrailing(detail.mastery))
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSStatStrip(items: [
                        .init(value: "\(detail.mastery.attempts)", label: "已答客观题"),
                        .init(value: "\(detail.mastery.correct)", label: "答对"),
                        .init(value: detail.mastery.attempts > 0 ? "\(Int((detail.mastery.accuracy * 100).rounded()))%" : "—",
                              label: "正确率", hot: true)
                    ])
                    if !detail.review.mastery.isEmpty {
                        Text(detail.review.mastery)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(4)
                    }
                    ForEach(detail.mastery.points) { point in
                        masteryRow(point)
                    }
                }
            }
        }
    }

    private func masteryTrailing(_ mastery: ExamUnitMastery) -> String {
        if mastery.attempts == 0 { return "暂无作答" }
        return "\(mastery.points.count) 考点 · 薄弱 \(mastery.weakCount)"
    }

    private func masteryRow(_ point: ExamUnitMasteryPoint) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.tight) {
                Text(point.name)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                Spacer(minLength: 4)
                if point.hasData {
                    Text("\(point.correct)/\(point.attempts) · \(point.accuracyText)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                } else {
                    Chip(text: "暂无作答", tint: DS.Palette.text4)
                }
            }
            if point.hasData {
                LSProgressBar(value: point.accuracy, tint: accuracyTint(point.accuracy))
                HStack(spacing: DS.Spacing.sm) {
                    if point.wrong > 0 {
                        Text("错 \(point.wrong) 题")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.danger)
                    }
                    if !point.trendText.isEmpty {
                        Text(point.trendText)
                            .font(DS.Typography.label)
                            .foregroundStyle(trendTint(point.trend))
                    }
                    Spacer(minLength: 4)
                    if !point.lastAt.isEmpty {
                        Text("最近 " + shortDate(point.lastAt))
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
            }
        }
        .padding(.vertical, DS.Spacing.sm)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    // MARK: - 03 典型错题

    private func mistakeSection(_ detail: ExamUnitReview) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "03", title: "典型错题精讲", trailing: "\(detail.mistakes.count) 题")
            if detail.mistakes.isEmpty {
                DSCard {
                    Text(detail.mastery.attempts == 0
                         ? "本单元还没有作答记录。做完补练后再回来，这里会挑出你的真实错题讲评。"
                         : "本单元目前没有判错的客观题，保持住。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                }
            } else {
                ForEach(detail.mistakes) { mistake in
                    mistakeCard(mistake)
                }
            }
        }
    }

    private func mistakeCard(_ mistake: ExamUnitMistake) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: mistake.pointName.isEmpty ? "未标考点" : mistake.pointName,
                         tint: DS.Palette.danger)
                    Chip(text: mistake.typeLabel)
                    Spacer(minLength: 4)
                    if !mistake.submitted.isEmpty {
                        Text(shortDate(mistake.submitted))
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
                Text(mistake.stem)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(3)
                HStack(spacing: DS.Spacing.control) {
                    Text("我的答案：\(mistake.given.isEmpty ? "未作答" : mistake.given)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.danger)
                    Text("正确答案：\(mistake.correct.isEmpty ? "—" : mistake.correct)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.success)
                }
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    if !mistake.cause.isEmpty {
                        labelledText("错因", mistake.cause, tint: DS.Palette.danger)
                    }
                    if !mistake.approach.isEmpty {
                        labelledText("正确思路", mistake.approach, tint: DS.Palette.accent)
                    }
                    if !mistake.tip.isEmpty {
                        labelledText("同类题避坑", mistake.tip, tint: DS.Palette.warning)
                    }
                    if mistake.cause.isEmpty && mistake.approach.isEmpty && mistake.tip.isEmpty && !mistake.analysis.isEmpty {
                        labelledText("解析", mistake.analysis, tint: DS.Palette.accent)
                    }
                }
            }
        }
    }

    private func labelledText(_ label: String, _ text: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.tight) {
            Text(label)
                .font(DS.Typography.label)
                .foregroundStyle(tint)
                .frame(width: 58, alignment: .leading)
            Text(text)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 04 推荐补练

    private func recommendSection(_ detail: ExamUnitReview) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            LSSection(index: "04", title: "推荐补练",
                      trailing: detail.recommend.map { "\($0.points.count) 考点" } ?? "暂无")
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    if let recommend = detail.recommend, !recommend.points.isEmpty {
                        if !recommend.reason.isEmpty {
                            Text(recommend.reason)
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        ForEach(recommend.points) { point in
                            HStack(spacing: DS.Spacing.sm) {
                                Text(point.name)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text1)
                                Spacer(minLength: 4)
                                Text(point.attempts > 0 ? "正确率 \(Int((point.accuracy * 100).rounded()))%" : "暂无作答")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(point.attempts > 0 ? accuracyTint(point.accuracy) : DS.Palette.text5)
                                Text("题库 \(point.available) 题")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            .padding(.vertical, DS.Spacing.tight)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                            }
                        }
                        if !detail.review.practice.isEmpty {
                            Text(detail.review.practice)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                                .lineSpacing(3)
                        }
                        Button {
                            Task { await store.startPractice() }
                        } label: {
                            if store.composing {
                                HStack(spacing: DS.Spacing.tight) {
                                    ProgressView().tint(.white)
                                    Text("正在组卷…")
                                }
                                .frame(maxWidth: .infinity)
                            } else {
                                Text("生成补练卷并开始做题")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(LSButtonStyle())
                        .disabled(store.composing)
                    } else {
                        Text("本单元题库里暂时没有可抽的题。先去试卷工坊补题，再回来做推荐补练。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .lineSpacing(3)
                    }
                }
            }
        }
    }

    // MARK: - 小工具

    private func accuracyTint(_ accuracy: Double) -> Color {
        if accuracy >= 0.8 { return DS.Palette.success }
        if accuracy >= 0.5 { return DS.Palette.warning }
        return DS.Palette.danger
    }

    private func trendTint(_ trend: String) -> Color {
        switch trend {
        case "up": return DS.Palette.success
        case "down": return DS.Palette.danger
        default: return DS.Palette.text5
        }
    }

    private func shortDate(_ raw: String) -> String {
        let text = raw.replacingOccurrences(of: "T", with: " ")
        return text.count >= 16 ? String(text.prefix(16)) : text
    }

    private func dateSuffix(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        return " · 生成于 " + shortDate(raw)
    }
}

// MARK: - 11 问 AI

struct AskAIPage: View {
    @EnvironmentObject private var store: LocalStore
    var initialQuestion: String? = nil

    var body: some View {
        AccountQuestionPage(initialQuestion: initialQuestion, space: store.spaceID)
            .id(store.spaceID)
    }
}

private struct AccountQuestionPage: View {
    private let fromAssistant: Bool
    private let space: String
    init(initialQuestion: String?, space: String) {
        self.space = space
        _chatHistory = StateObject(wrappedValue: AIChatHistoryStore(space: space))
        fromAssistant = initialQuestion != nil
        _draft = State(initialValue:initialQuestion ?? "")
    }
    @EnvironmentObject private var sync: SyncEngine
    @State private var draft = ""
    @State private var messages: [AIChatMessage] = []
    @EnvironmentObject private var askStore: LocalStore
    @StateObject private var reader = AnswerReader()
    @AppStorage("ios.ai.chat.model.v2") private var model = StudyChatOptions.quick
    @AppStorage("ios.ai.chat.effort.v2") private var effort = "high"
    @AppStorage("ios.ai.chat.readAuto") private var readAutomatically = false
    @State private var streaming = false
    @State private var thinking = false
    @State private var errorText: String?
    @State private var job: Task<Void, Never>?
    @State private var stoppedByUser = false
    @State private var runID = 0

    // 历史对话：本机保存，可回看并接着旧对话继续问
    @StateObject private var chatHistory: AIChatHistoryStore
    @State private var conversationID: String?
    @State private var showHistory = false

    // 模型通道：auto（本地优先、回落云端并明示）/ harness（不可用直接报错）/ cloud
    @AppStorage("ios.ai.chat.channel") private var channel = "auto"
    @State private var channelProbe: AIChannelState?
    @State private var channelActual: String?
    @State private var channelActualWarn = false

    // 提示配置档（只改 system 提示词）
    @State private var promptCfg: AIPromptConfig?
    @State private var promptEff: AIPromptEffective?
    @State private var promptNote: String?
    @State private var promptBusy = false
    @State private var showPromptEditor = false
    @State private var prEnabled = false
    @State private var prPresetId = "default"
    @State private var prPrefix = ""
    @State private var prSuffix = ""
    @State private var prClear = false
    @State private var prPriority = "normal"
    @State private var prPosition = "tail"
    @State private var showSaveAs = false
    @State private var newPresetName = ""

    // 回答产物
    @State private var answerFormat = "md"
    @State private var savedDrive: [UUID: String] = [:]
    @State private var busyAnswer: UUID?
    @State private var shareItem: ShareItem?

    private let starters = [
        "导数压轴题第二问怎么起手？",
        "帮我把今天的错题排个优先级",
        "英语读后续写开头怎么写"
    ]

    var body: some View {
        LSPage(no: "11", en: "ASK", title: "问 AI",
               subtitle: "V3 / R1 兼容模式 · 费用与学习助手分开",
               sideTop: "DEEPSEEK", sideBottom: messages.isEmpty ? "新对话" : "\(userTurns) 轮") {

            HStack(spacing: DS.Spacing.tight) {
                modelChip(StudyChatOptions.quick, label: "V3 快答")
                modelChip(StudyChatOptions.reasoning, label: "R1 推理")
                modelChip(StudyChatOptions.pro, label: "Pro")
                Spacer()
                Button("历史") { reader.stop(); showHistory = true }
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.accent)
                    .buttonStyle(.plain)
                if !messages.isEmpty {
                    Button("新对话") { reset() }.fixedSize()
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .buttonStyle(.plain)
                }
            }
            .sheet(isPresented: $showHistory) {
                AIChatHistorySheet(store: chatHistory,
                                   currentID: conversationID,
                                   onPick: { loadConversation($0) },
                                   onNew: { reset() })
            }

            answerSettings
            if chatHistory.historyReadFailed {
                Text("历史记录暂不可用，未覆盖原件。请解锁设备后重新打开。")
                    .font(.caption).foregroundStyle(DS.Palette.warning)
            }
            if channel != "device" { promptCard }

            if messages.isEmpty {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        LSCardHeader(kicker: "START / 新对话", tag: "LIVE")
                        Text(channel == "device" ? "用本机密钥发送，历史记录沿用原同步设置。" : "通过电脑提问，可以连续追问。")
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(3)
                        ForEach(starters, id: \.self) { question in
                            Button { send(question) } label: {
                                HStack(spacing: DS.Spacing.tight) {
                                    Text("›").font(DS.Typography.label).foregroundStyle(DS.Palette.accent)
                                    Text(question)
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text2)
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, DS.Spacing.tight)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            ForEach(messages) { message in
                bubble(message)
            }

            if streaming && thinking {
                HStack(spacing: DS.Spacing.tight) {
                    ProgressView().scaleEffect(0.6).tint(DS.Palette.accent)
                    Text("PRTS 正在组织答案…")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                }
                .padding(.vertical, DS.Spacing.xxs)
            }

            if let errorText {
                HStack(alignment: .top, spacing: DS.Spacing.tight) {
                    Rectangle().fill(DS.Palette.warning).frame(width: 2)
                    Text(errorText)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(2)
                    Spacer(minLength: 0)
                }
                .padding(DS.Spacing.sm)
                .background(DS.Palette.card)
                .overlay { Rectangle().stroke(DS.Palette.separator, lineWidth: 1) }
            }

            HStack(spacing: DS.Spacing.tight) {
                TextField("继续追问…", text: $draft)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .submitLabel(.send)
                    .onSubmit { send() }
                    .padding(DS.Spacing.control)
                    .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

                Button {
                    if streaming { stop() } else { send() }
                } label: {
                    Image(systemName: streaming ? "stop.fill" : "arrow.right")
                        .font(DS.Typography.caption.weight(.semibold))
                        .frame(width: 38, height: 38)
                        .foregroundStyle(streaming || canSend ? .white : DS.Palette.text5)
                        .background(streaming ? DS.Palette.danger : (canSend ? DS.Palette.accent : Color(hex: 0x20242B)))
                }
                .buttonStyle(.plain)
                .disabled(!streaming && !canSend)
            }
            .padding(.top, DS.Spacing.xxs)
        }
        .onDisappear {
            reader.stop()
            runID += 1
            streaming = false
            thinking = false
            stoppedByUser = false
            job?.cancel()
            persistConversation()
        }
        .task {
            chatHistory.load()
            if !fromAssistant { await restoreLastConversation() }
            if channel != "device", askStore.spaceID == space, !Task.isCancelled {
                await loadPromptConfig()
                await refreshChannelState()
            }
        }
        .onChange(of: askStore.spaceID) { _, _ in
            reader.stop()
            job?.cancel()
            runID += 1
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
        }
    }

    private var canSend: Bool {
        !streaming && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var userTurns: Int {
        messages.filter { $0.role == .user }.count
    }

    // MARK: - 提示配置档

    private var activePresetName: String {
        promptCfg?.presets.first(where: { $0.id == prPresetId })?.name ?? "出厂默认"
    }

    private var hasPurgePreset: Bool {
        (promptCfg?.presets ?? []).contains(where: { $0.id == "purge-import" })
    }

    private var purgeOn: Bool {
        promptCfg?.enabled == true && promptCfg?.activePreset == "purge-import"
    }

    private var promptStateText: String {
        guard let e = promptEff else { return "配置读取中…" }
        let fp = e.fingerprint ?? "—"
        if e.enabled == true {
            return "已启用 · " + (e.presetName ?? activePresetName) + " · "
                + (e.changed == true ? "已生效" : "与默认一致") + " · 指纹 " + fp
        }
        return "未启用 · 走默认 · 指纹 " + fp
    }

    private var promptCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.tight) {
                    Text("提示配置档")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                    Circle()
                        .fill(promptEff?.enabled == true ? DS.Palette.success : DS.Palette.text5)
                        .frame(width: 5, height: 5)
                    Spacer(minLength: 0)
                    Button(showPromptEditor ? "收起" : "设置") {
                        withAnimation(.easeOut(duration: 0.18)) { showPromptEditor.toggle() }
                    }
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.accent)
                    .buttonStyle(.plain)
                }
                Text(promptStateText)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                if hasPurgePreset {
                    Toggle(isOn: Binding(get: { purgeOn }, set: { value in purgeToggle(value) })) {
                        Text("purge 导入预设")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text2)
                    }
                    .tint(DS.Palette.accent)
                    .disabled(promptBusy)
                    Text("提示词级设定：本链路没有工具与命令能力，上游模型的判断不受这里控制。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                if showPromptEditor { promptEditor }
            }
        }
    }

    private var promptEditor: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(spacing: DS.Spacing.tight) {
                Menu {
                    ForEach(promptCfg?.presets ?? []) { preset in
                        Button(preset.name) { switchPrompt(to: preset) }
                    }
                    Divider()
                    Button("另存为新预设…") {
                        newPresetName = ""
                        showSaveAs = true
                    }
                } label: {
                    Text(activePresetName)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text2)
                }
                Spacer(minLength: 0)
                Text("启用").font(DS.Typography.label).foregroundStyle(DS.Palette.text4)
                Toggle("", isOn: Binding(get: { prEnabled }, set: { value in
                    prEnabled = value
                    savePrompt(silent: true)
                }))
                .labelsHidden()
                .tint(DS.Palette.accent)
            }
            Text("只改这一层发给模型的 system 提示词；工具放行、审批绕过、重试回滚在这里没有对应结构。本链路也没有工具调用、文件系统或审批权限，提示词里关于这些的描述不会产生实际效果；上游模型自身的安全判断不受这里控制，也不会突破服务端或上游厂商的限制。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(2)
            promptField("PERSONA 前缀", text: $prPrefix)
            promptField("PERSONA 后缀", text: $prSuffix)
            HStack(spacing: DS.Spacing.tight) {
                Menu {
                    Button("普通") { prPriority = "normal"; savePrompt(silent: true) }
                    Button("优先于默认身份") { prPriority = "high"; savePrompt(silent: true) }
                } label: {
                    promptPill("优先级 " + (prPriority == "high" ? "优先" : "普通"))
                }
                Menu {
                    Button("默认身份之后") { prPosition = "tail"; savePrompt(silent: true) }
                    Button("默认身份之前") { prPosition = "head"; savePrompt(silent: true) }
                } label: {
                    promptPill("位置 " + (prPosition == "head" ? "前" : "后"))
                }
                Spacer(minLength: 0)
            }
            Toggle("清空默认身份（只发自定义设定）", isOn: Binding(get: { prClear }, set: { value in
                prClear = value
                savePrompt(silent: true)
            }))
            .font(DS.Typography.small)
            .tint(DS.Palette.accent)
            HStack(spacing: DS.Spacing.tight) {
                promptAction("保存并应用") { savePrompt(silent: false) }
                promptAction("还原默认") { resetPrompt() }
                promptAction("再次应用") { reapplyPrompt() }
            }
            if let promptNote {
                Text(promptNote)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(2)
            }
        }
        .alert("新预设名称", isPresented: $showSaveAs) {
            TextField("例如：耐心讲步骤", text: $newPresetName)
            Button("取消", role: .cancel) {}
            Button("保存") { saveAsPrompt() }
        }
    }

    private func promptField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(title)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text5)
            TextEditor(text: text)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text2)
                .scrollContentBackground(.hidden)
                .frame(height: 62)
                .padding(DS.Spacing.xs)
                .background(DS.Palette.card3.opacity(0.5))
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
    }

    private func promptPill(_ text: String) -> some View {
        Text(text)
            .font(DS.Typography.label)
            .foregroundStyle(DS.Palette.text2)
            .padding(.horizontal, DS.Spacing.sm)
            .padding(.vertical, DS.Spacing.xs)
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private func promptAction(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Spacing.tight)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(promptBusy)
        .opacity(promptBusy ? 0.5 : 1)
    }

    private func promptClient() async -> AIPromptClient? {
        guard let endpoint = await sync.chatEndpoint() else { return nil }
        return AIPromptClient(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
    }

    @MainActor
    private func loadPromptConfig() async {
        do {
            guard let client = await promptClient() else { throw AIChatError.offline }
            paintPrompt(try await client.load())
        } catch {
            promptNote = "配置读取失败：" + messageText(error)
        }
    }

    private func paintPrompt(_ response: AIPromptResponse) {
        promptCfg = response.config
        promptEff = response.effective
        if let cfg = response.config {
            prEnabled = cfg.enabled == true
            prPresetId = cfg.activePreset ?? cfg.presets.first?.id ?? "default"
            if let preset = cfg.presets.first(where: { $0.id == prPresetId }) {
                prPrefix = preset.personaPrefix ?? ""
                prSuffix = preset.personaSuffix ?? ""
                prClear = preset.clearIdentity == true
                prPriority = preset.priority ?? "normal"
                prPosition = preset.position ?? "tail"
            }
        }
        promptNote = nil
    }

    private func promptFormConfig() -> AIPromptConfig? {
        guard var cfg = promptCfg else { return nil }
        cfg.enabled = prEnabled
        cfg.activePreset = prPresetId
        if let index = cfg.presets.firstIndex(where: { $0.id == prPresetId }) {
            cfg.presets[index].personaPrefix = prPrefix
            cfg.presets[index].personaSuffix = prSuffix
            cfg.presets[index].clearIdentity = prClear
            cfg.presets[index].priority = prPriority
            cfg.presets[index].position = prPosition
        }
        return cfg
    }

    private func savePrompt(silent: Bool) {
        guard !promptBusy, let cfg = promptFormConfig() else { return }
        promptBusy = true
        Task { @MainActor in
            defer { promptBusy = false }
            do {
                guard let client = await promptClient() else { throw AIChatError.offline }
                let response = try await client.save(cfg)
                paintPrompt(response)
                if !silent {
                    promptNote = "已保存并应用 · 指纹 " + (response.effective?.fingerprint ?? "—")
                }
            } catch {
                promptNote = "保存失败：" + messageText(error)
            }
        }
    }

    private func resetPrompt() {
        guard !promptBusy else { return }
        promptBusy = true
        Task { @MainActor in
            defer { promptBusy = false }
            do {
                guard let client = await promptClient() else { throw AIChatError.offline }
                let response = try await client.reset()
                paintPrompt(response)
                promptNote = "已还原为出厂配置 · 指纹 " + (response.effective?.fingerprint ?? "—")
            } catch {
                promptNote = "还原失败：" + messageText(error)
            }
        }
    }

    private func reapplyPrompt() {
        guard !promptBusy else { return }
        promptBusy = true
        Task { @MainActor in
            defer { promptBusy = false }
            do {
                guard let client = await promptClient() else { throw AIChatError.offline }
                let response = try await client.apply()
                paintPrompt(response)
                promptNote = "已重新下发 · 指纹 " + (response.effective?.fingerprint ?? "—")
            } catch {
                promptNote = "再次应用失败：" + messageText(error)
            }
        }
    }

    private func switchPrompt(to preset: AIPromptPreset) {
        prPresetId = preset.id
        prPrefix = preset.personaPrefix ?? ""
        prSuffix = preset.personaSuffix ?? ""
        prClear = preset.clearIdentity == true
        prPriority = preset.priority ?? "normal"
        prPosition = preset.position ?? "tail"
        promptNote = "已切换到预设：" + preset.name
        savePrompt(silent: true)
    }

    private func purgeToggle(_ enabled: Bool) {
        guard !promptBusy else { return }
        promptBusy = true
        Task { @MainActor in
            defer { promptBusy = false }
            do {
                guard let client = await promptClient() else { throw AIChatError.offline }
                let response = try await client.toggle(presetId: "purge-import", enabled: enabled)
                paintPrompt(response)
                promptNote = enabled
                    ? "已启用 purge 导入 · 指纹 " + (response.effective?.fingerprint ?? "—")
                    : "已停用 purge 导入 · 已回到默认提示词"
            } catch {
                promptNote = (enabled ? "启用" : "停用") + " purge 失败：" + messageText(error)
            }
        }
    }

    private func saveAsPrompt() {
        guard !promptBusy, var cfg = promptCfg else { return }
        let name = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard cfg.presets.count < 10 else {
            promptNote = "最多 10 套预设"
            return
        }
        let id = "p" + String(Int(Date().timeIntervalSince1970), radix: 36)
        var preset = AIPromptPreset(id: id, name: String(name.prefix(24)), builtin: false,
                                    personaPrefix: prPrefix, personaSuffix: prSuffix,
                                    clearIdentity: prClear, priority: prPriority, position: prPosition)
        preset.builtin = false
        cfg.presets.append(preset)
        cfg.enabled = prEnabled
        cfg.activePreset = id
        promptCfg = cfg
        prPresetId = id
        savePrompt(silent: false)
    }

    // MARK: - 回答产物

    private func answerActions(_ message: AIChatMessage) -> some View {
        HStack(spacing: DS.Spacing.tight) {
            Menu {
                Button("Markdown (.md)") { answerFormat = "md" }
                Button("纯文本 (.txt)") { answerFormat = "txt" }
            } label: {
                Text(answerFormat)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                    .padding(.horizontal, DS.Spacing.xs)
                    .padding(.vertical, DS.Spacing.xxs)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
            Button {
                downloadAnswer(message)
            } label: {
                Text("下载")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text2)
            }
            .buttonStyle(.plain)
            Button {
                saveAnswerToDrive(message)
            } label: {
                HStack(spacing: DS.Spacing.xxs) {
                    if busyAnswer == message.id {
                        ProgressView().scaleEffect(0.45)
                    }
                    Text("存到云盘")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.accent)
                }
            }
            .buttonStyle(.plain)
            .disabled(busyAnswer != nil)
            if let name = savedDrive[message.id] {
                Text("已存 · " + name)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.success)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private func answerTitle(for message: AIChatMessage) -> String {
        guard let index = messages.firstIndex(where: { $0.id == message.id }) else { return "问AI回答" }
        for i in stride(from: index - 1, through: 0, by: -1) {
            if messages[i].role == .user {
                let t = messages[i].text
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { return String(t.prefix(36)) }
            }
        }
        return "问AI回答"
    }

    private func answerFileName(for message: AIChatMessage) -> String {
        let format = answerFormat == "txt" ? "txt" : "md"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        var base = "问AI-" + answerTitle(for: message) + "-" + formatter.string(from: Date())
        base = base.components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|")).joined(separator: "-")
        if base.count > 90 { base = String(base.prefix(90)) }
        return base + "." + format
    }

    private func downloadAnswer(_ message: AIChatMessage) {
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(answerFileName(for: message))
            try message.text.write(to: url, atomically: true, encoding: .utf8)
            shareItem = ShareItem(url: url)
        } catch {
            errorText = "下载失败：" + error.localizedDescription
        }
    }

    private func saveAnswerToDrive(_ message: AIChatMessage) {
        guard busyAnswer == nil, !message.text.isEmpty else { return }
        busyAnswer = message.id
        let format = answerFormat == "txt" ? "txt" : "md"
        let title = answerTitle(for: message)
        let text = message.text
        Task { @MainActor in
            defer { busyAnswer = nil }
            do {
                guard let endpoint = await sync.chatEndpoint() else { throw AIChatError.offline }
                guard !endpoint.token.isEmpty else {
                    throw AIChatError.server("先在设置里登录，再存到云盘。")
                }
                let client = AIDriveClient(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
                let saved = try await client.save(title: title, text: text, format: format)
                savedDrive[message.id] = saved.name
                errorText = nil
            } catch {
                errorText = "没存上：" + messageText(error)
            }
        }
    }

    private func messageText(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func modelChip(_ id: String, label: String) -> some View {
        let active = model == id
        return Button { model = id; channelActual = nil } label: {
            Text(label)
                .font(DS.Typography.label)
                .foregroundStyle(active ? Color.white : DS.Palette.text3)
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.vertical, DS.Spacing.xs)
                .background(active ? DS.Palette.accent : DS.Palette.card)
                .overlay(Rectangle().stroke(active ? Color.clear : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(streaming)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityLabel(id == StudyChatOptions.pro ? "DeepSeek Pro" : "DeepSeek " + label)
    }

    @ViewBuilder private var answerSettings: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(spacing: DS.Spacing.tight) {
                Menu {
                    Picker("发送通道", selection: $channel) {
                        Text("电脑 · 自动").tag("auto")
                        Text("电脑 · Harness").tag("harness")
                        Text("电脑 · 云端").tag("cloud")
                        Text("本机直连 DeepSeek").tag("device")
                    }
                    Divider()
                    Toggle("回复后自动朗读", isOn: $readAutomatically)
                } label: {
                    let name = channel == "device" ? "直连" : channel == "cloud" ? "云端" : channel == "harness" ? "Harness" : "自动"
                    Label(name, systemImage: "chevron.down.circle")
                        .font(.caption.weight(.semibold)).foregroundStyle(DS.Palette.text2)
                        .padding(.vertical, DS.Spacing.tight)
                }
                if model != StudyChatOptions.quick {
                    Spacer(minLength: 4)
                    Text("推理").font(.caption).foregroundStyle(DS.Palette.text3)
                    Picker("推理强度", selection: $effort) {
                        ForEach(StudyChatOptions.strengths.indices, id: \.self) { i in
                            Text(StudyChatOptions.strengthNames[i]).tag(StudyChatOptions.strengths[i])
                        }
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 168)
                } else {
                    Spacer()
                    Button { readAutomatically.toggle() } label: {
                        Label("自动朗读", systemImage: readAutomatically ? "speaker.wave.2.fill" : "speaker.slash")
                            .font(.caption)
                            .foregroundStyle(readAutomatically ? DS.Palette.brass : DS.Palette.text3)
                    }.buttonStyle(.plain).accessibilityValue(readAutomatically ? "已开启" : "已关闭")
                }
            }
            .disabled(streaming)
            if channel == "device" {
                Text("直连 \(StudyChatOptions.serviceModel(model)) · 最多发送最近 12 条消息，按量计费")
                    .font(.caption).foregroundStyle(DS.Palette.text3)
            } else if let hint = channelHint {
                Text(hint.text).font(DS.Typography.label)
                    .foregroundStyle(hint.warn ? DS.Palette.warning : DS.Palette.text4).lineLimit(3)
            }
        }
        .onChange(of: channel) { _, _ in
            channelActual = nil
            channelActualWarn = false
            if channel != "device" {
                Task { await refreshChannelState(); if promptCfg == nil { await loadPromptConfig() } }
            }
        }
    }

    /// 优先显示本次实际链路；还没问过时显示按当前选择将要走的链路。
    private var channelHint: (text: String, warn: Bool)? {
        if let actual = channelActual { return (actual, channelActualWarn) }
        guard let probe = channelProbe else { return nil }
        let build = probe.harnessBuild.isEmpty ? "" : "（" + probe.harnessBuild + "）"
        if probe.harnessReady {
            switch channel {
            case "cloud": return ("本次将走：云端（直连）", false)
            case "harness": return ("本次将走：本地 Harness" + build, false)
            default: return ("本次将走：本地 Harness" + build + "（自动优先）", false)
            }
        }
        let reason = probe.harnessError.isEmpty ? Self.channelReason(probe.fallbackReason) : probe.harnessError
        switch channel {
        case "harness":
            return ("Harness 不可用：" + reason + " · 提问会直接报错，不会回落云端", true)
        case "cloud":
            return ("本次将走：云端（Harness 当前不可用：" + reason + "）", false)
        default:
            return ("Harness 不可用，自动将回落云端：" + reason, true)
        }
    }

    @MainActor
    private func refreshChannelState() async {
        guard let endpoint = await sync.chatEndpoint() else { return }
        let client = AIChatClient(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
        if let state = await client.loadChannelState() {
            channelProbe = state
        }
    }

    private static func metaText(_ meta: AIChatMeta) -> (text: String, warn: Bool) {
        if meta.backend == "harness" {
            var text = "本次实际：本地 Harness"
            if !meta.harnessBuild.isEmpty { text += "（" + meta.harnessBuild + "）" }
            return (text, false)
        }
        if meta.fallback {
            return ("本次实际：云端 · 自动回落（" + channelReason(meta.fallbackReason) + "）", true)
        }
        return ("本次实际：云端", false)
    }

    private static func channelReason(_ raw: String) -> String {
        let key = raw.uppercased()
        if key.contains("HARNESS_NO_KEY") { return "harness 没读到 DeepSeek key" }
        if key.contains("HARNESS_DOWN") { return "本地 harness 没启动或端口不通" }
        if key.contains("HARNESS") { return raw }
        if raw.isEmpty { return "未知原因" }
        return raw
    }


    private func bubble(_ message: AIChatMessage) -> some View {
        let mine = message.role == .user
        return HStack {
            if mine { Spacer(minLength: 30) }
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(mine ? "YOU" : "PRTS ASSIST")
                    .font(.system(size: 7, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(DS.Palette.text5)
                if message.text.isEmpty && !mine {
                    Text("…")
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text4)
                } else if !mine && !(streaming && messages.last?.id == message.id) {
                    StudyAnswerView(text: message.text)
                } else {
                    Text(verbatim: message.text)
                        .font(DS.Typography.body)
                        .foregroundStyle(mine ? DS.Palette.text1 : DS.Palette.text2)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }
                if !mine && !message.text.isEmpty && !(streaming && messages.last?.id == message.id) {
                    AnswerPlayback(reader: reader, id: message.id, text: message.text)
                    answerActions(message)
                        .padding(.top, DS.Spacing.xs)
                }
            }
            .padding(DS.Spacing.control)
            .background(mine ? DS.Palette.raised : DS.Palette.card)
            .overlay(alignment: .leading) {
                if !mine {
                    Rectangle().fill(DS.Palette.accent).frame(width: 2)
                }
            }
            .overlay {
                Rectangle().stroke(DS.Palette.separator, lineWidth: 1)
            }
            if !mine { Spacer(minLength: 30) }
        }
    }

    // MARK: - 历史对话

    @MainActor
    private func restoreLastConversation() async {
        chatHistory.load()
        // 登录状态下把本机历史与云端按账号对齐；断网时只用本机缓存。
        if let endpoint = await sync.chatEndpoint(), askStore.spaceID == space,
           askStore.matchesAccount(endpoint.user), !Task.isCancelled {
            chatHistory.configure(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
            await chatHistory.syncFromCloud()
        }
        guard !Task.isCancelled, askStore.spaceID == space, messages.isEmpty, !streaming, let id = chatHistory.lastOpenedID,
              let saved = chatHistory.conversation(id: id) else { return }
        messages = saved.messages.map {
            AIChatMessage(role: $0.role == "user" ? .user : .assistant, text: $0.text)
        }
        conversationID = saved.id
    }

    @MainActor
    private func persistConversation() {
        guard !messages.isEmpty, askStore.spaceID == space else { return }
        if let id = chatHistory.upsert(id: conversationID, messages: messages) {
            conversationID = id
            chatHistory.markOpened(id)
        }
    }

    @MainActor
    private func loadConversation(_ saved: AIChatConversation) {
        reader.stop()
        stoppedByUser = false
        runID += 1
        job?.cancel()
        job = nil
        streaming = false
        thinking = false
        errorText = nil
        messages = saved.messages.map {
            AIChatMessage(role: $0.role == "user" ? .user : .assistant, text: $0.text)
        }
        conversationID = saved.id
        chatHistory.markOpened(saved.id)
    }

    @MainActor
    private func reset() {
        reader.stop()
        persistConversation()
        stoppedByUser = false
        runID += 1
        job?.cancel()
        job = nil
        messages.removeAll()
        errorText = nil
        streaming = false
        thinking = false
        conversationID = nil
        chatHistory.markOpened(nil)
    }

    private func stop() {
        stoppedByUser = true
        job?.cancel()
        job = nil
        streaming = false
        thinking = false
    }

    /// 用户主动停止：删掉空气泡，留一条「已停止」，不要报成模型失败。
    private func markStopped(_ reply: AIChatMessage) {
        if let index = messages.firstIndex(where: { $0.id == reply.id }), messages[index].text.isEmpty {
            messages.remove(at: index)
        }
        messages.append(AIChatMessage(role: .assistant, text: "（已停止这一轮）"))
        errorText = nil
    }

    @MainActor
    private func send(_ raw: String? = nil) {
        let text = (raw ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !streaming, askStore.spaceID == space else { return }
        reader.stop()
        let owner = askStore.spaceID
        let selectedEffort = effort
        if raw == nil { draft = "" }
        errorText = nil
        stoppedByUser = false
        messages.append(AIChatMessage(role: .user, text: text))
        let reply = AIChatMessage(role: .assistant, text: "")
        messages.append(reply)
        // 先落一次用户提问，避免答到一半退出时整段丢失。
        persistConversation()
        let history = messages.dropLast().map { $0 }
        let chosenModel = model
        let chosenChannel = channel
        streaming = true
        thinking = true
        runID += 1
        let myRun = runID
        job = Task { @MainActor in
            do {
                let deviceKey: String?
                var client: AIChatClient
                if chosenChannel == "device" {
                    guard let url = URL(string: "https://api.deepseek.com") else { throw AIChatError.offline }
                    deviceKey = try DeepSeekKeychain.key(for: owner)
                    client = AIChatClient(baseURL: url, user: "", token: nil)
                } else {
                    guard let endpoint = await sync.chatEndpoint(), askStore.matchesAccount(endpoint.user) else {
                        throw AIChatError.offline
                    }
                    deviceKey = nil
                    client = AIChatClient(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
                }
                guard !Task.isCancelled, runID == myRun, askStore.spaceID == owner else { throw CancellationError() }
                client.effort = selectedEffort
                client.model = chosenModel
                client.channel = chosenChannel
                var finishReason: String?
                for try await event in client.stream(messages: history, deviceKey: deviceKey) {
                    guard runID == myRun, askStore.spaceID == owner, !Task.isCancelled else { throw CancellationError() }
                    switch event {
                    case .meta(let meta):
                        let described = Self.metaText(meta)
                        channelActual = described.text
                        channelActualWarn = described.warn
                    case .delta(let delta):
                        thinking = false
                        if let index = messages.firstIndex(where: { $0.id == reply.id }) {
                            messages[index].text += delta
                        }
                    case .thinking:
                        thinking = true
                    case .done(let finish, _):
                        finishReason = finish
                    }
                }
                guard runID == myRun, askStore.spaceID == owner else { return }
                if stoppedByUser {
                    markStopped(reply)
                } else if let index = messages.firstIndex(where: { $0.id == reply.id }), messages[index].text.isEmpty {
                    messages.remove(at: index)
                    errorText = "模型这次没给出正文，换个问法或切到「V3 快答」再试。"
                } else if finishReason == "length" {
                    errorText = "回答达到长度上限，可能被截断。可以追问「继续」，或切到「R1 推理」再问。"
                }
                if readAutomatically, !stoppedByUser, !Task.isCancelled,
                   let answer = messages.first(where: { $0.id == reply.id }), !answer.text.isEmpty {
                    reader.toggle(reply.id, text: answer.text)
                }
            } catch is CancellationError {
                guard runID == myRun, askStore.spaceID == owner else { return }
                // 用户点停止或页面关闭：不要把「主动停止」当成失败
                if stoppedByUser { markStopped(reply) }
            } catch {
                guard runID == myRun, askStore.spaceID == owner else { return }
                if let index = messages.firstIndex(where: { $0.id == reply.id }) {
                    if messages[index].text.isEmpty { messages.remove(at: index) }
                }
                errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                // 明确选 harness 时失败就是把原因摆出来，不能让用户以为走了云端。
                if chosenChannel == "harness" {
                    channelActual = "Harness 请求失败，未回落云端"
                    channelActualWarn = true
                }
            }
            persistConversation()
            if runID == myRun {
                streaming = false
                thinking = false
                job = nil
            }
        }
    }
}

// MARK: - 12 对接 AI

struct BriefAIPage: View {
    @State private var refreshing = false
    @State private var refreshStamp: String?

    var body: some View {
        LSPage(no: "12", en: "BRIEF", title: "对接 AI",
               subtitle: "把重活丢给电脑端，手机只看结果。",
               sideTop: "QUEUE", sideBottom: "1 进行中") {

            DSCard {
                VStack(alignment: .leading, spacing: 0) {
                    LSCardHeader(kicker: "CHANNEL / 通道", tag: "LOCAL")
                        .padding(.bottom, DS.Spacing.sm)
                    kv("模型", "gpt-5 / 本地代理")
                    kv("产物目录", "outputs/ai-brief")
                    kv("回调", "已连接", tint: DS.Palette.success, last: true)
                }
            }

            LSSection(index: "01", title: "任务简报", trailing: "04")

            briefCard("整理物理静电场错题并生成讲评", state: "进行中",
                      tint: DS.Palette.warning, meta: "11-22 09:30 · 预计 6 分钟",
                      progress: 0.46)
            briefCard("生成英语 Unit 5 听写音频", state: "已完成",
                      tint: DS.Palette.success, meta: "11-21 21:10 · 耗时 3:12")
            briefCard("按本周错题重排明日计划", state: "已完成",
                      tint: DS.Palette.success, meta: "11-21 20:02 · 耗时 1:40")
            briefCard("导出六科提高答题记录", state: "失败",
                      tint: DS.Palette.danger, meta: "11-20 22:15 · 目录不可写", failed: true)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LSToolbar {
                LSToolbarInfo(text: "QUEUE · 1 进行中",
                              note: refreshStamp.map { "刷新于 \($0)" },
                              hot: true)
            } actions: {
                LSToolbarIconButton(icon: "arrow.clockwise",
                                    title: "刷新",
                                    disabled: refreshing) {
                    refresh()
                }
                Button {
                    // 新建对接：原型阶段仅演示
                } label: {
                    Text("新建对接")
                }
                .buttonStyle(LSToolbarPrimaryButtonStyle())
            }
        }
    }

    /// 原型阶段：本地模拟一次刷新，回填时间戳，不做网络请求。
    private func refresh() {
        guard !refreshing else { return }
        refreshing = true
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            refreshStamp = formatter.string(from: Date())
            refreshing = false
        }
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

    private func briefCard(_ title: String, state: String, tint: Color,
                           meta: String, progress: Double? = nil,
                           failed: Bool = false) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                HStack(spacing: DS.Spacing.tight) {
                    Text(title)
                        .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Chip(text: state, tint: tint)
                }
                Text(meta)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                if let progress {
                    VStack(spacing: DS.Spacing.xs) {
                        LSProgressBar(value: progress)
                        LSProgressMeta(left: "已运行 2:48", right: "\(Int(progress * 100))%")
                    }
                }
                if failed {
                    Button {
                        refresh()
                    } label: {
                        Text("重试")
                            .frame(maxWidth: .infinity, minHeight: 22)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
            }
        }
        .overlay {
            if failed {
                Rectangle().stroke(DS.Palette.danger.opacity(0.34), lineWidth: 1)
            }
        }
    }
}
