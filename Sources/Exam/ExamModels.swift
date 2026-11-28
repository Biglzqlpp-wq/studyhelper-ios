import Foundation

// MARK: - 题库 / 试卷模型
// 对应服务端 D:\StudyHelper\outputs\网页版\exam-api.ps1 的实际字段。
// 题库里的 knowledge 可能是数组也可能是单个字符串（历史数据），这里统一容错。

struct ExamState: Decodable {
    struct Subject: Decodable, Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    struct PaperRow: Decodable, Identifiable {
        let id: String
        let title: String
        let subject: String
        let created: String
        let totalScore: Int
        let count: Int
    }

    let ok: Bool
    let bound: Bool
    let bindName: String?
    let bankCount: Int
    let subjects: [Subject]
    let papers: [PaperRow]

    enum CodingKeys: String, CodingKey {
        case ok, bound, bindName, bankCount, subjects, papers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        bound = (try? c.decodeIfPresent(Bool.self, forKey: .bound)) ?? false
        bindName = try? c.decodeIfPresent(String.self, forKey: .bindName)
        bankCount = (try? c.decodeIfPresent(Int.self, forKey: .bankCount)) ?? 0
        subjects = (try? c.decodeIfPresent([Subject].self, forKey: .subjects)) ?? []
        papers = (try? c.decodeIfPresent([PaperRow].self, forKey: .papers)) ?? []
    }
}

struct ExamOption: Codable, Identifiable {
    let k: String
    let v: String
    var id: String { k + v }

    enum CodingKeys: String, CodingKey { case k, v }

    init(k: String, v: String) {
        self.k = k
        self.v = v
    }

    init(from decoder: Decoder) throws {
        // 少数历史题目的 options 是纯字符串，没有 k/v。
        if let single = try? decoder.singleValueContainer(),
           let text = try? single.decode(String.self) {
            k = ""
            v = text
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        k = (try? c.decodeIfPresent(String.self, forKey: .k)) ?? ""
        v = (try? c.decodeIfPresent(String.self, forKey: .v)) ?? ""
    }
}

struct ExamQuestion: Decodable, Identifiable {
    let id: String
    let subject: String?
    let type: String?
    let stem: String
    let options: [ExamOption]
    let answer: String?
    let analysis: String?
    let difficulty: Int?
    let knowledge: [String]

    enum CodingKeys: String, CodingKey {
        case id, subject, type, stem, options, answer, analysis, difficulty, knowledge
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        subject = try? c.decodeIfPresent(String.self, forKey: .subject)
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        stem = (try? c.decodeIfPresent(String.self, forKey: .stem)) ?? ""
        options = (try? c.decodeIfPresent([ExamOption].self, forKey: .options)) ?? []
        answer = try? c.decodeIfPresent(String.self, forKey: .answer)
        analysis = try? c.decodeIfPresent(String.self, forKey: .analysis)
        difficulty = try? c.decodeIfPresent(Int.self, forKey: .difficulty)
        knowledge = ExamQuestion.decodeStringList(c, forKey: .knowledge)
    }

    static func decodeStringList(_ c: KeyedDecodingContainer<CodingKeys>,
                                 forKey key: CodingKeys) -> [String] {
        if let list = (try? c.decodeIfPresent([String].self, forKey: key)) ?? nil {
            return list.filter { !$0.isEmpty }
        }
        if let single = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil, !single.isEmpty {
            return [single]
        }
        return []
    }

    var typeLabel: String {
        switch type {
        case "single": return "单选"
        case "multiple": return "多选"
        case "judge": return "判断"
        case "fill": return "填空"
        case "solve": return "解答"
        case "solution": return "解答"
        default: return type ?? "试题"
        }
    }

