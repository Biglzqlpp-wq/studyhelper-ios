import Foundation
import Combine

/// 每日三题：在线优先 BKT/Elo 推荐，断网退回本机 20 题缓存。
/// 当天进度、待上报学习事件随主存档同步；题库缓存按账号空间隔离。
@MainActor
final class DailyThreeStore: ObservableObject {
    static let shared = DailyThreeStore()

    @Published private(set) var state: DailyThreeState?
    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published private(set) var sourceLabel: String = ""

    private weak var store: LocalStore?
    private weak var sync: SyncEngine?
    private var client: APIClient?
    private var poolMemo: [String: [DailyThreeQuestion]] = [:]

    init() {}

    func prepare(store: LocalStore, sync: SyncEngine) {
        self.store = store
        self.sync = sync
        reload()
    }

    func reload() {
        guard let store else { return }
        poolMemo.removeAll()
        let saved = DailyThreePersistence.load(store: store)
        if let saved, saved.dateKey == DailyThreeSupport.todayKey() {
            state = saved
            sourceLabel = saved.source
        } else {
            state = nil
            sourceLabel = ""
        }
    }

    /// 进入页面时调用；同一天已开局则续做，不重复抽题。
    func start(subject: String? = nil, force: Bool = false) async {
        guard !loading else { return }
        guard let store, let sync else { return }
        let today = DailyThreeSupport.todayKey()
        // 用户手动选科时只练该科；自动推荐才按薄弱度回退其他科目。
        let candidates = subject.map { [$0] } ?? DailyThreeSupport.candidates(store: store)

        if !force, let saved = DailyThreePersistence.load(store: store), saved.dateKey == today {
            state = saved
            sourceLabel = saved.source
            if !saved.questions.isEmpty {
                if let client = await sync.activeClient() {
                    self.client = client
                    await retryPendingEvents(client: client)
                }
                return
            }
        }

        loading = true
        errorText = nil
        defer { loading = false }

        let previous = DailyThreePersistence.load(store: store)
        var draft = DailyThreeState()
        draft.dateKey = today
        draft.recentIDs = previous?.recentIDs ?? []
        draft.subject = subject ?? previous?.subject ?? ""
        if draft.subject.isEmpty { draft.subject = DailyThreeSupport.preferredSubject(store: store) }

        let onlineClient = await sync.activeClient()
        client = onlineClient
        var lastFailure: String?

        if let onlineClient {
            await retryPendingEvents(client: onlineClient)
            for candidate in candidates.prefix(3) {
                do {
                    let picks = try await onlineClient.modelPick(subject: candidate, count: 3)
                    guard !picks.isEmpty else { continue }
                    let pool = try await onlinePool(client: onlineClient, subject: candidate, store: store)
                    let recommended = await hydrate(picks: picks, pool: pool,
                                                    client: onlineClient, store: store)
                        .filter { $0.canJudge && !$0.id.isEmpty }
                    let local = DailyThreeSupport.selectLocal(
                        pool,
                        subject: candidate,
                        weakNames: DailyThreeSupport.weakKnowledgeNames(store: store, subject: candidate),
                        recentIDs: draft.recentIDs,
                        day: today,
                        count: max(0, 3 - recommended.count)
                    )
                    var seen = Set<String>()
                    var selected = Array((recommended + local)
                        .filter { seen.insert($0.id).inserted }
                        .prefix(3))

                    // 本地补足的题也尽量补解析；接口失败时保留原题，不阻塞三题开局。
                    for index in selected.indices where selected[index].analysis.isEmpty {
                        if let enriched = try? await enrich(selected[index], client: onlineClient) {
                            selected[index] = enriched
                        }
                    }

                    // 每日三题保持固定题量；在线推荐缺题时继续找下一科或退回缓存。
                    guard selected.count == 3 else {
                        lastFailure = "\(candidate) 目前只能凑齐 \(selected.count) 道可判分题，正在尝试其他科目。"
                        continue
                    }
                    draft.subject = candidate
                    draft.questions = selected.map { question in
                        var normalized = question
                        if normalized.subject.isEmpty { normalized.subject = candidate }
                        return normalized
                    }
                    draft.source = recommended.isEmpty
                        ? "在线题库 · 薄弱补足"
                        : (recommended.count >= 3 ? "服务端自适应" : "自适应 + 薄弱补足")
                    draft.generatedAt = Self.stamp()
                    DailyThreePersistence.cache(selected + pool, subject: candidate, space: store.spaceID)
                    finish(draft, store: store)
                    return
                } catch {
                    lastFailure = Self.describe(error)
                    if case APIError.unauthorized = error { break }
                    if case APIError.forbidden = error { break }
                }
            }
        }

        // 离线：先找已同步的完整科目题库，再找每日三题专用 20 题缓存。
        for candidate in candidates {
            let pool = offlinePool(subject: candidate, store: store)
            let selected = DailyThreeSupport.selectLocal(
                pool,
                subject: candidate,
                weakNames: DailyThreeSupport.weakKnowledgeNames(store: store, subject: candidate),
                recentIDs: draft.recentIDs,
                day: today
            )
            if selected.count >= 3 {
                draft.subject = candidate
                draft.questions = selected.map { question in
                    var normalized = question
                    if normalized.subject.isEmpty { normalized.subject = candidate }
                    return normalized
                }
                draft.source = "本地缓存 · 优先薄弱知识点"
                draft.generatedAt = Self.stamp()
                finish(draft, store: store)
                return
            }
            if !selected.isEmpty { lastFailure = "当前离线缓存只有 \(selected.count) 道可判分题，联网后可补齐 3 题。" }
        }

        state = nil
        errorText = lastFailure ?? "当前没有可用的三题缓存。连接服务端后会自动同步每科 20 题。"
    }

