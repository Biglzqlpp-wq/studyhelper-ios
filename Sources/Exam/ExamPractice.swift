import SwiftUI

// MARK: - 交卷结果模型
// 对应 POST /api/exam/submit 与 GET /api/exam/result。
// ok == nil 表示未判分：主观题待批改，或题库缺答案。

struct ExamSubmitResult: Decodable {
    struct Item: Decodable, Identifiable {
        let no: Int
        let id: String
        let type: String
        let stem: String
        let point: String
        let given: String
        let ok: Bool?
        let correct: String
        let score: Int
        let full: Int
        let analysis: String
        let pending: Bool
        let answerMissing: Bool

        enum CodingKeys: String, CodingKey {
            case no, id, type, stem, point, given, ok, correct, score, full, analysis, pending
            case answerMissing
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            no = (try? c.decodeIfPresent(Int.self, forKey: .no)) ?? 0
            id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
            type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? ""
            stem = (try? c.decodeIfPresent(String.self, forKey: .stem)) ?? ""
            point = (try? c.decodeIfPresent(String.self, forKey: .point)) ?? ""
            given = (try? c.decodeIfPresent(String.self, forKey: .given)) ?? ""
            ok = try? c.decodeIfPresent(Bool.self, forKey: .ok)
            correct = (try? c.decodeIfPresent(String.self, forKey: .correct)) ?? ""
            score = (try? c.decodeIfPresent(Int.self, forKey: .score)) ?? 0
            full = (try? c.decodeIfPresent(Int.self, forKey: .full)) ?? 0
            analysis = (try? c.decodeIfPresent(String.self, forKey: .analysis)) ?? ""
            pending = (try? c.decodeIfPresent(Bool.self, forKey: .pending)) ?? false
            answerMissing = (try? c.decodeIfPresent(Bool.self, forKey: .answerMissing)) ?? false
        }

        var typeLabel: String { ExamMistakeRecord.typeLabel(type) }
    }

    let ok: Bool
    let paperId: String
    let title: String
    let subject: String
    let submitted: String
    let score: Double
    let objectiveFull: Int
    let totalScore: Int
    let correct: Int
    let objectiveCount: Int
    let answerMissingCount: Int
    let pendingCount: Int
    let items: [Item]
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, paperId, title, subject, submitted, score, objectiveFull
        case totalScore, correct, objectiveCount, answerMissingCount, pendingCount
        case items, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        paperId = (try? c.decodeIfPresent(String.self, forKey: .paperId)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        submitted = (try? c.decodeIfPresent(String.self, forKey: .submitted)) ?? ""
        score = Self.number(c, .score)
        objectiveFull = Int(Self.number(c, .objectiveFull))
        totalScore = Int(Self.number(c, .totalScore))
        correct = Int(Self.number(c, .correct))
        objectiveCount = Int(Self.number(c, .objectiveCount))
        answerMissingCount = Int(Self.number(c, .answerMissingCount))
        pendingCount = Int(Self.number(c, .pendingCount))
        items = (try? c.decodeIfPresent([Item].self, forKey: .items)) ?? []
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }

    /// 服务端 `Measure-Object -Sum` 可能返回整数、浮点或 null，统一容错。
    private static func number(_ c: KeyedDecodingContainer<CodingKeys>,
                               _ key: CodingKeys) -> Double {
        if let value = (try? c.decodeIfPresent(Double.self, forKey: key)) ?? nil {
            return value
        }
        if let value = (try? c.decodeIfPresent(Int.self, forKey: key)) ?? nil {
            return Double(value)
        }
        return 0
    }

    var wrongCount: Int { items.filter { $0.ok == false }.count }
}

// MARK: - 本地草稿

/// 中途退出后的续做草稿：按「账号空间 + 试卷」分开存在 UserDefaults。
enum ExamDraftStore {
    struct Draft: Codable {
        var answers: [String: String]
        var index: Int
        var updatedAt: Date
    }

    private static func key(spaceID: String, paperID: String) -> String {
        "fx.exam.draft.\(spaceID).\(paperID)"
    }

    static func read(spaceID: String, paperID: String) -> Draft? {
        guard let data = UserDefaults.standard.data(forKey: key(spaceID: spaceID, paperID: paperID)) else {
            return nil
        }
        return try? JSONDecoder().decode(Draft.self, from: data)
    }

