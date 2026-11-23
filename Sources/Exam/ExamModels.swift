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

struct ExamOption: Decodable, Identifiable {
    let k: String
    let v: String
    var id: String { k + v }

    enum CodingKeys: String, CodingKey { case k, v }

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
    let difficulty: Int?
    let knowledge: [String]

    enum CodingKeys: String, CodingKey {
        case id, subject, type, stem, options, answer, difficulty, knowledge
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        subject = try? c.decodeIfPresent(String.self, forKey: .subject)
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        stem = (try? c.decodeIfPresent(String.self, forKey: .stem)) ?? ""
        options = (try? c.decodeIfPresent([ExamOption].self, forKey: .options)) ?? []
        answer = try? c.decodeIfPresent(String.self, forKey: .answer)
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

struct ExamPaper: Decodable, Identifiable {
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

struct ExamSection: Decodable, Identifiable {
    let title: String
    let questions: [ExamPaperQuestion]

    var id: String { title + "#\(questions.count)" }

    enum CodingKeys: String, CodingKey { case title, questions }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "试题"
        questions = (try? c.decodeIfPresent([ExamPaperQuestion].self, forKey: .questions)) ?? []
    }
}

struct ExamPaperQuestion: Decodable, Identifiable {
    let no: Int
    let id: String
    let type: String
    let stem: String
    let options: [ExamOption]
    let score: Int

    enum CodingKeys: String, CodingKey { case no, id, type, stem, options, score }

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