    func restart(subject: String) async {
        await start(subject: subject, force: true)
    }

    func retry() async {
        await start(force: false)
    }

    func updateAnswer(_ answer: String, questionID: String) {
        guard var draft = state, draft.results[questionID] == nil else { return }
        draft.answers[questionID] = answer
        state = draft
        save(draft)
    }

    func selectOption(_ option: DailyThreeOption, question: DailyThreeQuestion) {
        guard let draft = state, draft.results[question.id] == nil else { return }
        let key = option.k.isEmpty ? option.v : option.k
        let current = draft.answers[question.id] ?? ""
        if question.type == "multiple" {
            var selected = Set(current.uppercased().filter { "ABCDEFGH".contains($0) }.map(String.init))
            let normalized = key.uppercased()
            if selected.contains(normalized) { selected.remove(normalized) } else { selected.insert(normalized) }
            updateAnswer(selected.sorted().joined(), questionID: question.id)
        } else if question.type == "judge" {
            let value = option.v.isEmpty ? key : option.v
            updateAnswer(current == value ? "" : value, questionID: question.id)
        } else {
            updateAnswer(current == key ? "" : key, questionID: question.id)
        }
    }

    func isSelected(_ option: DailyThreeOption, question: DailyThreeQuestion) -> Bool {
        guard let answer = state?.answers[question.id], !answer.isEmpty else { return false }
        if question.type == "multiple" {
            let key = option.k.isEmpty ? option.v : option.k
            return answer.uppercased().filter { "ABCDEFGH".contains($0) }.map(String.init).contains(key.uppercased())
        }
        if question.type == "judge" {
            let value = option.v.isEmpty ? option.k : option.v
            return answer == value
        }
        let key = option.k.isEmpty ? option.v : option.k
        return answer == key
    }