    static func write(_ draft: Draft, spaceID: String, paperID: String) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        UserDefaults.standard.set(data, forKey: key(spaceID: spaceID, paperID: paperID))
    }

    static func clear(spaceID: String, paperID: String) {
        UserDefaults.standard.removeObject(forKey: key(spaceID: spaceID, paperID: paperID))
    }
}

// MARK: - 作答状态

@MainActor
final class ExamPracticeStore: ObservableObject {
    let paper: ExamPaper
    let questions: [ExamPaperQuestion]
    let spaceID: String

    @Published private(set) var result: ExamSubmitResult?
    @Published private(set) var answers: [String: String] = [:]
    @Published private(set) var index = 0
    @Published private(set) var submitting = false
    @Published private(set) var loadingResult = false
    @Published private(set) var resumed = false
    @Published private(set) var savedWrongCount = 0
    @Published private(set) var errorText: String?

    private var client: APIClient?
    private var loadedOnce = false

    init(paper: ExamPaper, spaceID: String) {
        self.paper = paper
        self.questions = paper.allQuestions
        self.spaceID = spaceID
    }

    static func typeLabel(_ type: String) -> String {
        switch type {
        case "single": return "单选"
        case "multiple": return "多选"
        case "judge": return "判断"
        case "fill": return "填空"
        case "solve", "solution": return "解答"
        default: return type.isEmpty ? "试题" : type
        }
    }

    var current: ExamPaperQuestion? {
        guard questions.indices.contains(index) else { return nil }
        return questions[index]
    }

    var isSubmitted: Bool { result != nil }

