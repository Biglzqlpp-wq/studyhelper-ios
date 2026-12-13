import Foundation

/// Paper numbers are short lookup hints, never task identifiers or proof of work.
enum SchoolCode {
    static func make(_ day: String, _ task: PlanTask) -> String {
        let key = day + "|" + task.slot + "|" + task.name
        let hash = key.utf16.reduce(UInt32(2166136261)) { h, c in (h ^ UInt32(c)) &* 16777619 }
        return String(hash % 9000 + 1000)
    }
}

enum SchoolMode: String, CaseIterable {
    case done, separate, merge
    var title: String {
        switch self {
        case .done: return "只记完成"
        case .separate: return "单独统计"
        case .merge: return "合并统计"
        }
    }
}

struct SchoolItem: Identifiable {
    let id = UUID()
    let task: PlanTask?
    var selected = false
    var title = ""
    var material = ""
    var paper = ""
    var minutes = ""
    var disabled = false
    var name: String { task?.name ?? title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var key: String { task?.id ?? "" }
    func count(_ mode: SchoolMode) -> Int { mode == .done ? 0 : Int(minutes) ?? 0 }
}

struct SchoolSummary {
    var merged = 0
    var separate = 0
    var rows: [String] = []
    var label: String {
        var parts = ["在校 \(rows.count) 项"]
        if merged > 0 { parts.append("合并 \(merged) 分钟") }
        if separate > 0 { parts.append("单独 \(separate) 分钟") }
        return parts.joined(separator: " · ")
    }
}

extension LocalStore {
    func schoolSummary(on date: Date = Date()) -> SchoolSummary {
        let day = TaskDate.dayKey(for: date)
        let logs = rawValue(forKey: "完成记录") as? [[String: Any]] ?? []
        var value = SchoolSummary()
        for item in logs.reversed() where item["from"] as? String == "school-v1" && item["schoolDate"] as? String == day {
            let duration = max(0,min(1440,item["schoolMinutes"] as? Int ?? 0))
            let mode = SchoolMode(rawValue: item["schoolMode"] as? String ?? "") ?? .done
            if mode == .merge { value.merged += duration }
            if mode == .separate { value.separate += duration }
            let tokens = ["task","material","paper"].compactMap { item[$0] as? String }.filter { !$0.isEmpty }
            let suffix = duration == 0 ? "" : " \(duration) 分钟"
            value.rows.append((tokens + [mode.title + suffix]).joined(separator: " · "))
        }
        return value
    }

    func schoolItems(on date: Date) -> [SchoolItem] {
        let tasks = todayTasks(on: date)
        let counts = Dictionary(grouping: allTasks(), by: \.id)
        return tasks.map { task in
            let timer = timer(for: task.id)
            let valid = ["todo","paused","idle","未开始","待办","pending",""].contains(timer.status)
            let blocked = counts[task.id]?.count != 1 || !valid || (timer.lastStart ?? 0) > 0 ||
                FocusSessionEngine.shared.snapshot?.taskID == task.id
            return SchoolItem(task: task, disabled: blocked)
        }
    }

    func checkIn(_ entries: [SchoolItem], on date: Date, mode: SchoolMode, owner: String, version: Int) throws -> StudyEditReceipt {
        typealias Row = [String: Any]
        guard owner == spaceID, version == dataVersion else { throw StudyChangeError.stale }
        guard (1...100).contains(entries.count), date < (Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date()) else {
            throw PocketAdvisor.Failure("请选择今天或之前的学习日期，每次核对 1–100 项。")
        }
        let day = TaskDate.dayKey(for: date)
        let candidates = schoolItems(on: date)
        let batch = UUID().uuidString
        let doneAt = TaskDate.stampFormatter.string(from: Date())
        func cleaned(_ text: String, max limit: Int) throws -> String {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard t.utf16.count <= limit, t.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw PocketAdvisor.Failure("内容过长或包含换行，请缩短后重试。")
            }
            return t
        }
        func identity(_ key: String, _ name: String, _ material: String, _ paper: String) -> String {
            key.isEmpty ? ("N" + [name,material,paper].joined(separator: "\u{1f}")).lowercased() : "T" + key.lowercased()
        }
        return try commitStudyEdit(owner: owner, version: version, keys: ["任务状态","任务计时","完成记录"]) { data in
            guard data["任务状态"] == nil || data["任务状态"] is Row,
                  data["任务计时"] == nil || data["任务计时"] is Row,
                  data["完成记录"] == nil || data["完成记录"] is [Row] else { throw StudyChangeError.invalid }
            var states = data["任务状态"] as? Row ?? [:]
            var timers = data["任务计时"] as? Row ?? [:]
            var logs = data["完成记录"] as? [Row] ?? []
            var seen = Set<String>()
            var total = 0
            for record in logs where record["from"] as? String == "school-v1" && record["schoolDate"] as? String == day {
                let signature = identity(record["taskKey"] as? String ?? "",record["task"] as? String ?? "",
                                         record["material"] as? String ?? "",record["paper"] as? String ?? "")
                seen.insert(signature)
                guard let n = record["schoolMinutes"] as? Int, (0...1440).contains(n) else { throw StudyChangeError.invalid }
                total += n
            }
            for item in entries {
                let duration = item.count(mode)
                guard item.selected, !item.disabled, (mode == .done || (1...1440).contains(duration)) else {
                    throw PocketAdvisor.Failure("请填每项新增分钟，或选择只记完成。")
                }
                total += duration
                guard total <= 1440 else { throw PocketAdvisor.Failure("在校时间超过 24 小时，请核对重复记录。") }
                let name = try cleaned(item.name, max: item.task == nil ? 100 : 1000)
                let material = try cleaned(item.material, max: 80)
                let paper = try cleaned(item.paper, max: 80)
                guard !name.isEmpty, seen.insert(identity(item.key,name,material,paper)).inserted else {
                    throw PocketAdvisor.Failure("名称为空或这项已经录入，没有重复计时。")
                }
                var elapsed = 0
                if let task = item.task {
                    guard candidates.contains(where: { $0.task == task && !$0.disabled }),
                          timers[task.id] == nil || timers[task.id] is Row else { throw StudyChangeError.invalid }
                    var row = timers[task.id] as? Row ?? [:]
                    elapsed = self.timer(for: task.id).elapsedMs
                    guard elapsed >= 0 else { throw StudyChangeError.invalid }
                    row["status"] = "done"
                    row["elapsedMs"] = elapsed
                    row["lastStart"] = NSNull()
                    timers[task.id] = row
                    states[task.id] = "done"
                } else if candidates.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    throw PocketAdvisor.Failure("同名内容已在计划中，请勾选原任务。")
                }
                var record: Row = ["from":"school-v1", "recordId":UUID().uuidString, "batchId":batch,
                                   "taskId":item.task?.taskUUID ?? "", "taskKey":item.key, "task":name, "status":"已完成"]
                record["date"] = item.task?.date ?? TaskDate.taskKey(for: date)
                record["slot"] = item.task?.slot ?? ""
                record["type"] = item.task?.type ?? "在校学习"
                record["subject"] = QuickWeekEngine.subject(name)
                record["completedAt"] = doneAt
                record["schoolDate"] = day
                record["schoolMode"] = mode.rawValue
                record["schoolMinutes"] = duration
                record["minutes"] = (Double(elapsed) / 6000).rounded() / 10
                record["material"] = material
                record["paper"] = paper
                logs.append(record)
            }
            data["任务状态"] = states
            data["任务计时"] = timers
            data["完成记录"] = logs
        }
    }
}
