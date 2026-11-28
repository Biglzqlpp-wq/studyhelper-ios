import Foundation

/// 日程倒计时只使用用户明确填写的 MM.dd + HH:mm。
/// 不使用时段兜底、提醒时间或 09:00，避免制造不存在的日程。
struct PlanScheduleMoment: Equatable {
    let startAt: Date
    let endAt: Date
    let durationMinutes: Int
}

enum PlanSchedulePhase: Equatable {
    case missingTime
    case invalidTime
    case inactive
    case beforeStart
    case inProgress
    case ended
}

enum PlanScheduleTimeline {
    static func moment(for task: PlanTask, now: Date = Date(),
                       calendar: Calendar = .current) -> PlanScheduleMoment? {
        guard let time = task.time?.trimmingCharacters(in: .whitespacesAndNewlines),
              !time.isEmpty else { return nil }
        let dayParts = task.date.split(separator: ".", omittingEmptySubsequences: false)
        let timeParts = time.split(separator: ":", omittingEmptySubsequences: false)
        guard dayParts.count == 2, timeParts.count == 2,
              dayParts.allSatisfy({ $0.count >= 1 && $0.count <= 2 }),
              timeParts.allSatisfy({ $0.count >= 1 && $0.count <= 2 }),
              let month = Int(dayParts[0]), let day = Int(dayParts[1]),
              let hour = Int(timeParts[0]), let minute = Int(timeParts[1]),
              (1...12).contains(month), (1...31).contains(day),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }

        var components = calendar.dateComponents([.year], from: now)
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        guard var start = calendar.date(from: components),
              calendar.component(.month, from: start) == month,
              calendar.component(.day, from: start) == day else { return nil }

        // 与既有提醒一致：半年前 MM.dd 视为明年；今天的过去时间仍保留为今天。
        if start.timeIntervalSince(now) < -180 * 24 * 3600 {
            guard let nextYear = calendar.date(byAdding: .year, value: 1, to: start) else { return nil }
            start = nextYear
        }
        guard start.timeIntervalSince(now) <= 370 * 24 * 3600 else { return nil }
        let duration = max(5, min(24 * 60, task.plannedMinutes ?? 45))
        return PlanScheduleMoment(startAt: start,
                                  endAt: start.addingTimeInterval(TimeInterval(duration * 60)),
                                  durationMinutes: duration)
    }

    static func phase(for task: PlanTask, status: String, now: Date = Date(),
                      calendar: Calendar = .current) -> PlanSchedulePhase {
        if status == "done" || status == "stopped" { return .inactive }
        guard let time = task.time?.trimmingCharacters(in: .whitespacesAndNewlines),
              !time.isEmpty else { return .missingTime }
        guard let value = moment(for: task, now: now, calendar: calendar) else { return .invalidTime }
        if now < value.startAt { return .beforeStart }
        if now < value.endAt { return .inProgress }
        return .ended
    }

    static func remainingText(until date: Date, now: Date = Date()) -> String {
        text(max(0, Int(ceil(date.timeIntervalSince(now)))))
    }

    static func text(_ seconds: Int) -> String {
        let value = max(0, seconds)
        let days = value / 86_400
        let hours = (value % 86_400) / 3_600
        let minutes = (value % 3_600) / 60
        let secs = value % 60
        if days > 0 { return String(format: "%d天 %02d:%02d:%02d", days, hours, minutes, secs) }
        if hours > 0 { return String(format: "%02d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func startLabel(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.calendar = calendar
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}

/// 当前选定日程只记在当前账号的本机偏好里，不污染同步快照。
enum PlanScheduleSelectionStore {
    static func load(spaceID: String) -> String? {
        let value = UserDefaults.standard.string(forKey: key(spaceID))
        return value?.isEmpty == false ? value : nil
    }

    static func save(_ taskID: String?, spaceID: String) {
        let defaults = UserDefaults.standard
        if let taskID, !taskID.isEmpty {
            defaults.set(taskID, forKey: key(spaceID))
        } else {
            defaults.removeObject(forKey: key(spaceID))
        }
    }

    private static func key(_ spaceID: String) -> String {
        "ios.plan.schedule.\(spaceID)"
    }
}
