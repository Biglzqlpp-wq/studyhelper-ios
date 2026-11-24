import Foundation
import UserNotifications
import Combine

enum ReminderSettingsKey {
    static let enabled = "fx.notify.enabled"
    static let quietFrom = "fx.notify.quietFrom"
    static let quietTo = "fx.notify.quietTo"
    static let extraTen = "fx.notify.extraTen"
    /// 新增任务时「提醒时间」的默认值，记住上一次的选择。
    static let lastReminderTime = "fx.notify.lastReminderTime"

    static func defaults() -> UserDefaults { .standard }

    static var isEnabled: Bool {
        let d = defaults()
        if d.object(forKey: enabled) == nil { return true }
        return d.bool(forKey: enabled)
    }

    static var currentQuietFrom: String { defaults().string(forKey: quietFrom) ?? "22:30" }
    static var currentQuietTo: String { defaults().string(forKey: quietTo) ?? "06:30" }
    static var extraTenEnabled: Bool { defaults().bool(forKey: extraTen) }
    static var lastReminderTimeValue: String {
        let text = defaults().string(forKey: lastReminderTime) ?? ""
        return text.isEmpty ? "20:30" : text
    }
}

/// 任务多次提醒调度器。
///
/// 规则（PRD FR-08）：
/// - 每个任务默认 4 个提醒点：提前 1 天 / 2 小时 / 10 分钟 / 到点；可再加 +10 分钟；
/// - 同一任务最多 5 条，全局待发控制在 60 条（系统 64 条上限留余量）；
/// - 受「总开关 + 夜间免打扰」约束；到点时间早于当前时刻的提醒直接丢弃；
/// - 任务完成后由调用方触发重排，旧提醒整体清空再按最新任务排。
@MainActor
final class ReminderScheduler: ObservableObject {
    static let shared = ReminderScheduler()

    nonisolated static let identifierPrefix = "task."
    nonisolated static let globalBudget = 60
    nonisolated static let categoryIdentifier = "TASK_REMINDER"
    nonisolated static let doneActionIdentifier = "TASK_DONE"

    @Published private(set) var pendingCount = 0
    @Published private(set) var authorized = false
    @Published private(set) var lastSummary = "尚未排程"

    private let center = UNUserNotificationCenter.current()

    private init() {}

    // MARK: - 权限

