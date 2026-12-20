import Foundation
import CryptoKit

/// Used by the notification queue and its standalone tests. Dates are local wall times.
enum ReminderLogic {
    struct Policy {
        var quietFrom = "22:30"
        var quietTo = "06:30"
        var early = false
        var followUp = false
        var paper = false
        var names = false
    }

    struct Item: Identifiable, Equatable {
        let id: String
        let fire: Date
        let keys: [String]
        let title: String
        let body: String
    }

    struct Result {
        var items: [Item] = []
        var invalid = 0
        var muted = 0
        var deferred = 0
    }

    static func minute(_ raw: String) -> Int? {
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ (1...2).contains($0.count) && $0.allSatisfy(\.isNumber) }),
              let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }

    static func time(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }

    static func date(_ day: String, _ time: String?, now: Date) -> Date? {
        guard let time, let min = minute(time) else { return nil }
        let cal = Calendar(identifier: .gregorian)
        let iso = day.contains("-")
        let bits = day.split(separator: iso ? "-" : ".", omittingEmptySubsequences: false)
        guard bits.count == (iso ? 3 : 2), bits.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let n = bits.compactMap { Int($0) }
        guard n.count == bits.count else { return nil }
        // A yearless archived task does not automatically recur next year.
        let y = iso ? n[0] : cal.component(.year, from: now)
        let m = n[n.count - 2], d = n[n.count - 1]
        guard (1900...9999).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
        let c = DateComponents(year: y, month: m, day: d, hour: min / 60, minute: min % 60)
        guard let value = cal.date(from: c), cal.date(value, matchesComponents: c) else { return nil }
        return value
    }

    private static func digest(_ values: [String]) -> String {
        let bytes = Data(values.map { "\($0.utf8.count):\($0)" }.joined().utf8)
        return Data(SHA256.hash(data: bytes).prefix(18)).base64EncodedString()
    }

    static func key(_ task: PlanTask, owner: String) -> String {
        let parts = task.studySegments.map { "\($0.date)@\($0.start)-\($0.end)" }
        return digest([owner, task.stableId, task.id, task.fullDate ?? "", task.time ?? "",
                       task.reminderTime ?? "", task.dueDate ?? "", task.dueTime ?? ""] + parts)
    }

    static func eligible(_ task: PlanTask, status: String) -> Bool {
        task.reminderEnabled && !task.markedComplete && ["todo", "paused", ""].contains(status)
    }

    static func plan(tasks: [PlanTask], owner: String, policy p: Policy, now: Date, limit: Int,
                     windows: (String) -> [[Int]]? = { _ in nil }) -> Result {
        var result = Result()
        guard let from = minute(p.quietFrom), let to = minute(p.quietTo) else {
            result.invalid = 1
            return result
        }
        let cal = Calendar(identifier: .gregorian)
        let cutoff = now.addingTimeInterval(1)
        func clock(_ at: Date) -> Int { cal.component(.hour, from: at) * 60 + cal.component(.minute, from: at) }
        func quiet(_ t: Int) -> Bool { from == to ? false : (from < to ? t >= from && t < to : t >= from || t < to) }
        var cache: [String:[[Int]]] = [:]
        func spans(_ day: String) -> [[Int]] {
            if let previous = cache[day] { return previous }
            let ranges = (windows(day) ?? [[0,1440]]).filter { $0.count == 2 && $0[0] >= 0 && $0[0] < $0[1] && $0[1] <= 1440 }
            cache[day] = ranges
            return ranges
        }
        func allowed(_ at: Date) -> Bool {
            let t = clock(at)
            return !quiet(t) && spans(TaskDate.dayKey(for: at)).contains { $0[0] <= t && t < $0[1] }
        }
        // Pick an available minute inside a saved window. Never move an explicit start or deadline.
        func flexible(_ date: Date, preferred: Int, before: Int = 1440) -> Date? {
            let day = TaskDate.dayKey(for: date)
            var best: Int?
            for range in spans(day) {
                let lower = range[0], upper = min(before, range[1]) - 1
                guard lower <= upper else { continue }
                for t in [min(upper, max(lower, preferred)), to, from - 1, lower, upper]
                    where t >= lower && t <= upper && !quiet(t) {
                    if best.map({ abs($0 - preferred) > abs(t - preferred) }) ?? true { best = t }
                }
            }
            return best.flatMap { self.date(day, time($0), now: now) }
        }
        struct Hit {
            let id: String
            let name: String
            let label: String
            let priority: Int
        }
        var hits: [Date:[String:Hit]] = [:]
        for task in tasks where task.reminderEnabled && !task.markedComplete {
            var token: String?
            func add(_ at: Date, _ label: String, _ priority: Int) {
                guard at > cutoff else { return }
                guard allowed(at) else { result.muted += 1; return }
                let k = token ?? key(task, owner: owner)
                token = k
                if let old = hits[at]?[k], old.priority <= priority { return }
                hits[at, default: [:]][k] = Hit(id:k, name:task.name, label:label, priority:priority)
            }
            func base(_ at: Date, _ text: String) {
                if at.addingTimeInterval(600) <= cutoff { return }
                add(at, text, 1)
                if p.early { add(at.addingTimeInterval(-600), "10 分钟后开始", 3) }
                if p.followUp { add(at.addingTimeInterval(600), "待办回看 · 先做保底一步", 4) }
                if p.paper, cal.component(.weekday, from: at) != 1, cal.component(.weekday, from: at) != 7,
                   let prev = cal.date(byAdding: .day, value: -1, to: at),
                   let pack = flexible(prev, preferred: 21 * 60) {
                    add(pack, "明天要用，今晚备好纸笔材料", 2)
                }
            }
            let rawDay = task.fullDate ?? task.date
            if !task.studySegments.isEmpty {
                let segments = task.studySegments.sorted { ($0.date, $0.start) < ($1.date, $1.start) }
                for (index, s) in segments.enumerated() {
                    let raw = index == 0 ? (task.reminderTime?.isEmpty == false ? task.reminderTime : nil) : nil
                    if let at = date(s.date, raw ?? time(s.start), now:now) { base(at, "第 \(index + 1) 段 · \(s.end - s.start) 分钟") }
                    else { result.invalid += 1 }
                }
            } else if let raw = task.reminderBaseTime {
                if let at = date(rawDay, raw, now:now) { base(at, task.reminderTime?.isEmpty == false ? "安排的提醒时间到了" : "计划开始") }
                else { result.invalid += 1 }
            } else if let day = date(rawDay, "12:00", now:now) {
                if cal.startOfDay(for:day) >= cal.startOfDay(for:now) {
                    let weekend = [1,7].contains(cal.component(.weekday, from:day))
                    let preferred = weekend && task.slot == "上午" ? 540 : weekend && task.slot == "下午" ? 870 : 1230
                    if let at = flexible(day, preferred:preferred) { base(at, "今天的待办") }
                    else { result.muted += 1 }
                }
            } else if task.dueDate == nil { result.invalid += 1 }
            if let due = task.dueDate, !due.isEmpty {
                if let raw = task.dueTime, !raw.isEmpty {
                    if let at = date(due, raw, now:now) { add(at, "待办截止", 0) } else { result.invalid += 1 }
                } else if let day = date(due, "12:00", now:now) {
                    if cal.startOfDay(for:day) >= cal.startOfDay(for:now) {
                        if let at = flexible(day, preferred:1200) { add(at, "今天截止，核对提交", 0) }
                        else { result.muted += 1 }
                    }
                } else { result.invalid += 1 }
            }
        }
        // Preserve the next primary events before optional nudges when the queue is full.
        let groups = hits.map { (date, values) in
            (date, values.values.sorted { ($0.priority, $0.id) < ($1.priority, $1.id) })
        }.sorted { a,b in
            let pa = a.1[0].priority > 1 ? 1 : 0, pb = b.1[0].priority > 1 ? 1 : 0
            return (pa,a.0) < (pb,b.0)
        }
        result.deferred = max(0, groups.count - max(0, limit))
        for (at, list) in groups.prefix(max(0, limit)) {
            let first = list[0]
            let title = list.count == 1 ? first.label : "\(list.count) 项计划与待办"
            let body = p.names ? list.prefix(3).map { String($0.name.prefix(36)) }.joined(separator: " · ") :
                (list.count == 1 ? "轻点查看任务与计时" : "轻点选择先做哪一项")
            let ids = list.map(\.id)
            let id = "task." + digest([String(Int(at.timeIntervalSince1970)), title, body] + ids)
            result.items.append(Item(id:id, fire:at, keys:ids, title:title, body:body))
        }
        result.items.sort { $0.fire < $1.fire }
        return result
    }
}
