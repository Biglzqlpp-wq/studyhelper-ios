import SwiftUI
import ActivityKit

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

        init(no: Int, id: String, type: String, stem: String, point: String,
             given: String, ok: Bool?, correct: String, score: Int, full: Int,
             analysis: String, pending: Bool, answerMissing: Bool) {
            self.no = no
            self.id = id
            self.type = type
            self.stem = stem
            self.point = point
            self.given = given
            self.ok = ok
            self.correct = correct
            self.score = score
            self.full = full
            self.analysis = analysis
            self.pending = pending
            self.answerMissing = answerMissing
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

    init(ok: Bool, paperId: String, title: String, subject: String,
         submitted: String = TaskDate.stampFormatter.string(from: Date()),
         score: Double, objectiveFull: Int, totalScore: Int, correct: Int,
         objectiveCount: Int, answerMissingCount: Int, pendingCount: Int,
         items: [Item], error: String? = nil) {
        self.ok = ok
        self.paperId = paperId
        self.title = title
        self.subject = subject
        self.submitted = submitted
        self.score = score
        self.objectiveFull = objectiveFull
        self.totalScore = totalScore
        self.correct = correct
        self.objectiveCount = objectiveCount
        self.answerMissingCount = answerMissingCount
        self.pendingCount = pendingCount
        self.items = items
        self.error = error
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

/// 中途退出后的续做草稿：按「账号空间 + 试卷 + 模式」分开存在 UserDefaults。
enum ExamDraftStore {
    struct Draft: Codable {
        var answers: [String: String]
        var index: Int
        var updatedAt: Date
        var marked: [String] = []
        var startedAt: Date? = nil
        var endAt: Date? = nil
        var pausedRemaining: Int? = nil
        /// 策略诊断：逐题用时、改答案次数与跳过题。
        var questionSeconds: [String: Double] = [:]
        var editCounts: [String: Int] = [:]
        var skipped: [String] = []

        enum CodingKeys: String, CodingKey {
            case answers, index, updatedAt, marked, startedAt, endAt, pausedRemaining
            case questionSeconds, editCounts, skipped
        }

        init(answers: [String: String], index: Int, updatedAt: Date,
             marked: [String] = [], startedAt: Date? = nil,
             endAt: Date? = nil, pausedRemaining: Int? = nil,
             questionSeconds: [String: Double] = [:],
             editCounts: [String: Int] = [:],
             skipped: [String] = []) {
            self.answers = answers
            self.index = index
            self.updatedAt = updatedAt
            self.marked = marked
            self.startedAt = startedAt
            self.endAt = endAt
            self.pausedRemaining = pausedRemaining
            self.questionSeconds = questionSeconds
            self.editCounts = editCounts
            self.skipped = skipped
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            answers = (try? c.decodeIfPresent([String: String].self, forKey: .answers)) ?? [:]
            index = (try? c.decodeIfPresent(Int.self, forKey: .index)) ?? 0
            updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? .distantPast
            marked = (try? c.decodeIfPresent([String].self, forKey: .marked)) ?? []
            startedAt = try? c.decodeIfPresent(Date.self, forKey: .startedAt)
            endAt = try? c.decodeIfPresent(Date.self, forKey: .endAt)
            pausedRemaining = try? c.decodeIfPresent(Int.self, forKey: .pausedRemaining)
            questionSeconds = (try? c.decodeIfPresent([String: Double].self, forKey: .questionSeconds)) ?? [:]
            editCounts = (try? c.decodeIfPresent([String: Int].self, forKey: .editCounts)) ?? [:]
            skipped = (try? c.decodeIfPresent([String].self, forKey: .skipped)) ?? []
        }
    }

    private static func key(spaceID: String, paperID: String, mode: ExamRunMode) -> String {
        "fx.exam.draft.\(spaceID).\(paperID).\(mode.rawValue)"
    }

    private static func legacyKey(spaceID: String, paperID: String) -> String {
        "fx.exam.draft.\(spaceID).\(paperID)"
    }

    static func read(spaceID: String, paperID: String, mode: ExamRunMode) -> Draft? {
        let storageKey = key(spaceID: spaceID, paperID: paperID, mode: mode)
        var data = UserDefaults.standard.data(forKey: storageKey)
        // 旧版练习草稿没有模式后缀；首次读取时原地迁移，不丢已有答案。
        if data == nil, mode == .practice,
           let legacy = UserDefaults.standard.data(forKey: legacyKey(spaceID: spaceID, paperID: paperID)) {
            data = legacy
            UserDefaults.standard.set(legacy, forKey: storageKey)
            UserDefaults.standard.removeObject(forKey: legacyKey(spaceID: spaceID, paperID: paperID))
        }
        guard let data else { return nil }
        return try? JSONDecoder().decode(Draft.self, from: data)
    }

    static func write(_ draft: Draft, spaceID: String, paperID: String, mode: ExamRunMode) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        UserDefaults.standard.set(data, forKey: key(spaceID: spaceID, paperID: paperID, mode: mode))
    }

    static func clear(spaceID: String, paperID: String, mode: ExamRunMode) {
        UserDefaults.standard.removeObject(forKey: key(spaceID: spaceID, paperID: paperID, mode: mode))
        if mode == .practice {
            UserDefaults.standard.removeObject(forKey: legacyKey(spaceID: spaceID, paperID: paperID))
        }
    }
}

// MARK: - 作答状态

enum ExamRunMode: String {
    case practice
    case mock
}

@MainActor
final class ExamPracticeStore: ObservableObject {
    let paper: ExamPaper
    let questions: [ExamPaperQuestion]
    let spaceID: String
    let mode: ExamRunMode

    @Published private(set) var result: ExamSubmitResult?
    @Published private(set) var answers: [String: String] = [:]
    @Published private(set) var index = 0
    @Published private(set) var submitting = false
    @Published private(set) var loadingResult = false
    @Published private(set) var resumed = false
    @Published private(set) var savedWrongCount = 0
    @Published private(set) var savedScoreID: String?
    @Published private(set) var scoreArchiveMessage: String?
    @Published private(set) var errorText: String?
    @Published private(set) var marked: Set<String> = []
    @Published private(set) var started = false
    @Published private(set) var paused = false
    @Published private(set) var remainingSeconds: Int
    @Published private(set) var deadlineExpired = false
    @Published private(set) var activityMessage: String?
    // 策略诊断：逐题用时、改答案次数、跳过题与交卷后的诊断结果。
    @Published private(set) var questionSeconds: [String: Double] = [:]
    @Published private(set) var editCounts: [String: Int] = [:]
    @Published private(set) var skipped: Set<String> = []
    @Published private(set) var diagnosis: ExamStrategyDiagnosis?

    private var client: APIClient?
    private var questionEnteredAt: Date?
    private var timingQuestionID: String?
    private var visitStartAnswers: [String: String] = [:]
    /// 离线包带来的本地答案副本；非空时即使没有网络也能判分。
    private let offlineAnswers: [String: OfflineAnswerKey]?
    private let offlinePackID: String
    var isOfflineCapable: Bool { offlineAnswers != nil }
    private var loadedOnce = false
    private var ticker: Timer?
    private var activity: Activity<ExamActivityAttributes>?
    private var mockStartedAt: Date?
    private var mockEndAt: Date?
    private var pausedRemainingSeconds: Int?

    init(paper: ExamPaper, spaceID: String, mode: ExamRunMode = .practice,
         offlineAnswers: [String: OfflineAnswerKey]? = nil,
         offlinePackID: String = "") {
        self.paper = paper
        self.questions = paper.allQuestions
        self.spaceID = spaceID
        self.mode = mode
        self.offlineAnswers = offlineAnswers
        self.offlinePackID = offlinePackID
        remainingSeconds = Self.mockDuration(paper)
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
    var isMock: Bool { mode == .mock }
    var canPause: Bool { isMock && started && !paused && result == nil && !submitting }
    var canResume: Bool { isMock && started && paused && result == nil && !submitting }

    var countdownText: String { Self.clockText(remainingSeconds) }

    private static func mockDuration(_ paper: ExamPaper) -> Int {
        max(1, min(480, paper.minutes ?? 60))
    }

    static func clockText(_ seconds: Int) -> String {
        let value = max(0, seconds)
        let h = value / 3600
        let m = (value % 3600) / 60
        let s = value % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    /// 先读已交卷结果；没有结果再恢复本地草稿。
    func load(client: APIClient?, localStore: LocalStore, force: Bool = false) async {
        guard force || !loadedOnce else { return }
        loadedOnce = true
        self.client = client

        if offlineAnswers == nil, let client {
            loadingResult = true
            defer { loadingResult = false }
            if let stored = try? await client.examResult(paperID: paper.id) {
                result = stored
                if isMock {
                    await archiveResult(stored, client: client, store: localStore)
                }
                return
            }
        }
        if let draft = ExamDraftStore.read(spaceID: spaceID, paperID: paper.id, mode: mode) {
            answers = draft.answers
            index = min(max(0, draft.index), max(0, questions.count - 1))
            marked = Set(draft.marked)
            questionSeconds = draft.questionSeconds
            editCounts = draft.editCounts
            skipped = Set(draft.skipped)
            resumed = !draft.answers.isEmpty
            if isMock, let startedAt = draft.startedAt {
                started = true
                mockStartedAt = startedAt
                mockEndAt = draft.endAt
                pausedRemainingSeconds = draft.pausedRemaining
                paused = draft.pausedRemaining != nil
                if let endAt = draft.endAt, !paused {
                    remainingSeconds = max(0, Int(ceil(endAt.timeIntervalSinceNow)))
                    deadlineExpired = remainingSeconds == 0
                } else {
                    remainingSeconds = max(0, draft.pausedRemaining ?? Self.mockDuration(paper) * 60)
                }
                resumeTicker()
                startExamActivity()
            }
        }
        if result == nil && (mode == .practice || started) {
            beginQuestionTiming()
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

    func toggleMarked(_ questionID: String) {
        guard result == nil else { return }
        if marked.contains(questionID) { marked.remove(questionID) } else { marked.insert(questionID) }
        saveDraft()
    }

    func isMarked(_ questionID: String) -> Bool { marked.contains(questionID) }

    func isOptionSelected(_ option: String, for question: ExamPaperQuestion) -> Bool {
        guard let key = option.uppercased().first else { return false }
        return (answers[question.id] ?? "").uppercased().contains(key)
    }

    func go(to newIndex: Int) {
        guard !questions.isEmpty else { return }
        flushQuestionTiming()
        index = min(max(0, newIndex), questions.count - 1)
        saveDraft()
        beginQuestionTiming()
    }

    func next() { go(to: index + 1) }
    func previous() { go(to: index - 1) }

    /// 跳过当前题并记一次跳过，用于策略诊断。
    func skipCurrent() {
        guard let current, result == nil else { return }
        skipped.insert(current.id)
        flushQuestionTiming()
        if !isLast {
            index = min(questions.count - 1, index + 1)
        }
        saveDraft()
        beginQuestionTiming()
    }

    // MARK: - 逐题计时

    /// 开始给当前题计时；切题前会先结算上一题。
    func beginQuestionTiming() {
        guard result == nil, let current else { return }
        if timingQuestionID == current.id, questionEnteredAt != nil { return }
        flushQuestionTiming()
        timingQuestionID = current.id
        visitStartAnswers[current.id] = answers[current.id] ?? ""
        questionEnteredAt = Date()
    }

    /// 结算当前题已停留的时间；离开一题时若答案变了，记一次「改答案」。
    func flushQuestionTiming() {
        guard let id = timingQuestionID, let start = questionEnteredAt else { return }
        let delta = Date().timeIntervalSince(start)
        if delta > 0.5 {
            questionSeconds[id, default: 0] += delta
        }
        if let visitStart = visitStartAnswers[id],
           (answers[id] ?? "") != visitStart {
            editCounts[id, default: 0] += 1
        }
        visitStartAnswers.removeValue(forKey: id)
        questionEnteredAt = nil
        timingQuestionID = nil
    }

    func pauseQuestionTiming() { flushQuestionTiming() }
    func resumeQuestionTiming() { beginQuestionTiming() }

    func saveDraft() {
        guard result == nil else { return }
        ExamDraftStore.write(ExamDraftStore.Draft(
            answers: answers,
            index: index,
            updatedAt: Date(),
            marked: marked.sorted(),
            startedAt: isMock ? mockStartedAt : nil,
            endAt: isMock ? mockEndAt : nil,
            pausedRemaining: isMock ? pausedRemainingSeconds : nil,
            questionSeconds: questionSeconds,
            editCounts: editCounts,
            skipped: skipped.sorted()
        ), spaceID: spaceID, paperID: paper.id, mode: mode)
    }

    // MARK: - 模拟考计时

    func beginMock(store: LocalStore? = nil) {
        guard isMock, !started, result == nil else { return }
        guard client != nil || offlineAnswers != nil else {
            errorText = "开始考试前需要连接服务端，或先从「考前离线包」下载这份试卷。"
            return
        }
        // 开考前留一份本地快照，误操作或设备异常后可以回到这次考试前。
        if let store {
            LocalBackupManager.shared.capture(store: store,
                                              note: "考前快照 · \(paper.title)",
                                              kind: .beforeExam)
        }
        let now = Date()
        started = true
        paused = false
        deadlineExpired = false
        mockStartedAt = now
        mockEndAt = now.addingTimeInterval(TimeInterval(Self.mockDuration(paper) * 60))
        pausedRemainingSeconds = nil
        remainingSeconds = Self.mockDuration(paper) * 60
        errorText = nil
        saveDraft()
        beginQuestionTiming()
        startExamActivity()
        resumeTicker()
    }

    func pauseMock() {
        guard canPause, let endAt = mockEndAt else { return }
        pausedRemainingSeconds = max(0, Int(ceil(endAt.timeIntervalSinceNow)))
        remainingSeconds = pausedRemainingSeconds ?? 0
        mockEndAt = nil
        paused = true
        stopTicker()
        pauseQuestionTiming()
        saveDraft()
        updateExamActivity()
    }

    func resumeMock() {
        guard canResume, let remaining = pausedRemainingSeconds else { return }
        mockEndAt = Date().addingTimeInterval(TimeInterval(max(1, remaining)))
        pausedRemainingSeconds = nil
        paused = false
        deadlineExpired = false
        remainingSeconds = max(1, remaining)
        saveDraft()
        updateExamActivity()
        beginQuestionTiming()
        resumeTicker()
    }

    func resumeTicker() {
        guard isMock, started, !paused, result == nil else { return }
        stopTicker()
        tick()
        guard !deadlineExpired else { return }
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func tick() {
        guard isMock, started, !paused, result == nil, !deadlineExpired else { return }
        guard let endAt = mockEndAt else { return }
        remainingSeconds = max(0, Int(ceil(endAt.timeIntervalSinceNow)))
        if remainingSeconds == 0 {
            deadlineExpired = true
            stopTicker()
            updateExamActivity()
        }
    }

    private func startExamActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            activityMessage = "系统未允许实时活动，已使用应用内倒计时。"
            return
        }
        for stale in Activity<ExamActivityAttributes>.activities where stale.activityState == .active {
            Task { await stale.end(nil, dismissalPolicy: .immediate) }
        }
        let attributes = ExamActivityAttributes(title: paper.title,
                                               subject: paper.subject,
                                               totalMinutes: Self.mockDuration(paper))
        do {
            activity = try Activity.request(attributes: attributes,
                                            content: ActivityContent(state: examActivityState(),
                                                                     staleDate: mockEndAt),
                                            pushType: nil)
            activityMessage = nil
        } catch {
            activityMessage = "灵动岛启动失败：\(error.localizedDescription)"
        }
    }

    private func updateExamActivity() {
        guard let activity else { return }
        let content = ActivityContent(state: examActivityState(), staleDate: mockEndAt)
        Task { await activity.update(content) }
    }

    private func endExamActivity() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    private func examActivityState() -> ExamActivityAttributes.ContentState {
        let note: String
        if deadlineExpired {
            note = "已到点，等待交卷"
        } else if paused {
            note = "已暂停，回到 App 继续"
        } else {
            note = "切后台倒计时继续，到点后回 App 交卷"
        }
        return ExamActivityAttributes.ContentState(endAt: mockEndAt,
                                                   paused: paused,
                                                   pausedRemaining: pausedRemainingSeconds,
                                                   note: note)
    }

    func submit(localStore: LocalStore, automatic: Bool = false) async {
        guard !submitting else { return }
        guard client != nil || offlineAnswers != nil else {
            errorText = "还没有连接服务端，无法交卷。请回到「我的 → 同步设置」确认地址后再试。"
            return
        }
        submitting = true
        errorText = nil
        defer { submitting = false }

        if let client {
            do {
                let res = try await client.examSubmit(paperID: paper.id, answers: answers)
                finish(res, localStore: localStore, client: client)
                return
            } catch {
                guard offlineAnswers != nil else {
                    errorText = (automatic ? "到点自动交卷失败：" : "交卷失败：")
                        + ExamWorkshopStore.describe(error)
                    return
                }
                // 有离线答案时，网络失败退到本机判分，并把作答排进补报队列。
            }
        }

        guard let local = gradeOffline() else {
            errorText = "这份卷缺少本地答案，暂不能离线判分。请联网后重新交卷。"
            return
        }
        finish(local, localStore: localStore, client: nil)
        if paper.id.hasPrefix("unit-") == false {
            OfflineSubmissionStore.enqueue(spaceID: spaceID,
                                           paper: paper,
                                           answers: answers,
                                           packID: offlinePackID)
            errorText = "已在本机判分；联网后会自动补报给服务端。"
        } else {
            errorText = "单元离线包已在本机判分；这类自组卷只保存在本机。"
        }
    }

    private func finish(_ res: ExamSubmitResult, localStore: LocalStore, client: APIClient?) {
        flushQuestionTiming()
        result = res
        stopTicker()
        endExamActivity()
        ExamDraftStore.clear(spaceID: spaceID, paperID: paper.id, mode: mode)
        saveMistakes(from: res, to: localStore)
        let diagnosis = buildDiagnosis(result: res)
        self.diagnosis = diagnosis
        ExamStrategyArchive.save(diagnosis, store: localStore)
        if isMock, let client {
            Task { await archiveResult(res, client: client, store: localStore) }
        }
    }

    /// 规则判分：单选 / 多选 / 判断 / 填空按题库答案严格比对；解答题只展示参考答案。
    private func gradeOffline() -> ExamSubmitResult? {
        guard let offlineAnswers else { return nil }
        let stamp = TaskDate.stampFormatter.string(from: Date())
        var items: [ExamSubmitResult.Item] = []
        var score = 0
        var full = 0
        var correctCount = 0
        var objectiveCount = 0
        var missingCount = 0
        var pendingCount = 0

        for question in questions {
            let given = answers[question.id] ?? ""
            let trimmed = given.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = offlineAnswers[question.id]
            let isObjective = ["single", "multiple", "judge", "fill"].contains(question.type)
            let answerText = key?.answer.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            var ok: Bool?
            var itemScore = 0
            var answerMissing = false
            var pending = false

            if answerText.isEmpty {
                answerMissing = true
                missingCount += 1
                if !trimmed.isEmpty { pending = true }
            } else if isObjective {
                ok = Self.normalized(trimmed, type: question.type)
                    == Self.normalized(answerText, type: question.type)
                itemScore = ok == true ? question.score : 0
                objectiveCount += 1
                full += question.score
                if ok == true { correctCount += 1 }
                score += itemScore
            } else {
                pending = true
            }
            if pending { pendingCount += 1 }

            items.append(ExamSubmitResult.Item(no: question.no,
                                               id: question.id,
                                               type: question.type,
                                               stem: question.stem,
                                               point: key?.point ?? "",
                                               given: given,
                                               ok: ok,
                                               correct: answerText,
                                               score: itemScore,
                                               full: question.score,
                                               analysis: key?.analysis ?? "",
                                               pending: pending,
                                               answerMissing: answerMissing))
        }

        let total = paper.totalScore ?? questions.reduce(0) { $0 + $1.score }
        return ExamSubmitResult(ok: true,
                                paperId: paper.id,
                                title: paper.title,
                                subject: paper.subject,
                                submitted: stamp,
                                score: Double(score),
                                objectiveFull: full,
                                totalScore: total,
                                correct: correctCount,
                                objectiveCount: objectiveCount,
                                answerMissingCount: missingCount,
                                pendingCount: pendingCount,
                                items: items)
    }

    private static func normalized(_ text: String, type: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if type == "multiple" || type == "single" || type == "judge" {
            return trimmed.uppercased().filter { $0.isLetter }.sorted().map(String.init).joined()
        }
        return trimmed
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "。", with: ".")
            .lowercased()
    }

    private func archiveResult(_ result: ExamSubmitResult, client: APIClient,
                               store: LocalStore) async {
        if let entry = await ExamScoreArchive.record(result: result, paper: paper,
                                                    client: client, store: store) {
            savedScoreID = entry.id
            scoreArchiveMessage = entry.syncState == .synced
                ? "成绩已写入 scores.json，并加入成绩趋势。"
                : "成绩已保存在本机，联网后会补传到 scores.json。"
        } else {
            scoreArchiveMessage = "本次含主观题或题库缺答案，未把不完整分数写入成绩趋势。"
        }
    }

    func restart() {
        stopTicker()
        endExamActivity()
        flushQuestionTiming()
        result = nil
        answers = [:]
        index = 0
        resumed = false
        savedWrongCount = 0
        savedScoreID = nil
        scoreArchiveMessage = nil
        errorText = nil
        marked = []
        started = false
        paused = false
        deadlineExpired = false
        remainingSeconds = Self.mockDuration(paper) * 60
        mockStartedAt = nil
        mockEndAt = nil
        pausedRemainingSeconds = nil
        questionSeconds = [:]
        editCounts = [:]
        skipped = []
        diagnosis = nil
        questionEnteredAt = nil
        timingQuestionID = nil
        visitStartAnswers = [:]
        ExamDraftStore.clear(spaceID: spaceID, paperID: paper.id, mode: mode)
    }

    private func saveMistakes(from result: ExamSubmitResult, to store: LocalStore) {
        savedWrongCount = ExamMistakeStore.recordExam(result, paper: paper, in: store)
    }

    /// 把逐题用时、改答案、跳过与正确率按题型汇总，生成可执行的考试建议。
    private func buildDiagnosis(result: ExamSubmitResult) -> ExamStrategyDiagnosis {
        let itemByID = Dictionary(result.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let grouped = Dictionary(grouping: questions, by: { Self.typeLabel($0.type) })
        var stats: [ExamTypeStat] = []

        for (type, rows) in grouped {
            let total = rows.reduce(0.0) { $0 + (questionSeconds[$1.id] ?? 0) }
            let skipCount = rows.filter { skipped.contains($0.id) }.count
            let editTotal = rows.reduce(0) { $0 + (editCounts[$1.id] ?? 0) }
            let graded = rows.compactMap { itemByID[$0.id] }.filter { $0.ok != nil }
            let correct = graded.filter { $0.ok == true }.count
            stats.append(ExamTypeStat(type: type,
                                      count: rows.count,
                                      totalSeconds: total,
                                      skipped: skipCount,
                                      edits: editTotal,
                                      correct: correct,
                                      graded: graded.count))
        }
        stats.sort { $0.averageSeconds > $1.averageSeconds }

        let totalSeconds = questionSeconds.values.reduce(0, +)
        let answeredCount = questions.filter {
            !(answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count
        let editTotal = editCounts.values.reduce(0, +)
        let checkedCorrect = questions.filter { question in
            guard marked.contains(question.id),
                  let item = itemByID[question.id],
                  let ok = item.ok else { return false }
            return ok
        }.count

        var advice: [String] = []
        if let slow = stats.first, slow.averageSeconds > 0, totalSeconds > 0 {
            let share = Int((slow.totalSeconds / totalSeconds * 100).rounded())
            let target = max(20, Int((slow.averageSeconds * 0.7).rounded()))
            advice.append("最耗时的是「\(slow.type)」：平均 \(Int(slow.averageSeconds.rounded())) 秒/题，占全卷用时 \(share)%。下次给这类题设 \(target) 秒上限，超过就先标记跳过。")
        }
        if !skipped.isEmpty {
            let slow = stats.first.map { Int($0.averageSeconds.rounded()) } ?? 60
            advice.append("本次跳过 \(skipped.count) 题。先通读全卷，把预计超过 \(max(30, slow)) 秒的题先标记；做完一轮再回头，避免卡在一道题上。")
        }
        if editTotal > 0 {
            let perQuestion = Double(editTotal) / Double(max(1, answeredCount))
            advice.append("改答案 \(editTotal) 次（已答题平均每题 \(String(format: "%.1f", perQuestion)) 次）。首遍读题把条件、问法和单位圈出来，再落笔，能减少来回改。")
        }
        if !marked.isEmpty {
            advice.append("检查标记 \(marked.count) 道，其中 \(checkedCorrect) 道最终正确。检查时间优先留给计算题与主观题，纯记忆型选择题只在有明确把握时改。")
        }
        if result.wrongCount > 0, let weakest = stats.filter({ $0.graded > 0 }).min(by: { ($0.accuracy ?? 1) < ($1.accuracy ?? 1) }),
           let accuracy = weakest.accuracy, accuracy < 0.7 {
            advice.append("正确率最低的是「\(weakest.type)」（\(Int(accuracy * 100))%）。这轮先用 10 分钟回看错题，把错因归到概念 / 计算 / 审题三类里。")
        }
        if advice.isEmpty {
            advice.append("本次节奏平稳：没有跳过、改答案也很少。保持这个顺序，下一次把检查时间固定留出最后 10%。")
        }

        return ExamStrategyDiagnosis(
            id: "\(paper.id)-\(Int(Date().timeIntervalSince1970))",
            paperID: paper.id,
            title: paper.title,
            subject: paper.subject,
            at: TaskDate.stampFormatter.string(from: Date()),
            totalSeconds: totalSeconds,
            questionCount: questions.count,
            answeredCount: answeredCount,
            skippedCount: skipped.count,
            checkedCount: marked.count,
            editCount: editTotal,
            stats: stats,
            advice: advice
        )
    }

    func questionNumber(_ question: ExamPaperQuestion) -> Int {
        questions.firstIndex(where: { $0.id == question.id }).map { $0 + 1 } ?? question.no
    }
}

// MARK: - 作答页

struct ExamPracticeSheet: View {
    let paper: ExamPaper
    let spaceID: String
    let mode: ExamRunMode
    let offlineAnswers: [String: OfflineAnswerKey]?
    let offlinePackID: String

    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var localStore: LocalStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var session: ExamPracticeStore
    @State private var confirmSubmit = false
    @State private var confirmRestart = false
    /// Phase 2: 渐进提示等级记录（仅练习模式可用，考试模式严格禁用；使用提示后不计入独立掌握）
    @State private var hintLevels: [String: Int] = [:]
    @State private var evidenceRecorded = false

    init(paper: ExamPaper, spaceID: String, mode: ExamRunMode = .practice,
         offlineAnswers: [String: OfflineAnswerKey]? = nil,
         offlinePackID: String = "") {
        self.paper = paper
        self.spaceID = spaceID
        self.mode = mode
        self.offlineAnswers = offlineAnswers
        self.offlinePackID = offlinePackID
        _session = StateObject(wrappedValue: ExamPracticeStore(paper: paper, spaceID: spaceID, mode: mode,
                                                               offlineAnswers: offlineAnswers,
                                                               offlinePackID: offlinePackID))
    }

    var body: some View {
        LSPage(no: "EXAM", en: mode == .mock ? "MOCK EXAM" : "PRACTICE",
               title: session.isSubmitted ? "结果 · \(paper.title)" : (mode == .mock ? "模考 · \(paper.title)" : "作答 · \(paper.title)"),
               subtitle: metaLine,
               sideTop: session.isSubmitted ? "已交卷" : (mode == .mock && session.started ? session.countdownText : session.progressText),
               sideBottom: session.isSubmitted ? scoreSideText : "\(paper.totalScore ?? 0) 分") {

            if session.loadingResult {
                DSCard {
                    HStack(spacing: DS.Spacing.control) {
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
            } else if mode == .mock && !session.started {
                mockBriefing
            } else {
                answeringContent
            }
        }
        .task {
            let client = await sync.activeClient()
            await session.load(client: client, localStore: localStore)
        }
        .onAppear { session.resumeTicker() }
        .onDisappear {
            session.stopTicker()
            session.pauseQuestionTiming()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                session.resumeTicker()
                session.resumeQuestionTiming()
            case .background:
                session.pauseQuestionTiming()
            default:
                break
            }
        }
        .onChange(of: session.deadlineExpired) { _, expired in
            guard expired, !session.isSubmitted, !session.submitting else { return }
            Task { await session.submit(localStore: localStore, automatic: true) }
        }
        .onChange(of: session.isSubmitted) { _, submitted in
            guard submitted, !evidenceRecorded, let res = session.result else { return }
            evidenceRecorded = true
            let sub = paper.subject.isEmpty ? "综合" : paper.subject
            for it in res.items {
                guard let ok = it.ok else { continue }
                let usedHint = (hintLevels[it.id] ?? 0) > 0
                TodayOSStore.shared.recordLearningEvent(
                    type: usedHint ? "assisted_practice" : "practice_independent",
                    subject: sub,
                    result: ok ? (usedHint ? "assisted" : "correct") : "wrong",
                    assisted: usedHint,
                    source: mode == .mock ? "ios_mock_exam" : "ios_exam_practice"
                )
            }
        }
        .interactiveDismissDisabled(mode == .mock && session.started && !session.isSubmitted)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !session.isSubmitted && !session.loadingResult && !session.questions.isEmpty
                && !(mode == .mock && !session.started) {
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

    private var mockBriefing: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    LSCardHeader(kicker: "BRIEFING / 考试说明", tag: "\(paper.minutes ?? 60) 分钟")
                    Text("开始后进入考试模式")
                        .font(DS.Typography.title.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text("答案自动保存在本机；切后台或锁屏后，灵动岛与锁屏倒计时继续。到点后回到 App 会自动交卷。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                    LSStatStrip(items: [
                        .init(value: "\(paper.questionCount)", label: "题目", hot: true),
                        .init(value: "\(paper.totalScore ?? 0)", label: "全卷满分"),
                        .init(value: "\(paper.allQuestions.filter { $0.type == "solve" || $0.type == "solution" }.count)", label: "主观题")
                    ])
                    Text("客观题统一判分；主观题只展示参考答案与解析，不自动给分。含未判分题目的成绩不会写入趋势。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(2)
                }
            }
            if let error = session.errorText {
                ErrorBanner(message: error, onRetry: {})
            }
            if let message = session.activityMessage {
                Text(message)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.warning)
            }
            Button {
                session.beginMock(store: localStore)
            } label: {
                Text("开始考试并启动灵动岛")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())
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
        VStack(alignment: .leading, spacing: DS.Spacing.control) {
            if let error = session.errorText {
                ErrorBanner(message: error, onRetry: {
                    Task {
                        if session.deadlineExpired {
                            await session.submit(localStore: localStore, automatic: true)
                        } else {
                            await reload()
                        }
                    }
                })
            }
            if session.resumed {
                resumeBanner
            }
            if mode == .mock && session.started {
                countdownCard
            }
            progressCard
            if let question = session.current {
                questionCard(question)
            }
        }
    }

    private var countdownCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "COUNTDOWN / 考试倒计时",
                             tag: session.paused ? "已暂停" : (session.deadlineExpired ? "已到点" : "进行中"))
                HStack(alignment: .firstTextBaseline) {
                    Text(session.countdownText)
                        .font(DS.Typography.display.monospaced().weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(session.deadlineExpired ? DS.Palette.danger : DS.Palette.brass)
                    Spacer()
                    if !session.deadlineExpired {
                        Button {
                            confirmSubmit = true
                        } label: {
                            Text("提前交卷")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        .disabled(session.submitting)
                    }
                    if session.canPause || session.canResume {
                        Button {
                            if session.paused { session.resumeMock() } else { session.pauseMock() }
                        } label: {
                            Label(session.paused ? "继续" : "暂停", systemImage: session.paused ? "play.fill" : "pause.fill")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    }
                }
                ProgressView(value: min(1, Double(session.remainingSeconds) / Double(max(1, (paper.minutes ?? 60) * 60))))
                    .tint(session.deadlineExpired ? DS.Palette.danger : DS.Palette.brass)
                Text(session.deadlineExpired
                     ? "考试时间已到，正在尝试自动交卷；失败后可点错误提示重试。"
                     : (session.paused ? "已暂停，答案暂时锁定；点「继续」恢复计时与作答。" : "锁屏与灵动岛按截止时间显示；暂停后计时停止。"))
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                if let message = session.activityMessage {
                    Text(message).font(DS.Typography.label).foregroundStyle(DS.Palette.warning)
                }
            }
        }
    }

    private var resumeBanner: some View {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
            Image(systemName: "arrow.counterclockwise")
                .font(DS.Typography.micro)
                .foregroundStyle(DS.Palette.cold)
            Text("已恢复上次进度：第 \(session.index + 1) 题，已答 \(session.answeredCount) 题。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(DS.Spacing.control)
        .background(DS.Palette.cold.opacity(0.07))
        .overlay(Rectangle().stroke(DS.Palette.cold.opacity(0.30), lineWidth: 1))
    }

    private var progressCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "PROGRESS / 进度",
                             tag: "\(session.index + 1)/\(session.questions.count)")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.tight), count: 8),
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
            ZStack(alignment: .topTrailing) {
                Text("\(offset + 1)")
                    .font(DS.Typography.micro.monospaced().weight(.semibold))
                    .foregroundStyle(current ? .white : (answered ? DS.Palette.accent : DS.Palette.text4))
                    .frame(maxWidth: .infinity, minHeight: 26)
                    .background(current ? DS.Palette.accent : (answered ? DS.Palette.accentSoft : .clear))
                    .overlay {
                        Rectangle().stroke(current ? DS.Palette.accent : DS.Palette.hairline, lineWidth: 1)
                    }
                if session.isMarked(question.id) {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 6))
                        .foregroundStyle(DS.Palette.brass)
                        .padding(DS.Spacing.xxs)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("第 \(offset + 1) 题\(answered ? "，已作答" : "，未作答")\(session.isMarked(question.id) ? "，已标记" : "")")
    }

    private func questionCard(_ question: ExamPaperQuestion) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.tight) {
                    Text("第 \(session.index + 1) 题")
                        .font(DS.Typography.label)
                        .tracking(1.2)
                        .foregroundStyle(DS.Palette.accent)
                    Chip(text: ExamPracticeStore.typeLabel(question.type))
                    Chip(text: "\(question.score) 分")
                    Spacer(minLength: 0)
                    Button {
                        session.toggleMarked(question.id)
                    } label: {
                        Image(systemName: session.isMarked(question.id) ? "flag.fill" : "flag")
                            .font(DS.Typography.micro)
                            .foregroundStyle(session.isMarked(question.id) ? DS.Palette.brass : DS.Palette.text5)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(session.isMarked(question.id) ? "取消标记此题" : "标记此题")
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
                    .font(DS.Typography.reading)
                    .foregroundStyle(DS.Palette.text1)
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)

                answerEditor(question)
                    .disabled(session.paused)

                if mode == .practice {
                    progressiveHintBox(question)
                } else {
                    Text("考试模式：交卷前不开放提示与解析，保障真实独立证据。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                }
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
            HStack(spacing: DS.Spacing.sm) {
                judgeButton("对", value: "对", question: question)
                judgeButton("错", value: "错", question: question)
            }
        } else if question.options.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                Text("本题缺少可选项，可直接在下方填写答案。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.warning)
                fillEditor(question)
            }
        } else {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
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
            HStack(alignment: .top, spacing: DS.Spacing.sm) {
                Text(option.k.isEmpty ? "·" : option.k.uppercased())
                    .font(DS.Typography.micro.monospaced().weight(.semibold))
                    .foregroundStyle(selected ? .white : DS.Palette.text3)
                    .frame(width: 20, height: 20)
                    .background(selected ? DS.Palette.accent : .clear)
                    .overlay {
                        Rectangle().stroke(selected ? DS.Palette.accent : DS.Palette.hairline, lineWidth: 1)
                    }
                Text(option.v)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(3)
                Spacer(minLength: 0)
            }
            .padding(.vertical, DS.Spacing.control)
            .padding(.horizontal, DS.Spacing.control)
            .frame(minHeight: 44)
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
            .padding(DS.Spacing.sm)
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
                .padding(DS.Spacing.tight)
            if (session.answers[question.id] ?? "").isEmpty {
                Text("写出解答过程或关键步骤…")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .padding(.horizontal, DS.Spacing.control)
                    .padding(.vertical, DS.Spacing.md)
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
            if let question = session.current {
                LSToolbarIconButton(icon: session.isMarked(question.id) ? "flag.fill" : "flag",
                                    title: "标记",
                                    active: session.isMarked(question.id),
                                    disabled: session.paused) {
                    session.toggleMarked(question.id)
                }
                LSToolbarIconButton(icon: "arrow.uturn.forward",
                                    title: "跳过",
                                    disabled: session.paused) {
                    session.skipCurrent()
                }
            }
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
        VStack(alignment: .leading, spacing: DS.Spacing.control) {
            scoreCard(result)

            if let diagnosis = session.diagnosis {
                strategyCard(diagnosis)
            }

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
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "RESULT / 交卷结果", tag: result.submitted.replacingOccurrences(of: "T", with: " "))
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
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
                if let archiveMessage = session.scoreArchiveMessage {
                    Text(archiveMessage)
                        .font(DS.Typography.label)
                        .foregroundStyle(session.savedScoreID == nil ? DS.Palette.warning : DS.Palette.success)
                        .lineSpacing(2)
                }
                if let scoreID = session.savedScoreID {
                    Text("成绩档案编号：\(scoreID)")
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.text5)
                }
                Text("主观题不自动给分，只展示参考答案与解析；题库缺答案的题不参与计分。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)

                Divider().overlay(DS.Palette.separator).padding(.vertical, DS.Spacing.xs)
                postExamNextSteps(result)
            }
        }
    }

    @ViewBuilder
    private func progressiveHintBox(_ question: ExamPaperQuestion) -> some View {
        let lv = hintLevels[question.id] ?? 0
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack {
                Button {
                    DSHaptics.tap()
                    if lv < 3 { hintLevels[question.id] = lv + 1 }
                } label: {
                    Text(lv == 0 ? "💡 获取 L1 知识点提示" : (lv < 3 ? "继续解锁 L\(lv + 1) 提示" : "已解锁全部 3 级提示（答案交卷后见）"))
                        .font(DS.Typography.caption.weight(.medium))
                        .foregroundStyle(lv < 3 ? DS.Palette.brass : DS.Palette.text4)
                        .frame(minHeight: 38)
                }
                .disabled(lv >= 3)
                .buttonStyle(.plain)
                Spacer()
                if lv > 0 {
                    Text("辅助作答")
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.warning)
                }
            }
            if lv >= 1 {
                let kpHint = paper.subject.isEmpty ? "综合考点" : "\(paper.subject) · \(paper.title)"
                Text("L1 知识点：\(kpHint)")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text2)
            }
            if lv >= 2 {
                Text("L2 解题方向：\(question.type == "single" || question.type == "multiple" ? "先排除明显违背定义/量纲的选项，再回扣题干限定词。" : "先列出已知量与待求量，画出受力/流程简图再套用核心公式。")")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text2)
            }
            if lv >= 3 {
                Text("L3 核验步骤：检查正负号、单位换算与边界条件；提交后查看完整解析（本题已标记为辅助练习，不污染独立掌握率）。")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text3)
            }
        }
        .padding(DS.Spacing.control)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.canvas)
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    @ViewBuilder
    private func postExamNextSteps(_ result: ExamSubmitResult) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("NEXT STEP · 下一步建议")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.brass)
            if result.wrongCount > 0 {
                Text("本次有 \(result.wrongCount) 道错题，建议先趁热订正，不必立刻加刷整套新卷。")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.text2)
                HStack(spacing: DS.Spacing.sm) {
                    NavigationLink {
                        MistakeBookPage()
                    } label: {
                        Text("去错题本订正")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(LSButtonStyle(kind: .primary))

                    Button("重做巩固") { confirmRestart = true }
                        .frame(minHeight: 44)
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                }
            } else {
                Text("本轮客观题全部独立通过，可以正常休息或按计划进入下一项。")
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.success)
                Button("再做一轮巩固") { confirmRestart = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }

    /// 交卷后的策略诊断：逐题用时、跳过、改答案与检查标记。
    private func strategyCard(_ diagnosis: ExamStrategyDiagnosis) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "STRATEGY / 策略诊断",
                             tag: ExamPracticeStore.clockText(Int(diagnosis.totalSeconds.rounded())))
                LSStatStrip(items: [
                    .init(value: "\(Int(diagnosis.averageSeconds.rounded()))s", label: "平均每题", hot: true),
                    .init(value: "\(diagnosis.skippedCount)", label: "跳过"),
                    .init(value: "\(diagnosis.editCount)", label: "改答案")
                ])
                if let slowest = diagnosis.slowestType {
                    Text("最耗时题型：\(slowest.type) · 平均 \(Int(slowest.averageSeconds.rounded())) 秒/题")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.warning)
                }
                ForEach(Array(diagnosis.advice.prefix(3).indices), id: \.self) { index in
                    let line = diagnosis.advice[index]
                    HStack(alignment: .top, spacing: DS.Spacing.tight) {
                        Text("\(index + 1)")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.accent)
                            .frame(width: 12)
                        Text(line)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text2)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("完整历史在「学习流程 → 考试策略诊断」。检查标记 \(diagnosis.checkedCount) 道。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func reviewCard(_ item: ExamSubmitResult.Item) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.tight) {
                    Image(systemName: resultIcon(item))
                        .font(DS.Typography.micro.weight(.bold))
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
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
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
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    Text(item.pending ? "参考答案" : "正确答案")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .frame(width: 56, alignment: .leading)
                    Text(item.answerMissing ? "题库暂缺答案" : item.correct)
                        .font(DS.Typography.small)
                        .foregroundStyle(item.answerMissing ? DS.Palette.warning : DS.Palette.success)
                }
                if !item.analysis.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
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
        await session.load(client: client, localStore: localStore, force: true)
    }
}
