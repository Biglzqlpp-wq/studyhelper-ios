import ActivityKit
import Foundation
import UserNotifications
import Combine

extension Notification.Name {
    /// 专注会话结束（完成或放弃）。userInfo 含 completed / minutes / subject。
    static let focusSessionDidFinish = Notification.Name("studyhelper.focus.didFinish")
}

/// 一次专注倒计时的快照。持久化到 UserDefaults，冷启动/被杀后按时间戳恢复。
struct FocusSessionSnapshot: Codable, Equatable {
    var id: String
    var title: String
    var subject: String
    var totalMinutes: Int
    var startedAt: Date
    /// 运行中为结束时刻；暂停为 nil。
    var endAt: Date?
    /// 暂停时剩余秒数。
    var pausedRemaining: Int?
    var taskID: String?
    var allocatedSeconds: Int? = nil
    var pausedMilliseconds: Int? = nil

    var isPaused: Bool { pausedRemaining != nil }

    func remaining(at now: Date) -> Int {
        if let pausedRemaining { return max(0, pausedRemaining) }
        guard let endAt else { return totalMinutes * 60 }
        return max(0, Int(ceil(endAt.timeIntervalSince(now))))
    }
}

/// 专注计时引擎：以「开始时间 + 时长」为权威，不依赖后台每秒计数。
/// 灵动岛由系统按 `endAt` 自更新；重新打开 App 时按时间戳恢复。
@MainActor
final class FocusSessionEngine: ObservableObject {
    static let shared = FocusSessionEngine()

    /// Live Activity 最长活跃 8 小时，超过按结束处理。
    static let maxSessionSeconds = 8 * 3600

    @Published private(set) var snapshot: FocusSessionSnapshot?
    @Published var lastError: String?

    private var activity: Activity<FocusActivityAttributes>?
    /// 专注会话按存档空间分开存：A 的进行中计时不会在切到 B 后被 B 收尾。
    private var space = LocalStore.anonymousSpace
    private var storageKey: String { "fx.focus.snapshot." + space }
    private static let legacyStorageKey = "fx.focus.snapshot"
    private let center = UNUserNotificationCenter.current()

    private init() {
        load()
        adoptExistingActivity()
    }

    /// 账号空间切换：把当前空间的会话按原空间存好，再装载目标空间的会话，
    /// 连灵动岛与结束提醒一起换，避免跨账号串数据。
    func activateSpace(_ spaceID: String) {
        guard spaceID != space else { return }
        save()
        endActivity()
        cancelEndNotifications()
        space = spaceID
        snapshot = nil
        load()
        guard let snap = snapshot else { return }
        if !snap.isPaused { startActivity(for: snap) }
        if let endAt = snap.endAt {
            scheduleEndNotifications(seconds: Int(endAt.timeIntervalSinceNow), title: snap.title)
        }
    }

    // MARK: - 状态读取

    var isRunning: Bool { snapshot != nil && !(snapshot?.isPaused ?? false) }
    var isPaused: Bool { snapshot?.isPaused ?? false }
    var hasSession: Bool { snapshot != nil }

    func remaining(at now: Date = Date()) -> Int {
        snapshot?.remaining(at: now) ?? 0
    }

    // MARK: - 开始 / 暂停 / 继续

