import ActivityKit
import Foundation

/// 整卷模拟考的实时活动。与专注计时使用不同类型，二者不会互相结束。
struct ExamActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// 运行中为截止时间；暂停时为 nil。
        var endAt: Date?
        var paused: Bool
        /// 暂停时剩余秒数。
        var pausedRemaining: Int?
        var note: String
    }

    var title: String
    var subject: String
    var totalMinutes: Int
}
