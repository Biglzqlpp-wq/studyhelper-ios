import Foundation

enum StudyDayRules {
    static let practice = "多邻国每日练习（Duolingo）"
    static let practiceTitle = "[英语冲刺] " + practice
    static let durations = 1...365

    static func deadline(start: Date, days: Int, calendar: Calendar = .current) -> Date? {
        guard durations.contains(days) else { return nil }
        return calendar.date(byAdding: .day, value: days - 1, to: calendar.startOfDay(for: start))
    }

    static func duration(start: Date, due: Date, calendar: Calendar = .current) -> Int? {
        guard let delta = calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                                  to: calendar.startOfDay(for: due)).day,
              durations.contains(delta + 1) else { return nil }
        return delta + 1
    }

    static func flexibleTitle(_ name: String, days: Int) -> String {
        let suffix = "（\(days)天弹性目标）"
        return name.hasSuffix(suffix) ? name : name + suffix
    }

    static func hasPractice(_ names: [String]) -> Bool {
        names.contains { $0 == practiceTitle || $0 == practice }
    }

    // 今天尚未练习时展示截至昨天的连击，按当地自然日计算，跨夏令时也不丢天数。
    static func streak(_ dates: Set<String>, today: Date, calendar: Calendar = .current,
                       key: (Date) -> String) -> Int {
        var day = calendar.startOfDay(for: today)
        if !dates.contains(key(day)), let yesterday = calendar.date(byAdding: .day, value: -1, to: day) {
            day = yesterday
        }
        var count = 0
        while count < 365, dates.contains(key(day)) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }
}
