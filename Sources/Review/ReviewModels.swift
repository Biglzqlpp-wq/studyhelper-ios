import Foundation

// MARK: - 复习域模型
//
// 全部落在主存档 `ios.review` 下，随账号空间切换与云端快照一起走。
// 七科口径与知识网格一致：数学、物理、化学、生物、语文、英语、地理。

enum ReviewGrade: String, Codable, CaseIterable, Identifiable {
    case again
    case hard
    case good

    var id: String { rawValue }

    var title: String {
        switch self {
        case .again: return "忘了"
        case .hard: return "模糊"
        case .good: return "记得"
        }
    }

    var code: String {
        switch self {
        case .again: return "AGAIN"
        case .hard: return "HARD"
        case .good: return "GOOD"
        }
    }

    var hint: String {
        switch self {
        case .again: return "完全想不起来"
        case .hard: return "想起来但不完整"
        case .good: return "能完整复述"
        }
    }
}

struct ReviewAlgorithm: Codable, Equatable {
    var efStart: Double = 2.5
    var efMin: Double = 1.3
    var efMax: Double = 2.8
    var efGood: Double = 0.10
    var efHard: Double = -0.15
    var efAgain: Double = -0.30
    var maxIntervalDays: Int = 180
    var targetRetention: Double = 0.9
    var strengthFloor: Int = 5
    var goodThreshold: Double = 0.8
    var hardThreshold: Double = 0.5
}

struct ReviewSettings: Codable, Equatable {
    var defaultMode: String = "auto"      // auto / manual
    var dailyLimit: Int = 30
    var taskSlot: String = "晚上"
    var taskTime: String = "20:30"
    var minutesPerItem: Int = 3
    var autoMaterializeDays: Int = 7
    var writeCalendar: Bool = true
    var writeTask: Bool = true
    var algorithm: ReviewAlgorithm = ReviewAlgorithm()
}

struct ReviewTarget: Codable, Identifiable, Equatable {
    var key: String
    var subject: String
    var subjectCode: String
    var pointId: String
    var name: String
    var chapter: String = ""
    var autoSchedule: Bool = true
    var active: Bool = true
    var addedAt: String = ""
    var ef: Double = 2.5
    var intervalDays: Int = 0
    var reps: Int = 0
    var lapses: Int = 0
    var strength: Int = 5
    var lastGrade: String = ""
    var lastReviewedAt: String = ""
    var nextDue: String = ""
    var reviewCount: Int = 0
    var againCount: Int = 0
    var totalMinutes: Int = 0

    var id: String { key }

    var grade: ReviewGrade? {
        ReviewGrade(rawValue: lastGrade)
    }
}

struct ReviewLog: Codable, Identifiable, Equatable {
    var id: String
    var key: String
    var date: String
    var grade: String
    var accuracy: Double
    var minutes: Int
    var beforeStrength: Int
    var afterStrength: Int
    var beforeInterval: Int
    var afterInterval: Int
    var at: String
}

struct ReviewDayStat: Codable, Equatable {
    var due: Int = 0
    var done: Int = 0
    var again: Int = 0
    var hard: Int = 0
    var good: Int = 0
    var minutes: Int = 0
}

struct ReviewLink: Codable, Equatable {
    var date: String
    var kind: String            // auto / manual
    var keys: [String]
    var createdAt: String
}

struct ReviewDocument: Codable, Equatable {
    var version: Int = 1
    var settings: ReviewSettings = ReviewSettings()
    var targets: [String: ReviewTarget] = [:]
    var logs: [ReviewLog] = []
    var daily: [String: ReviewDayStat] = [:]
    var taskLinks: [String: ReviewLink] = [:]
    var eventLinks: [String: ReviewLink] = [:]
    var dismissedTaskDates: [String] = []
}

// MARK: - 日期

enum ReviewDate {
    static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        return f
    }()

    static func key(_ date: Date = Date()) -> String { day.string(from: date) }
    static func now(_ date: Date = Date()) -> String { stamp.string(from: date) }

    static func parse(_ key: String) -> Date? { day.date(from: key) }

    static func add(_ key: String, days: Int) -> String {
        guard let base = parse(key) else { return key }
        let next = Calendar.current.date(byAdding: .day, value: days, to: base) ?? base
        return day.string(from: next)
    }

    /// b - a 的自然日差。
    static func gap(from a: String, to b: String) -> Int {
        guard let da = parse(a), let db = parse(b) else { return 0 }
        return Calendar.current.dateComponents([.day], from: da, to: db).day ?? 0
    }

    static func monthDay(_ key: String) -> String {
        guard let date = parse(key) else { return key }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM.dd"
        return f.string(from: date)
    }

    static func label(_ key: String) -> String {
        let gap = self.gap(from: self.key(), to: key)
        switch gap {
        case 0: return "今天"
        case 1: return "明天"
        case -1: return "昨天"
        default: return monthDay(key)
        }
    }
}

// MARK: - 科目

enum ReviewSubject {
    /// 展示与统计的固定顺序，与知识网格一致。
    static let ordered = KnowledgeSubject.allCases.map(\.rawValue)

    static func code(for subject: String) -> String {
        KnowledgeSubject(rawValue: subject)?.serverCode ?? subject
    }

    static func name(for code: String) -> String {
        KnowledgeSubject.allCases.first { $0.serverCode == code }?.rawValue ?? code
    }

    static func order(_ subject: String) -> Int {
        ordered.firstIndex(of: subject) ?? 99
    }
}