    var hasAnswer: Bool {
        !(answer ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct ExamBankResponse: Decodable {
    let ok: Bool
    let total: Int
    let rows: [ExamQuestion]
    let error: String?

    enum CodingKeys: String, CodingKey { case ok, total, rows, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0
        rows = (try? c.decodeIfPresent([ExamQuestion].self, forKey: .rows)) ?? []
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct ExamKnowledgeResponse: Decodable {
    let ok: Bool
    let point: String?
    let count: Int?
    let questions: [ExamQuestion]
    let error: String?

    enum CodingKeys: String, CodingKey { case ok, point, count, questions, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        point = try? c.decodeIfPresent(String.self, forKey: .point)
        count = try? c.decodeIfPresent(Int.self, forKey: .count)
        questions = (try? c.decodeIfPresent([ExamQuestion].self, forKey: .questions)) ?? []
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct ExamPaper: Codable, Identifiable {
    let id: String
    let title: String
    let subject: String
    let created: String?
    let minutes: Int?
    let totalScore: Int?
    let sections: [ExamSection]
    let note: String?

    enum CodingKeys: String, CodingKey {
        case id, title, subject, created, minutes, totalScore, sections, note
    }

    init(id: String, title: String, subject: String, created: String? = nil,
         minutes: Int? = nil, totalScore: Int? = nil, sections: [ExamSection],
         note: String? = nil) {
        self.id = id
        self.title = title
        self.subject = subject
        self.created = created
        self.minutes = minutes
        self.totalScore = totalScore
        self.sections = sections
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "未命名试卷"
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        created = try? c.decodeIfPresent(String.self, forKey: .created)
        minutes = try? c.decodeIfPresent(Int.self, forKey: .minutes)
        totalScore = try? c.decodeIfPresent(Int.self, forKey: .totalScore)
        sections = (try? c.decodeIfPresent([ExamSection].self, forKey: .sections)) ?? []
        note = try? c.decodeIfPresent(String.self, forKey: .note)
    }

    var allQuestions: [ExamPaperQuestion] {
        sections.flatMap { $0.questions }
    }

    var questionCount: Int { allQuestions.count }
}

struct ExamSection: Codable, Identifiable {
    let title: String
    let questions: [ExamPaperQuestion]

    var id: String { title + "#\(questions.count)" }

    enum CodingKeys: String, CodingKey { case title, questions }

    init(title: String, questions: [ExamPaperQuestion]) {
        self.title = title
        self.questions = questions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "试题"
        questions = (try? c.decodeIfPresent([ExamPaperQuestion].self, forKey: .questions)) ?? []
    }
}

struct ExamPaperQuestion: Codable, Identifiable {
    let no: Int
    let id: String
    let type: String
    let stem: String
    let options: [ExamOption]
    let score: Int

    enum CodingKeys: String, CodingKey { case no, id, type, stem, options, score }

    init(no: Int, id: String, type: String, stem: String, options: [ExamOption], score: Int) {
        self.no = no
        self.id = id
        self.type = type
        self.stem = stem
        self.options = options
        self.score = score
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        no = (try? c.decodeIfPresent(Int.self, forKey: .no)) ?? 0
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? ""
        stem = (try? c.decodeIfPresent(String.self, forKey: .stem)) ?? ""
        options = (try? c.decodeIfPresent([ExamOption].self, forKey: .options)) ?? []
        score = (try? c.decodeIfPresent(Int.self, forKey: .score)) ?? 0
    }
}

struct ExamGenerateResponse: Decodable {
    let ok: Bool
    let paper: ExamPaper?
    let error: String?
    let note: String?

    enum CodingKeys: String, CodingKey { case ok, paper, error, note }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        paper = try? c.decodeIfPresent(ExamPaper.self, forKey: .paper)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
    }
}

// MARK: - 智能组卷模型

/// GET /api/exam/points：考点清单与题量。empty = true 的考点界面标「题目待补」。
struct ExamPointOverview: Decodable {
    struct Row: Decodable, Identifiable {
        let id: String
        let name: String
        let chapterName: String
        let count: Int
        let empty: Bool

        enum CodingKeys: String, CodingKey { case id, name, chapterName, count, empty }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名考点"
            chapterName = (try? c.decodeIfPresent(String.self, forKey: .chapterName)) ?? ""
            count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
            empty = (try? c.decodeIfPresent(Bool.self, forKey: .empty)) ?? (count == 0)
        }
    }

    let ok: Bool
    let subject: String
    let total: Int
    let withQuestions: Int
    let emptyCount: Int
    let points: [Row]
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, subject, total, withQuestions, emptyCount, points, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0
        withQuestions = (try? c.decodeIfPresent(Int.self, forKey: .withQuestions)) ?? 0
        emptyCount = (try? c.decodeIfPresent(Int.self, forKey: .emptyCount)) ?? 0
        points = (try? c.decodeIfPresent([Row].self, forKey: .points)) ?? []
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

/// GET /api/exam/blueprints：默认蓝图（内置）+ 用户蓝图。
struct ExamBlueprint: Decodable, Identifiable {
    let id: String
    let name: String
    let subject: String
    let minutes: Int
    let totalScore: Int
    let count: Int
    let builtin: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, subject, minutes, totalScore, count, builtin
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名蓝图"
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        minutes = (try? c.decodeIfPresent(Int.self, forKey: .minutes)) ?? 0
        totalScore = (try? c.decodeIfPresent(Int.self, forKey: .totalScore)) ?? 0
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
        builtin = (try? c.decodeIfPresent(Bool.self, forKey: .builtin)) ?? false
    }
}

struct ExamBlueprintList: Decodable {
    let ok: Bool
    let total: Int
    let rows: [ExamBlueprint]
    let error: String?

    enum CodingKeys: String, CodingKey { case ok, total, rows, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0
        rows = (try? c.decodeIfPresent([ExamBlueprint].self, forKey: .rows)) ?? []
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

/// 组卷报告：覆盖、空考点、放宽次数、AI 降级原因。
struct ExamSmartReport: Decodable {
    struct Coverage: Decodable, Identifiable {
        let pointId: String
        let name: String
        let count: Int
        var id: String { pointId.isEmpty ? name : pointId }
    }

    struct EmptyPoint: Decodable, Identifiable {
        let pointId: String
        let name: String
        let reason: String
        var id: String { pointId.isEmpty ? name : pointId }
    }

    struct Relaxed: Decodable {
        let difficulty: Int
        let type: Int
        let unassigned: Int
    }

    struct BlueprintInfo: Decodable {
        let id: String
        let name: String
        let widened: Int
        let totalScore: Int
        let missingPoints: [String]

        enum CodingKeys: String, CodingKey {
            case id, name, widened, totalScore, missingPoints
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            widened = (try? c.decodeIfPresent(Int.self, forKey: .widened)) ?? 0
            totalScore = (try? c.decodeIfPresent(Int.self, forKey: .totalScore)) ?? 0
            missingPoints = (try? c.decodeIfPresent([String].self, forKey: .missingPoints)) ?? []
        }
    }

    let subject: String
    let requested: Int
    let filled: Int
    let coverageCount: Int
    let emptyCount: Int
    let coverage: [Coverage]
    let emptyPoints: [EmptyPoint]
    let relaxed: Relaxed?
    let blueprint: BlueprintInfo?
    let scope: String
    let reviewSkipped: Int
    let qualityDropped: Int

    enum CodingKeys: String, CodingKey {
        case subject, requested, filled, coverageCount, emptyCount
        case coverage, emptyPoints, relaxed, blueprint, scope
        case reviewSkipped, qualityDropped
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        requested = (try? c.decodeIfPresent(Int.self, forKey: .requested)) ?? 0
        filled = (try? c.decodeIfPresent(Int.self, forKey: .filled)) ?? 0
        coverageCount = (try? c.decodeIfPresent(Int.self, forKey: .coverageCount)) ?? 0
        emptyCount = (try? c.decodeIfPresent(Int.self, forKey: .emptyCount)) ?? 0
        coverage = (try? c.decodeIfPresent([Coverage].self, forKey: .coverage)) ?? []
        emptyPoints = (try? c.decodeIfPresent([EmptyPoint].self, forKey: .emptyPoints)) ?? []
        relaxed = try? c.decodeIfPresent(Relaxed.self, forKey: .relaxed)
        blueprint = try? c.decodeIfPresent(BlueprintInfo.self, forKey: .blueprint)
        scope = (try? c.decodeIfPresent(String.self, forKey: .scope)) ?? "subject"
        reviewSkipped = (try? c.decodeIfPresent(Int.self, forKey: .reviewSkipped)) ?? 0
        qualityDropped = (try? c.decodeIfPresent(Int.self, forKey: .qualityDropped)) ?? 0
    }
}

struct ExamSmartAI: Decodable {
    let requested: Bool
    let used: Bool
    let mode: String
    let model: String
    let reason: String

    enum CodingKeys: String, CodingKey { case requested, used, mode, model, reason }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        requested = (try? c.decodeIfPresent(Bool.self, forKey: .requested)) ?? false
        used = (try? c.decodeIfPresent(Bool.self, forKey: .used)) ?? false
        mode = (try? c.decodeIfPresent(String.self, forKey: .mode)) ?? "local"
        model = (try? c.decodeIfPresent(String.self, forKey: .model)) ?? ""
        reason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? ""
    }
}

struct ExamSmartResponse: Decodable {
    let ok: Bool
    let paper: ExamPaper?
    let report: ExamSmartReport?
    let ai: ExamSmartAI?
    let error: String?

    enum CodingKeys: String, CodingKey { case ok, paper, report, ai, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        paper = try? c.decodeIfPresent(ExamPaper.self, forKey: .paper)
        report = try? c.decodeIfPresent(ExamSmartReport.self, forKey: .report)
        ai = try? c.decodeIfPresent(ExamSmartAI.self, forKey: .ai)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

// MARK: - 单元讲评模型

/// GET /api/exam/units：服务端按考点图 chapters 推导出的单元列表。
struct ExamUnit: Decodable, Identifiable {
    let id: String
    let name: String
    let order: Int
    let pointCount: Int
    let attempts: Int
    let correct: Int
    let accuracy: Double
    let hasData: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, order, pointCount, attempts, correct, accuracy, hasData
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名单元"
        order = (try? c.decodeIfPresent(Int.self, forKey: .order)) ?? 0
        pointCount = (try? c.decodeIfPresent(Int.self, forKey: .pointCount)) ?? 0
        attempts = (try? c.decodeIfPresent(Int.self, forKey: .attempts)) ?? 0
        correct = (try? c.decodeIfPresent(Int.self, forKey: .correct)) ?? 0
        accuracy = (try? c.decodeIfPresent(Double.self, forKey: .accuracy)) ?? 0
        hasData = (try? c.decodeIfPresent(Bool.self, forKey: .hasData)) ?? (attempts > 0)
    }

    var accuracyText: String { "\(Int((accuracy * 100).rounded()))%" }
}

struct ExamUnitList: Decodable {
    let ok: Bool
    let subject: String
    let total: Int
    let rows: [ExamUnit]
    let error: String?

    enum CodingKeys: String, CodingKey { case ok, subject, total, rows, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0
        rows = (try? c.decodeIfPresent([ExamUnit].self, forKey: .rows)) ?? []
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

struct ExamUnitKnowledgePoint: Decodable, Identifiable {
    let id: String
    let name: String
    let desc: String
    let pre: [String]

    enum CodingKeys: String, CodingKey { case id, name, desc, pre }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名考点"
        desc = (try? c.decodeIfPresent(String.self, forKey: .desc)) ?? ""
        pre = (try? c.decodeIfPresent([String].self, forKey: .pre)) ?? []
    }
}

struct ExamUnitMasteryPoint: Decodable, Identifiable {
    let id: String
    let name: String
    let desc: String
    let attempts: Int
    let correct: Int
    let wrong: Int
    let accuracy: Double
    let status: String
    let lastAt: String
    let trend: String
    let trendText: String
    let recentAccuracy: Double?
    let previousAccuracy: Double?
    let pre: [String]

    enum CodingKeys: String, CodingKey {
        case id, name, desc, attempts, correct, wrong, accuracy, status
        case lastAt, trend, trendText, recentAccuracy, previousAccuracy, pre
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名考点"
        desc = (try? c.decodeIfPresent(String.self, forKey: .desc)) ?? ""
        attempts = (try? c.decodeIfPresent(Int.self, forKey: .attempts)) ?? 0
        correct = (try? c.decodeIfPresent(Int.self, forKey: .correct)) ?? 0
        wrong = (try? c.decodeIfPresent(Int.self, forKey: .wrong)) ?? 0
        accuracy = (try? c.decodeIfPresent(Double.self, forKey: .accuracy)) ?? 0
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? (attempts == 0 ? "noData" : "ok")
        lastAt = (try? c.decodeIfPresent(String.self, forKey: .lastAt)) ?? ""
        trend = (try? c.decodeIfPresent(String.self, forKey: .trend)) ?? "none"
        trendText = (try? c.decodeIfPresent(String.self, forKey: .trendText)) ?? ""
        recentAccuracy = try? c.decodeIfPresent(Double.self, forKey: .recentAccuracy)
        previousAccuracy = try? c.decodeIfPresent(Double.self, forKey: .previousAccuracy)
        pre = (try? c.decodeIfPresent([String].self, forKey: .pre)) ?? []
    }

    var hasData: Bool { attempts > 0 }
    var accuracyText: String { hasData ? "\(Int((accuracy * 100).rounded()))%" : "暂无作答" }
}

struct ExamUnitMastery: Decodable {
    let points: [ExamUnitMasteryPoint]
    let attempts: Int
    let correct: Int
    let accuracy: Double
    let weakCount: Int
    let noDataCount: Int

    static let empty = ExamUnitMastery(points: [], attempts: 0, correct: 0,
                                       accuracy: 0, weakCount: 0, noDataCount: 0)

    init(points: [ExamUnitMasteryPoint], attempts: Int, correct: Int,
         accuracy: Double, weakCount: Int, noDataCount: Int) {
        self.points = points
        self.attempts = attempts
        self.correct = correct
        self.accuracy = accuracy
        self.weakCount = weakCount
        self.noDataCount = noDataCount
    }

    enum CodingKeys: String, CodingKey {
        case points, attempts, correct, accuracy, weakCount, noDataCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        points = (try? c.decodeIfPresent([ExamUnitMasteryPoint].self, forKey: .points)) ?? []
        attempts = (try? c.decodeIfPresent(Int.self, forKey: .attempts)) ?? 0
        correct = (try? c.decodeIfPresent(Int.self, forKey: .correct)) ?? 0
        accuracy = (try? c.decodeIfPresent(Double.self, forKey: .accuracy)) ?? 0
        weakCount = (try? c.decodeIfPresent(Int.self, forKey: .weakCount)) ?? 0
        noDataCount = (try? c.decodeIfPresent(Int.self, forKey: .noDataCount)) ?? 0
    }
}

struct ExamUnitMistake: Decodable, Identifiable {
    let key: String
    let pointId: String
    let pointName: String
    let type: String
    let stem: String
    let given: String
    let correct: String
    let analysis: String
    let paperId: String
    let paperTitle: String
    let submitted: String
    let cause: String
    let approach: String
    let tip: String

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, pointId, pointName, type, stem, given, correct, analysis
        case paperId, paperTitle, submitted, cause, approach, tip
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decodeIfPresent(String.self, forKey: .key)) ?? UUID().uuidString
        pointId = (try? c.decodeIfPresent(String.self, forKey: .pointId)) ?? ""
        pointName = (try? c.decodeIfPresent(String.self, forKey: .pointName)) ?? ""
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? ""
        stem = (try? c.decodeIfPresent(String.self, forKey: .stem)) ?? ""
        given = (try? c.decodeIfPresent(String.self, forKey: .given)) ?? ""
        correct = (try? c.decodeIfPresent(String.self, forKey: .correct)) ?? ""
        analysis = (try? c.decodeIfPresent(String.self, forKey: .analysis)) ?? ""
        paperId = (try? c.decodeIfPresent(String.self, forKey: .paperId)) ?? ""
        paperTitle = (try? c.decodeIfPresent(String.self, forKey: .paperTitle)) ?? ""
        submitted = (try? c.decodeIfPresent(String.self, forKey: .submitted)) ?? ""
        cause = (try? c.decodeIfPresent(String.self, forKey: .cause)) ?? ""
        approach = (try? c.decodeIfPresent(String.self, forKey: .approach)) ?? ""
        tip = (try? c.decodeIfPresent(String.self, forKey: .tip)) ?? ""
    }

    var typeLabel: String {
        switch type {
        case "single": return "单选"
        case "multiple": return "多选"
        case "judge": return "判断"
        case "fill": return "填空"
        case "solve", "solution": return "解答"
        default: return type.isEmpty ? "试题" : type
        }
    }
}

struct ExamUnitRecommendPoint: Decodable, Identifiable {
    let id: String
    let name: String
    let accuracy: Double
    let attempts: Int
    let wrong: Int
    let available: Int

    enum CodingKeys: String, CodingKey {
        case id, name, accuracy, attempts, wrong, available
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名考点"
        accuracy = (try? c.decodeIfPresent(Double.self, forKey: .accuracy)) ?? 0
        attempts = (try? c.decodeIfPresent(Int.self, forKey: .attempts)) ?? 0
        wrong = (try? c.decodeIfPresent(Int.self, forKey: .wrong)) ?? 0
        available = (try? c.decodeIfPresent(Int.self, forKey: .available)) ?? 0
    }
}

/// 推荐补练的组卷条件，直接喂给 POST /api/exam/smart。
struct ExamUnitRecommendSpec: Decodable {
    let subject: String
    let points: [String]
    let count: Int
    let difficulty: [String: Int]?
    let ai: String?
    let seed: Int?

    enum CodingKeys: String, CodingKey { case subject, points, count, difficulty, ai, seed }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        points = (try? c.decodeIfPresent([String].self, forKey: .points)) ?? []
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 8
        difficulty = try? c.decodeIfPresent([String: Int].self, forKey: .difficulty)
        ai = try? c.decodeIfPresent(String.self, forKey: .ai)
        seed = try? c.decodeIfPresent(Int.self, forKey: .seed)
    }

    var dictionary: [String: Any] {
        var spec: [String: Any] = [
            "subject": subject,
            "points": points,
            "count": count,
            "ai": ai ?? "off"
        ]
        if let difficulty { spec["difficulty"] = difficulty }
        if let seed { spec["seed"] = seed }
        return spec
    }
}

struct ExamUnitRecommend: Decodable {
    let reason: String
    let points: [ExamUnitRecommendPoint]
    let spec: ExamUnitRecommendSpec?

    enum CodingKeys: String, CodingKey { case reason, points, spec }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? ""
        points = (try? c.decodeIfPresent([ExamUnitRecommendPoint].self, forKey: .points)) ?? []
        spec = try? c.decodeIfPresent(ExamUnitRecommendSpec.self, forKey: .spec)
    }
}

struct ExamUnitReviewText: Decodable {
    let source: String
    let note: String
    let generatedAt: String
    let cached: Bool
    let knowledge: String
    let mastery: String
    let practice: String

    static let empty = ExamUnitReviewText(source: "local", note: "", generatedAt: "",
                                          cached: false, knowledge: "", mastery: "",
                                          practice: "")

    init(source: String, note: String, generatedAt: String, cached: Bool,
         knowledge: String, mastery: String, practice: String) {
        self.source = source
        self.note = note
        self.generatedAt = generatedAt
        self.cached = cached
        self.knowledge = knowledge
        self.mastery = mastery
        self.practice = practice
    }

    enum CodingKeys: String, CodingKey {
        case source, note, generatedAt, cached, knowledge, mastery, practice
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? "local"
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        generatedAt = (try? c.decodeIfPresent(String.self, forKey: .generatedAt)) ?? ""
        cached = (try? c.decodeIfPresent(Bool.self, forKey: .cached)) ?? false
        knowledge = (try? c.decodeIfPresent(String.self, forKey: .knowledge)) ?? ""
        mastery = (try? c.decodeIfPresent(String.self, forKey: .mastery)) ?? ""
        practice = (try? c.decodeIfPresent(String.self, forKey: .practice)) ?? ""
    }
}

struct ExamUnitInfo: Decodable {
    let id: String
    let name: String
    let order: Int
    let pointCount: Int

    static let empty = ExamUnitInfo(id: "", name: "", order: 0, pointCount: 0)

    init(id: String, name: String, order: Int, pointCount: Int) {
        self.id = id
        self.name = name
        self.order = order
        self.pointCount = pointCount
    }

    enum CodingKeys: String, CodingKey { case id, name, order, pointCount }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        order = (try? c.decodeIfPresent(Int.self, forKey: .order)) ?? 0
        pointCount = (try? c.decodeIfPresent(Int.self, forKey: .pointCount)) ?? 0
    }
}

struct ExamUnitReview: Decodable {
    let ok: Bool
    let subject: String
    let unit: ExamUnitInfo
    let knowledge: [ExamUnitKnowledgePoint]
    let mastery: ExamUnitMastery
    let mistakes: [ExamUnitMistake]
    let recommend: ExamUnitRecommend?
    let review: ExamUnitReviewText
    let error: String?

    enum CodingKeys: String, CodingKey {
        case ok, subject, unit, knowledge, mastery, mistakes, recommend, review, error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        unit = (try? c.decodeIfPresent(ExamUnitInfo.self, forKey: .unit)) ?? ExamUnitInfo.empty
        knowledge = (try? c.decodeIfPresent([ExamUnitKnowledgePoint].self, forKey: .knowledge)) ?? []
        mastery = (try? c.decodeIfPresent(ExamUnitMastery.self, forKey: .mastery)) ?? ExamUnitMastery.empty
        mistakes = (try? c.decodeIfPresent([ExamUnitMistake].self, forKey: .mistakes)) ?? []
        recommend = try? c.decodeIfPresent(ExamUnitRecommend.self, forKey: .recommend)
        review = (try? c.decodeIfPresent(ExamUnitReviewText.self, forKey: .review)) ?? ExamUnitReviewText.empty
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

