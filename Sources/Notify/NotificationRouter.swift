import Combine
import Foundation
import UserNotifications

/// 通知点击与前台展示的统一入口。
/// 「完成」快捷动作会直接结算对应任务，并重排剩余提醒；
/// 同时监听存档变化，任务新增/改期/完成后自动重排（2 秒防抖）。
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    private weak var store: LocalStore?
    private var cancellables = Set<AnyCancellable>()
    private var lastFingerprint = ""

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

        lastFingerprint = Self.fingerprint(store)
        store.objectWillChange
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                Task { @MainActor in self.handleStoreChange(store) }
            }
            .store(in: &cancellables)
    }

    @MainActor
    private func handleStoreChange(_ store: LocalStore) {
        let fingerprint = Self.fingerprint(store)
        guard fingerprint != lastFingerprint else { return }
        lastFingerprint = fingerprint
        Task {
            await ReminderScheduler.shared.reschedule(store: store)
            ScheduledTaskActivity.shared.reschedule(store: store)
            PlanScheduleActivity.shared.reconcile(store: store)
        }
    }

    /// 只关心会影响排程的字段，避免同步/计时抖动造成无意义重排。
    @MainActor
    private static func fingerprint(_ store: LocalStore) -> String {
        store.allTasks().map { task in
            "\(task.id)|\(task.time ?? "")|\(task.reminderEnabled)|\(task.reminderTime ?? "")|\(store.timer(for: task.id).status)"
        }.joined(separator: ";")
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async
    -> UNNotificationPresentationOptions {
        // 系统专注模式下只保留专注计时自己的提醒，其余学习提醒静默进列表。
        if SystemDND.isActive,
           SystemIntegrationSettings.filterNotifications,
           notification.request.content.threadIdentifier != "focus" {
            return [.list]
        }
        return [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == ReminderScheduler.doneActionIdentifier else { return }
        let info = response.notification.request.content.userInfo
        guard let taskID = info["taskID"] as? String else { return }

        let handled: Bool = await MainActor.run {
            guard let store = self.store,
                  let task = store.allTasks().first(where: { $0.id == taskID }) else { return false }
            let elapsed = store.timer(for: taskID).elapsedMs(now: Date())
            store.finishTask(task, status: "done", elapsedMs: elapsed, from: "notification")
            return true
        }
        guard handled, let store = self.store else { return }
        await ReminderScheduler.shared.reschedule(store: store)
    }
}
