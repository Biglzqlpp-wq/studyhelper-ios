import Foundation

struct MomentPost: Codable, Identifiable, Equatable {
    let id: String
    var author: String
    var tag: String
    var text: String
    var images: [String]
    var starred: Bool
    let createdAt: String
    var updatedAt: String
    // 旧版动态没有此字段，Windows 以字符串数组保存追评。
    var comments: [String]? = nil

    private static func date(_ raw: String) -> Date? {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = parser.date(from: raw) { return parsed }
        parser.formatOptions = [.withInternetDateTime]
        return parser.date(from: raw)
    }

    static func timestamp(after previous: String = "", now: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let last = date(previous) else { return formatter.string(from: now) }
        // 旧 iOS 只有整秒。服务端按 ISO 字符串比较，不能让同秒的 ".123Z" 排在 "Z" 之前。
        let unit = previous.contains(".") ? 0.0011 : 1
        return formatter.string(from: max(now, last.addingTimeInterval(unit)))
    }

    func mergingRemote(_ remote: Self) -> Self {
        precondition(remote.id == id)
        if self == remote { return remote }
        let newerLocal: Bool
        if let a = Self.date(updatedAt), let b = Self.date(remote.updatedAt) {
            newerLocal = a > b
        } else {
            newerLocal = updatedAt > remote.updatedAt
        }
        var winner = newerLocal ? self : remote
        // 两端都只追加。按每段文字出现的次数取并集，保留重复追评，重试时不倍增。
        var combined = remote.comments ?? []
        var counts = combined.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        for comment in comments ?? [] {
            if counts[comment, default: 0] > 0 { counts[comment, default: 0] -= 1 }
            else { combined.append(comment) }
        }
        if !combined.isEmpty { winner.comments = combined }
        if winner != remote && winner.updatedAt <= remote.updatedAt {
            winner.updatedAt = Self.timestamp(after: remote.updatedAt)
        }
        return winner
    }
}
