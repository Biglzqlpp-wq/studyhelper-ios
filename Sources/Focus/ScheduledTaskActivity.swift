import ActivityKit
import Foundation

/// 任务到点自动出现在灵动岛（iOS 26 预约启动）。
///
/// 系统限制：预约也要占并发名额，因此只预约最近的 1–2 个任务；
/// 到点由系统在后台启动，不依赖 App 存活。失败（名额不足/系统限制）时静默跳过，
/// 对应任务仍由 `ReminderScheduler` 的本地通知兜底。
@MainActor
final class ScheduledTaskActivity {
    static let shared = ScheduledTaskActivity()

    private var scheduled: [Activity<FocusActivityAttributes>] = []

    private init() {}

    /// 按当前任务重排预约启动。在 App 启动、回前台、任务变化时调用。
    func reschedule(store: LocalStore, now: Date = Date()) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        endAll()

        let upcoming = ReminderScheduler.activeTasks(store)
            .compactMap { task -> (PlanTask, Date)? in
                guard let start = ReminderScheduler.taskDateTime(dayKey: task.fullDate ?? task.date,
                                                                 time: task.time,
                                                                 now: now),
                      start > now.addingTimeInterval(120),
                      start < now.addingTimeInterval(36 * 3600) else { return nil }
                return (task, start)
            }
            .sorted { $0.1 < $1.1 }
            .prefix(2)

        for (task, start) in upcoming {
            let minutes = max(5, task.plannedMinutes ?? 45)
            let endAt = start.addingTimeInterval(TimeInterval(minutes * 60))
            let attributes = FocusActivityAttributes(title: task.name,
                                                     subject: subjectName(task),
                                                     totalMinutes: minutes)
            let state = FocusActivityAttributes.ContentState(endAt: endAt,
                                                             paused: false,
                                                             pausedRemaining: nil,
                                                             note: "任务开始")
            let content = ActivityContent(state: state, staleDate: endAt)
            let alert = AlertConfiguration(title: "\(task.name) 开始了",
                                           body: "灵动岛已就位，去专注吧。",
                                           sound: .default)
            do {
                let activity = try Activity.request(attributes: attributes,
                                                    content: content,
                                                    pushType: nil,
                                                    style: .standard,
                                                    alertConfiguration: alert,
                                                    start: start)
                scheduled.append(activity)
            } catch {
                // 并发名额不足或系统限制：跳过，通知仍会到点提醒。
            }
        }
    }

    /// 结束本管理器登记的活动，并清理系统里遗留的 pending 预约。
    func endAll() {
        let current = scheduled
        scheduled = []
        for activity in Activity<FocusActivityAttributes>.activities where activity.activityState == .pending {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        for activity in current {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func subjectName(_ task: PlanTask) -> String {
        let head = task.name
            .split(separator: "·")
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if !head.isEmpty { return head }
        if let type = task.type, !type.isEmpty { return type }
        return "专注"
    }
}
