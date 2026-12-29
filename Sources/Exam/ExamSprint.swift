import SwiftUI

// MARK: - 考试冲刺模型
// 会话状态以服务端为准（data/exam/<账号>/sprints/<id>.json），本地只留一份只读副本；
// 出题走现有智能组卷，判分走现有 /api/exam/submit，这里只负责推进与展示。

struct ExamSprintEmptyPoint: Decodable, Identifiable {
    let pointId: String
    let name: String
    let reason: String
    var id: String { pointId }

    enum CodingKeys: String, CodingKey { case pointId, name, reason }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pointId = (try? c.decodeIfPresent(String.self, forKey: .pointId)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名考点"
        reason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? "题目待补"
    }
}

struct ExamSprintPointRow: Decodable, Identifiable {
    let id: String
    let name: String
    let desc: String
    let pre: [String]
    let chapterId: String
    let available: Int

    enum CodingKeys: String, CodingKey { case id, name, desc, pre, chapterId, available }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名考点"
        desc = (try? c.decodeIfPresent(String.self, forKey: .desc)) ?? ""
        pre = (try? c.decodeIfPresent([String].self, forKey: .pre)) ?? []
        chapterId = (try? c.decodeIfPresent(String.self, forKey: .chapterId)) ?? ""
        available = (try? c.decodeIfPresent(Int.self, forKey: .available)) ?? 0
    }
}

struct ExamSprintOverview: Decodable {
    let text: String
    let source: String
    let note: String
    let generatedAt: String
    let points: [ExamSprintPointRow]
    let emptyPoints: [ExamSprintEmptyPoint]

    enum CodingKeys: String, CodingKey { case text, source, note, generatedAt, points, emptyPoints }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? "local"
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        generatedAt = (try? c.decodeIfPresent(String.self, forKey: .generatedAt)) ?? ""
        points = (try? c.decodeIfPresent([ExamSprintPointRow].self, forKey: .points)) ?? []
        emptyPoints = (try? c.decodeIfPresent([ExamSprintEmptyPoint].self, forKey: .emptyPoints)) ?? []
    }
}

struct ExamSprintItem: Decodable, Identifiable {
    let id: String
    let no: Int
    let type: String
    let pointId: String
    let point: String
    let given: String
    let correct: String
    let ok: Bool?
    let pending: Bool
    let answerMissing: Bool
    let analysis: String

    enum CodingKeys: String, CodingKey {
        case id, no, type, pointId, point, given, correct, ok, pending, answerMissing, analysis
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        no = (try? c.decodeIfPresent(Int.self, forKey: .no)) ?? 0
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? ""
        pointId = (try? c.decodeIfPresent(String.self, forKey: .pointId)) ?? ""
        point = (try? c.decodeIfPresent(String.self, forKey: .point)) ?? ""
        given = (try? c.decodeIfPresent(String.self, forKey: .given)) ?? ""
        correct = (try? c.decodeIfPresent(String.self, forKey: .correct)) ?? ""
        ok = try? c.decodeIfPresent(Bool.self, forKey: .ok)
        pending = (try? c.decodeIfPresent(Bool.self, forKey: .pending)) ?? false
        answerMissing = (try? c.decodeIfPresent(Bool.self, forKey: .answerMissing)) ?? false
        analysis = (try? c.decodeIfPresent(String.self, forKey: .analysis)) ?? ""
    }
}

struct ExamSprintRound: Decodable, Identifiable {
    let index: Int
    let focus: String
    let createdAt: String
    let submittedAt: String
    let paperId: String
    let title: String
    let count: Int
    let requested: Int
    let points: [String]
    let emptyPoints: [ExamSprintEmptyPoint]
    let items: [ExamSprintItem]
    let objectiveCount: Int
    let correct: Int
    let wrong: Int
    let pendingCount: Int
    let answerMissingCount: Int

    var id: Int { index }
    var focusText: String { focus == "weak" ? "薄弱点补练" : "范围覆盖" }
    var submitted: Bool { !submittedAt.isEmpty }

