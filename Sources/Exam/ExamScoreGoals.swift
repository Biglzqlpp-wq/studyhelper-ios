import Foundation

/// 成绩趋势页使用的各科目标分，随主存档同步。
@MainActor
enum ExamScoreGoals {
    static let key = "ios.exam.goals"
    static let subjectOrder = ["语文", "数学", "英语", "物理", "化学", "生物", "地理", "政治", "历史"]

    static let fullMarks: [String: Int] = [
        "语文": 150, "数学": 150, "英语": 150,
        "物理": 100, "化学": 100, "生物": 100,
        "地理": 100, "政治": 100, "历史": 100
    ]

    static func goals(from raw: Any?) -> [String: Int] {
        guard let object = raw as? [String: Any] else { return [:] }
        var result: [String: Int] = [:]
        for (subject, value) in object {
            guard let mark = Self.fullMarks[subject],
                  let score = Self.number(value),
                  score > 0, score <= mark else { continue }
            result[subject] = score
        }
        return result
    }

    static func goal(_ subject: String, from raw: Any?) -> Int? {
        goals(from: raw)[subject]
    }

    @discardableResult
    static func setGoal(_ score: Int?, subject: String, in store: LocalStore) -> [String: Int] {
        var goals = goals(from: store.rawValue(forKey: key))
        if let score, score > 0, score <= (fullMarks[subject] ?? 150) {
            goals[subject] = score
        } else {
            goals.removeValue(forKey: subject)
        }
        return setGoals(goals, in: store)
    }

    @discardableResult
    static func setGoals(_ values: [String: Int], in store: LocalStore) -> [String: Int] {
        var valid: [String: Int] = [:]
        for (subject, score) in values {
            guard score > 0, score <= (fullMarks[subject] ?? 150) else { continue }
            valid[subject] = score
        }
        store.setRawValue(valid, forKey: key)
        return valid
    }

    private static func number(_ value: Any) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }
}
