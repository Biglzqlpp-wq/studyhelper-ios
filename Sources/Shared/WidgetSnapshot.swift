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
}