    enum CodingKeys: String, CodingKey {
        case index, focus, createdAt, submittedAt, paperId, title, count, requested,
             points, emptyPoints, items, objectiveCount, correct, wrong, pendingCount, answerMissingCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = (try? c.decodeIfPresent(Int.self, forKey: .index)) ?? 0
        focus = (try? c.decodeIfPresent(String.self, forKey: .focus)) ?? "scope"
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
        submittedAt = (try? c.decodeIfPresent(String.self, forKey: .submittedAt)) ?? ""
        paperId = (try? c.decodeIfPresent(String.self, forKey: .paperId)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
        requested = (try? c.decodeIfPresent(Int.self, forKey: .requested)) ?? 0
        points = (try? c.decodeIfPresent([String].self, forKey: .points)) ?? []
        emptyPoints = (try? c.decodeIfPresent([ExamSprintEmptyPoint].self, forKey: .emptyPoints)) ?? []
        items = (try? c.decodeIfPresent([ExamSprintItem].self, forKey: .items)) ?? []
        objectiveCount = (try? c.decodeIfPresent(Int.self, forKey: .objectiveCount)) ?? 0
        correct = (try? c.decodeIfPresent(Int.self, forKey: .correct)) ?? 0
        wrong = (try? c.decodeIfPresent(Int.self, forKey: .wrong)) ?? 0
        pendingCount = (try? c.decodeIfPresent(Int.self, forKey: .pendingCount)) ?? 0
        answerMissingCount = (try? c.decodeIfPresent(Int.self, forKey: .answerMissingCount)) ?? 0
    }
}

struct ExamSprintWeakPoint: Decodable, Identifiable {
    let id: String
    let name: String
    let attempts: Int
    let correct: Int
    let wrong: Int
    let accuracy: Double

    enum CodingKeys: String, CodingKey { case id, name, attempts, correct, wrong, accuracy }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名考点"
        attempts = (try? c.decodeIfPresent(Int.self, forKey: .attempts)) ?? 0
        correct = (try? c.decodeIfPresent(Int.self, forKey: .correct)) ?? 0
        wrong = (try? c.decodeIfPresent(Int.self, forKey: .wrong)) ?? 0
        accuracy = (try? c.decodeIfPresent(Double.self, forKey: .accuracy)) ?? 0
    }
}

struct ExamSprintCoverage: Decodable, Identifiable {
    let id: String
    let name: String
    let available: Int
    let attempts: Int
    let correct: Int
    let wrong: Int
    let accuracy: Double
    let status: String

    enum CodingKeys: String, CodingKey { case id, name, available, attempts, correct, wrong, accuracy, status }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名考点"
        available = (try? c.decodeIfPresent(Int.self, forKey: .available)) ?? 0
        attempts = (try? c.decodeIfPresent(Int.self, forKey: .attempts)) ?? 0
        correct = (try? c.decodeIfPresent(Int.self, forKey: .correct)) ?? 0
        wrong = (try? c.decodeIfPresent(Int.self, forKey: .wrong)) ?? 0
        accuracy = (try? c.decodeIfPresent(Double.self, forKey: .accuracy)) ?? 0
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
    }
}

struct ExamSprintSummary: Decodable {
    let text: String
    let source: String
    let generatedAt: String
    let reason: String
    let coverage: [ExamSprintCoverage]
    let repeatedWrong: [ExamSprintCoverage]
    let advice: [String]

    enum CodingKeys: String, CodingKey {
        case text, source, generatedAt, reason, coverage, repeatedWrong, advice
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? "local"
        generatedAt = (try? c.decodeIfPresent(String.self, forKey: .generatedAt)) ?? ""
        reason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? ""
        coverage = (try? c.decodeIfPresent([ExamSprintCoverage].self, forKey: .coverage)) ?? []
        repeatedWrong = (try? c.decodeIfPresent([ExamSprintCoverage].self, forKey: .repeatedWrong)) ?? []
        advice = (try? c.decodeIfPresent([String].self, forKey: .advice)) ?? []
    }
}

struct ExamSprintScopeInfo: Decodable {
    let points: [String]
    let chapters: [String]
    let names: [String]

    enum CodingKeys: String, CodingKey { case points, chapters, names }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        points = (try? c.decodeIfPresent([String].self, forKey: .points)) ?? []
        chapters = (try? c.decodeIfPresent([String].self, forKey: .chapters)) ?? []
        names = (try? c.decodeIfPresent([String].self, forKey: .names)) ?? []
    }
}

struct ExamSprint: Decodable, Identifiable {
    let id: String
    let user: String
    let subject: String
    let title: String
    let status: String
    let round: Int
    let currentPaperId: String
    let scope: ExamSprintScopeInfo
    let overview: ExamSprintOverview
    let rounds: [ExamSprintRound]
    let weakPoints: [ExamSprintWeakPoint]
    let summary: ExamSprintSummary?
    let finishReason: String
    let deadline: String
    let durationMin: Int
    let createdAt: String
    let updatedAt: String

    var statusText: String {
        switch status {
        case "overview": return "范围速览"
        case "testing": return "本轮作答中"
        case "reviewing": return "薄弱点复习"
        case "finished": return "已收尾"
        default: return status
        }
    }

