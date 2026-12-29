import Foundation

// Milliseconds are part of the Windows wire contract. A revision is the last
// version acknowledged by the vault, never a best guess based on wall time.
struct StudyMemo: Codable, Identifiable, Equatable {
    static let folders = ["学习灵感","错题卡点","作文素材","生活待办"]
    static let subjects = ["","语文","数学","英语","物理","化学","地理","综合"]
    var version = 1
    var id = "memo." + UUID().uuidString.lowercased()
    var text = ""
    var folder = "学习灵感"
    var subject = ""
    var pinned = false
    var done = false
    var archived = false
    var createdAt = Int(Date().timeIntervalSince1970 * 1000)
    var modified = 0
    var title: String {
        let line = text.trimmingCharacters(in:.whitespacesAndNewlines).prefix(while: { !$0.isNewline })
        return String(line.prefix(60)).replacingOccurrences(of:"|",with:"｜")
    }
    var valid: Bool {
        version == 1 && id.hasPrefix("memo.") && UUID(uuidString:String(id.dropFirst(5))) != nil &&
        id == id.lowercased() && createdAt > 0 && createdAt <= modified && modified < 253402300800000 &&
        !title.isEmpty && text.utf16.count <= 12000 && Self.folders.contains(folder) && subject.utf16.count <= 14
    }
    var stamp: String {
        let utc = ISO8601DateFormatter()
        let second = utc.string(from: Date(timeIntervalSince1970: Double(modified / 1000)))
        return String(second.dropLast()) + String(format:".%03dZ",modified % 1000)
    }
    func packet() throws -> HandoffPacket {
        guard valid else { throw MemoIssue.invalid }
        return HandoffPacket(id:id,sourceDevice:"ios",kind:"memo_v1",title:"备忘",
            payload:String(decoding:try JSONEncoder().encode(self),as:UTF8.self),progress:0,updatedAt:stamp)
    }
    static func decode(_ p: HandoffPacket) throws -> StudyMemo {
        let n = try JSONDecoder().decode(StudyMemo.self, from:Data(p.payload.utf8))
        guard p.kind == "memo_v1", ["windows","ios"].contains(p.sourceDevice),
              n.valid, n.id == p.id, n.stamp == p.updatedAt else { throw MemoIssue.invalid }
        return n
    }
    mutating func touch(_ now: Int) { modified = max(createdAt,now,modified + 1) }
}

enum MemoIssue: Error { case invalid, stale, capacity }

struct MemoCollection: Codable {
    var list: [StudyMemo] = []
    var synced: [String:Int] = [:]
    var valid: Bool {
        Set(list.map(\.id)).count == list.count && list.allSatisfy(\.valid) && synced.values.allSatisfy { $0 > 0 }
    }
    var pending: [StudyMemo] { list.filter { synced[$0.id] != $0.modified } }
    mutating func merge(_ packets: [HandoffPacket], now: Int) throws -> Int {
        guard valid else { throw MemoIssue.invalid }
        var byID = Dictionary(uniqueKeysWithValues: list.map { ($0.id,$0) })
        var conflicts = 0
        for p in packets where p.id.hasPrefix("memo.") {
            let cloud = try StudyMemo.decode(p)
            let ack = synced[p.id] ?? 0
            if var current = byID[p.id], current != cloud {
                if cloud.modified < ack || (current.modified > ack && cloud.modified == ack) { continue }
                if current.modified > ack && cloud.modified > ack {
                    current.id = "memo." + UUID().uuidString.lowercased()
                    current.touch(now)
                    byID[current.id] = current
                    conflicts += 1
                }
            }
            byID[p.id] = cloud
            synced[p.id] = cloud.modified
        }
        list = Array(byID.values)
        return conflicts
    }
}
