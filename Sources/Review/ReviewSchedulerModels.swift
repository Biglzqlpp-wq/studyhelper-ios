import Foundation

// MARK: - 智能复习 · 服务端调度模型
//
// 与服务端 review-api.ps1 对齐：错题 / 单词 / 考点共用一套 SM-2 状态，
// 账号隔离存储；设备分流决定内容归 mobile（背诵）还是 desktop（推演）。

enum ReviewDeviceKind: String, Codable {
    case mobile
    case desktop
}

struct ReviewPushWindow: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var days: [Int]          // 0 = 周日，1 = 周一 … 6 = 周六（与 .NET DayOfWeek 一致）
    var start: String        // HH:mm
    var end: String          // HH:mm
    var enabled: Bool

    enum CodingKeys: String, CodingKey { case id, name, days, start, end, enabled }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        days = try c.decodeIfPresent([Int].self, forKey: .days) ?? []
        start = try c.decodeIfPresent(String.self, forKey: .start) ?? "00:00"
        end = try c.decodeIfPresent(String.self, forKey: .end) ?? "23:59"
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

struct ReviewWeeklySetting: Codable, Equatable {
    var enabled: Bool
    var weekday: Int
    var time: String

    enum CodingKeys: String, CodingKey { case enabled, weekday, time }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        weekday = try c.decodeIfPresent(Int.self, forKey: .weekday) ?? 0
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? "19:30"
    }
}

struct ReviewServerSettings: Codable, Equatable {
    var dailyLimit: Int
    var mobileLimit: Int
    var desktopLimit: Int
    var deviceSplit: Bool
    var quietOutsideWindow: Bool
    var minutesPerItem: Int
    var pushWindows: [ReviewPushWindow]
    var weekly: ReviewWeeklySetting?

    enum CodingKeys: String, CodingKey {
        case dailyLimit, mobileLimit, desktopLimit, deviceSplit, quietOutsideWindow, minutesPerItem, pushWindows, weekly
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dailyLimit = try c.decodeIfPresent(Int.self, forKey: .dailyLimit) ?? 40
        mobileLimit = try c.decodeIfPresent(Int.self, forKey: .mobileLimit) ?? 25
        desktopLimit = try c.decodeIfPresent(Int.self, forKey: .desktopLimit) ?? 20
        deviceSplit = try c.decodeIfPresent(Bool.self, forKey: .deviceSplit) ?? true
        quietOutsideWindow = try c.decodeIfPresent(Bool.self, forKey: .quietOutsideWindow) ?? true
        minutesPerItem = try c.decodeIfPresent(Int.self, forKey: .minutesPerItem) ?? 3
        pushWindows = try c.decodeIfPresent([ReviewPushWindow].self, forKey: .pushWindows) ?? []
        weekly = try c.decodeIfPresent(ReviewWeeklySetting.self, forKey: .weekly)
    }
}

