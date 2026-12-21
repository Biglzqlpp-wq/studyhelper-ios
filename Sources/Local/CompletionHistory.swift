import Foundation

/// The absence of aiAssisted means unknown, never independent.
struct CompletionHistory {
    struct Entry: Identifiable {
        let id: Int
        let owner: String
        let record: [String:Any]
        var title: String { record["task"] as? String ?? "未命名任务" }
        var assisted: Bool? { record["aiAssisted"] as? Bool }
        var review: String? { record["independentReviewId"] as? String }
        var at: String { record["completedAt"] as? String ?? "" }
        var label: String {
            guard let assisted else { return "未标注" }
            return assisted ? "AI 辅助" : "独立完成"
        }
        func matches(_ records: [[String:Any]]) -> Bool {
            records.indices.contains(id) && NSDictionary(dictionary:record).isEqual(to:records[id])
        }
    }
    var solo = 0
    var ai = 0
    var unknown = 0
    var recent: [Entry] = []
    var summary: String { "独立 \(solo) 次 · AI 辅助 \(ai) 次 · 未标注 \(unknown) 次" }

    static func set(_ mode: Bool?, in record: inout [String:Any]) {
        if let mode { record["aiAssisted"] = mode } else { record.removeValue(forKey:"aiAssisted") }
        if mode == true && (record["independentReviewId"] as? String ?? "").isEmpty {
            record["independentReviewId"] = UUID().uuidString
        }
    }

    static func weeklyLog(_ rows: [[String:Any]], today: String) -> (daily: [String:Double], done: [String:Int], finished: Set<String>) {
        var daily = [String:Double](), done = [String:Int](), finished = Set<String>()
        var seen = Set<String>()
        for row in rows where row["from"] as? String != "school-v1" {
            guard let stamp = row["completedAt"] as? String, let date = day(stamp), date <= today,
                  let status = row["status"] as? String,
                  ["done","completed","已完成","stopped","已终止"].contains(status) else { continue }
            let duration = (row["minutes"] as? NSNumber)?.doubleValue ?? 0
            guard duration.isFinite, (0...1440).contains(duration) else { continue }
            // Separate sessions can share a task ID. Only suppress duplicate completion events.
            let task = row["taskId"] as? String ?? ""
            let id = row["id"] as? String ?? ""
            if !id.isEmpty {
                guard seen.insert("id:" + id).inserted else { continue }
            } else if !task.isEmpty {
                let key = "task:" + task + "|" + date + String(stamp.dropFirst(10))
                guard seen.insert(key).inserted else { continue }
            }
            if !task.isEmpty { finished.insert(task) }
            daily[date,default:0] += duration
            if ["done","completed","已完成"].contains(status) { done[date,default:0] += 1 }
        }
        return (daily,done,finished)
    }

    static func day(_ raw: String) -> String? {
        let key = raw.prefix(10).replacingOccurrences(of:"/",with:"-")
        guard key.count == 10, let d = TaskDate.dayFormatter.date(from:key), TaskDate.dayKey(for:d) == key else { return nil }
        return key
    }

    init(_ records: [[String:Any]], owner: String, now: Date, rollingMonth:Bool = false) {
        let calendar = Calendar(identifier:.gregorian)
        let offset = (calendar.component(.weekday,from:now)+5)%7
        let start = TaskDate.dayKey(for:calendar.date(byAdding:.day,value:rollingMonth ? -29 : -offset,to:now) ?? now)
        let today = TaskDate.dayKey(for:now)
        var rows: [Entry] = []
        for (index, r) in records.enumerated() {
            guard ["done","已完成","completed"].contains(r["status"] as? String ?? "") else { continue }
            let e = Entry(id:index,owner:owner,record:r)
            let key = e.at.prefix(10).replacingOccurrences(of:"/",with:"-")
            guard key >= start, key <= today, Self.day(key) != nil else { continue }
            switch e.assisted {
            case true?: ai += 1
            case false?: solo += 1
            case nil: unknown += 1
            }
            rows.append(e)
        }
        recent = rows.sorted {
            let a = $0.at.replacingOccurrences(of:"/",with:"-")
            let b = $1.at.replacingOccurrences(of:"/",with:"-")
            return (a,$0.id) > (b,$1.id)
        }
    }
}