    /// 所有入口共用同一轮目标。跨设备接力只计剩余部分，正计时不建倒计时快照。
    @discardableResult
    func begin(_ task: PlanTask, store: LocalStore, minutes: Int, fromStudio: Bool = false) -> Bool {
        let studio = StudyStudioStore.shared
        studio.activate(store)
        if let current = studio.active {
            guard fromStudio, current.step.kind == "task", current.step.id == task.id else { return false }
        }
        activateSpace(store.spaceID)
        reconcile(store: store)
        guard !store.allTasks().contains(where: { store.timer(for: $0.id).isRunning }),
              !["done", "stopped", "已完成", "已终止"].contains(store.status(for: task.id)) else { return false }
        // 暂停的上一科已在任务中保留本轮剩余时间，切换任务只切换提醒。
        if let snap = snapshot, snap.isPaused, let old = snap.taskID, old != task.id {
            snapshot = nil
            save()
            endActivity()
            cancelEndNotifications()
        }
        if let snap = snapshot {
            guard snap.taskID == task.id, snap.isPaused else { return false }
            resume(store: store)
            return isRunning
        }
        let timer = store.timer(for: task.id)
        guard !timer.isRunning else { return false }
        let remaining = timer.pendingRoundMs
        let mode = min(480, max(0, minutes))
        let ms = max(0, timer.elapsedMs)
        let instant = Date()
        store.writeTimer(id: task.id, status: "running", elapsedMs: ms,
                         lastStart: Int(instant.timeIntervalSince1970 * 1000),
                         roundMinutes: remaining == nil ? mode : nil)
        if let left = remaining ?? (mode > 0 ? mode * 60_000 : nil) {
            let duration = remaining == nil ? mode : max((left + 59_999) / 60_000, (timer.roundLengthMs ?? 0) / 60_000)
            start(title: task.name, subject: QuickWeekEngine.subject(for: task), minutes: duration,
                  taskID: task.id, remainingMs: left, now: instant)
        }
        return true
    }

    func start(title: String, subject: String, minutes: Int, taskID: String?, remainingMs: Int? = nil, now: Date = Date()) {
        guard snapshot == nil else { return }
        let clamped = max(1, min(minutes, Self.maxSessionSeconds / 60))
        let duration = min(Double(Self.maxSessionSeconds),max(0.001, Double(remainingMs ?? clamped * 60_000) / 1000))
        let snap = FocusSessionSnapshot(
            id: UUID().uuidString,
            title: title,
            subject: subject,
            totalMinutes: clamped,
            startedAt: now,
            endAt: now.addingTimeInterval(duration),
            pausedRemaining: nil,
            taskID: taskID, allocatedSeconds: Int(ceil(duration))
        )
        snapshot = snap
        save()
        startActivity(for: snap)
        scheduleEndNotifications(seconds: Int(ceil(duration)), title: title)
    }

    func pause(store: LocalStore? = nil) {
        guard var snap = snapshot, !snap.isPaused, store == nil || store?.spaceID == space else { return }
        let now = Date()
        if let end = snap.endAt, now >= end { finish(store: store, reason: "到点自动结算"); return }
        if let id = snap.taskID, let store {
            let current = store.timer(for: id)
            guard current.timerDevice != "windows", current.isRunning else { reconcile(store: store); return }
        }
        snap.pausedMilliseconds = max(1, Int(ceil((snap.endAt ?? now).timeIntervalSince(now) * 1000)))
        snap.pausedRemaining = snap.remaining(at: now)
        snap.endAt = nil
        snapshot = snap
        save()
        updateActivity(for: snap)
        cancelEndNotifications()

        // 暂停即停表：任务用时不再按真实时间累计。
        if let taskID = snap.taskID, let store {
            let timer = store.timer(for: taskID)
            store.writeTimer(id: taskID,
                             status: "paused",
                             elapsedMs: timer.elapsedMs(now: now),
                             lastStart: nil)
        }
    }

    func resume(store: LocalStore? = nil) {
        if let studio = StudyStudioStore.shared.active, studio.step.kind != "task" || studio.step.id != snapshot?.taskID { return }
        guard var snap = snapshot, let remaining = snap.pausedRemaining, store == nil || store?.spaceID == space else { return }
        if let id = snap.taskID, let store {
            let current = store.timer(for:id)
            guard current.status == "paused", current.timerDevice != "windows",
                  !store.allTasks().contains(where: { store.timer(for: $0.id).isRunning })
            else { reconcile(store: store); return }
            if let ms = current.pendingRoundMs { snap.pausedMilliseconds = ms }
        }
        let now = Date()
        let remainingMs = snap.pausedMilliseconds ?? (max(1, remaining) * 1000)
        snap.endAt = now.addingTimeInterval(Double(remainingMs) / 1000)
        snap.pausedMilliseconds = nil
        snap.pausedRemaining = nil
        snapshot = snap
        save()
        updateActivity(for: snap)
        scheduleEndNotifications(seconds: max(1, remaining), title: snap.title)

        if let taskID = snap.taskID, let store {
            let timer = store.timer(for: taskID)
            store.writeTimer(id: taskID,
                             status: "running",
                             elapsedMs: timer.elapsedMs(now: now),
                             lastStart: Int(now.timeIntervalSince1970 * 1000))
        }
    }

