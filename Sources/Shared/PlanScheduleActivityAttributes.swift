import ActivityKit
import Foundation

/// 选定的计划日程倒计时。与专注、考试实时活动使用不同类型，互不结束。
struct PlanScheduleActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {}

    var title: String
    var subject: String
    var startAt: Date
    var totalMinutes: Int
    var taskID: String
}
