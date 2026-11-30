import Foundation
import WidgetKit

/// App 与 Widget 唯一共享的数据契约。这里只放小组件需要的摘要，
/// 不把完整学习存档塞进 App Group，避免扩大量、泄露无关数据。
struct WidgetSnapshot: Codable, Equatable {
    static let appGroupID = "group.asia.fxerly.studyhelper"
    static let snapshotKey = "studyhelper.widget.snapshot.v1"

    var generatedAt: Date
    var dateKey: String
    var hasData: Bool
    var todayDone: Int
    var todayTotal: Int
    var dueVocabCount: Int
    var dueMistakeCount: Int
    var gaokaoDays: Int
    var nextTaskName: String
    var nextTaskTime: String

    // MARK: - 系统集成扩展（新增字段都有默认值；旧快照解码失败时退回 empty）

    /// 下一项待办的任务 ID，供「完成今日任务」按钮精确结算。
    var nextTaskID: String = ""
    /// 到期考点复习数量。
    var dueReviewCount: Int = 0
    /// 今日三题进度。
    var quizSubject: String = ""
    var quizDone: Int = 0
    var quizTotal: Int = 0
    /// 收集箱里还没分类的速记数量。
    var inboxCount: Int = 0

    /// 正在进行 / 暂停的专注会话。
    var focusTitle: String = ""
    var focusSubject: String = ""
    var focusEndAt: Date?
    var focusPaused: Bool = false
    var focusPausedRemaining: Int?
    var focusTotalMinutes: Int = 0

    /// 锁屏每日一卡。
    var dailyCardKind: String = ""
    var dailyCardTitle: String = ""
    var dailyCardBody: String = ""
    var dailyCardDetail: String = ""
    var dailyCardSource: String = ""

    /// 周末学习看板：待打印卷子、薄弱专题与周末日程进度。
    var printPaperCount: Int = 0
    var printPaperTitles: [String] = []
    var weakTopicCount: Int = 0
    var weakTopicNames: [String] = []
    var weekendTaskTotal: Int = 0
    var weekendTaskDone: Int = 0
    var weekendLabel: String = ""

    var hasFocus: Bool {
        focusEndAt != nil || focusPaused
    }

    /// 运行中返回剩余秒数；暂停时返回暂停剩余。
    func focusRemaining(at now: Date = Date()) -> Int {
        if focusPaused { return max(0, focusPausedRemaining ?? 0) }
        guard let focusEndAt else { return 0 }
        return max(0, Int(focusEndAt.timeIntervalSince(now)))
    }

    static let empty = WidgetSnapshot(
        generatedAt: .distantPast,
        dateKey: "",
        hasData: false,
        todayDone: 0,
        todayTotal: 0,
        dueVocabCount: 0,
        dueMistakeCount: 0,
        gaokaoDays: WidgetSnapshot.daysUntilGaokao(),
        nextTaskName: "",
        nextTaskTime: ""
    )

    var taskProgress: Double {
        guard todayTotal > 0 else { return 0 }
        return min(1, max(0, Double(todayDone) / Double(todayTotal)))
    }

    /// 以 6 月 7 日为高考日；当天之后自动切换到下一年。
    static func daysUntilGaokao(from date: Date = Date(), calendar: Calendar = .current) -> Int {
        let year = calendar.component(.year, from: date)
        var components = DateComponents()
        components.year = year
        components.month = 6
        components.day = 7
        components.hour = 0
        components.minute = 0
        components.second = 0
        var target = calendar.date(from: components) ?? date
        if target < calendar.startOfDay(for: date) {
            components.year = year + 1
            target = calendar.date(from: components) ?? target
        }
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: target).day ?? 0)
    }
}

enum WidgetSnapshotStore {
    static var defaults: UserDefaults {
        UserDefaults(suiteName: WidgetSnapshot.appGroupID) ?? .standard
    }

    static func load() -> WidgetSnapshot {
        guard let data = defaults.data(forKey: WidgetSnapshot.snapshotKey),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: WidgetSnapshot.snapshotKey)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// 小组件点按钮时先本地乐观更新，回到 App 后再按真实存档结算。
    static func mutate(_ body: (inout WidgetSnapshot) -> Void) {
        var snapshot = load()
        body(&snapshot)
        snapshot.generatedAt = Date()
        save(snapshot)
    }
}
