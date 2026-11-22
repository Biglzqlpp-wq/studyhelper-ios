import Foundation
import UserNotifications

/// 通知点击与前台展示的统一入口。
/// 「完成」快捷动作会直接结算对应任务，并重排剩余提醒。
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    private weak var store: LocalStore?

    @MainActor
    func configure(store: LocalStore) {
        self.store = store
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let done = UNNotificationAction(identifier: ReminderScheduler.doneActionIdentifier,
                                        title: "标记完成",
                                        options: [.authenticationRequired])
        let category = UNNotificationCategory(identifier: ReminderScheduler.categoryIdentifier,
                                              actions: [done],
                                              intentIdentifiers: [],
                                              options: [])
        center.setNotificationCategories([category])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async
    -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == ReminderScheduler.doneActionIdentifier else { return }
        let info = response.notification.request.content.userInfo
        guard let taskID = info["taskID"] as? String else { return }

        let tasks: [PlanTask] = await MainActor.run {
            guard let store = self.store else { return [] }
            guard let task = store.allTasks().first(where: { $0.id == taskID }) else { return [] }
            let elapsed = store.timer(for: taskID).elapsedMs(now: Date())
            store.finishTask(task, status: "done", elapsedMs: elapsed, from: "notification")
            return store.allTasks()
        }
        if !tasks.isEmpty {
            await ReminderScheduler.shared.reschedule(tasks: tasks)
        }
    }
}
