import Foundation
import CryptoKit

/// 服务端成绩行只包含前七个字段；其余字段仅用于本机离线归档与错题报告。
struct ExamScoreBreakdownRow: Codable, Identifiable, Equatable {
    let label: String
    let total: Int
    let correct: Int
    let score: Double
    let full: Double

    var id: String { label }

    init(label: String, total: Int, correct: Int, score: Double, full: Double) {
        self.label = label
        self.total = total
        self.correct = correct
        self.score = score
        self.full = full
    }

    enum CodingKeys: String, CodingKey {
        case label, total, correct, score, full
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? "未归类"
        total = Self.int(c, .total)
        correct = Self.int(c, .correct)
        score = Self.number(c, .score)
        full = Self.number(c, .full)
    }

    private static func int(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int {
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? c.decodeIfPresent(Double.self, forKey: key), value.isFinite {
            return Int(value)
        }
        return 0
    }

    private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double {
        if let value = try? c.decodeIfPresent(Double.self, forKey: key), value.isFinite { return value }
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return Double(value) }
        if let value = try? c.decodeIfPresent(String.self, forKey: key),
           let number = Double(value), number.isFinite { return number }
        return 0
    }
}

enum ExamScoreSyncState: String, Codable {
    case pending
    case synced
    case failed
}

struct ExamScoreEntry: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var subject: String
    var score: Double
    var full: Double
    var date: String
    var at: String

    // 本机字段：旧服务端与网页版成绩没有这些键，解码时必须补默认值。
    var paperId: String = ""
    var syncState: ExamScoreSyncState = .synced
    var typeBreakdown: [ExamScoreBreakdownRow] = []
    var knowledgeBreakdown: [ExamScoreBreakdownRow] = []

    init(id: String, name: String, subject: String, score: Double, full: Double,
         date: String, at: String, paperId: String = "",
         syncState: ExamScoreSyncState = .synced,
         typeBreakdown: [ExamScoreBreakdownRow] = [],
         knowledgeBreakdown: [ExamScoreBreakdownRow] = []) {
        self.id = id
        self.name = name
        self.subject = subject
        self.score = score
        self.full = full
        self.date = date
        self.at = at
        self.paperId = paperId
        self.syncState = syncState
        self.typeBreakdown = typeBreakdown
        self.knowledgeBreakdown = knowledgeBreakdown
    }

    enum CodingKeys: String, CodingKey {
        case id, name, subject, score, full, date, at
        case paperId, syncState, typeBreakdown, knowledgeBreakdown
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        score = Self.number(c, .score)
        full = Self.number(c, .full)
        date = (try? c.decodeIfPresent(String.self, forKey: .date)) ?? ""
        at = (try? c.decodeIfPresent(String.self, forKey: .at)) ?? ""
        paperId = (try? c.decodeIfPresent(String.self, forKey: .paperId)) ?? ""
        syncState = (try? c.decodeIfPresent(ExamScoreSyncState.self, forKey: .syncState)) ?? .synced
        typeBreakdown = (try? c.decodeIfPresent([ExamScoreBreakdownRow].self, forKey: .typeBreakdown)) ?? []
        knowledgeBreakdown = (try? c.decodeIfPresent([ExamScoreBreakdownRow].self, forKey: .knowledgeBreakdown)) ?? []

        // 极旧的空 id 行仍可显示；用内容生成稳定本机 id，而不是每次刷新换一个 UUID。
        if id.isEmpty {
            var digest = SHA256()
            digest.update(data: Data("\(name)\u{0}\(subject)\u{0}\(score)\u{0}\(full)\u{0}\(date)\u{0}\(at)".utf8))
            id = "ios_" + digest.finalize().prefix(24).map { String(format: "%02x", $0) }.joined()
        }
    }

    var isValid: Bool {
        !id.isEmpty && score.isFinite && full.isFinite && score >= 0 && full > 0 && score <= full
    }

    /// 与网页版/旧服务端的幂等兼容：新服务端按 id 去重，旧服务端可能给同一内容生成另一个 id。
    var contentKey: String {
        "\(name)\u{0}\(subject)\u{0}\(score)\u{0}\(full)\u{0}\(date)"
    }

    private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double {
        if let value = try? c.decodeIfPresent(Double.self, forKey: key), value.isFinite { return value }
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return Double(value) }
        if let value = try? c.decodeIfPresent(String.self, forKey: key),
           let number = Double(value), number.isFinite { return number }
        return 0
    }
}
