import Foundation
import UserNotifications
import Combine

enum ReminderSettingsKey {
    static let enabled = "fx.notify.enabled"
    static let quietFrom = "fx.notify.quietFrom"
    static let quietTo = "fx.notify.quietTo"
    static let extraTen = "fx.notify.extraTen"
    static let early = "fx.notify.early"
    static let paper = "fx.notify.paper"
    static let useRoutine = "fx.notify.useRoutine"
    static let names = "fx.notify.names"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabled) as? Bool ?? true }
    static var useWindows: Bool { UserDefaults.standard.object(forKey: useRoutine) as? Bool ?? true }
    static var policy: ReminderLogic.Policy {
        let d = UserDefaults.standard
        return .init(quietFrom:d.string(forKey:quietFrom) ?? "22:30",
                     quietTo:d.string(forKey:quietTo) ?? "06:30",
                     early:d.bool(forKey:early), followUp:d.bool(forKey:extraTen),
                     paper:d.bool(forKey:paper), names:d.bool(forKey:names))
    }
}

@MainActor
final class ReminderScheduler: ObservableObject {
    static let shared = ReminderScheduler()
    nonisolated static let identifierPrefix = "task."
    nonisolated static let categoryIdentifier = "TASK_REMINDER"
    nonisolated static let openActionIdentifier = "TASK_OPEN"
    @Published private(set) var pendingCount = 0
    @Published private(set) var authorized = false
    @Published private(set) var denied = false
    @Published private(set) var lastSummary = "正在读取系统通知"
    @Published private(set) var queue: [ReminderLogic.Item] = []
    @Published private(set) var failure: String?
    private let center = UNUserNotificationCenter.current()
    private var running = false
    private var rerun = false
    private init() {}

    func requestAuthorization() async {
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
            failure = nil
        } catch {
            failure = "未能申请通知，请在系统设置中检查权限。"
        }
        await refreshStatus()
    }

    func refreshStatus() async {
        let state = await center.notificationSettings()
        authorized = [.authorized,.provisional,.ephemeral].contains(state.authorizationStatus)
        denied = state.authorizationStatus == .denied
        if authorized { failure = nil }
    }

    static func taskDateTime(dayKey: String, time: String?, now: Date) -> Date? {
        ReminderLogic.date(dayKey, time, now: now)
    }

    static func activeTasks(_ store: LocalStore) -> [PlanTask] {
        store.allTasks().filter { ReminderLogic.eligible($0, status:store.status(for:$0.id)) }
    }

    private static var muted: Bool {
        SystemDND.isActive && SystemIntegrationSettings.filterNotifications
    }

    func reschedule(store: LocalStore) async {
        if running { rerun = true; return }
        running = true
        defer { running = false }
        repeat {
            rerun = false
            await reconcile(store)
        } while rerun
    }

    private func reconcile(_ store: LocalStore) async {
        await refreshStatus()
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        let existing = pending.filter { $0.identifier.hasPrefix(Self.identifierPrefix) }
        let room = max(0, min(48, 60 - (pending.count - existing.count)))
        let owner = store.spaceFileToken
        let policy = ReminderSettingsKey.policy
        let enabled = ReminderSettingsKey.isEnabled && authorized && !Self.muted
        let tasks = enabled ? Self.activeTasks(store) : []
        let routine = ReminderSettingsKey.useWindows && UserDefaults.standard.data(forKey:"sh.week.1." + owner) != nil
        let options = QuickWeekEngine.Options.read(owner)
        var invalidRoutine = false
        let plan = ReminderLogic.plan(tasks:tasks, owner:owner, policy:policy, now:Date(), limit:room) { day in
            guard routine else { return nil }
            do { return try QuickWeekEngine.window(options, date:day, now:0, limit:1440).slots }
            catch { invalidRoutine = true; return [] }
        }
        let desired = Set(plan.items.map(\.id))
        let current = Set(existing.map(\.identifier))
        let obsolete = current.subtracting(desired)
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers:Array(obsolete)) }

        let posted = delivered.filter { $0.request.identifier.hasPrefix(Self.identifierPrefix) }
        if !posted.isEmpty {
            let valid = Set(tasks.map { ReminderLogic.key($0, owner:owner) })
            let expired = posted.compactMap { note -> String? in
                let keys = note.request.content.userInfo["targets"] as? [String] ?? []
                if keys.isEmpty || !Set(keys).isSubset(of:valid) || (!policy.names && note.request.content.userInfo["named"] as? Bool == true) {
                    return note.request.identifier
                }
                return nil
            }
            if !expired.isEmpty { center.removeDeliveredNotifications(withIdentifiers:expired) }
        }

        for item in plan.items where !current.contains(item.id) {
            if rerun || store.spaceFileToken != owner || Self.muted || !ReminderSettingsKey.isEnabled {
                rerun = true
                return
            }
            guard item.fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.categoryIdentifier = Self.categoryIdentifier
            content.threadIdentifier = "task-reminder"
            content.sound = .default
            content.userInfo = ["targets":item.keys, "named":policy.names]
            let c = Calendar(identifier:.gregorian).dateComponents([.year,.month,.day,.hour,.minute,.second], from:item.fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching:c, repeats:false)
            do { try await center.add(UNNotificationRequest(identifier:item.id, content:content, trigger:trigger)) }
            catch { continue } // The system queue below is authoritative, including failed additions.
        }
        let actual = await center.pendingNotificationRequests()
        if owner != store.spaceFileToken || enabled != (ReminderSettingsKey.isEnabled && authorized && !Self.muted) {
            rerun = true
            return
        }
        let ids = Set(actual.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) })
        pendingCount = ids.count
        queue = plan.items.filter { ids.contains($0.id) }
        var lines: [String] = []
        if !ReminderSettingsKey.isEnabled { lines.append("已暂停计划和待办提醒") }
        else if !authorized { lines.append(denied ? "前往系统设置，允许通知" : "允许通知后，锁屏也能收到提醒") }
        else if Self.muted { lines.append("应用内免打扰中，关闭后重新排程") }
        else {
            lines.append(queue.isEmpty ? "暂无待发提醒" : "系统已安排 \(queue.count) 条")
            if plan.deferred > 0 { lines.append("\(plan.deferred) 条将在下次打开或同步时补排") }
            if plan.muted > 0 { lines.append("\(plan.muted) 次在免打扰或可用时段外") }
            if plan.invalid > 0 { lines.append("请核对日期和时间") }
            if invalidRoutine { lines.append("请在七天安排里核对可用时段") }
        }
        if ids != desired { lines.append("有提醒未能更新，请点重新检查") }
        lastSummary = lines.joined(separator:" · ")
    }
}