    var finishReasonText: String {
        switch finishReason {
        case "allCorrect": return "本轮全对，自动收尾"
        case "deadline": return "到截止时间，自动收尾"
        case "noQuestions": return "范围内没有可出的题"
        case "user": return "你主动结束了冲刺"
        default: return ""
        }
    }

    var isFinished: Bool { status == "finished" }

    enum CodingKeys: String, CodingKey {
        case id, user, subject, title, status, round, currentPaperId, scope, overview,
             rounds, weakPoints, summary, finishReason, deadline, durationMin, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        user = (try? c.decodeIfPresent(String.self, forKey: .user)) ?? ""
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "考试冲刺"
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "overview"
        round = (try? c.decodeIfPresent(Int.self, forKey: .round)) ?? 0
        currentPaperId = (try? c.decodeIfPresent(String.self, forKey: .currentPaperId)) ?? ""
        scope = (try? c.decodeIfPresent(ExamSprintScopeInfo.self, forKey: .scope)) ?? ExamSprintScopeInfo.empty
        overview = (try? c.decodeIfPresent(ExamSprintOverview.self, forKey: .overview)) ?? ExamSprintOverview.empty
        rounds = (try? c.decodeIfPresent([ExamSprintRound].self, forKey: .rounds)) ?? []
        weakPoints = (try? c.decodeIfPresent([ExamSprintWeakPoint].self, forKey: .weakPoints)) ?? []
        summary = try? c.decodeIfPresent(ExamSprintSummary.self, forKey: .summary)
        finishReason = (try? c.decodeIfPresent(String.self, forKey: .finishReason)) ?? ""
        deadline = (try? c.decodeIfPresent(String.self, forKey: .deadline)) ?? ""
        durationMin = (try? c.decodeIfPresent(Int.self, forKey: .durationMin)) ?? 0
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
        updatedAt = (try? c.decodeIfPresent(String.self, forKey: .updatedAt)) ?? ""
    }
}

struct ExamSprintView: Decodable {
    let ok: Bool
    let error: String?
    let code: String?
    let sprint: ExamSprint?
    let paper: ExamPaper?

    enum CodingKeys: String, CodingKey { case ok, error, code, sprint, paper, result }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        code = try? c.decodeIfPresent(String.self, forKey: .code)
        sprint = try? c.decodeIfPresent(ExamSprint.self, forKey: .sprint)
        paper = try? c.decodeIfPresent(ExamPaper.self, forKey: .paper)
    }
}

private extension ExamSprintScopeInfo {
    static let empty = ExamSprintScopeInfo(points: [], chapters: [], names: [])
    init(points: [String], chapters: [String], names: [String]) {
        self.points = points
        self.chapters = chapters
        self.names = names
    }
}

private extension ExamSprintOverview {
    static let empty = ExamSprintOverview(text: "", source: "local", note: "", generatedAt: "",
                                          points: [], emptyPoints: [])
    init(text: String, source: String, note: String, generatedAt: String,
         points: [ExamSprintPointRow], emptyPoints: [ExamSprintEmptyPoint]) {
        self.text = text
        self.source = source
        self.note = note
        self.generatedAt = generatedAt
        self.points = points
        self.emptyPoints = emptyPoints
    }
}

// MARK: - 状态管理

@MainActor
final class SprintStore: ObservableObject {
    @Published private(set) var subjects: [ExamState.Subject] = []
    @Published var selectedSubject = ""
    @Published private(set) var points: [ExamPointOverview.Row] = []
    @Published private(set) var units: [ExamUnit] = []
    @Published var rangeMode = "point"
    @Published var selectedPoints = Set<String>()
    @Published var selectedUnits = Set<String>()
    @Published var durationMin = 60
    @Published var useDeadline = false
    @Published var deadline = Date().addingTimeInterval(3 * 3600)
    @Published var useAI = true
    @Published private(set) var sprint: ExamSprint?
    @Published private(set) var paper: ExamPaper?
    @Published private(set) var loading = false
    @Published private(set) var loadingScope = false
    @Published private(set) var busy = false
    @Published var errorText: String?
    @Published var practicePaper: ExamPaper?

    private var client: APIClient?
    private var spaceID = ""

    private static let subjectOrder = ["数学", "物理", "化学", "生物", "语文", "英语", "地理", "政治", "历史", "通用技术"]
    private static let durations = [30, 45, 60, 90, 120]

    var sideTopText: String {
        if let sprint { return "第 \(max(sprint.round, 1)) 轮" }
        return selectedSubject.isEmpty ? "SPRINT" : selectedSubject
    }

