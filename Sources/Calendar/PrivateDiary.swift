import Foundation

struct DiaryDay: Codable, Equatable {
    static let choices = ["平静", "充实", "期待", "专注", "疲惫", "焦虑", "烦躁", "低落", "轻松", "紧绷"]
    var moods: [String] = []
    var energy: Int?
    var pressure: Int?
    var cause = ""
    var title = ""
    var text = ""

    var written: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var empty: Bool {
        !written && cause.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        moods.isEmpty && energy == nil && pressure == nil
    }

    var hasValidRatings: Bool {
        [energy, pressure].compactMap { $0 }.allSatisfy { (1...10).contains($0) }
    }
}

/// 与计划、系统日历和同步快照分开。更换空间时只使用创建这份日记时的键。
struct DiaryBook {
    let spaceID: String
    private let storageKey: String
    private(set) var entries: [String: DiaryDay] = [:]
    private(set) var revision = 0
    private(set) var dirty = false
    private(set) var error: String?
    private(set) var readOnly = false

    init(spaceID: String, defaults: UserDefaults = .standard) {
        self.spaceID = spaceID
        let owner = spaceID.hasPrefix("account-") ? String(spaceID.dropFirst(8)).lowercased() : "~local"
        storageKey = "fx.diary.v1." + owner
        guard !spaceID.isEmpty, !owner.isEmpty else { readOnly = true; return }
        guard let raw = defaults.object(forKey: storageKey) else { return }
        guard let data = raw as? Data ?? (raw as? String)?.data(using: .utf8),
              let saved = try? JSONDecoder().decode([String: DiaryDay].self, from: data),
              saved.allSatisfy({ Self.date($0.key) != nil && $0.value.hasValidRatings }) else {
            readOnly = true
            error = "日记格式无法读取。已保留原件，请核对本机备份后重试。"
            return
        }
        entries = saved
    }

    static func date(_ key: String) -> Date? {
        guard let day = EventDate.dayFmt.date(from: key), EventDate.dayKey(day) == key else { return nil }
        return day
    }

    mutating func update(_ value: DiaryDay, day: String) {
        guard !readOnly, value.hasValidRatings, Self.date(day) != nil else { return }
        let next: DiaryDay? = value.empty ? nil : value
        guard next != entries[day] else { return }
        entries[day] = next
        revision += 1
        dirty = true
    }

    mutating func persist(defaults: UserDefaults = .standard) {
        guard dirty, !readOnly else { return }
        guard let data = try? JSONEncoder().encode(entries) else {
            error = "日记尚未保存，请先保留文字再重试。"
            return
        }
        defaults.set(data, forKey: storageKey)
        guard defaults.data(forKey: storageKey) == data else {
            error = "日记未写入，请检查本机存储空间后重新保存。"
            return
        }
        dirty = false
        error = nil
    }

    func dates(matching query: String = "") -> [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.compactMap { key, day in
            guard day.written else { return nil }
            let fields = [key, day.title, day.text, day.cause] + day.moods
            return term.isEmpty || fields.contains(where: { $0.localizedCaseInsensitiveContains(term) }) ? key : nil
        }.sorted(by: >)
    }

    func streak(now: Date, calendar: Calendar) -> Int {
        var date = calendar.startOfDay(for: now)
        if entries[EventDate.dayKey(date)]?.written != true {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: date) else { return 0 }
            date = yesterday
        }
        var count = 0
        while entries[EventDate.dayKey(date)]?.written == true {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: date) else { break }
            date = previous
        }
        return count
    }

    func trend(ending date: Date, calendar: Calendar) -> [DiarySample] {
        (-13...0).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { return nil }
            let key = EventDate.dayKey(day)
            return DiarySample(day: key, energy: entries[key]?.energy, pressure: entries[key]?.pressure)
        }
    }
}

struct DiarySample {
    let day: String
    let energy: Int?
    let pressure: Int?
}