    /// 立即判分、讲评、错题入库，并异位上报模型事件。
    func judgeCurrent() async {
        guard let store, let sync, var draft = state,
              let question = draft.current,
              draft.results[question.id] == nil else { return }
        let given = (draft.answers[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !given.isEmpty else {
            errorText = "先作答，再看解析。"
            return
        }
        guard question.canJudge else {
            errorText = "这道题暂缺可判分答案，已跳过自动判分。"
            return
        }

        errorText = nil
        let correct = DailyThreeSupport.isCorrect(question, given: given)
        draft.results[question.id] = DailyThreeResult(given: given,
                                                       correct: correct,
                                                       judgedAt: Self.stamp())
        let node = eventNode(question, store: store)
        if !node.isEmpty {
            draft.pendingEvents.append(DailyThreeModelEvent(node: node,
                                                            questionID: question.id,
                                                            correct: correct))
        }
        let knowledgeIds = node.isEmpty ? question.knowledge : [node]
        if let p0Event = LearningEventV1.answer(
            questionId: question.id,
            subject: question.subject,
            knowledgeIds: knowledgeIds,
            evidence: correct ? .independentCorrect : .independentIncorrect,
            result: correct ? "correct" : "incorrect"
        ) {
            LearningEventStore.shared.record(p0Event, enqueueReviewEvidence: false)
        }
        if !correct {
            ExamMistakeStore.recordDaily(question, given: given, in: store)
        }
        state = draft
        save(draft)

        if let client = await sync.activeClient() {
            self.client = client
            await retryPendingEvents(client: client)
        }
    }

    func advance() {
        guard var draft = state, let question = draft.current, draft.results[question.id] != nil else { return }
        if draft.index < draft.questions.count - 1 {
            draft.index += 1
        } else {
            draft.completed = true
            draft.recentIDs = Array(Set(draft.recentIDs + draft.questions.map(\.id))).suffix(30)
        }
        state = draft
        save(draft)
    }

    func go(to index: Int) {
        guard let draft = state else { return }
        var next = draft
        next.index = min(max(0, index), max(0, next.questions.count - 1))
        state = next
        save(next)
    }

    // MARK: - 在线补题

    private func hydrate(picks: [DailyModelPick],
                         pool: [DailyThreeQuestion],
                         client: APIClient,
                         store: LocalStore) async -> [DailyThreeQuestion] {
        var output: [DailyThreeQuestion] = []
        for pick in picks {
            if var question = pool.first(where: { $0.id == pick.id }) {
                question.node = pick.node
                if question.analysis.isEmpty {
                    question = (try? await enrich(question, client: client)) ?? question
                }
                output.append(question)
                continue
            }

            let names = knowledgeNames(node: pick.node, subject: pick.subject, store: store)
            var found: DailyThreeQuestion?
            for name in names {
                if let question = try? await fetchQuestion(id: pick.id, point: name, client: client) {
                    found = question
                    break
                }
            }
            if var question = found {
                question.node = pick.node
                output.append(question)
            }
        }
        return output
    }

    private func enrich(_ question: DailyThreeQuestion, client: APIClient) async throws -> DailyThreeQuestion {
        for name in question.knowledge.prefix(3) {
            if let full = try? await fetchQuestion(id: question.id, point: name, client: client) {
                var copy = full
                copy.node = question.node
                return copy
            }
        }
        throw APIError.badPayload
    }

    private func fetchQuestion(id: String, point: String, client: APIClient) async throws -> DailyThreeQuestion {
        let response = try await client.examByKnowledge(point: point, limit: 200)
        guard let question = response.questions.first(where: { $0.id == id }) else {
            throw APIError.badPayload
        }
        return DailyThreeQuestion(question)
    }

    private func onlinePool(client: APIClient, subject: String, store: LocalStore) async throws -> [DailyThreeQuestion] {
        if let memo = poolMemo[subject], !memo.isEmpty { return memo }
        var pool = contentPool(subject: subject)
        if pool.filter(\.canJudge).count < 3 {
            let response = try await client.examBank(subject: subject, limit: 2000)
            guard response.ok else { throw APIError.server(response.error ?? "题库加载失败") }
            pool = response.rows.map { DailyThreeQuestion($0) }
        }
        poolMemo[subject] = pool
        DailyThreePersistence.cache(pool, subject: subject, space: store.spaceID)
        return pool
    }

    private func offlinePool(subject: String, store: LocalStore) -> [DailyThreeQuestion] {
        if let memo = poolMemo[subject], !memo.isEmpty { return memo }
        let content = contentPool(subject: subject)
        let cached = DailyThreePersistence.loadCache(space: store.spaceID).subjects[subject] ?? []
        var seen = Set<String>()
        let merged = (cached + content).filter { seen.insert($0.id).inserted }
        poolMemo[subject] = merged
        return merged
    }

    private func contentPool(subject: String) -> [DailyThreeQuestion] {
        guard let data = ContentCache.shared.data(for: "exam." + subject),
              let payload = try? JSONDecoder().decode(DailyThreeExamDataset.self, from: data) else {
            return []
        }
        return payload.items
    }

    private func knowledgeNames(node: String, subject: String, store: LocalStore) -> [String] {
        let suffix = node.split(separator: ":").last.map(String.init) ?? node
        return DailyThreeSupport.cachedPoints(store: store, subject: subject).compactMap { point in
            if point.id == node || point.id == suffix || node.hasSuffix(":" + point.id) {
                return point.name
            }
            return nil
        }
    }

    /// 模型事件必须使用稳定的「科目代码:考点 ID」；只有考点名称时先反查 ID。
    private func eventNode(_ question: DailyThreeQuestion, store: LocalStore) -> String {
        let raw = question.node.isEmpty ? question.knowledge.first ?? "" : question.node
        guard !raw.isEmpty else { return "" }
        if raw.contains(":") { return raw }

        let code = KnowledgeSubject(rawValue: question.subject)?.serverCode ?? ""
        guard !code.isEmpty else { return "" }
        if let point = DailyThreeSupport.cachedPoints(store: store, subject: question.subject)
            .first(where: { $0.id == raw || $0.name == raw }) {
            return "\(code):\(point.id)"
        }
        return ""
    }

    // MARK: - 事件重试

    private func retryPendingEvents(client: APIClient) async {
        guard let store else { return }
        let original = state ?? DailyThreePersistence.load(store: store)
        guard let original, !original.pendingEvents.isEmpty else { return }
        var pending: [DailyThreeModelEvent] = []
        for event in original.pendingEvents {
            do { try await client.modelEvent(event) } catch { pending.append(event) }
        }

        // 网络等待期间用户可能已作答或换题，只合并事件队列，不能回写旧整份进度。
        if var current = state {
            current.pendingEvents = pending
            state = current
            save(current)
        } else {
            var saved = original
            saved.pendingEvents = pending
            save(saved)
        }
    }

    // MARK: - 状态

    private func finish(_ draft: DailyThreeState, store: LocalStore) {
        var next = draft
        // 抽题期间可能已补报旧事件；开局只继承最新队列，不恢复已上报事件。
        next.pendingEvents = state?.pendingEvents
            ?? DailyThreePersistence.load(store: store)?.pendingEvents
            ?? []
        state = next
        sourceLabel = next.source
        save(next)
    }

    private func save(_ draft: DailyThreeState) {
        guard let store else { return }
        DailyThreePersistence.save(draft, store: store)
    }

    private static func stamp() -> String { TaskDate.stampFormatter.string(from: Date()) }

    private static func describe(_ error: Error) -> String {
        if let api = error as? APIError { return api.localizedDescription }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return "网络不可用或服务端未响应" }
        return ns.localizedDescription
    }
}