    func requestAuthorization() async {
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            lastSummary = "通知授权失败：\(error.localizedDescription)"
        }
        await refreshStatus()
    }

    func refreshStatus() async {
        let settings = await center.notificationSettings()
        authorized = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        let pending = await center.pendingNotificationRequests()
        pendingCount = pending.filter { $0.identifier.hasPrefix(Self.identifierPrefix) }.count
    }

    // MARK: - 重排

    /// 按当前任务全集重排任务提醒。调用方负责传入 `store.allTasks()`。
    func reschedule(tasks: [PlanTask]) async {
        let pending = await center.pendingNotificationRequests()
        let stale = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }

        await refreshStatus()

        guard ReminderSettingsKey.isEnabled else {
            lastSummary = "总开关已关闭，不排提醒"
            pendingCount = 0
            return
        }
        guard authorized else {
            lastSummary = "通知权限未开启，仅在 App 内提醒"
            pendingCount = 0
            return
        }

        let items = Self.plan(tasks: tasks,
                              extraTen: ReminderSettingsKey.extraTenEnabled,
                              quietFrom: ReminderSettingsKey.currentQuietFrom,
                              quietTo: ReminderSettingsKey.currentQuietTo,
                              limit: Self.globalBudget,
                              now: Date())

        for item in items {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.categoryIdentifier = Self.categoryIdentifier
            content.userInfo = ["taskID": item.taskID]
            content.threadIdentifier = "task-reminder"

            let interval = max(5, item.fireAt.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(identifier: item.identifier,
                                                content: content,
                                                trigger: trigger)
            try? await center.add(request)
        }

        pendingCount = items.count
        lastSummary = items.isEmpty
            ? "近期没有需要提醒的任务"
            : "已排 \(items.count) 条（上限 \(Self.globalBudget) 条）"
    }

    /// 按存档重排，跳过已完成 / 已停止的任务。
    func reschedule(store: LocalStore) async {
        await reschedule(tasks: Self.activeTasks(store))
    }

    /// 仍在进行、值得提醒的任务。
    static func activeTasks(_ store: LocalStore) -> [PlanTask] {
        store.allTasks().filter {
            let status = store.timer(for: $0.id).status
            return status != "done" && status != "stopped"
        }
    }

    /// 取消某个任务的全部提醒（任务完成/删除后调用）。
    func cancel(taskID: String) async {
        let pending = await center.pendingNotificationRequests()
        let hits = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix + taskID + ".") }
        if !hits.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: hits)
        }
        await refreshStatus()
    }

    // MARK: - 预览

    struct PreviewItem: Identifiable {
        let id: String
        let title: String
        let fireAt: Date
        let taskID: String
        var label: String { title }
    }

    /// 供提醒中心展示的「接下来会发什么」，不真正排程。
    func preview(tasks: [PlanTask], limit: Int = 8) -> [PreviewItem] {
        Self.plan(tasks: tasks,
                  extraTen: ReminderSettingsKey.extraTenEnabled,
                  quietFrom: ReminderSettingsKey.currentQuietFrom,
                  quietTo: ReminderSettingsKey.currentQuietTo,
                  limit: limit,
                  now: Date())
            .map { PreviewItem(id: $0.identifier, title: $0.title + " · " + Self.humanTime($0.fireAt), fireAt: $0.fireAt, taskID: $0.taskID) }
    }

    // MARK: - 纯计算

    struct Planned: Equatable {
        let identifier: String
        let taskID: String
        let title: String
        let body: String
        let fireAt: Date
    }

    /// 计算待排程提醒。纯函数，方便预览与排程共用同一套规则。
    static func plan(tasks: [PlanTask],
                     extraTen: Bool,
                     quietFrom: String,
                     quietTo: String,
                     limit: Int,
                     now: Date) -> [Planned] {
        let offsets: [Int] = extraTen ? [-1440, -120, -10, 0, 10] : [-1440, -120, -10, 0]
        var out: [Planned] = []

        for task in tasks where task.reminderEnabled {
            guard let base = taskDateTime(dayKey: task.date, time: task.reminderBaseTime, now: now) else { continue }
            for offset in offsets {
                guard let fireAt = Calendar.current.date(byAdding: .minute, value: offset, to: base) else { continue }
                if fireAt <= now.addingTimeInterval(5) { continue }
                if inQuietHours(fireAt, from: quietFrom, to: quietTo) { continue }

                let label: String
                switch offset {
                case -1440: label = "明天要做的任务"
                case -120: label = "还有 2 小时"
                case -10: label = "还有 10 分钟"
                case 0: label = "到点了"
                default: label = "补提醒 · 已经 10 分钟"
                }

                let timeText = task.reminderBaseTime ?? "未定时间"
                out.append(Planned(
                    identifier: "\(identifierPrefix)\(task.id).\(offset)",
                    taskID: task.id,
                    title: "\(task.name) · \(timeText)",
                    body: "\(label)｜\(task.slot)\(task.type.map { " · \($0)" } ?? "")",
                    fireAt: fireAt
                ))
            }
        }

        return out.sorted { $0.fireAt < $1.fireAt }.prefix(limit).map { $0 }
    }

    /// 解析 "MM.dd" + "HH:mm" 为具体时间点。跨年时自动补到明年。
    static func taskDateTime(dayKey: String, time: String?, now: Date) -> Date? {
        let dateParts = dayKey.split(separator: ".").compactMap { Int($0) }
        guard dateParts.count == 2 else { return nil }
        let timeText = (time?.isEmpty == false) ? time! : "09:00"
        let timeParts = timeText.split(separator: ":").compactMap { Int($0) }
        guard timeParts.count == 2 else { return nil }

        var comps = DateComponents()
        comps.year = Calendar.current.component(.year, from: now)
        comps.month = dateParts[0]
        comps.day = dateParts[1]
        comps.hour = timeParts[0]
        comps.minute = timeParts[1]

        guard var date = Calendar.current.date(from: comps) else { return nil }
        // 存档里日期不带年份：落在半年前的一律视为明年。
        if date < now.addingTimeInterval(-180 * 86_400) {
            comps.year = (comps.year ?? 0) + 1
            date = Calendar.current.date(from: comps) ?? date
        }
        return date
    }

    /// 免打扰时段判断，支持跨午夜（如 22:30 → 06:30）。
    static func inQuietHours(_ date: Date, from: String, to: String) -> Bool {
        guard let fromMinutes = minutes(from: from), let toMinutes = minutes(from: to), fromMinutes != toMinutes else {
            return false
        }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        let value = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        if fromMinutes < toMinutes {
            return value >= fromMinutes && value < toMinutes
        }
        return value >= fromMinutes || value < toMinutes
    }

    private static func minutes(from text: String) -> Int? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    private static func humanTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: date)
    }
}
