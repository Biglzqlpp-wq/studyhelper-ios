import Foundation

// MARK: - 词汇进度
//
// 存档形状对齐 PRD 6.5：`ios.vocab = {version, words:{wordId:{state,nextDue,seen,doneAt}},
// daily:{yyyy-MM-dd:{new,review,done}}, streak, lastDay}`。
// 只增不删：某个词一旦作答，就只在 words 里改标记位。

enum VocabAnswer {
    case known
    case fuzzy
    case unknown
}

/// 每日学习的两条词线：高考篇目单词（内置词库）与短期要求背的单词（自建词表）。
enum VocabPool: String {
    case gaokao
    case short

    var title: String {
        switch self {
        case .gaokao: return "高考篇目"
        case .short: return "短期"
        }
    }
}

struct VocabEntry: Equatable {
    var state: String = "new"
    var nextDue: String = ""
    var seen: Int = 0
    var streak: Int = 0
    var doneAt: String = ""
}

struct VocabDayRecord: Equatable {
    var newCount: Int = 0
    var reviewCount: Int = 0
    var doneCount: Int = 0
    /// 短期词表当日新词数；旧存档没有这个字段时按 0 处理。
    var shortNewCount: Int = 0
}

enum VocabDate {
    static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func key(_ date: Date = Date()) -> String { fmt.string(from: date) }

    static func days(_ offset: Int, from key: String) -> String {
        guard let base = fmt.date(from: key) else { return key }
        let next = Calendar.current.date(byAdding: .day, value: offset, to: base) ?? base
        return fmt.string(from: next)
    }

    /// b - a 的自然日差。
    static func gap(from a: String, to b: String) -> Int {
        guard let da = fmt.date(from: a), let db = fmt.date(from: b) else { return 0 }
        return Calendar.current.dateComponents([.day], from: da, to: db).day ?? 0
    }
}

struct VocabState {
    var entries: [String: VocabEntry] = [:]
    var daily: [String: VocabDayRecord] = [:]
    var streak: Int = 0
    var lastDay: String = ""

    init(raw: Any?) {
        guard let dict = raw as? [String: Any] else { return }

        if let words = dict["words"] as? [String: Any] {
            for (key, value) in words {
                guard let row = value as? [String: Any] else { continue }
                entries[key] = VocabEntry(
                    state: row["state"] as? String ?? "new",
                    nextDue: row["nextDue"] as? String ?? "",
                    seen: Self.int(row["seen"]) ?? 0,
                    streak: Self.int(row["streak"]) ?? 0,
                    doneAt: row["doneAt"] as? String ?? ""
                )
            }
        }

        if let days = dict["daily"] as? [String: Any] {
            for (key, value) in days {
                guard let row = value as? [String: Any] else { continue }
                daily[key] = VocabDayRecord(
                    newCount: Self.int(row["new"]) ?? 0,
                    reviewCount: Self.int(row["review"]) ?? 0,
                    doneCount: Self.int(row["done"]) ?? 0,
                    shortNewCount: Self.int(row["shortNew"]) ?? 0
                )
            }
        }

        streak = Self.int(dict["streak"]) ?? 0
        lastDay = dict["lastDay"] as? String ?? ""
    }

    var payload: [String: Any] {
        var words: [String: Any] = [:]
        for (key, entry) in entries {
            words[key] = [
                "state": entry.state,
                "nextDue": entry.nextDue,
                "seen": entry.seen,
                "streak": entry.streak,
                "doneAt": entry.doneAt
            ]
        }
        var days: [String: Any] = [:]
        for (key, row) in daily {
            days[key] = [
                "new": row.newCount,
                "review": row.reviewCount,
                "done": row.doneCount,
                "shortNew": row.shortNewCount
            ]
        }
        return [
            "version": 1,
            "words": words,
            "daily": days,
            "streak": streak,
            "lastDay": lastDay
        ]
    }

    // MARK: - 派生状态

    func entry(_ id: String) -> VocabEntry? { entries[id] }

    func isNew(_ id: String) -> Bool { entries[id] == nil }

    /// 到期复习：已作答过，且下次复习日不晚于今天。
    func dueWords(today: String = VocabDate.key()) -> [VocabWord] {
        due(from: VocabLibrary.allWords, today: today)
    }

