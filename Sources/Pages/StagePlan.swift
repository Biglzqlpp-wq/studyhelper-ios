import SwiftUI

struct StagePlan: Decodable {
    let date: String
    let time: String?
    let minutes: Int
    let label: String

    @MainActor static func preview(_ store: LocalStore, name: String, start: Date, due: Date, total: Int, daily: Int) throws -> [StagePlan] {
        let now = Date()
        let cal = Calendar.current
        let year = cal.component(.year, from: now)
        let clock = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let raw = (store.rawValue(forKey:"计划") as? [String:Any])?["任务"] as? [[String:Any]] ?? []
        let byKey = Dictionary(grouping: raw) { row in
            (row["日期"] as? String ?? "") + "|" + (row["时段"] as? String ?? "") + "|" + (row["名称"] as? String ?? "")
        }
        var existing = [[String:Any]]()
        for task in store.allTasks() {
            let row = byKey[task.id]?.first ?? [:]
            if row["completed"] as? Bool == true || ["done","stopped","已完成","已终止"].contains(store.status(for:task.id)) { continue }
            let parts = task.date.split(separator: ".").compactMap { Int($0) }
            let date = task.fullDate ?? (parts.count == 2 ? String(format: "%04d-%02d-%02d",year,parts[0],parts[1]) : task.date)
            let pieces: [[String:Any]] = task.studySegments.map { ["date":$0.date,"start":$0.start,"end":$0.end] }
            let elapsed = store.timer(for:task.id).elapsedMs(now:now)
            let remaining = row["remainingMin"] as? Int
            let anchor = remaining == nil || !pieces.isEmpty ? 0 : row["remainingAtMs"] as? Int ?? 0
            let used = max(0,elapsed - anchor) / 60000
            let duration = remaining ?? task.plannedMinutes ?? 25
            existing.append(["date":date,"time":task.time ?? "","fixed":row["fixed"] as? Bool ?? false,
                             "segments":pieces,"plan":duration,"used":used])
        }
        let pattern = QuickWeekEngine.workload("cadence", ["name":name, "minutes":total])
        let perDay = pattern?["perDay"] as? Int ?? 0
        return try StudyRuntime.shared.run("phases", [
            "perDay":perDay,
            "start":TaskDate.dayKey(for:start),"due":TaskDate.dayKey(for:due),
            "today":TaskDate.dayKey(for:now),"now":clock,"existing":existing,
            "routine":try QuickWeekEngine.savedRoutine(store.spaceFileToken),
            "daily":daily,"minutes":total], as:[StagePlan].self)
    }

    @MainActor static func save(_ store: LocalStore, parts: [StagePlan], name: String, subject: String, slot: String, due: Date, floor: String, reminder: Bool = true) throws -> String {
        guard !parts.isEmpty else { throw StudyRuntime.Failure("请先预览分段。") }
        var goals = store.rawValue(forKey:"长期任务") as? [[String:Any]] ?? []
        guard store.rawValue(forKey:"长期任务") == nil || store.rawValue(forKey:"长期任务") is [[String:Any]],
              !goals.contains(where:{ ($0["name"] as? String) == name && ($0["due"] as? String) == TaskDate.dayKey(for:due) })
        else { throw StudyRuntime.Failure("检查已有目标，或换一个名称。") }
        var plan = store.rawValue(forKey:"计划") as? [String:Any] ?? ["计划名称":"我的计划"]
        var rows = plan["任务"] as? [[String:Any]] ?? []
        guard (plan["任务"] == nil || plan["任务"] is [[String:Any]]),
              store.rawValue(forKey:"计划") == nil || store.rawValue(forKey:"计划") is [String:Any] else {
            throw StudyRuntime.Failure("原计划格式异常，未写入。请先检查存档。")
        }
        let resolved = subject == "其他" ? subject : QuickWeekEngine.subject(name, explicit: subject, kind: "长期阶段")
        var steps = [[String:Any]]()
        let id = UUID().uuidString
        let year = TaskDate.dayKey(for: Date()).prefix(4)
        let existing = Set(store.allTasks().map(\.id))
        var first = ""
        for p in parts {
            let date = p.date.prefix(4) == year ? p.date.suffix(5).replacingOccurrences(of:"-",with:".") : p.date
            if first.isEmpty { first = date }
            let title = name + " · " + p.label
            let uid = TaskIdentityHelper.makeUUID()
            let hour = p.time.flatMap { Int($0.prefix(2)) }
            let period = hour.map { $0 < 12 ? "上午" : $0 < 18 ? "下午" : "晚上" } ?? slot
            let key = date + "|" + period + "|" + title
            guard !existing.contains(key) else { throw StudyRuntime.Failure("已有同名阶段，请核对计划。") }
            rows.append(["日期":date, "fullDate":p.date, "名称":title, "时段":period, "类型":"长期阶段",
                         "预计分钟":p.minutes, "保底":floor, "时间":p.time ?? "", "提醒":reminder, "id":uid, "taskId":uid,
                         "subject":resolved, "subjectLocked":!subject.isEmpty, "goalId":id, "legacyRefs":[key]])
            steps.append(["label":p.label,"key":key,"taskId":uid,"date":p.date,"minutes":p.minutes])
        }
        goals.append(["id":id,"name":name,"kind":"project","due":TaskDate.dayKey(for:due),"steps":steps])
        plan["任务"] = rows
        try store.commitStudyEdit(owner: store.spaceID, version: store.dataVersion, keys: ["计划", "长期任务"]) {
            $0["长期任务"] = goals
            $0["计划"] = plan
        }
        return first
    }
}

struct StageProgress: View {
    @EnvironmentObject private var store: LocalStore
    var body: some View {
        let goals = store.rawValue(forKey:"长期任务") as? [[String:Any]] ?? []
        let tasks = store.allTasks()
        ForEach(goals.indices, id:\.self) { i in
            if let steps = goals[i]["steps"] as? [[String:Any]], !steps.isEmpty {
                let matched = steps.compactMap { row in
                    tasks.first { task in
                        if let id = row["taskId"] as? String, !id.isEmpty { return task.taskUUID == id || task.id == row["key"] as? String }
                        return task.id == row["key"] as? String
                    }
                }
                let rest = matched.filter { store.status(for:$0.id) != "done" }
                let done = matched.count - rest.count
                DSCard(padding:DS.Spacing.md) {
                    VStack(alignment:.leading,spacing:DS.Spacing.tight) {
                        Text((goals[i]["name"] as? String ?? "长期目标") + "    \(done)/\(steps.count)").bold()
                        ProgressView(value:Double(done),total:Double(steps.count)).tint(DS.Palette.accent)
                        if let next = rest.first {
                            NavigationLink { TimerPage(initialTaskID:next.id) } label: {
                                Label(next.date + " · " + next.name + "  \(next.plannedMinutes ?? 0) 分",systemImage:"timer")
                            }
                        }
                        if matched.count != steps.count { Text("有阶段不在计划里，请核对同步或删除记录。").font(.caption) }
                    }
                }
            }
        }
    }
}