    var answeredCount: Int {
        questions.filter { !(answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    var progressText: String { "已答 \(answeredCount)/\(questions.count)" }

    var isLast: Bool { index >= questions.count - 1 }

    /// 先读已交卷结果；没有结果再恢复本地草稿。
    func load(client: APIClient?, force: Bool = false) async {
        guard force || !loadedOnce else { return }
        loadedOnce = true
        self.client = client

        if let client {
            loadingResult = true
            defer { loadingResult = false }
            if let stored = try? await client.examResult(paperID: paper.id) {
                result = stored
                return
            }
        }
        if let draft = ExamDraftStore.read(spaceID: spaceID, paperID: paper.id) {
            answers = draft.answers
            index = min(max(0, draft.index), max(0, questions.count - 1))
            resumed = !draft.answers.isEmpty
        }
    }

    func updateAnswer(_ questionID: String, _ text: String) {
        answers[questionID] = text
        saveDraft()
    }

    func selectOption(_ option: String, for question: ExamPaperQuestion) {
        let current = answers[question.id] ?? ""
        switch question.type {
        case "multiple":
            var set = Set(current.uppercased().filter { $0.isLetter })
            if set.contains(Character(option.uppercased())) {
                set.remove(Character(option.uppercased()))
            } else {
                set.insert(Character(option.uppercased()))
            }
            updateAnswer(question.id, set.sorted().map(String.init).joined())
        default:
            updateAnswer(question.id, current == option ? "" : option)
        }
    }

    func isOptionSelected(_ option: String, for question: ExamPaperQuestion) -> Bool {
        guard let key = option.uppercased().first else { return false }
        return (answers[question.id] ?? "").uppercased().contains(key)
    }

    func go(to newIndex: Int) {
        guard !questions.isEmpty else { return }
        index = min(max(0, newIndex), questions.count - 1)
        saveDraft()
    }

    func next() { go(to: index + 1) }
    func previous() { go(to: index - 1) }

    func saveDraft() {
        guard result == nil else { return }
        ExamDraftStore.write(ExamDraftStore.Draft(answers: answers,
                                                   index: index,
                                                   updatedAt: Date()),
                             spaceID: spaceID,
                             paperID: paper.id)
    }

    func submit(localStore: LocalStore) async {
        guard let client else {
            errorText = "还没有连接服务端，无法交卷。请回到「我的 → 同步设置」确认地址后再试。"
            return
        }
        guard !submitting else { return }
        submitting = true
        errorText = nil
        defer { submitting = false }

        do {
            let res = try await client.examSubmit(paperID: paper.id, answers: answers)
            result = res
            ExamDraftStore.clear(spaceID: spaceID, paperID: paper.id)
            saveMistakes(from: res, to: localStore)
        } catch {
            errorText = "交卷失败：\(ExamWorkshopStore.describe(error))"
        }
    }

    func restart() {
        result = nil
        answers = [:]
        index = 0
        resumed = false
        savedWrongCount = 0
        errorText = nil
        ExamDraftStore.clear(spaceID: spaceID, paperID: paper.id)
    }

    private func saveMistakes(from result: ExamSubmitResult, to store: LocalStore) {
        savedWrongCount = ExamMistakeStore.recordExam(result, paper: paper, in: store)
    }

    func questionNumber(_ question: ExamPaperQuestion) -> Int {
        questions.firstIndex(where: { $0.id == question.id }).map { $0 + 1 } ?? question.no
    }
}

// MARK: - 作答页

struct ExamPracticeSheet: View {
    let paper: ExamPaper
    let spaceID: String

    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var localStore: LocalStore
    @StateObject private var session: ExamPracticeStore
    @State private var confirmSubmit = false
    @State private var confirmRestart = false

    init(paper: ExamPaper, spaceID: String) {
        self.paper = paper
        self.spaceID = spaceID
        _session = StateObject(wrappedValue: ExamPracticeStore(paper: paper, spaceID: spaceID))
    }

    var body: some View {
        LSPage(no: "EXAM", en: "PRACTICE",
               title: session.isSubmitted ? "结果 · \(paper.title)" : "作答 · \(paper.title)",
               subtitle: metaLine,
               sideTop: session.isSubmitted ? "已交卷" : session.progressText,
               sideBottom: session.isSubmitted ? scoreSideText : "\(paper.totalScore ?? 0) 分") {

            if session.loadingResult {
                DSCard {
                    HStack(spacing: 10) {
                        ProgressView().tint(DS.Palette.accent)
                        Text("正在检查是否已经交过这份卷…")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
            } else if let result = session.result {
                resultContent(result)
            } else if session.questions.isEmpty {
                EmptyStateView(icon: "tray", title: "这份卷没有题目",
                               message: "回到试卷详情检查一下试卷内容。")
            } else {
                answeringContent
            }
        }
        .task {
            let client = await sync.activeClient()
            await session.load(client: client)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !session.isSubmitted && !session.loadingResult && !session.questions.isEmpty {
                answerToolbar
            }
        }
        .confirmationDialog("确认交卷？", isPresented: $confirmSubmit, titleVisibility: .visible) {
            Button("交卷并自动判分") {
                Task { await session.submit(localStore: localStore) }
            }
            Button("再检查一下", role: .cancel) {}
        } message: {
            Text(unansweredHint)
        }
        .confirmationDialog("重新做这份卷？", isPresented: $confirmRestart, titleVisibility: .visible) {
            Button("清空答案，重新开始", role: .destructive) { session.restart() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前作答和已交卷结果会被新一次作答覆盖。")
        }
    }

    private var metaLine: String {
        var parts: [String] = []
        if !paper.subject.isEmpty { parts.append(paper.subject) }
        if let minutes = paper.minutes, minutes > 0 { parts.append("建议 \(minutes) 分钟") }
        parts.append("\(paper.questionCount) 题")
        return parts.joined(separator: " · ")
    }

    private var scoreSideText: String {
        guard let result = session.result else { return "—" }
        return "\(formatted(result.score)) 分"
    }

    private var unansweredHint: String {
        let left = session.questions.count - session.answeredCount
        if left > 0 {
            return "还有 \(left) 题没作答，未答的客观题会按错处理。主观题交卷后只展示参考答案。"
        }
        return "客观题会立即判分；主观题展示参考答案与解析，不自动给分。"
    }

    // MARK: - 作答

    private var answeringContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = session.errorText {
                ErrorBanner(message: error, onRetry: { Task { await reload() } })
            }
            if session.resumed {
                resumeBanner
            }
            progressCard
            if let question = session.current {
                questionCard(question)
            }
        }
    }

    private var resumeBanner: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 11))
                .foregroundStyle(DS.Palette.cold)
            Text("已恢复上次进度：第 \(session.index + 1) 题，已答 \(session.answeredCount) 题。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(11)
        .background(DS.Palette.cold.opacity(0.07))
        .overlay(Rectangle().stroke(DS.Palette.cold.opacity(0.30), lineWidth: 1))
    }

    private var progressCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 9) {
                LSCardHeader(kicker: "PROGRESS / 进度",
                             tag: "\(session.index + 1)/\(session.questions.count)")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8),
                          spacing: 6) {
                    ForEach(Array(session.questions.enumerated()), id: \.element.id) { offset, question in
                        numberButton(offset: offset, question: question)
                    }
                }
                Text("点题号可直接跳题；有答案的题号会高亮。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func numberButton(offset: Int, question: ExamPaperQuestion) -> some View {
        let answered = !(session.answers[question.id] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let current = offset == session.index
        return Button {
            session.go(to: offset)
        } label: {
            Text("\(offset + 1)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(current ? .white : (answered ? DS.Palette.accent : DS.Palette.text4))
                .frame(maxWidth: .infinity, minHeight: 26)
                .background(current ? DS.Palette.accent : (answered ? DS.Palette.accentSoft : .clear))
                .overlay {
                    Rectangle().stroke(current ? DS.Palette.accent : DS.Palette.hairline, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func questionCard(_ question: ExamPaperQuestion) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 6) {
                    Text("第 \(session.index + 1) 题")
                        .font(DS.Typography.label)
                        .tracking(1.2)
                        .foregroundStyle(DS.Palette.accent)
                    Chip(text: ExamPracticeStore.typeLabel(question.type))
                    Chip(text: "\(question.score) 分")
                    Spacer(minLength: 0)
                    Button {
                        confirmRestart = true
                    } label: {
                        Text("重做")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                    .buttonStyle(.plain)
                }

                Text(question.stem)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)

                answerEditor(question)
            }
        }
    }

    @ViewBuilder
    private func answerEditor(_ question: ExamPaperQuestion) -> some View {
        switch question.type {
        case "single", "multiple", "judge":
            optionList(question)
        case "fill":
            fillEditor(question)
        default:
            solveEditor(question)
        }
    }

    @ViewBuilder
    private func optionList(_ question: ExamPaperQuestion) -> some View {
        if question.type == "judge" {
            HStack(spacing: 8) {
                judgeButton("对", value: "对", question: question)
                judgeButton("错", value: "错", question: question)
            }
        } else if question.options.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("本题缺少可选项，可直接在下方填写答案。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.warning)
                fillEditor(question)
            }
        } else {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(question.options) { option in
                    optionRow(option, question: question)
                }
                if question.type == "multiple" {
                    Text("多选题：可选多个选项，再点一次取消。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        }
    }

    private func optionRow(_ option: ExamOption, question: ExamPaperQuestion) -> some View {
        let selected = session.isOptionSelected(option.k, for: question)
        return Button {
            session.selectOption(option.k, for: question)
        } label: {
            HStack(alignment: .top, spacing: 9) {
                Text(option.k.isEmpty ? "·" : option.k.uppercased())
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(selected ? .white : DS.Palette.text3)
                    .frame(width: 20, height: 20)
                    .background(selected ? DS.Palette.accent : .clear)
                    .overlay {
                        Rectangle().stroke(selected ? DS.Palette.accent : DS.Palette.hairline, lineWidth: 1)
                    }
                Text(option.v)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text2)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(2)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 8)
            .background(selected ? DS.Palette.accentSoft : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func judgeButton(_ title: String, value: String, question: ExamPaperQuestion) -> some View {
        let selected = (session.answers[question.id] ?? "") == value
        return Button {
            session.updateAnswer(question.id, selected ? "" : value)
        } label: {
            Text(title)
                .font(DS.Typography.small)
                .foregroundStyle(selected ? .white : DS.Palette.text2)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(selected ? DS.Palette.accent : .clear)
                .overlay {
                    Rectangle().stroke(selected ? DS.Palette.accent : DS.Palette.hairline, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func fillEditor(_ question: ExamPaperQuestion) -> some View {
        TextField("填写答案", text: answerBinding(question), axis: .vertical)
            .font(DS.Typography.small)
            .foregroundStyle(DS.Palette.text1)
            .lineLimit(2...5)
            .padding(9)
            .background(DS.Palette.accent.opacity(0.03))
            .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
    }

    private func solveEditor(_ question: ExamPaperQuestion) -> some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: answerBinding(question))
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text1)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 130)
                .padding(6)
            if (session.answers[question.id] ?? "").isEmpty {
                Text("写出解答过程或关键步骤…")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 14)
                    .allowsHitTesting(false)
            }
        }
        .background(DS.Palette.accent.opacity(0.03))
        .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
    }

    private func answerBinding(_ question: ExamPaperQuestion) -> Binding<String> {
        Binding(get: { session.answers[question.id] ?? "" },
                set: { session.updateAnswer(question.id, $0) })
    }

    private var answerToolbar: some View {
        LSToolbar {
            LSToolbarInfo(text: session.progressText,
                          note: "第 \(session.index + 1) / \(session.questions.count) 题",
                          hot: session.answeredCount > 0)
        } actions: {
            Button("上一题") { session.previous() }
                .disabled(session.index == 0)
            if session.isLast {
                Button {
                    confirmSubmit = true
                } label: {
                    Text(session.submitting ? "交卷中…" : "交卷")
                }
                .buttonStyle(LSToolbarPrimaryButtonStyle())
                .disabled(session.submitting)
            } else {
                Button {
                    session.next()
                } label: {
                    Text("下一题")
                }
                .buttonStyle(LSToolbarPrimaryButtonStyle())
            }
        }
    }

    // MARK: - 结果

    private func resultContent(_ result: ExamSubmitResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            scoreCard(result)

            ForEach(result.items) { item in
                reviewCard(item)
            }

            Button {
                confirmRestart = true
            } label: {
                Text("再做一次这份卷")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
        }
    }

    private func scoreCard(_ result: ExamSubmitResult) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: 10) {
                LSCardHeader(kicker: "RESULT / 交卷结果", tag: result.submitted.replacingOccurrences(of: "T", with: " "))
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(formatted(result.score))
                        .font(DS.Typography.pageTitle)
                        .foregroundStyle(DS.Palette.accent)
                    Text("/ \(result.objectiveFull) 客观满分")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer(minLength: 0)
                    Text("全卷 \(result.totalScore) 分")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                LSStatStrip(items: [
                    .init(value: "\(result.correct)/\(result.objectiveCount)", label: "客观题答对", hot: true),
                    .init(value: "\(result.pendingCount)", label: "主观题待批"),
                    .init(value: "\(result.answerMissingCount)", label: "题库缺答案")
                ])
                if session.savedWrongCount > 0 {
                    Text("已把 \(session.savedWrongCount) 道错题收进「错题本」。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.success)
                } else if result.wrongCount == 0 && result.objectiveCount > 0 {
                    Text("客观题全部答对，没有新增错题。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.success)
                }
                Text("主观题不自动给分，只展示参考答案与解析；题库缺答案的题不参与计分。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func reviewCard(_ item: ExamSubmitResult.Item) -> some View {
        DSCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: resultIcon(item))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(resultTint(item))
                    Text("第 \(item.no) 题")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Chip(text: item.typeLabel)
                    Spacer(minLength: 0)
                    Text(resultTag(item))
                        .font(DS.Typography.label)
                        .foregroundStyle(resultTint(item))
                }
                Text(item.stem)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text2)
                    .lineSpacing(3)
                HStack(alignment: .top, spacing: 8) {
                    Text("你的答案")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .frame(width: 56, alignment: .leading)
                    Text(item.given.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? "未作答"
                         : item.given)
                        .font(DS.Typography.small)
                        .foregroundStyle(item.given.isEmpty ? DS.Palette.text5 : DS.Palette.text2)
                }
                HStack(alignment: .top, spacing: 8) {
                    Text(item.pending ? "参考答案" : "正确答案")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .frame(width: 56, alignment: .leading)
                    Text(item.answerMissing ? "题库暂缺答案" : item.correct)
                        .font(DS.Typography.small)
                        .foregroundStyle(item.answerMissing ? DS.Palette.warning : DS.Palette.success)
                }
                if !item.analysis.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("解析")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                        Text(item.analysis)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(3)
                    }
                }
            }
        }
    }

    private func resultIcon(_ item: ExamSubmitResult.Item) -> String {
        if item.answerMissing { return "questionmark.circle" }
        if item.pending { return "clock" }
        return item.ok == true ? "checkmark.circle" : "xmark.circle"
    }

    private func resultTint(_ item: ExamSubmitResult.Item) -> Color {
        if item.answerMissing { return DS.Palette.warning }
        if item.pending { return DS.Palette.cold }
        return item.ok == true ? DS.Palette.success : DS.Palette.danger
    }

    private func resultTag(_ item: ExamSubmitResult.Item) -> String {
        if item.answerMissing { return "缺答案，未判分" }
        if item.pending { return "待批改 · 参考 \(item.full) 分" }
        return "\(item.ok == true ? "正确" : "错误") \(item.score)/\(item.full) 分"
    }

    private func formatted(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    private func reload() async {
        let client = await sync.activeClient()
        await session.load(client: client, force: true)
    }
}