    var sideBottomText: String {
        if let sprint, !sprint.deadline.isEmpty { return deadlineText(sprint.deadline) }
        return "\(durationMin) 分钟"
    }

    var availablePoints: [ExamPointOverview.Row] { points.filter { !$0.empty && $0.count > 0 } }

    var selectionCount: Int {
        rangeMode == "point" ? selectedPoints.count : selectedUnits.count
    }

    var canStart: Bool {
        !selectedSubject.isEmpty && selectionCount > 0 && !busy
    }

    var latestRound: ExamSprintRound? { sprint?.rounds.last }

    // MARK: 加载

    func reload(client: APIClient?, spaceID: String) async {
        guard let client else {
            errorText = "还没有连接上学习助手服务，先确认手机和电脑在同一个网络。"
            return
        }
        self.client = client
        if self.spaceID != spaceID {
            self.spaceID = spaceID
            restoreCache()
        }
        errorText = nil
        loading = true
        defer { loading = false }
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
            if let view = try? await client.examSprintLatest() {
                apply(view)
                if view.sprint?.status == "testing" {
                    await attachSilently()
                }
            } else if sprint == nil || sprint?.isFinished == false {
                // 服务端没有未结束会话：缓存里还没收尾的旧会话已经作废，清掉后回到开局设定；
                // 已收尾的缓存保留，方便离线回看小结。
                if sprint?.isFinished == false {
                    sprint = nil
                    paper = nil
                }
                await loadScope()
            }
        } catch {
            errorText = "科目加载失败：" + Self.describe(error)
        }
    }

    func selectSubject(_ name: String) async {
        guard name != selectedSubject else { return }
        selectedSubject = name
        selectedPoints = []
        selectedUnits = []
        points = []
        units = []
        await loadScope()
    }

    func loadScope() async {
        guard let client, !selectedSubject.isEmpty else { return }
        loadingScope = true
        defer { loadingScope = false }
        do {
            async let pointRequest = client.examPoints(subject: selectedSubject)
            async let unitRequest = client.examUnits(subject: selectedSubject)
            let pointList = try await pointRequest
            let unitList = try await unitRequest
            points = pointList.points
            units = unitList.rows
        } catch {
            points = []
            units = []
            errorText = "范围加载失败：" + Self.describe(error)
        }
    }

    func togglePoint(_ name: String) {
        if selectedPoints.contains(name) { selectedPoints.remove(name) } else { selectedPoints.insert(name) }
    }

    func toggleUnit(_ id: String) {
        if selectedUnits.contains(id) { selectedUnits.remove(id) } else { selectedUnits.insert(id) }
    }

    // MARK: 推进

    func start() async {
        guard let client, canStart else { return }
        busy = true
        errorText = nil
        defer { busy = false }
        let pointNames = rangeMode == "point" ? Array(selectedPoints) : []
        let chapterIDs = rangeMode == "unit" ? Array(selectedUnits) : []
        let deadlineText = useDeadline ? Self.deadlineFormatter.string(from: deadline) : nil
        do {
            let view = try await client.examSprintStart(subject: selectedSubject,
                                                        points: pointNames,
                                                        chapters: chapterIDs,
                                                        deadline: deadlineText,
                                                        durationMin: durationMin,
                                                        ai: useAI)
            sprint = nil
            paper = nil
            apply(view)
        } catch {
            errorText = "冲刺开局失败：" + Self.describe(error)
        }
    }

    func beginRound() async {
        guard let client, let sprint else { return }
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            let view = try await client.examSprintRound(id: sprint.id)
            apply(view)
        } catch {
            errorText = "本轮出题失败：" + Self.describe(error)
        }
    }

    /// 交卷后的回填：客户端沿用 ExamPracticeSheet 的 /submit，这里只把结果挂回会话。
    func attachSilently() async {
        guard let client, let sprint, sprint.status == "testing" else { return }
        do {
            let view = try await client.examSprintAttach(id: sprint.id)
            apply(view)
        } catch {
            // 还没交卷是正常情况（用户只是看了看就退出），不打扰。
            if let api = error as? APIError, case let .server(message) = api, message.contains("还没交卷") {
                return
            }
        }
    }

    func finish() async {
        guard let client, let sprint else { return }
        busy = true
        errorText = nil
        defer { busy = false }
        do {
            let view = try await client.examSprintFinish(id: sprint.id)
            apply(view)
        } catch {
            errorText = "收尾失败：" + Self.describe(error)
        }
    }

    func openPractice() {
        guard let paper else {
            errorText = "这一轮的试卷还没取到，点「重新出题」或刷新页面再试。"
            return
        }
        practicePaper = paper
    }

    func startAnother() {
        sprint = nil
        paper = nil
        errorText = nil
        selectedPoints = []
        selectedUnits = []
        Task { await loadScope() }
    }

    // MARK: 本地副本

    private func apply(_ view: ExamSprintView) {
        guard let incoming = view.sprint else { return }
        let isNew = sprint?.id != incoming.id
        sprint = incoming
        if isNew {
            paper = view.paper
        } else if let p = view.paper {
            paper = p
        }
    }

    private func restoreCache() {
        guard let user = client?.user, !user.isEmpty,
              let data = UserDefaults.standard.data(forKey: "sprint.raw.\(user).last"),
              let view = try? JSONDecoder().decode(ExamSprintView.self, from: data),
              let cached = view.sprint else { return }
        sprint = cached
        paper = view.paper
    }

    // MARK: 小工具

    static func describe(_ error: Error) -> String {
        if let api = error as? APIError { return api.localizedDescription }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain || ns.domain == NSPOSIXErrorDomain {
            let failure = APIClient.classify(ns)
            return "\(failure.title)。\(failure.advice)"
        }
        return error.localizedDescription
    }

    static let deadlineFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private static let isoFormatters: [DateFormatter] = {
        ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"].map { format in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            return f
        }
    }()

    static func parse(_ raw: String) -> Date? {
        if raw.isEmpty { return nil }
        for f in isoFormatters {
            if let d = f.date(from: raw) { return d }
        }
        return nil
    }

    func deadlineText(_ raw: String) -> String {
        guard let date = Self.parse(raw) else { return "未设截止" }
        let remain = date.timeIntervalSinceNow
        if remain <= 0 { return "已截止" }
        let minutes = Int(remain / 60)
        if minutes >= 60 {
            return "剩 \(minutes / 60) 小时 \(minutes % 60) 分"
        }
        return "剩 \(minutes) 分钟"
    }

    var durationsList: [Int] { Self.durations }
}