    /// 结束并结算。`completed == false` 表示提前放弃。
    func finish(store: LocalStore?, completed: Bool = true, reason: String = "") {
        if let store, store.spaceID != space { return }
        guard let snap = snapshot else {
            endActivity()
            cancelEndNotifications()
            return
        }
        let now = Date()
        let remaining = snap.remaining(at: now)
        // Reaching a time target only settles elapsed time. Completing the task needs a separate tap.
        if let taskID = snap.taskID, let store {
            let timer = store.timer(for: taskID)
            if timer.timerDevice != "windows", timer.isRunning || timer.status == "paused" {
                let atTarget = snap.endAt.map { $0 <= now } ?? false
                let elapsed = timer.elapsedMs(now: min(snap.endAt ?? now, now))
                let ms = atTarget && timer.isRunning ? max(elapsed, timer.roundTargetMs ?? 0) : elapsed
                store.writeTimer(id: taskID, status: "paused", elapsedMs: ms, lastStart: nil,
                                 roundMinutes: atTarget ? nil : 0)
            }
        }
        let elapsedSeconds = max(0, (snap.allocatedSeconds ?? snap.totalMinutes * 60) - remaining)
        let minutes = elapsedSeconds / 60
        if minutes > 0 {
            store?.addSubjectTime(subject: snap.subject,
                                 minutes: minutes,
                                 source: "timer",
                                 note: completed ? reason : (reason.isEmpty ? "提前结束" : reason))
        }

        let finishedSubject = snap.subject
        let finishedMinutes = minutes
        snapshot = nil
        save()
        endActivity()
        cancelEndNotifications()

        // 每轮结束（含到点自动结算）都通知休息提示中心；提前放弃不算完成。
        NotificationCenter.default.post(
            name: .focusSessionDidFinish,
            object: nil,
            userInfo: [
                "completed": completed,
                "minutes": finishedMinutes,
                "subject": finishedSubject
            ]
        )
    }

    /// 回到前台 / 冷启动时调用：按时间戳补齐，超过 8 小时或已到点则自动收尾。
    func reconcile(store: LocalStore) {
        guard let snap = snapshot, store.spaceID == space else { return }

        if let id = snap.taskID {
            let current = store.timer(for:id)
            if current.timerDevice == "windows" || ["done","stopped","todo"].contains(current.status) {
                snapshot = nil; save(); endActivity(); cancelEndNotifications()
                return
            }
        }
        if snap.isPaused {
            // 暂停状态可以无限期保留，但超过 8 小时视为失效。
            if Date().timeIntervalSince(snap.startedAt) > TimeInterval(Self.maxSessionSeconds) {
                finish(store: store, completed: false, reason: "暂停超过 8 小时")
            }
            return
        }

        let now = Date()
        guard let endAt = snap.endAt else { return }
        if now >= endAt {
            finish(store: store, completed: true, reason: "到点自动结算")
        } else if now.timeIntervalSince(snap.startedAt) > TimeInterval(Self.maxSessionSeconds) {
            finish(store: store, completed: false, reason: "超过 8 小时上限")
        }
    }

    // MARK: - Live Activity

