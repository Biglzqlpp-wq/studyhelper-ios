import Foundation

// MARK: - 每日三题数据契约

struct DailyThreeOption: Codable, Equatable, Identifiable {
    var k: String
    var v: String
    var id: String { k + "|" + v }
}

///  daily3 自己保存完整题目，避免把 ExamQuestion 的兼容解码逻辑复制进存档。
struct DailyThreeQuestion: Codable, Equatable, Identifiable {
    var id: String
    var subject: String
    var type: String
    var stem: String
    var options: [DailyThreeOption]
    var answer: String
    var analysis: String
    var difficulty: Int?
    var knowledge: [String]
    var node: String

    init(id: String,
         subject: String,
         type: String,
         stem: String,
         options: [DailyThreeOption],
         answer: String,
         analysis: String,
         difficulty: Int?,
         knowledge: [String],
         node: String = "") {
        self.id = id
        self.subject = subject
        self.type = type
        self.stem = stem
        self.options = options
        self.answer = answer
        self.analysis = analysis
        self.difficulty = difficulty
        self.knowledge = knowledge
        self.node = node
    }

    init(_ question: ExamQuestion, node: String = "") {
        self.init(id: question.id,
                  subject: question.subject ?? "",
                  type: question.type ?? "single",
                  stem: question.stem,
                  options: question.options.enumerated().map { index, option in
                      DailyThreeOption(k: option.k.isEmpty ? Self.optionKey(index) : option.k,
                                       v: option.v)
                  },
                  answer: question.answer ?? "",
                  analysis: question.analysis ?? "",
                  difficulty: question.difficulty,
                  knowledge: question.knowledge,
                  node: node)
    }

    private static func optionKey(_ index: Int) -> String {
        index < 26 ? String(UnicodeScalar(65 + index)!) : String(index + 1)
    }

    enum CodingKeys: String, CodingKey {
        case id, subject, type, stem, options, answer, analysis, difficulty, knowledge, node
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? "single"
        stem = (try? c.decodeIfPresent(String.self, forKey: .stem)) ?? ""
        options = (try? c.decodeIfPresent([DailyThreeOption].self, forKey: .options)) ?? []
        for index in options.indices where options[index].k.isEmpty {
            options[index].k = Self.optionKey(index)
        }
        answer = (try? c.decodeIfPresent(String.self, forKey: .answer)) ?? ""
        analysis = (try? c.decodeIfPresent(String.self, forKey: .analysis)) ?? ""
        difficulty = try? c.decodeIfPresent(Int.self, forKey: .difficulty)
        knowledge = (try? c.decodeIfPresent([String].self, forKey: .knowledge)) ?? []
        node = (try? c.decodeIfPresent(String.self, forKey: .node)) ?? ""
    }