/// 本地副本直接使用服务端原始响应（见 ExamAPI.decodeSprint 的 UserDefaults 写入）。

// MARK: - 页面

struct SprintPage: View {
    @EnvironmentObject private var localStore: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @StateObject private var store = SprintStore()

    var body: some View {
        LSPage(no: "08", en: "SPRINT", title: "考试冲刺",
               subtitle: "先过一遍要点，再按薄弱点循环出题。",
               sideTop: store.sideTopText, sideBottom: store.sideBottomText) {

            if let errorText = store.errorText {
                ErrorBanner(message: errorText) {
                    Task { await store.reload(client: await sync.activeClient(),
                                              spaceID: localStore.spaceID) }
                }
            }

            if store.loading && store.sprint == nil {
                loadingCard("正在读取冲刺会话…")
            } else if let sprint = store.sprint {
                sessionHeader(sprint)
                switch sprint.status {
                case "overview": overviewBody(sprint)
                case "testing": testingBody(sprint)
                case "reviewing": reviewingBody(sprint)
                case "finished": summaryBody(sprint)
                default: overviewBody(sprint)
                }
                roundHistory(sprint)
            } else {
                setupBody
            }
        }
        .task {
            await store.reload(client: await sync.activeClient(), spaceID: localStore.spaceID)
        }
        .sheet(item: $store.practicePaper, onDismiss: {
            Task { await store.attachSilently() }
        }) { paper in
            ExamPracticeSheet(paper: paper, spaceID: localStore.spaceID)
        }
    }

    // MARK: 开局设定

