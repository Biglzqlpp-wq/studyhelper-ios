import Foundation
import UIKit

// MARK: - 知识网格模型
// 数据来源：服务端 GET /api/exam/points?subject=<科目>
// 服务端目前只保证 id / name / chapterName / count / empty，lessons 与 bilibili
// 属于可选扩展字段：没有就按「讲解待补 / 暂未绑定」展示，绝不伪造内容。

enum KnowledgeSubject: String, CaseIterable, Identifiable, Hashable {
    case math = "数学"
    case physics = "物理"
    case chemistry = "化学"
    case biology = "生物"
    case chinese = "语文"
    case english = "英语"
    case geography = "地理"

    var id: String { rawValue }

    /// 服务端考点图里的科目代号；考点 ID 形如 MATH:m1a。
    var serverCode: String {
        switch self {
        case .math: return "MATH"
        case .physics: return "PHYS"
        case .chemistry: return "CHEM"
        case .biology: return "BIO"
        case .geography: return "GEO"
        case .chinese: return "CHIN"
        case .english: return "ENGL"
        }
    }
}

struct KnowledgePoint: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let chapterName: String
    let subject: String
    let count: Int
    let empty: Bool
    let lessons: [KnowledgeLesson]
    let bilibili: [String]

    enum CodingKeys: String, CodingKey {
        case id, name, chapterName, subject, count, empty, lessons, bilibili
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名考点"
        chapterName = (try? c.decodeIfPresent(String.self, forKey: .chapterName)) ?? "未分单元"
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
        empty = (try? c.decodeIfPresent(Bool.self, forKey: .empty)) ?? (count == 0)
        lessons = Self.decodeLessons(c)
        bilibili = Self.decodeBilibili(c)
    }

    /// 讲解既允许数组，也允许按层名组织的字典（basic / advanced / master 或中文键）。
    private static func decodeLessons(_ c: KeyedDecodingContainer<CodingKeys>) -> [KnowledgeLesson] {
        if let list = (try? c.decodeIfPresent([KnowledgeLesson].self, forKey: .lessons)) ?? nil {
            return list.sorted { $0.level.order < $1.level.order }
        }
        if let map = (try? c.decodeIfPresent([String: KnowledgeLesson].self, forKey: .lessons)) ?? nil {
            var list: [KnowledgeLesson] = []
            for (key, var lesson) in map {
                if let level = KnowledgeLesson.Level.parse(key) { lesson.level = level }
                list.append(lesson)
            }
            return list.sorted { $0.level.order < $1.level.order }
        }
        return []
    }

    private static func decodeBilibili(_ c: KeyedDecodingContainer<CodingKeys>) -> [String] {
        if let list = (try? c.decodeIfPresent([String].self, forKey: .bilibili)) ?? nil {
            return list.compactMap { KnowledgeBV.normalize($0) }
        }
        if let single = (try? c.decodeIfPresent(String.self, forKey: .bilibili)) ?? nil,
           let bv = KnowledgeBV.normalize(single) {
            return [bv]
        }
        return []
    }

    var isPendingQuestions: Bool { empty || count == 0 }
}

struct KnowledgeLesson: Codable, Identifiable, Hashable {
    enum Level: String, CaseIterable, Identifiable, Codable, Hashable {
        case basic, advanced, master

        var id: String { rawValue }

        var title: String {
            switch self {
            case .basic: return "基础"
            case .advanced: return "进阶"
            case .master: return "拔高"
            }
        }

        var code: String {
            switch self {
            case .basic: return "BASIC"
            case .advanced: return "ADVANCED"
            case .master: return "MASTER"
            }
        }

        var order: Int {
            switch self {
            case .basic: return 0
            case .advanced: return 1
            case .master: return 2
            }
        }

        /// 兼容 basic / 1 / 基础 / 入门 等写法。
        static func parse(_ raw: String) -> Level? {
            let text = raw.lowercased()
            if text.contains("basic") || text.contains("基础") || text == "1" { return .basic }
            if text.contains("adv") || text.contains("进阶") || text.contains("提高") || text == "2" { return .advanced }
            if text.contains("master") || text.contains("拔高") || text.contains("拓展") || text == "3" { return .master }
            return nil
        }
    }

    var level: Level
    let title: String
    var body: String
    let examples: [KnowledgeExample]

    var id: String { level.rawValue }