    private func startActivity(for snap: FocusSessionSnapshot) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            lastError = "系统未允许实时活动，已降级为通知 + 应用内计时"
            return
        }
        // 同一时间只保留一个专注活动。
        for stale in Activity<FocusActivityAttributes>.activities {
            Task { await stale.end(nil, dismissalPolicy: .immediate) }
        }
        let attributes = FocusActivityAttributes(title: snap.title,
                                                 subject: snap.subject,
                                                 totalMinutes: snap.totalMinutes)
        let content = ActivityContent(state: state(for: snap), staleDate: snap.endAt)
        do {
            activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            lastError = nil
        } catch {
            lastError = "灵动岛启动失败：\(error.localizedDescription)"
        }
    }

    private func updateActivity(for snap: FocusSessionSnapshot) {
        guard let activity else {
            // 活动丢失（例如系统回收）时重建一次。
            startActivity(for: snap)
            return
        }
        let content = ActivityContent(state: state(for: snap), staleDate: snap.endAt)
        Task { await activity.update(content) }
    }

    private func endActivity() {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    private func adoptExistingActivity() {
        // 只接管运行中的活动，不碰「预约但未开始」的任务活动。
        if let existing = Activity<FocusActivityAttributes>.activities.first(where: { $0.activityState == .active }) {
            activity = existing
        } else if let snap = snapshot, !snap.isPaused, let endAt = snap.endAt, endAt > Date() {
            startActivity(for: snap)
        }
    }

    private func state(for snap: FocusSessionSnapshot) -> FocusActivityAttributes.ContentState {
        FocusActivityAttributes.ContentState(endAt: snap.endAt,
                                             paused: snap.isPaused,
                                             pausedRemaining: snap.pausedRemaining,
                                             note: snap.isPaused ? "已暂停" : "专注中")
    }

    // MARK: - 结束提醒

    private func scheduleEndNotifications(seconds: Int, title: String) {
        cancelEndNotifications()
        guard seconds > 5 else { return }

        if seconds > 70 {
            let soon = UNMutableNotificationContent()
            soon.title = "还有 1 分钟"
            soon.body = "\(title) 即将结束，准备收尾。"
            soon.sound = nil
            soon.threadIdentifier = "focus"
            let request = UNNotificationRequest(
                identifier: "focus.soon",
                content: soon,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds - 60), repeats: false)
            )
            center.add(request)
        }

        let end = UNMutableNotificationContent()
        end.title = "专注结束"
        end.body = "\(title) 这一轮结束了，起来活动一下。"
        end.sound = .default
        end.threadIdentifier = "focus"
        let request = UNNotificationRequest(
            identifier: "focus.end",
            content: end,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds), repeats: false)
        )
        center.add(request)
    }

    private func cancelEndNotifications() {
        center.removePendingNotificationRequests(withIdentifiers: ["focus.soon", "focus.end"])
    }

    // MARK: - 持久化

    private func save() {
        let defaults = UserDefaults.standard
        guard let snap = snapshot else {
            defaults.removeObject(forKey: storageKey)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        if let data = try? encoder.encode(snap) {
            defaults.set(data, forKey: storageKey)
        }
    }

    private func load() {
        let defaults = UserDefaults.standard
        var data = defaults.data(forKey: storageKey)
        // 老版本的单一快照属于匿名空间，首次升级时就地搬过来。
        if data == nil, space == LocalStore.anonymousSpace,
           let legacy = defaults.data(forKey: Self.legacyStorageKey) {
            defaults.set(legacy, forKey: storageKey)
            defaults.removeObject(forKey: Self.legacyStorageKey)
            data = legacy
        }
        guard let data else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        snapshot = try? decoder.decode(FocusSessionSnapshot.self, from: data)
    }
}

// MARK: - 科目用时写入

extension LocalStore {
    /// 写一条科目用时明细（`ios.subjectTime`），同科目同日保留明细，由展示层累加。
    func addSubjectTime(subject: String, minutes: Int, source: String, note: String = "") {
        guard minutes > 0 else { return }
        let id = UUID().uuidString
        mutate { root in
            var list = root["ios.subjectTime"] as? [[String: Any]] ?? []
            list.insert([
                "id": id,
                "date": TaskDate.dayKey(for: Date()),
                "subject": subject,
                "minutes": minutes,
                "source": source,
                "at": TaskDate.stampFormatter.string(from: Date()),
                "note": note
            ], at: 0)
            if list.count > 1000 { list.removeLast(list.count - 1000) }
            root["ios.subjectTime"] = list
        }
    }

    /// 今日某科目累计分钟数。
    func subjectMinutesToday(subject: String) -> Int {
        guard let data = try? snapshotData(),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = object["ios.subjectTime"] as? [[String: Any]] else { return 0 }
        let today = TaskDate.dayKey(for: Date())
        return list.reduce(0) { partial, item in
            guard item["date"] as? String == today,
                  item["subject"] as? String == subject else { return partial }
            let minutes = (item["minutes"] as? NSNumber)?.intValue ?? 0
            return partial + minutes
        }
    }
}