    private var setupBody: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "SUBJECT / 科目",
                             tag: store.selectedSubject.isEmpty ? "未选" : store.selectedSubject)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(store.subjects) { subject in
                            Button {
                                Task { await store.selectSubject(subject.name) }
                            } label: {
                                Chip(text: subject.name,
                                     tint: store.selectedSubject == subject.name ? DS.Palette.accent : DS.Palette.text3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    LSCardHeader(kicker: "RANGE / 范围", tag: "\(store.selectionCount) 项")
                    Spacer()
                    modeChip("point", label: "按考点")
                    modeChip("unit", label: "按教材单元")
                }
                if store.loadingScope {
                    loadingCard("正在读取考点与单元…")
                } else if store.rangeMode == "point" {
                    pointPicker
                } else {
                    unitPicker
                }
                if store.rangeMode == "point" && !store.points.isEmpty {
                    Text("标「题目待补」的考点会写进速览与小结，但不会出题，也不会用别的考点顶替。")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "TIME / 时间", tag: store.useDeadline ? "截止" : "\(store.durationMin) 分钟")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(store.durationsList, id: \.self) { minutes in
                            Button {
                                store.durationMin = minutes
                            } label: {
                                Chip(text: "\(minutes) 分钟",
                                     tint: store.durationMin == minutes ? DS.Palette.accent : DS.Palette.text3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Toggle(isOn: $store.useDeadline) {
                    Text("指定截止时间")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }
                .tint(DS.Palette.accent)
                if store.useDeadline {
                    DatePicker("截止", selection: $store.deadline, displayedComponents: [.date, .hourAndMinute])
                        .font(DS.Typography.small)
                        .tint(DS.Palette.accent)
                }
                Toggle(isOn: $store.useAI) {
                    Text("用 AI 改写范围速览与收尾小结")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }
                .tint(DS.Palette.accent)
            }

            Button {
                Task { await store.start() }
            } label: {
                Text(store.busy ? "正在生成速览…" : "开始冲刺 START")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
            .disabled(!store.canStart)

            if store.selectionCount == 0 {
                Text("至少选一个考点或一个教材单元。")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
            }
        }
    }

    private func modeChip(_ mode: String, label: String) -> some View {
        Button {
            store.rangeMode = mode
        } label: {
            Chip(text: label, tint: store.rangeMode == mode ? DS.Palette.accent : DS.Palette.text3)
        }
        .buttonStyle(.plain)
    }

    private var pointPicker: some View {
        DSCard(padding: DS.Spacing.control) {
            VStack(spacing: 0) {
                if store.points.isEmpty {
                    EmptyStateView(icon: "doc.text.magnifyingglass",
                                   title: "这个科目还没有考点",
                                   message: "先在电脑端补齐题库与考点数据，再回来刷新。")
                } else {
                    ForEach(store.points) { row in
                        Button {
                            store.togglePoint(row.name)
                        } label: {
                            HStack(spacing: DS.Spacing.sm) {
                                Image(systemName: store.selectedPoints.contains(row.name) ? "checkmark.square.fill" : "square")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(store.selectedPoints.contains(row.name) ? DS.Palette.accent : DS.Palette.text5)
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text(row.name)
                                        .font(DS.Typography.body)
                                        .foregroundStyle(DS.Palette.text1)
                                        .multilineTextAlignment(.leading)
                                    Text(row.chapterName.isEmpty ? "未归入单元" : row.chapterName)
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text5)
                                }
                                Spacer(minLength: 4)
                                Text(row.empty || row.count == 0 ? "题目待补" : "\(row.count) 题")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(row.empty || row.count == 0 ? DS.Palette.warning : DS.Palette.text4)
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

    private var unitPicker: some View {
        DSCard(padding: DS.Spacing.control) {
            VStack(spacing: 0) {
                if store.units.isEmpty {
                    EmptyStateView(icon: "text.book.closed",
                                   title: "这个科目还没有单元",
                                   message: "服务端按考点图推导单元；补齐考点后再刷新。")
                } else {
                    ForEach(store.units) { unit in
                        Button {
                            store.toggleUnit(unit.id)
                        } label: {
                            HStack(spacing: DS.Spacing.sm) {
                                Image(systemName: store.selectedUnits.contains(unit.id) ? "checkmark.square.fill" : "square")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(store.selectedUnits.contains(unit.id) ? DS.Palette.accent : DS.Palette.text5)
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text(unit.name)
                                        .font(DS.Typography.body)
                                        .foregroundStyle(DS.Palette.text1)
                                        .multilineTextAlignment(.leading)
                                    Text("\(unit.pointCount) 个考点")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text5)
                                }
                                Spacer(minLength: 4)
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

    // MARK: 会话头部

    private func sessionHeader(_ sprint: ExamSprint) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(sprint.title)
                            .font(DS.Typography.reading.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                        Text("\(sprint.subject) · 范围 \(sprint.scope.points.count) 考点 · 第 \(max(sprint.round, 0)) 轮")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                    Spacer()
                    LSTag(text: sprint.statusText,
                          tone: sprint.isFinished ? .cold : (sprint.status == "reviewing" ? .red : .ghost))
                }
                LSStatStrip(items: [
                    .init(value: "\(sprint.rounds.count)", label: "已开轮次"),
                    .init(value: "\(sprint.weakPoints.count)", label: "薄弱考点", hot: !sprint.weakPoints.isEmpty),
                    .init(value: sprint.deadline.isEmpty ? "—" : store.deadlineText(sprint.deadline), label: "剩余时间")
                ])
                if sprint.isFinished && !sprint.finishReasonText.isEmpty {
                    Text(sprint.finishReasonText)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        }
    }

    // MARK: 速览

    private func overviewBody(_ sprint: ExamSprint) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            LSSection(index: "01", title: "先过一遍", trailing: overviewSource(sprint.overview))
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    Text(sprint.overview.text)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(4)
                    if !sprint.overview.note.isEmpty {
                        Text(sprint.overview.note)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.warning)
                    }
                }
            }

            if !sprint.overview.emptyPoints.isEmpty {
                LSSection(index: "02", title: "题目待补", trailing: "\(sprint.overview.emptyPoints.count) 个")
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        ForEach(sprint.overview.emptyPoints) { point in
                            HStack(spacing: DS.Spacing.tight) {
                                LSTag(text: "待补", tone: .rust)
                                Text(point.name)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                Spacer()
                            }
                        }
                        Text("这些考点暂时没有题，会写进小结，但不会用别的考点补位。")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                            .lineSpacing(3)
                    }
                }
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    Task { await store.beginRound() }
                } label: {
                    Text(store.busy ? "正在出题…" : "看完了，开始第 1 轮")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))
                .disabled(store.busy)

                Button {
                    Task { await store.finish() }
                } label: {
                    Text("结束")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                .disabled(store.busy)
            }
        }
    }

    private func overviewSource(_ overview: ExamSprintOverview) -> String {
        overview.source == "ai" ? "AI 速览" : "本地速览"
    }

    // MARK: 作答中

    private func testingBody(_ sprint: ExamSprint) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            if let round = store.latestRound {
                LSSection(index: "01", title: "第 \(round.index) 轮", trailing: round.focusText)
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Text(round.title)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text1)
                        Text("本轮 \(round.count) 题" + emptySuffix(round))
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                        if store.paper == nil {
                            Text("试卷已下发，但本机还没取到题面；点下面按钮重新拉一次。")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.warning)
                        }
                    }
                }
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    store.openPractice()
                } label: {
                    Text("继续作答")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))

                Button {
                    Task { await store.finish() }
                } label: {
                    Text("结束冲刺")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                .disabled(store.busy)
            }
            Text("交卷后回到这里，会自动汇总对错并挑出薄弱点；中途退出不会丢进度。")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
        }
    }

    // MARK: 复习中

    private func reviewingBody(_ sprint: ExamSprint) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            if let round = store.latestRound, round.submitted {
                LSSection(index: "01", title: "本轮结果", trailing: "第 \(round.index) 轮")
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        LSStatStrip(items: [
                            .init(value: "\(round.objectiveCount)", label: "客观题"),
                            .init(value: "\(round.correct)", label: "答对"),
                            .init(value: "\(round.wrong)", label: "答错", hot: round.wrong > 0)
                        ])
                        if round.pendingCount > 0 {
                            Text("主观题 \(round.pendingCount) 道待批改，不计入对错判断。")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        let wrongItems = round.items.filter { $0.ok == false }
                        ForEach(wrongItems.prefix(5)) { item in
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text("第 \(item.no) 题 · \(item.point.isEmpty ? "未归类考点" : item.point)")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text2)
                                Text("你答 \(item.given.isEmpty ? "（空）" : item.given) · 正确 \(item.correct.isEmpty ? "—" : item.correct)")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.danger)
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

            if !sprint.weakPoints.isEmpty {
                LSSection(index: "02", title: "要补的考点", trailing: "\(sprint.weakPoints.count) 个")
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        ForEach(sprint.weakPoints) { point in
                            HStack(spacing: DS.Spacing.sm) {
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text(point.name)
                                        .font(DS.Typography.body)
                                        .foregroundStyle(DS.Palette.text1)
                                    if let desc = pointDesc(point.id), !desc.isEmpty {
                                        Text(desc)
                                            .font(DS.Typography.small)
                                            .foregroundStyle(DS.Palette.text3)
                                            .lineSpacing(3)
                                    }
                                    Text("累计 \(point.attempts) 题 · 错 \(point.wrong) 题 · 正确率 \(Int((point.accuracy * 100).rounded()))%")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text5)
                                }
                                Spacer()
                                LSTag(text: "重点", tone: .red)
                            }
                            .padding(.vertical, DS.Spacing.tight)
                        }
                        Text("下一轮会只围绕这些考点出题；做对后它们会自动退出薄弱名单。")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                            .lineSpacing(3)
                    }
                }
            } else {
                Text("这一轮没有判错的客观题，可以直接再来一轮覆盖其余范围，或结束看小结。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)
            }

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    Task { await store.beginRound() }
                } label: {
                    Text(store.busy ? "正在出题…" : "针对薄弱点再来一轮")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))
                .disabled(store.busy)

                Button {
                    Task { await store.finish() }
                } label: {
                    Text("结束")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                .disabled(store.busy)
            }
        }
    }

    // MARK: 收尾小结

    private func summaryBody(_ sprint: ExamSprint) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            LSSection(index: "01", title: "收尾小结", trailing: sprint.summary?.source == "ai" ? "AI" : "本地")
            if let summary = sprint.summary {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        if !summary.text.isEmpty {
                            Text(summary.text)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text3)
                                .lineSpacing(4)
                        }
                        if !summary.advice.isEmpty {
                            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                Text("接下来怎么追")
                                    .font(DS.Typography.label)
                                    .tracking(1.4)
                                    .foregroundStyle(DS.Palette.text4)
                                ForEach(Array(summary.advice.enumerated()), id: \.offset) { index, line in
                                    Text("\(index + 1). \(line)")
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text3)
                                        .lineSpacing(3)
                                }
                            }
                        }
                    }
                }

                LSSection(index: "02", title: "范围覆盖", trailing: "\(summary.coverage.count) 考点")
                DSCard {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(summary.coverage) { row in
                            HStack(spacing: DS.Spacing.sm) {
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text(row.name)
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text1)
                                    Text(coverageDetail(row))
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text5)
                                }
                                Spacer()
                                LSTag(text: coverageStatus(row), tone: coverageTone(row))
                            }
                            .padding(.vertical, DS.Spacing.sm)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                            }
                        }
                    }
                }

                if !summary.repeatedWrong.isEmpty {
                    LSSection(index: "03", title: "反复错的考点", trailing: "\(summary.repeatedWrong.count) 个")
                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                            ForEach(summary.repeatedWrong) { row in
                                HStack(spacing: DS.Spacing.tight) {
                                    LSTag(text: "错 \(row.wrong)", tone: .red)
                                    Text(row.name)
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text2)
                                    Spacer()
                                }
                            }
                        }
                    }
                }
            } else {
                Text("小结还在生成，稍后刷新再看。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
            }

            Button {
                store.startAnother()
            } label: {
                Text("新开一次冲刺")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
        }
    }

    private func coverageDetail(_ row: ExamSprintCoverage) -> String {
        if row.available == 0 { return "题目待补 · 未覆盖" }
        if row.attempts == 0 { return "可出 \(row.available) 题 · 本轮未测" }
        return "答 \(row.attempts) 题 · 对 \(row.correct) · 错 \(row.wrong)"
    }

    private func coverageStatus(_ row: ExamSprintCoverage) -> String {
        if row.available == 0 { return "待补" }
        if row.attempts == 0 { return "未测" }
        if row.wrong > 0 { return "仍薄弱" }
        return "已掌握"
    }

    private func coverageTone(_ row: ExamSprintCoverage) -> LSTagTone {
        if row.available == 0 { return .cold }
        if row.attempts == 0 { return .ghost }
        return row.wrong > 0 ? .red : .cold
    }

    // MARK: 轮次记录

    private func roundHistory(_ sprint: ExamSprint) -> some View {
        Group {
            if sprint.rounds.count > 1 {
                LSSection(index: "09", title: "轮次记录", trailing: "\(sprint.rounds.count) 轮")
                DSCard(padding: DS.Spacing.control) {
                    VStack(spacing: 0) {
                        ForEach(sprint.rounds.sorted { $0.index > $1.index }) { round in
                            HStack(spacing: DS.Spacing.sm) {
                                Text("R\(round.index)")
                                    .font(DS.Typography.micro.monospaced().weight(.semibold))
                                    .foregroundStyle(DS.Palette.text5)
                                    .frame(width: 26, alignment: .leading)
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    Text(round.focusText + " · \(round.count) 题")
                                        .font(DS.Typography.small)
                                        .foregroundStyle(DS.Palette.text2)
                                    Text(round.submitted ? "对 \(round.correct) · 错 \(round.wrong)" : "未交卷")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(round.submitted ? DS.Palette.text5 : DS.Palette.warning)
                                }
                                Spacer()
                            }
                            .padding(.vertical, DS.Spacing.sm)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(DS.Palette.separator).frame(height: 1)
                            }
                        }
                    }
                }
            }
        }
    }

    private func pointDesc(_ id: String) -> String? {
        store.sprint?.overview.points.first(where: { $0.id == id })?.desc
    }

    private func emptySuffix(_ round: ExamSprintRound) -> String {
        round.emptyPoints.isEmpty ? "" : " · \(round.emptyPoints.count) 个考点题目待补"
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
}
