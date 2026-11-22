import ActivityKit
import Foundation

/// App 与 Widget 扩展共用的实时活动结构。
struct ProbeActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var step: Int
        var note: String
    }

    var title: String
}