struct ReviewServerItem: Codable, Identifiable, Equatable {
    var kind: String
    var key: String
    var name: String
    var subject: String
    var point: String
    var reason: String
    var device: String
    var ef: Double
    var intervalDays: Int
    var reps: Int
    var lapses: Int
    var strength: Int
    var mastery: Int
    var lastGrade: String
    var lastReviewedAt: String
    var nextDue: String
    var reviewCount: Int
    var againCount: Int
    var totalMinutes: Int
    var addedAt: String
    var due: Bool?

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case kind, key, name, subject, point, reason, device, ef, intervalDays, reps, lapses
        case strength, mastery, lastGrade, lastReviewedAt, nextDue, reviewCount, againCount
        case totalMinutes, addedAt, due
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "point"
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? key
        subject = try c.decodeIfPresent(String.self, forKey: .subject) ?? ""
        point = try c.decodeIfPresent(String.self, forKey: .point) ?? ""
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        device = try c.decodeIfPresent(String.self, forKey: .device) ?? "mobile"
        ef = try c.decodeIfPresent(Double.self, forKey: .ef) ?? 2.5
        intervalDays = try c.decodeIfPresent(Int.self, forKey: .intervalDays) ?? 0
        reps = try c.decodeIfPresent(Int.self, forKey: .reps) ?? 0
        lapses = try c.decodeIfPresent(Int.self, forKey: .lapses) ?? 0
        strength = try c.decodeIfPresent(Int.self, forKey: .strength) ?? 5
        mastery = try c.decodeIfPresent(Int.self, forKey: .mastery) ?? 5
        lastGrade = try c.decodeIfPresent(String.self, forKey: .lastGrade) ?? ""
        lastReviewedAt = try c.decodeIfPresent(String.self, forKey: .lastReviewedAt) ?? ""
        nextDue = try c.decodeIfPresent(String.self, forKey: .nextDue) ?? ""
        reviewCount = try c.decodeIfPresent(Int.self, forKey: .reviewCount) ?? 0
        againCount = try c.decodeIfPresent(Int.self, forKey: .againCount) ?? 0
        totalMinutes = try c.decodeIfPresent(Int.self, forKey: .totalMinutes) ?? 0
        addedAt = try c.decodeIfPresent(String.self, forKey: .addedAt) ?? ""
        due = try c.decodeIfPresent(Bool.self, forKey: .due)
    }

    init(kind: String, key: String, name: String, subject: String,
         point: String, reason: String, device: String) {
        self.kind = kind
        self.key = key
        self.name = name
        self.subject = subject
        self.point = point
        self.reason = reason
        self.device = device
        self.ef = 2.5
        self.intervalDays = 0
        self.reps = 0
        self.lapses = 0
        self.strength = 5
        self.mastery = 5
        self.lastGrade = ""
        self.lastReviewedAt = ""
        self.nextDue = ""
        self.reviewCount = 0
        self.againCount = 0
        self.totalMinutes = 0
        self.addedAt = ""
        self.due = nil
    }

    var kindLabel: String {
        switch kind {
        case "mistake": return "错题"
        case "word": return "单词"
        default: return "考点"
        }
    }
}

struct ReviewDueCounts: Codable, Equatable {
    var mobile: Int
    var desktop: Int

    enum CodingKeys: String, CodingKey { case mobile, desktop }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mobile = try c.decodeIfPresent(Int.self, forKey: .mobile) ?? 0
        desktop = try c.decodeIfPresent(Int.self, forKey: .desktop) ?? 0
    }
}

struct ReviewKindStat: Codable, Equatable {
    var total: Int
    var due: Int
    var mastery: Int

    enum CodingKeys: String, CodingKey { case total, due, mastery }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        due = try c.decodeIfPresent(Int.self, forKey: .due) ?? 0
        mastery = try c.decodeIfPresent(Int.self, forKey: .mastery) ?? 0
    }
}

struct ReviewServerStats: Codable, Equatable {
    var byKind: [String: ReviewKindStat]
    var todayDone: Int
    var todayDue: Int

    enum CodingKeys: String, CodingKey { case byKind, todayDone, todayDue }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        byKind = try c.decodeIfPresent([String: ReviewKindStat].self, forKey: .byKind) ?? [:]
        todayDone = try c.decodeIfPresent(Int.self, forKey: .todayDone) ?? 0
        todayDue = try c.decodeIfPresent(Int.self, forKey: .todayDue) ?? 0
    }
}

struct ReviewServerState: Codable {
    var ok: Bool
    var user: String
    var today: String
    var updatedAt: String
    var settings: ReviewServerSettings?
    var items: [ReviewServerItem]
    var due: ReviewDueCounts
    var stats: ReviewServerStats?
    var pushWindowOpen: Bool
    var nextPushWindow: String