    var typeLabel: String { ExamMistakeRecord.typeLabel(type) }
    var pointLabel: String { knowledge.first ?? "综合练习" }
    var isObjective: Bool {
        ["single", "multiple", "judge", "fill"].contains(type)
    }
    var canJudge: Bool { isObjective && !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct DailyThreeResult: Codable, Equatable {
    var given: String
    var correct: Bool
    var judgedAt: String
}

struct DailyThreeModelEvent: Codable, Equatable {
    var t: Int64
    var node: String
    var q: String
    var ok: Bool
    var src: String

    init(node: String, questionID: String, correct: Bool) {
        self.t = Int64(Date().timeIntervalSince1970 * 1000)
        self.node = node
        self.q = questionID
        self.ok = correct
        self.src = "daily"
    }

    var dictionary: [String: Any] {
        ["t": t, "node": node, "q": q, "ok": ok, "src": src]
    }
}

/// 当天进度随主存档同步；换天自动开新的一组，不覆盖历史错题与模型事件。
struct DailyThreeState: Codable, Equatable {
    var dateKey: String = ""
    var subject: String = ""
    var questions: [DailyThreeQuestion] = []
    var answers: [String: String] = [:]
    var results: [String: DailyThreeResult] = [:]
    var index: Int = 0
    var completed: Bool = false
    var source: String = ""
    var generatedAt: String = ""
    var recentIDs: [String] = []
    var pendingEvents: [DailyThreeModelEvent] = []

    var current: DailyThreeQuestion? {
        guard questions.indices.contains(index) else { return nil }
        return questions[index]
    }

    var correctCount: Int { results.values.filter(\.correct).count }
    var judgedCount: Int { results.count }
    var progress: Double {
        guard !questions.isEmpty else { return 0 }
        return Double(judgedCount) / Double(questions.count)
    }
}

struct DailyThreeCache: Codable, Equatable {
    var subjects: [String: [DailyThreeQuestion]] = [:]
}

struct DailyThreeExamDataset: Decodable {
    var items: [DailyThreeQuestion]
}

struct DailyModelPick: Decodable, Equatable {
    var id: String
    var subject: String
    var node: String
    var pExpect: Double
    var score: Double
    var stem: String

    enum CodingKeys: String, CodingKey {
        case id, subject, node, pExpect, score, stem
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        node = (try? c.decodeIfPresent(String.self, forKey: .node)) ?? ""
        pExpect = (try? c.decodeIfPresent(Double.self, forKey: .pExpect)) ?? 0
        score = (try? c.decodeIfPresent(Double.self, forKey: .score)) ?? 0
        stem = (try? c.decodeIfPresent(String.self, forKey: .stem)) ?? ""
    }
}

struct DailyModelPickResponse: Decodable {
    var ok: Bool
    var picks: [DailyModelPick]
    var error: String?

    enum CodingKeys: String, CodingKey { case ok, picks, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        picks = (try? c.decodeIfPresent([DailyModelPick].self, forKey: .picks)) ?? []
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct DailyModelEventResponse: Decodable {
    var ok: Bool
    var error: String?
}

// MARK: - 本地选题与判分

@MainActor
enum DailyThreeSupport {
    static let subjectOrder = ["语文", "数学", "英语", "物理", "化学", "生物", "地理", "政治", "历史"]

    static func todayKey() -> String { TaskDate.dayKey(for: Date()) }

    /// 首页同步显示今天要练的科目：掌握度低、未解决错题多、成绩占比低的科目优先。
    static func preferredSubject(store: LocalStore) -> String {
        if let saved = DailyThreePersistence.load(store: store), saved.dateKey == todayKey() {
            if !saved.subject.isEmpty { return saved.subject }
        }

        var score: [String: Double] = [:]
        if let payload = decode(KnowledgeMasteryPayload.self, store.rawValue(forKey: KnowledgeStore.masteryKey)) {
            for (key, entry) in payload.map where entry.v <= 1 {
                guard let code = key.split(separator: ":").first,
                      let subjectName = subjectName(serverCode: String(code)) else { continue }
                score[subjectName, default: 0] += Double(3 - entry.v) * 2
            }
        }

        for row in ExamMistakeStore.records(from: store) where !row.mastered {
            score[row.subjectText, default: 0] += 4
        }

        if let placement = decode(PlacementDocument.self, store.rawValue(forKey: PlacementStore.storageKey)) {
            for row in placement.records where row.syncState != "deleted" && row.fullScore > 0 {
                let ratio = min(1, max(0, row.score / row.fullScore))
                if ratio < 0.75 {
                    score[row.subject, default: 0] += (0.75 - ratio) * 12
                }
            }
        }

        let ranked = Self.subjectOrder.sorted { lhs, rhs in
            let left = score[lhs] ?? 0
            let right = score[rhs] ?? 0
            if left == right { return Self.subjectOrder.firstIndex(of: lhs)! < Self.subjectOrder.firstIndex(of: rhs)! }
            return left > right
        }
        return ranked.first(where: { (score[$0] ?? 0) > 0 }) ?? "数学"
    }

    static func candidates(store: LocalStore) -> [String] {
        let preferred = preferredSubject(store: store)
        return [preferred] + subjectOrder.filter { $0 != preferred }
    }

    static func cachedPoints(store: LocalStore, subject: String) -> [KnowledgePoint] {
        decode(KnowledgeCachePayload.self, store.rawValue(forKey: KnowledgeStore.pointsKey))?.subjects[subject] ?? []
    }

    static func weakKnowledgeNames(store: LocalStore, subject: String) -> Set<String> {
        var names = Set<String>()
        let code = KnowledgeSubject(rawValue: subject)?.serverCode ?? subject
        let mastery = decode(KnowledgeMasteryPayload.self, store.rawValue(forKey: KnowledgeStore.masteryKey))?.map ?? [:]
        for point in cachedPoints(store: store, subject: subject) {
            let key = point.id.contains(":") ? point.id : "\(code):\(point.id)"
            if (mastery[key]?.v ?? 0) <= 1 { names.insert(point.name) }
        }
        for row in ExamMistakeStore.records(from: store) where !row.mastered && row.subjectText == subject {
            names.insert(row.pointText)
        }
        return names
    }

    /// 在线推荐不可用时，用薄弱知识点 + 当天稳定随机排序补足，保证同一天重开顺序不变。
    @discardableResult
    static func selectLocal(_ pool: [DailyThreeQuestion],
                            subject: String,
                            weakNames: Set<String>,
                            recentIDs: [String],
                            day: String,
                            count: Int = 3) -> [DailyThreeQuestion] {
        var seen = Set<String>()
        let rows = pool.filter { row in
            guard row.canJudge, !row.id.isEmpty, seen.insert(row.id).inserted else { return false }
            return row.subject.isEmpty || row.subject == subject
        }
        let recent = Set(recentIDs)
        let loweredWeak = Set(weakNames.map { $0.lowercased() })
        return rows.sorted { lhs, rhs in
            let leftWeak = lhs.knowledge.contains { loweredWeak.contains($0.lowercased()) }
            let rightWeak = rhs.knowledge.contains { loweredWeak.contains($0.lowercased()) }
            if leftWeak != rightWeak { return leftWeak }
            let leftRecent = recent.contains(lhs.id)
            let rightRecent = recent.contains(rhs.id)
            if leftRecent != rightRecent { return !leftRecent }
            let leftHash = stableHash(lhs.id + "|" + day) % 100_000
            let rightHash = stableHash(rhs.id + "|" + day) % 100_000
            if leftHash == rightHash { return lhs.id < rhs.id }
            return leftHash < rightHash
        }.prefix(count).map { $0 }
    }

    static func isCorrect(_ question: DailyThreeQuestion, given: String) -> Bool {
        let answer = question.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = given.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty, !value.isEmpty else { return false }

        switch question.type {
        case "single", "multiple":
            let expected = Set(answer.uppercased().filter { "ABCDEFGH".contains($0) }.map(String.init))
            let actual = Set(value.uppercased().filter { "ABCDEFGH".contains($0) }.map(String.init))
            guard !expected.isEmpty else { return false }
            return expected == actual
        case "judge":
            let truthy: Set<String> = ["对", "正确", "t", "true", "√", "是"]
            return truthy.contains(answer.lowercased()) == truthy.contains(value.lowercased())
        default:
            let normalized = normalizeAnswer(value)
            return answer.components(separatedBy: CharacterSet(charactersIn: "|｜")).contains {
                let candidate = normalizeAnswer($0)
                return !candidate.isEmpty && candidate == normalized
            }
        }
    }

    static func normalizeAnswer(_ text: String) -> String {
        let scalars = text.unicodeScalars.map { scalar -> Unicode.Scalar in
            if scalar.value >= 0xFF01 && scalar.value <= 0xFF5E {
                return Unicode.Scalar(scalar.value - 0xFEE0) ?? scalar
            }
            return scalar
        }
        return String(String.UnicodeScalarView(scalars))
            .lowercased()
            .replacingOccurrences(of: "\\s", with: "", options: .regularExpression)
            .replacingOccurrences(of: "[，。、；;,．.]", with: "", options: .regularExpression)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ raw: Any?) -> T? {
        guard let raw, JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func subjectName(serverCode: String) -> String? {
        KnowledgeSubject.allCases.first { $0.serverCode == serverCode }?.rawValue
    }

    private static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 1469598103934665603
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return hash
    }
}

// MARK: - 主存档 / 本机缓存

@MainActor
enum DailyThreePersistence {
    static let key = "ios.daily3"

    static func load(store: LocalStore) -> DailyThreeState? {
        guard let raw = store.rawValue(forKey: key),
              JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw) else { return nil }
        return try? JSONDecoder().decode(DailyThreeState.self, from: data)
    }

    static func save(_ state: DailyThreeState, store: LocalStore) {
        guard let data = try? JSONEncoder().encode(state),
              let object = try? JSONSerialization.jsonObject(with: data) else { return }
        store.setRawValue(object, forKey: key)
    }

    private static func cacheKey(space: String) -> String {
        "studyhelper.daily3.cache.v1." + space
    }

    static func loadCache(space: String) -> DailyThreeCache {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(space: space)) else {
            return DailyThreeCache()
        }
        return (try? JSONDecoder().decode(DailyThreeCache.self, from: data)) ?? DailyThreeCache()
    }

    static func cache(_ questions: [DailyThreeQuestion], subject: String, space: String) {
        guard !subject.isEmpty, !questions.isEmpty else { return }
        var cache = loadCache(space: space)
        var seen = Set<String>()
        let rows = questions.filter { $0.canJudge && seen.insert($0.id).inserted }
        cache.subjects[subject] = Array(rows.prefix(20))
        // 只保留常考的七科 + 用户手动切过的科目，避免本机缓存无限增长。
        if cache.subjects.count > 9 {
            let keep = Set(DailyThreeSupport.subjectOrder.prefix(7))
            cache.subjects = cache.subjects.filter { keep.contains($0.key) || $0.key == subject }
        }
        if let data = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(data, forKey: cacheKey(space: space))
        }
    }
}
