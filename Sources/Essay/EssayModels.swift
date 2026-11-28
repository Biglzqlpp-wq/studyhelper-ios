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
    var unit: String { self == .chinese ? "字" : "词" }
    var placeholder: String {
        switch self {
        case .chinese: return "在这里输入或粘贴作文正文。建议先写完整，再批改。"
        case .englishApplication: return "Write your application essay here…"
        case .englishContinuation: return "Paste the source passage and your two paragraphs here…"
        }
    }
    var promptPlaceholder: String {
        switch self {
        case .chinese: return "粘贴作文题目与材料；英语续写请同时粘贴原文和两段开头。"
        case .englishApplication: return "Paste the writing task and requirements…"
        case .englishContinuation: return "Paste the story and both paragraph beginnings…"
        }
    }
    var isEnglish: Bool { self != .chinese }

    func count(in text: String) -> Int {
        let pattern = isEnglish ? "[A-Za-z]+(?:['’\\-][A-Za-z]+)*" : "[\\p{IsCJKUnifiedIdeographs}\\p{IsCJKUnifiedIdeographsExtensionA}A-Za-z0-9]"
        return (try? NSRegularExpression(pattern: pattern))?.numberOfMatches(
            in: text, range: NSRange(text.startIndex..., in: text)
        ) ?? 0
    }
}

struct EssayDimension: Identifiable, Codable, Equatable {
    let key: String
    let title: String
    let score: Int
    let maxScore: Int
    let band: String
    let evidence: String
    var id: String { key }
    var ratio: Double { maxScore > 0 ? min(1, Double(score) / Double(maxScore)) : 0 }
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
    var id: String { "\(sentenceIndex)-\(quote)-\(title)" }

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

    var ratio: Double { maxScore > 0 ? min(1, Double(total) / Double(maxScore)) : 0 }
}

struct EssayEntry: Identifiable, Codable, Equatable {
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

    var category: EssayKind {
        EssayKind(rawValue: kind) ?? .chinese
    }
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

    var category: EssayKind { EssayKind(rawValue: kind) ?? .chinese }
    var date: Date? { EssayDate.parse(createdAt) }
}

struct EssayEnvelope: Decodable {
    let ok: Bool
    let code: String?
    let error: String?
    let entry: EssayEntry?
    let entries: [EssayHistorySummary]?
    let count: Int?
    let limit: Int?
    let used: Int?
}

struct EssayDraft: Codable, Equatable {
    var kind: String = EssayKind.chinese.rawValue
    var prompt: String = ""
    var text: String = ""
    var updatedAt: Date = .now
}

enum EssayDate {
    static func parse(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    static func stamp(_ date: Date = .now) -> String {
        let formatter = ISO8601DateFormatter()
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
