import Foundation
import UserNotifications

/// 本地每日 / 每周学习简报。全部走 UNCalendarNotificationTrigger，
/// 不依赖服务器，也不申请后台推送；App 每次启动/回前台会重排未来 7 天。
@MainActor
final class StudyBriefScheduler {
    static let shared = StudyBriefScheduler()

    nonisolated static let identifierPrefix = "brief."
    private let center = UNUserNotificationCenter.current()

    private init() {}

    func schedule(store: LocalStore, review: ReviewStore?) async {
        let pending = await center.pendingNotificationRequests()
        let stale = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }

        let dailyOn = SystemIntegrationSettings.briefDailyEnabled
        let weeklyOn = SystemIntegrationSettings.briefWeeklyEnabled
        guard dailyOn || weeklyOn else { return }

        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        let now = Date()
        let calendar = Calendar.current

        if dailyOn, let parts = SystemIntegrationSettings.minutes(from: SystemIntegrationSettings.briefDailyTime) {
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                var comps = calendar.dateComponents([.year, .month, .day], from: day)
                comps.hour = parts.hour
                comps.minute = parts.minute
                guard let fireAt = calendar.date(from: comps), fireAt > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = offset == 0 ? "今日学习简报" : "今天的学习安排"
                content.body = dailyBody(store: store, review: review, date: day)
                content.sound = nil
                content.threadIdentifier = "brief.daily"
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let request = UNNotificationRequest(
                    identifier: "\(Self.identifierPrefix)daily.\(TaskDate.dayKey(for: day))",
                    content: content,
                    trigger: trigger
                )
                try? await center.add(request)
            }
        }

        if weeklyOn, let parts = SystemIntegrationSettings.minutes(from: SystemIntegrationSettings.briefWeeklyTime) {
            let weekday = SystemIntegrationSettings.briefWeeklyWeekday
            for offset in 0..<2 {
                guard let fireAt = nextWeekday(weekday, hour: parts.hour, minute: parts.minute,
                                               after: now, addingWeeks: offset, calendar: calendar) else { continue }
                var comps = calendar.dateComponents([.year, .month, .day], from: fireAt)
                comps.hour = parts.hour
                comps.minute = parts.minute
                let content = UNMutableNotificationContent()
                content.title = "本周学习简报"
                content.body = weeklyBody(store: store, review: review)
                content.sound = nil
                content.threadIdentifier = "brief.weekly"
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let request = UNNotificationRequest(
                    identifier: "\(Self.identifierPrefix)weekly.\(TaskDate.dayKey(for: fireAt))",
                    content: content,
                    trigger: trigger
                )
                try? await center.add(request)
            }
        }
    }

    /// 简报开关或时间变化后立即重排；失败静默，不阻塞设置页。
    func reschedule(store: LocalStore, review: ReviewStore?) {
        Task { await schedule(store: store, review: review) }
    }

    // MARK: - 内容

    private func dailyBody(store: LocalStore, review: ReviewStore?, date: Date) -> String {
        let tasks = store.tasks(onTaskDate: TaskDate.taskKey(for: date))
        let done = tasks.filter { store.status(for: $0.id) == "done" }.count
        let focusMinutes = SubjectTimeData.load(store)
            .filter { $0.date == TaskDate.dayKey(for: date) }
            .reduce(0) { $0 + $1.minutes }
        let dueVocab = VocabState(raw: store.rawValue(forKey: "ios.vocab")).dueWords().count
        let dueMistake = ExamMistakeStore.dueRecords(from: store).count
        let dueReview = review?.dueToday().count ?? 0

        var pieces: [String] = []
        if tasks.isEmpty {
            pieces.append("今天没有排任务")
        } else {
            pieces.append("完成 \(done)/\(tasks.count) 项")
        }
        if focusMinutes > 0 { pieces.append("专注 \(focusMinutes) 分钟") }
        if dueReview > 0 { pieces.append("考点到期 \(dueReview) 个") }
        if dueVocab > 0 { pieces.append("单词到期 \(dueVocab) 个") }
        if dueMistake > 0 { pieces.append("错题到期 \(dueMistake) 道") }
        if pieces.count == 1 {
            pieces.append("明天从最小的一步开始")
        }
        return pieces.joined(separator: " · ")
    }

    private func weeklyBody(store: LocalStore, review: ReviewStore?) -> String {
        let today = Date()
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
        let keys = Set(days.map { TaskDate.dayKey(for: $0) })
        let taskKeys = Set(days.map { TaskDate.taskKey(for: $0) })
        let minutes = SubjectTimeData.load(store)
            .filter { keys.contains($0.date) }
            .reduce(0) { $0 + $1.minutes }
        let records = (store.rawValue(forKey: "完成记录") as? [[String: Any]] ?? [])
            .filter { taskKeys.contains($0["date"] as? String ?? "") }
            .count
        let reviewDone = review?.doc.daily
            .filter { keys.contains($0.key) }
            .reduce(0) { $0 + $1.value.done } ?? 0

        var pieces = ["专注 \(minutes) 分钟", "完成 \(records) 项"]
        if reviewDone > 0 { pieces.append("考点复习 \(reviewDone) 个") }
        let due = review?.dueToday().count ?? 0
        if due > 0 { pieces.append("下周还有 \(due) 个到期") }
        return pieces.joined(separator: " · ")
    }

    // MARK: - 日期

    private func nextWeekday(_ weekday: Int, hour: Int, minute: Int,
                             after now: Date, addingWeeks: Int,
                             calendar: Calendar) -> Date? {
        var comps = DateComponents()
        comps.weekday = weekday
        comps.hour = hour
        comps.minute = minute
        guard var next = calendar.nextDate(after: now,
                                          matching: comps,
                                          matchingPolicy: .nextTimePreservingSmallerComponents) else {
            return nil
        }
        if addingWeeks > 0 {
            next = calendar.date(byAdding: .weekOfYear, value: addingWeeks, to: next) ?? next
        }
        return next
    }
}