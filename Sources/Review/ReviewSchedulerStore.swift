import Foundation
import Combine
import UserNotifications

// MARK: - 智能复习 · iOS 侧状态
//
// 只从服务端领取 device=mobile 的内容（单词 / 古诗文等背诵类），
// 推演型大题留给电脑端，两端不会各推一次。
// 复习提醒只落在服务端配置的推送时段内，其他时间保持静默，且始终只保留一条待发通知。

@MainActor
final class ReviewSchedulerStore: ObservableObject {

    @Published private(set) var state: ReviewServerState?
    @Published private(set) var claimed: [ReviewServerItem] = []
    @Published private(set) var loading = false
    @Published private(set) var available = true
    @Published private(set) var message = ""
    @Published private(set) var reminderText = "未设置时段提醒"

    private var client: APIClient?
    private let notificationPrefix = "review.window."

    func configure(_ client: APIClient?) {
        self.client = client
    }

    var mobileDue: Int { state?.due.mobile ?? 0 }
    var desktopDue: Int { state?.due.desktop ?? 0 }
    var pushWindowOpen: Bool { state?.pushWindowOpen ?? true }
    var nextPushWindow: String { state?.nextPushWindow ?? "" }
    var averageMastery: Int {
        guard let stats = state?.stats else { return 0 }
        let values = stats.byKind.values.filter { $0.total > 0 }
        guard !values.isEmpty else { return 0 }
        let sum = values.reduce(0) { $0 + $1.mastery }
        return Int((Double(sum) / Double(values.count)).rounded())
    }

    // MARK: - 拉取 / 领取

    func refresh() async {
        guard let client else { return }
        loading = true
        defer { loading = false }
        do {
            let latest = try await client.reviewState()
            state = latest
            available = true
            message = "更新于 \(latest.updatedAt)"
        } catch {
            available = false
            message = "服务端复习接口不可用（服务端需加载 review-api.ps1）"
        }
    }

    @discardableResult
    func claimMobile() async -> Int {
        guard let client else { return 0 }
        loading = true
        defer { loading = false }
        do {
            let result = try await client.reviewClaim(device: "mobile")
            claimed = result.items
            available = true
            message = result.count > 0 ? "已领取 \(result.count) 项手机端复习" : "今天没有手机端到期内容"
            await refresh()
            return result.count
        } catch {
            available = false
            message = "领取失败：\(error.localizedDescription)"
            return 0
        }
    }

    // MARK: - 评分

    @discardableResult
    func grade(_ item: ReviewServerItem, _ grade: ReviewGrade) async -> Bool {
        let minutes = state?.settings?.minutesPerItem ?? 3
        let knowledgeIds = item.key.isEmpty ? [] : [item.key]
        if let p0Event = LearningEventV1.answer(
            questionId: item.key,
            subject: item.subject,
            knowledgeIds: knowledgeIds,
            evidence: .selfReport,
            result: grade == .good ? "correct" : "incorrect",
            durationSec: max(1, minutes) * 60
        ) {
            LearningEventStore.shared.record(p0Event, enqueueReviewEvidence: false)
        }
        guard let client else {
            LearningEventStore.shared.enqueueLegacyReviewGrade(key: item.key, grade: grade.code, minutes: minutes)
            message = "离线状态，评分已暂存本地，联网后自动补传"
            return false
        }
        do {
            let result = try await client.reviewGrade(key: item.key, grade: grade.code, minutes: minutes)
            if let updated = result.item {
                message = "\(updated.name)：下次复习 \(updated.nextDue)"
            }
            claimed.removeAll { $0.key == item.key }
            await refresh()
            await scheduleWindowReminder()
            return true
        } catch {
            LearningEventStore.shared.enqueueLegacyReviewGrade(key: item.key, grade: grade.code, minutes: minutes)
            message = "评分已暂存本地，联网后自动补传：\(error.localizedDescription)"
            return false
        }
    }

    // MARK: - 登记本机内容

    /// 把本机的考点 / 单词登记到统一调度器，服务端会补上记忆曲线状态。
    func registerLocalContent(points: [(key: String, name: String, subject: String)],
                              words: [String]) async {
        guard let client else { return }
        var items: [[String: Any]] = []
        for p in points {
            items.append([
                "kind": "point",
                "key": p.key,
                "name": p.name,
                "subject": p.subject,
                "source": "ios"
            ])
        }
        for w in words {
            let word = w.trimmingCharacters(in: .whitespacesAndNewlines)
            if word.isEmpty { continue }
            items.append([
                "kind": "word",
                "key": word,
                "name": word,
                "subject": "英语",
                "source": "ios"
            ])
        }
        guard !items.isEmpty else { return }
        do {
            let result = try await client.reviewRegister(items: items)
            if result.added > 0 || result.updated > 0 {
                message = "已同步 \(result.added + result.updated) 项内容到调度器"
            }
        } catch {
            // 登记失败不打扰用户：下次进入页面会重试。
        }
    }

    // MARK: - 时段提醒

    /// 只排一条待发通知，且落在允许推送的时段内。
    func scheduleWindowReminder() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let stale = pending.map(\.identifier).filter { $0.hasPrefix(notificationPrefix) }
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }

        guard mobileDue > 0, let settings = state?.settings else {
            reminderText = "今天没有手机端待复习"
            return
        }

        let calculator = ReviewPushWindowCalculator(windows: settings.pushWindows,
                                                    quietOutsideWindow: settings.quietOutsideWindow)
        let now = Date()
        let fireAt: Date
        if calculator.contains(now) {
            fireAt = now.addingTimeInterval(120)
        } else if let next = calculator.nextStart(after: now) {
            fireAt = next
        } else {
            reminderText = "推送时段配置为空，已跳过提醒"
            return
        }

        let granted = await ensureAuthorization(center)
        guard granted else {
            reminderText = "通知权限未开启，仅在 App 内提醒"
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "该复习了"
        content.body = "手机端有 \(mobileDue) 项待复习，约 \(max(1, mobileDue) * (settings.minutesPerItem)) 分钟"
        content.sound = .default
        content.threadIdentifier = "review-window"

        let interval = max(60, fireAt.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: notificationPrefix + "next",
                                            content: content,
                                            trigger: trigger)
        do {
            try await center.add(request)
            reminderText = "已排 1 条提醒 · \(Self.format(fireAt))"
        } catch {
            reminderText = "提醒排程失败：\(error.localizedDescription)"
        }
    }

    private func ensureAuthorization(_ center: UNUserNotificationCenter) async -> Bool {
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            return true
        }
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    private static func format(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: date)
    }
}