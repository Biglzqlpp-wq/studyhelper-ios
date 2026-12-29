import Combine
import Foundation
import UserNotifications

/// Opening is always foreground-only. Completion is verified in the current account.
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

        let open = UNNotificationAction(identifier: ReminderScheduler.openActionIdentifier,
                                        title: "查看待办与计时",
                                        options: [.foreground,.authenticationRequired])
        let category = UNNotificationCategory(identifier: ReminderScheduler.categoryIdentifier,
                                              actions: [open],
                                              intentIdentifiers: [],
                                              options: [])
        center.setNotificationCategories([category])

        cancellables.removeAll()
        lastFingerprint = Self.fingerprint(store)
        store.objectWillChange
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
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
        var value = Hasher()
        value.combine(store.spaceFileToken)
        for task in store.allTasks() {
            value.combine(task)
            value.combine(store.status(for:task.id))
        }
        return String(value.finalize())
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
        let request = response.notification.request
        if request.identifier.hasPrefix("todayos.relay."), response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            let id = String(request.identifier.dropFirst("todayos.relay.".count))
            await MainActor.run { DeviceRelay.shared.receiveTap(id) }
            return
        }
        guard request.identifier.hasPrefix(ReminderScheduler.identifierPrefix),
              response.actionIdentifier == UNNotificationDefaultActionIdentifier ||
              response.actionIdentifier == ReminderScheduler.openActionIdentifier else { return }
        let keys = request.content.userInfo["targets"] as? [String] ?? []
        await MainActor.run {
            let router = AppRouter.shared
            router.route = nil
            router.reminder = ReminderDestination(keys: keys)
        }
    }
}