    enum CodingKeys: String, CodingKey {
        case ok, user, today, updatedAt, settings, items, due, stats, pushWindowOpen, nextPushWindow
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? ""
        today = try c.decodeIfPresent(String.self, forKey: .today) ?? ""
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
        settings = try c.decodeIfPresent(ReviewServerSettings.self, forKey: .settings)
        items = try c.decodeIfPresent([ReviewServerItem].self, forKey: .items) ?? []
        due = try c.decodeIfPresent(ReviewDueCounts.self, forKey: .due) ?? ReviewDueCounts.empty
        stats = try c.decodeIfPresent(ReviewServerStats.self, forKey: .stats)
        pushWindowOpen = try c.decodeIfPresent(Bool.self, forKey: .pushWindowOpen) ?? true
        nextPushWindow = try c.decodeIfPresent(String.self, forKey: .nextPushWindow) ?? ""
    }
}

extension ReviewDueCounts {
    static let empty = ReviewDueCounts(mobile: 0, desktop: 0)

    init(mobile: Int, desktop: Int) {
        self.mobile = mobile
        self.desktop = desktop
    }
}

struct ReviewClaimResponse: Codable {
    var ok: Bool
    var device: String
    var today: String
    var count: Int
    var items: [ReviewServerItem]
    var pushWindowOpen: Bool
    var nextPushWindow: String

    enum CodingKeys: String, CodingKey {
        case ok, device, today, count, items, pushWindowOpen, nextPushWindow
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        device = try c.decodeIfPresent(String.self, forKey: .device) ?? "mobile"
        today = try c.decodeIfPresent(String.self, forKey: .today) ?? ""
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
        items = try c.decodeIfPresent([ReviewServerItem].self, forKey: .items) ?? []
        pushWindowOpen = try c.decodeIfPresent(Bool.self, forKey: .pushWindowOpen) ?? true
        nextPushWindow = try c.decodeIfPresent(String.self, forKey: .nextPushWindow) ?? ""
    }
}

struct ReviewGradeResponse: Codable {
    var ok: Bool
    var item: ReviewServerItem?
    var today: String

    enum CodingKeys: String, CodingKey { case ok, item, today }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        item = try c.decodeIfPresent(ReviewServerItem.self, forKey: .item)
        today = try c.decodeIfPresent(String.self, forKey: .today) ?? ""
    }
}

// MARK: - 推送时段计算
// 与服务端同一套规则：只在设定的放学后 / 周末白天推送，其余时间静默。

struct ReviewPushWindowCalculator {
    let windows: [ReviewPushWindow]
    let quietOutsideWindow: Bool

    static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    static func dayIndex(_ date: Date, calendar: Calendar = .current) -> Int {
        // Calendar.weekday: 1 = 周日 … 7 = 周六；服务端用 0 = 周日。
        return (calendar.component(.weekday, from: date) + 6) % 7
    }

    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard quietOutsideWindow else { return true }
        guard !windows.isEmpty else { return true }
        let dow = Self.dayIndex(date, calendar: calendar)
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let value = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        for w in windows where w.enabled {
            if !w.days.isEmpty && !w.days.contains(dow) { continue }
            guard let sm = Self.minutes(w.start), let em = Self.minutes(w.end) else { continue }
            if sm <= em {
                if value >= sm && value < em { return true }
            } else {
                if value >= sm || value < em { return true }
            }
        }
        return false
    }

    /// 下一次允许推送的时间；找不到返回 nil。
    func nextStart(after now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard !windows.isEmpty else { return nil }
        let today = calendar.startOfDay(for: now)
        for offset in 0..<8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let dow = Self.dayIndex(day, calendar: calendar)
            var candidates: [Date] = []
            for w in windows where w.enabled {
                if !w.days.isEmpty && !w.days.contains(dow) { continue }
                guard let sm = Self.minutes(w.start) else { continue }
                if let d = calendar.date(byAdding: .minute, value: sm, to: day), d > now {
                    candidates.append(d)
                }
            }
            if let best = candidates.min() { return best }
        }
        return nil
    }
}