    enum CodingKeys: String, CodingKey {
        case level, title, body, content, text, examples
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        level = Level.parse((try? c.decodeIfPresent(String.self, forKey: .level)) ?? "") ?? .basic
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        body = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
        if body.isEmpty {
            body = (try? c.decodeIfPresent(String.self, forKey: .content)) ?? ""
        }
        if body.isEmpty {
            body = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        }
        examples = (try? c.decodeIfPresent([KnowledgeExample].self, forKey: .examples)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(level, forKey: .level)
        try c.encode(title, forKey: .title)
        try c.encode(body, forKey: .body)
        try c.encode(examples, forKey: .examples)
    }
}

struct KnowledgeExample: Codable, Identifiable, Hashable {
    let id: String
    var stem: String
    var solution: String

    enum CodingKeys: String, CodingKey {
        case id, stem, question, solution, answer, analysis
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        stem = (try? c.decodeIfPresent(String.self, forKey: .stem)) ?? ""
        if stem.isEmpty {
            stem = (try? c.decodeIfPresent(String.self, forKey: .question)) ?? ""
        }
        solution = (try? c.decodeIfPresent(String.self, forKey: .solution)) ?? ""
        if solution.isEmpty {
            solution = (try? c.decodeIfPresent(String.self, forKey: .answer)) ?? ""
        }
        if solution.isEmpty {
            solution = (try? c.decodeIfPresent(String.self, forKey: .analysis)) ?? ""
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(stem, forKey: .stem)
        try c.encode(solution, forKey: .solution)
    }
}

// MARK: - 掌握度
// 服务端规范存储：GET /api/kb/mastery，key = "<科目>:<考点ID>"，value = { v, t }。
// v：0 未学 / 1 薄弱 / 2 在做 / 3 熟练。客户端只读，不另算公式；
// 错题本里该考点还有未解决错题时，最高压到 v=2（已确认口径）。

struct KnowledgeMasteryEntry: Codable, Hashable {
    var v: Int
    var t: String?
}

enum KnowledgeMasteryLevel: Int, CaseIterable, Hashable {
    case unlearned = 0
    case weak = 1
    case doing = 2
    case skilled = 3

    var title: String {
        switch self {
        case .unlearned: return "未学"
        case .weak: return "薄弱"
        case .doing: return "在做"
        case .skilled: return "熟练"
        }
    }

    var code: String {
        switch self {
        case .unlearned: return "NEW"
        case .weak: return "WEAK"
        case .doing: return "DOING"
        case .skilled: return "READY"
        }
    }

    init(clamped value: Int) {
        self = KnowledgeMasteryLevel(rawValue: max(0, min(3, value))) ?? .unlearned
    }
}

// MARK: - B 站绑定与本机计时
// B 站未向第三方开放用户观看时长接口，这里记录的全部是本机统计：
// 点开视频 → 离开 App → 回到 App 的停留时长（单次上限 4 小时），
// 外加「看完 / 未看完」手动标记。

struct KnowledgeBVRecord: Codable, Hashable {
    var bv: String
    var seconds: Double
    var watched: Bool
    var lastAt: String
}

struct KnowledgeBVCache: Codable {
    var bind: [String: String] = [:]
    var watch: [String: KnowledgeBVRecord] = [:]
}

enum KnowledgeBV {
    /// 从粘贴内容里抽出 BV 号：支持裸号、整条 bilibili 链接、带空格文本。
    static func normalize(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = text.range(of: "BV[0-9A-Za-z]{10}", options: .regularExpression) else {
            return nil
        }
        return String(text[range])
    }

    /// 优先唤起 B 站 App，没有安装或唤起失败再回落到网页。
    @MainActor
    static func open(_ bv: String, completion: @escaping (Bool) -> Void) {
        let web = URL(string: "https://www.bilibili.com/video/\(bv)")
        guard let appURL = URL(string: "bilibili://video/\(bv)") else {
            completion(false)
            return
        }
        UIApplication.shared.open(appURL, options: [:]) { opened in
            if opened {
                completion(true)
                return
            }
            guard let web else {
                completion(false)
                return
            }
            UIApplication.shared.open(web, options: [:]) { ok in completion(ok) }
        }
    }

    static func durationText(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        if total >= 60 {
            return String(format: "%d 分 %02d 秒", total / 60, total % 60)
        }
        return "\(total) 秒"
    }
}

// MARK: - 离线缓存载荷

struct KnowledgeCachePayload: Codable {
    var cachedAt: String
    var subjects: [String: [KnowledgePoint]]
}

struct KnowledgeMasteryPayload: Codable {
    var fetchedAt: String
    var map: [String: KnowledgeMasteryEntry]
}
