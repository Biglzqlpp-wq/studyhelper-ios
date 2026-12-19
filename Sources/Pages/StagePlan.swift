import SwiftUI

struct StagePlan: Decodable {
    let date: String
    let minutes: Int
    let label: String

    @MainActor static func preview(_ store: LocalStore, start: Date, due: Date, total: Int, daily: Int) throws -> [StagePlan] {
        var load = [String:Int]()
        let year = Calendar.current.component(.year, from: Date())
        for task in store.allTasks() {
            if ["done","stopped","已完成","已终止"].contains(store.status(for: task.id)) { continue }
            if !task.studySegments.isEmpty {
                for s in task.studySegments { load[s.date,default:0] += s.end - s.start }
                continue
            }
            let parts = task.date.split(separator: ".").compactMap { Int($0) }
            let key = task.fullDate ?? (parts.count == 2 ? String(format: "%04d-%02d-%02d", year, parts[0], parts[1]) : task.date)
            let elapsed = store.timer(for: task.id).elapsedMs(now: Date()) / 60000
            load[key,default:0] += max(0, min(task.plannedMinutes ?? 25, 1440) - elapsed)
        }
        return try StudyRuntime.shared.run("phases", ["start":TaskDate.dayKey(for:start),"due":TaskDate.dayKey(for:due),
                                                      "minutes":total,"daily":daily,"load":load], as:[StagePlan].self)
    }

    @MainActor static func save(_ store: LocalStore, parts: [StagePlan], name: String, slot: String, due: Date, floor: String) throws -> String {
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
            let key = date + "|" + slot + "|" + title
            guard !existing.contains(key) else { throw StudyRuntime.Failure("已有同名阶段，请核对计划。") }
            rows.append(["日期":date, "fullDate":p.date, "名称":title, "时段":slot, "类型":"长期阶段",
                         "预计分钟":p.minutes, "保底":floor, "时间":"", "提醒":false, "id":uid, "taskId":uid,
                         "goalId":id, "legacyRefs":[key]])
            steps.append(["label":p.label,"key":key,"taskId":uid,"date":p.date,"minutes":p.minutes])
        }
        goals.append(["id":id,"name":name,"kind":"project","due":TaskDate.dayKey(for:due),"steps":steps])
        plan["任务"] = rows
        store.mutate {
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
                DSCard(padding:12) {
                    VStack(alignment:.leading,spacing:7) {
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
