import SwiftUI

/// 日历事件类型与配色（对齐 PRD FR-10）。
enum CalendarKind: String, CaseIterable, Identifiable {
    case task
    case course
    case exam
    case focus
    case paper
    case life

    var id: String { rawValue }

    var title: String {
        switch self {
        case .task: return "任务"
        case .course: return "课程"
        case .exam: return "考试"
        case .focus: return "专注"
        case .paper: return "试卷复习"
        case .life: return "生活"
        }
    }

    var color: Color {
        switch self {
        case .task: return DS.Palette.accent
        case .course: return DS.Palette.cold
        case .exam: return Color(hex: 0xF2663A)
        case .focus: return Color(hex: 0x3FB3A6)
        case .paper: return DS.Palette.accentDeep
        case .life: return DS.Palette.rust
        }
    }

    static func of(_ raw: String) -> CalendarKind {
        CalendarKind(rawValue: raw) ?? .task
    }
}

struct CalendarEvent: Identifiable, Equatable {
    var id: String
    var title: String
    var kind: String
    var subject: String
    var start: Date
    var end: Date?
    var allDay: Bool
    var remind: [Int]
    var done: Bool
    var note: String
    /// 对应系统日历里那条事件的标识；为空表示只存在 App 内。
    /// 有它就只做更新、不再新建，避免反复同步出现重复条目。
    var ekIdentifier: String?
    var memoLevel: Int? = nil

    var dayKey: String { EventDate.dayKey(start) }
    var timeText: String { allDay ? "全天" : EventDate.timeKey(start) }

    static func make(title: String, kind: CalendarKind, subject: String,
                     start: Date, end: Date?, allDay: Bool,
                     remind: [Int], note: String = "") -> CalendarEvent {
        CalendarEvent(id: UUID().uuidString,
                      title: title,
                      kind: kind.rawValue,
                      subject: subject,
                      start: start,
                      end: allDay ? nil : end,
                      allDay: allDay,
                      remind: remind,
                      done: false,
                      note: note,
                      ekIdentifier: nil)
    }
}

enum EventDate {
    static let dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    static func dayKey(_ date: Date) -> String { dayFmt.string(from: date) }
    static func timeKey(_ date: Date) -> String { timeFmt.string(from: date) }
}

/// 事件的本地读写。键名 `ios.calendar`，数组元素字段见 PRD 6.5。
@MainActor
enum CalendarData {
    static let storageKey = "ios.calendar"

    static func load(_ store: LocalStore) -> [CalendarEvent] {
        guard let rows = store.rawValue(forKey: storageKey) as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard let title = row["title"] as? String,
                  let startRaw = row["start"] as? Double else { return nil }
            let start = Date(timeIntervalSince1970: startRaw)
            return CalendarEvent(
                id: row["id"] as? String ?? UUID().uuidString,
                title: title,
                kind: row["kind"] as? String ?? CalendarKind.task.rawValue,
                subject: row["subject"] as? String ?? "",
                start: start,
                end: (row["end"] as? Double).map { Date(timeIntervalSince1970: $0) },
                allDay: row["allDay"] as? Bool ?? false,
                remind: (row["remind"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? [],
                done: row["done"] as? Bool ?? false,
                note: row["note"] as? String ?? "",
                ekIdentifier: row["ekIdentifier"] as? String,
                memoLevel: row["memoLevel"] as? Int
            )
        }
        .sorted { $0.start < $1.start }
    }

    @discardableResult
    static func save(_ events: [CalendarEvent], to store: LocalStore) -> Bool {
        if let raw = store.rawValue(forKey:storageKey) {
            guard let existing = raw as? [[String:Any]], existing.count == load(store).count else { return false }
        }
        guard Set(events.map(\.id)).count == events.count else { return false }
        let rows: [[String: Any]] = events.map { event in
            var row: [String: Any] = [
                "id": event.id,
                "title": event.title,
                "kind": event.kind,
                "subject": event.subject,
                "start": event.start.timeIntervalSince1970,
                "allDay": event.allDay,
                "remind": event.remind,
                "done": event.done,
                "note": event.note
            ]
            if let end = event.end { row["end"] = end.timeIntervalSince1970 }
            if let ekIdentifier = event.ekIdentifier { row["ekIdentifier"] = ekIdentifier }
            if let level = event.memoLevel { row["memoLevel"] = level }
            return row
        }
        do {
            _ = try store.commitStudyEdit(owner:store.spaceID, version:store.dataVersion, keys:[storageKey]) {
                $0[storageKey] = rows
            }
            MemoAlarms.refresh(store)
            return true
        } catch { return false }
    }
}

/// 学习记录（完成记录）里能用于日历叠加的部分。
struct StudyRecord: Identifiable {
    let id: String
    let task: String
    let dayKey: String      // yyyy-MM-dd
    let minutes: Double
    let status: String

    @MainActor
    static func load(_ store: LocalStore) -> [StudyRecord] {
        guard let rows = store.rawValue(forKey: "完成记录") as? [[String: Any]] else { return [] }
        let now = Date()
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: now)
        return rows.enumerated().compactMap { index, row -> StudyRecord? in
            guard let task = row["task"] as? String,
                  let minutes = row["minutes"] as? NSNumber,
                  minutes.doubleValue.isFinite, (0...1440).contains(minutes.doubleValue) else { return nil }
            let raw = row["date"] as? String ?? ""
            let key: String
            if let stamped = CompletionHistory.day(row["completedAt"] as? String ?? "") ?? CompletionHistory.day(raw) {
                key = stamped
            } else {
                // 旧计划只有 MM.dd。跨年查看时选择离今天最近的一次，避免把 12 月记录推到明年底。
                let parts = raw.split(separator: ".")
                guard parts.count == 2, let month = Int(parts[0]), let day = Int(parts[1]) else { return nil }
                let candidates = (year - 1...year + 1).compactMap { y in
                    DiaryBook.date(String(format: "%04d-%02d-%02d", y, month, day))
                }
                guard let nearest = candidates.min(by: { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }) else { return nil }
                key = EventDate.dayKey(nearest)
            }
            return StudyRecord(id: "\(key)|\(index)",
                               task: task,
                               dayKey: key,
                               minutes: minutes.doubleValue,
                               status: row["status"] as? String ?? "")
        }
    }
}
