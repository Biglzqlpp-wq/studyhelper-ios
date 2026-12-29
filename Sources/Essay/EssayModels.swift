import Foundation

/// 全国卷参考口径的练习估分，不是省级正式阅卷结果。
enum EssayKind: String, CaseIterable, Identifiable {
    case chinese
    case englishApplication = "english_application"
    case englishContinuation = "english_continuation"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .chinese: return "语文作文"
        case .englishApplication: return "英语应用文"
        case .englishContinuation: return "英语读后续写"
        }
    }
    var shortTitle: String {
        switch self {
        case .chinese: return "语文"
        case .englishApplication: return "应用文"
        case .englishContinuation: return "续写"
        }
    }
    var mark: String {
        switch self {
        case .chinese: return "60"
        case .englishApplication: return "15"
        case .englishContinuation: return "25"
        }
    }
    var targetCount: Int {
        switch self {
        case .chinese: return 800
        case .englishApplication: return 80
        case .englishContinuation: return 150
        }
    }
    var unit: String { self == .chinese ? "格" : "词" }
    var placeholder: String {
        switch self {
        case .chinese: return "在这里输入或粘贴作文正文。语文首行可独立拟题。"
        case .englishApplication: return "Write your application essay here…"
        case .englishContinuation: return "Write your two continuation paragraphs here…"
        }
    }
    var promptPlaceholder: String {
        switch self {
        case .chinese: return "粘贴作文题目与材料…"
        case .englishApplication: return "Paste the writing task and points…"
        case .englishContinuation: return "Paste the story and both paragraph beginnings…"
        }
    }
    var isEnglish: Bool { self != .chinese }

    /// 语文按作文纸格数口径（含中文标点，去空白）；英语按英文词数。
    func count(in text: String) -> Int {
        if isEnglish {
            let pattern = "[A-Za-z]+(?:['’\\-][A-Za-z]+)*"
            return (try? NSRegularExpression(pattern: pattern))?.numberOfMatches(
                in: text, range: NSRange(text.startIndex..., in: text)
            ) ?? 0
        } else {
            return text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
        }
    }
}

struct EssayDimension: Identifiable, Codable, Equatable {
    let key: String
    let title: String
    let score: Int
    let maxScore: Int
    let band: String
    let evidence: String
    var scoreLow: Int? = nil
    var scoreHigh: Int? = nil
    var topFeatures: [String]? = nil

    var id: String { key }
    var ratio: Double { maxScore > 0 ? min(1, Double(score) / Double(maxScore)) : 0 }
    var lowRatio: Double { maxScore > 0 ? min(1, Double(scoreLow ?? score) / Double(maxScore)) : 0 }
    var highRatio: Double { maxScore > 0 ? min(1, Double(scoreHigh ?? score) / Double(maxScore)) : 0 }
}

struct EssayIssue: Identifiable, Codable, Equatable {
    let sentenceIndex: Int
    let sentence: String
    let quote: String
    let type: String
    let severity: String
    let title: String
    let explanation: String
    let upgraded: String
    var issueId: String? = nil
    var tagId: String? = nil
    var suspected: Bool? = nil

    var id: String { issueId ?? "\(sentenceIndex)-\(quote)-\(title)" }

    var severityLabel: String {
        switch severity {
        case "high": return "优先改"
        case "low": return "润色"
        default: return "需修改"
        }
    }
    var typeLabel: String {
        switch type {
        case "task": return "任务"
        case "content": return "内容"
        case "logic": return "逻辑"
        case "language": return "语言"
        case "cohesion": return "衔接"
        case "format": return "格式"
        default: return "表达"
        }
    }
}

struct EssayBaseline: Codable, Equatable {
    let sampleCount: Int
    let countDelta: Double?
    let scoreMidDelta: Double?
    let frequentTags: [String]?
    let resolvedTags: [String]?
    let note: String?
}

struct EssayConsistencyItem: Codable, Equatable, Identifiable {
    var id: String { "\(key)-\(kind)-\(detail)" }
    let key: String
    let kind: String
    let detail: String
    let checkAt: [Int]?
}

