import ActivityKit
import Foundation

/// App 与 Widget 扩展共用的专注计时实时活动结构。
/// 倒计时由系统按 `endAt` 自更新，App 不需要常驻后台。
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// 本轮结束时间；暂停时为 nil。
        var endAt: Date?
        var paused: Bool
        /// 暂停时剩余的秒数。
        var pausedRemaining: Int?
        var note: String
    }

    var title: String
    var subject: String
    var totalMinutes: Int
}