    /// 指定词表内的到期复习；短期词表走这里。
    func due(from words: [VocabWord], today: String = VocabDate.key()) -> [VocabWord] {
        words
            .filter { word in
                guard let entry = entries[word.id] else { return false }
                return entry.state != "new" && !entry.nextDue.isEmpty && entry.nextDue <= today
            }
            .sorted { (entries[$0.id]?.nextDue ?? "") < (entries[$1.id]?.nextDue ?? "") }
    }

    /// 尚未出现过的新词，按词库顺序。
    func freshWords() -> [VocabWord] {
        fresh(from: VocabLibrary.allWords)
    }

    func fresh(from words: [VocabWord]) -> [VocabWord] {
        words.filter { entries[$0.id] == nil }
    }

    func todayRecord(_ today: String = VocabDate.key()) -> VocabDayRecord {
        daily[today] ?? VocabDayRecord()
    }

    /// 近 N 天完成了多少天（用于主页 7 天进度环）。
    func activeDays(in lastDays: Int, today: String = VocabDate.key()) -> Int {
        (0..<lastDays).reduce(0) { sum, offset in
            let key = VocabDate.days(-offset, from: today)
            return sum + ((daily[key]?.doneCount ?? 0) > 0 ? 1 : 0)
        }
    }

    // MARK: - 作答

    mutating func record(_ word: VocabWord, answer: VocabAnswer, pool: VocabPool = .gaokao, today: String = VocabDate.key()) {
        let wasNew = entries[word.id] == nil
        var entry = entries[word.id] ?? VocabEntry()
        let alreadySeenToday=entry.doneAt==today
        entry.seen += 1
        entry.doneAt = today

        switch answer {
        case .known:
            entry.state = "known"
            entry.streak = alreadySeenToday ? max(1,entry.streak) : entry.streak+1
            entry.nextDue = VocabDate.days(Self.interval(forKnownStreak: entry.streak), from: today)
        case .fuzzy:
            entry.state = "fuzzy"
            entry.streak = 0
            entry.nextDue = VocabDate.days(1, from: today)
        case .unknown:
            entry.state = "unknown"
            entry.streak = 0
            entry.nextDue = VocabDate.days(1, from: today)
        }
        entries[word.id] = entry

        var row = daily[today] ?? VocabDayRecord()
        if wasNew {
            if pool == .short { row.shortNewCount += 1 } else { row.newCount += 1 }
        } else {
            row.reviewCount += 1
        }
        row.doneCount += 1
        daily[today] = row

        if lastDay != today {
            streak = VocabDate.gap(from: lastDay, to: today) == 1 ? streak + 1 : 1
            lastDay = today
        }
    }

    /// 认识后间隔拉长；模糊 / 不认识次日再见。
    private static func interval(forKnownStreak streak: Int) -> Int {
        let table = [3, 6, 12, 24, 45, 90]
        let index = min(max(streak - 1, 0), table.count - 1)
        return table[index]
    }

    private static func int(_ any: Any?) -> Int? {
        if let number = any as? NSNumber { return number.intValue }
        if let text = any as? String { return Int(text) }
        return nil
    }
}

// MARK: - 每日新词设置

enum VocabSettings {
    static let defaultDailyNewWords = 10
    static let defaultDailyNewShortWords = 5

    static func dailyNewWords(from raw: Any?) -> Int {
        guard let settings = raw as? [String: Any],
              let study = settings["study"] as? [String: Any],
              let value = study["dailyNewWords"] as? NSNumber else {
            return defaultDailyNewWords
        }
        return min(30, max(5, value.intValue))
    }

    static func setDailyNewWords(_ value: Int, raw: Any?) -> [String: Any] {
        var settings = raw as? [String: Any] ?? [:]
        var study = settings["study"] as? [String: Any] ?? [:]
        study["dailyNewWords"] = min(30, max(5, value))
        settings["study"] = study
        return settings
    }

    /// 短期词每日新词数，允许 0（暂停新词，只复习已有短期词）。
    static func dailyNewShortWords(from raw: Any?) -> Int {
        guard let settings = raw as? [String: Any],
              let study = settings["study"] as? [String: Any],
              let value = study["dailyNewShortWords"] as? NSNumber else {
            return defaultDailyNewShortWords
        }
        return min(30, max(0, value.intValue))
    }

    static func setDailyNewShortWords(_ value: Int, raw: Any?) -> [String: Any] {
        var settings = raw as? [String: Any] ?? [:]
        var study = settings["study"] as? [String: Any] ?? [:]
        study["dailyNewShortWords"] = min(30, max(0, value))
        settings["study"] = study
        return settings
    }
}