struct EssayConsistency: Codable, Equatable {
    let status: String
    let items: [EssayConsistencyItem]
}

struct EssayRevision: Codable, Equatable, Identifiable {
    var id: String { revId }
    let revId: String
    let createdAt: String
    let text: String
    let acceptedIssueIds: [String]?
    let rejectedIssueIds: [String]?
    let localReport: EssayReport?
}

struct EssayReport: Codable, Equatable {
    let overallBand: String
    let subtotal: Int
    let deduction: Int
    let total: Int
    let maxScore: Int
    let dimensions: [EssayDimension]
    let issues: [EssayIssue]
    let strengths: [String]
    let strategy: [String]
    let summary: String
    let warnings: [String]
    let count: Int
    let targetCount: Int
    var evaluationSource: String? = nil
    var scoreLow: Int? = nil
    var scoreHigh: Int? = nil
    var personalBaseline: EssayBaseline? = nil
    var suspectedTags: [String]? = nil

    var ratio: Double { maxScore > 0 ? min(1, Double(total) / Double(maxScore)) : 0 }
    var isOffline: Bool { (evaluationSource ?? "").hasPrefix("offline") }
    var isStructureCheck: Bool { isOffline && !isOfflineDeep }
    var isOfflineDeep: Bool { evaluationSource == "offline-deep" }
    var displayScoreText: String {
        if isStructureCheck { return "结构体检" }
        if isOffline, let lo = scoreLow, let hi = scoreHigh {
            return "\(lo)–\(hi)"
        }
        return "\(total)"
    }
}

struct EssayEntry: Identifiable, Codable, Equatable, E2EESyncable {
    let id: String
    let kind: String
    let kindLabel: String
    let title: String
    let createdAt: String
    let prompt: String
    let text: String
    let rubric: String
    let report: EssayReport
    let model: String?
    let clientID: String?
    var updatedAtValue: String? = nil
    var primarySource: String? = nil
    var consistency: EssayConsistency? = nil
    var revisions: [EssayRevision]? = nil

    enum CodingKeys: String, CodingKey {
        case id, kind, kindLabel, title, createdAt, prompt, text, rubric, report, model, clientID
        case updatedAtValue = "updatedAt"
        case primarySource, consistency, revisions
    }

    var updatedAt: String { updatedAtValue ?? createdAt }
    var category: EssayKind { EssayKind(rawValue: kind) ?? .chinese }
    var date: Date? { EssayDate.parse(createdAt) }
}

struct EssayHistorySummary: Identifiable, Codable, Equatable {
    let id: String
    let kind: String
    let kindLabel: String
    let title: String
    let createdAt: String
    let total: Int
    let maxScore: Int
    let overallBand: String
    let count: Int
    let excerpt: String
    var primarySource: String? = nil
    var revisionCount: Int? = nil

    var category: EssayKind { EssayKind(rawValue: kind) ?? .chinese }
    var date: Date? { EssayDate.parse(createdAt) }
}

struct EssayEnvelope: Decodable {
    let ok: Bool
    let code: String?
    let error: String?
    let entry: EssayEntry?
    let entries: [EssayHistorySummary]?
    let revision: EssayRevision?
    let count: Int?
    let limit: Int?
    let used: Int?
}

struct EssayJobEnvelope: Decodable {
    let ok: Bool
    let code: String?
    let error: String?
    let jobId: String?
    let status: String?
    let stage: String?
    let progress: Int?
    let message: String?
    let entry: EssayEntry?
}

struct EssayDraft: Codable, Equatable {
    var kind: String = EssayKind.chinese.rawValue
    var prompt: String = ""
    var text: String = ""
    var updatedAt: Date = .now
}

enum EssayDate {
    static func parse(_ value: String) -> Date? {
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: value) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        if let d = f2.date(from: value) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return df.date(from: value)
    }

    static func stamp(_ date: Date = .now) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone.current
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func label(_ value: String) -> String {
        guard let date = parse(value) else { return String(value.prefix(16)) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM月dd日 HH:mm"
        return formatter.string(from: date)
    }
}
