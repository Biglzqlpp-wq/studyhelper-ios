import SwiftUI
import UserNotifications

@MainActor
final class NotificationProbe: ObservableObject {
    @Published var authText: String = "未知"
    @Published var pendingText: String = "—"
    @Published var lastText: String = "未开始"
    @Published var authorized: Bool = false
    @Published var errorText: String?

    private let center = UNUserNotificationCenter.current()

    func refresh() async {
        let settings = await center.notificationSettings()
        authText = Self.describe(settings.authorizationStatus)
        authorized = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        let requests = await center.pendingNotificationRequests()
        pendingText = "\(requests.count) 条待触发"
    }

    func requestAuthorization() async {
        errorText = nil
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            lastText = granted ? "已获得通知权限" : "用户拒绝通知权限"
            await refresh()
        } catch {
            errorText = String(describing: error)
            lastText = "请求权限失败"
        }
    }

    func scheduleBatch(count: Int = 5, gap: Int = 10) async {
        errorText = nil
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            lastText = "请先授予通知权限"
            return
        }
        do {
            for index in 1...count {
                let content = UNMutableNotificationContent()
                content.title = "探针通知 \(index)/\(count)"
                content.body = "第 \(index * gap) 秒触发，验证多条本地通知是否排队"
                content.sound = .default
                content.interruptionLevel = .active
                let trigger = UNTimeIntervalNotificationTrigger(
                    timeInterval: TimeInterval(index * gap),
                    repeats: false
                )
                let request = UNNotificationRequest(
                    identifier: "probe-\(index)-\(UUID().uuidString)",
                    content: content,
                    trigger: trigger
                )
                try await center.add(request)
            }
            lastText = "已排入 \(count) 条通知，间隔 \(gap) 秒"
            await refresh()
        } catch {
            errorText = String(describing: error)
            lastText = "排入通知失败"
        }
    }

    func clearAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        lastText = "已清空全部通知"
        Task { await refresh() }
    }

    private static func describe(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: return "未决定"
        case .denied: return "已拒绝"
        case .authorized: return "已授权"
        case .provisional: return "临时授权"
        case .ephemeral: return "临时会话"
        @unknown default: return "未知"
        }
    }
}
