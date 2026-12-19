import Foundation

@MainActor
enum StudySchedule {
    static func history(_ store: LocalStore, now: Date) -> [[String: Any]] {
        let all = store.allTasks()
        let byID = Dictionary(grouping: all, by: { $0.taskUUID ?? $0.id })
        let records = store.rawValue(forKey: "完成记录") as? [[String: Any]] ?? []
        var samples = [[String: Any]]()
        for r in records.reversed() where samples.count < 180 {
            guard let name = r["task"] as? String, let stamp = r["completedAt"] as? String,
                  let date = TaskDate.dayFormatter.date(from: String(stamp.prefix(10))),
                  let age = Calendar.current.dateComponents([.day], from: date, to: now).day,
                  (0...56).contains(age), ["done", "已完成"].contains(r["status"] as? String ?? ""),
                  r["from"] as? String != "school-v1", let ms = r["minutes"] as? NSNumber, ms.doubleValue >= 2 else { continue }
            let origin = byID[r["taskId"] as? String ?? ""]?.first
            let planned = r["plannedMinutes"] as? Int ?? origin?.plannedMinutes ?? 0
            samples.append(["name": name, "subject": QuickWeekEngine.subject(name), "type": r["type"] as? String ?? "",
                            "plan": planned, "actual": ms.doubleValue, "age": age, "complete": true])
        }
        return samples
    }

    static func plan(_ tasks: [PlanTask], store: LocalStore, minutes: Int, energy: String,
                     rest: Int = 5, includeReview: Bool = false, evening: Bool = false,
                     pinned: String = "", omitted: Set<String> = [], continuous: Int = 0,
                     now: Date = Date()) throws -> StudioPlan {
        let planner = LocalPlannerV3Store.shared
        let cal = Calendar.current
        let start = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let raw = (store.rawValue(forKey: "计划") as? [String: Any])?["任务"] as? [[String: Any]] ?? []
        let byKey = Dictionary(grouping: raw) { r in
            (r["日期"] as? String ?? "") + "|" + (r["时段"] as? String ?? "") + "|" + (r["名称"] as? String ?? "")
        }
        let due = ExamMistakeStore.dueRecords(from: store)
        var stumbled = [String: Int]()
        for r in StudyStudioStore.shared.recent(store) where r.isDrill && r.ended >= StudioSession.ms(now) - 604_800_000 {
            stumbled[r.subject, default: 0] += r.splits.filter { $0.mark != "ok" }.count
        }
        var items = [[String: Any]]()
        for task in tasks {
            let id = task.id
            guard !omitted.contains(id), let matches = byKey[id], matches.count == 1, let row = matches.first else { continue }
            let timer = store.timer(for: id), status = store.status(for: id)
            guard !["done","stopped","已完成","已终止"].contains(status), row["completed"] as? Bool != true else { continue }
            let subject = QuickWeekEngine.subject(task.name)
            let elapsed = max(0,timer.elapsedMs(now: now))
            let pending = timer.pendingRoundMs ?? 0
            var entry: [String: Any] = ["id": id, "name": task.name, "status": status,
                                        "type": task.type ?? "", "subject": subject, "floor": task.floor ?? "",
                                        "time": task.time ?? "", "plan": task.plannedMinutes ?? 0,
                                        "used": elapsed / 60000, "pending": (pending + 59999) / 60000,
                                        "pinned": pinned == id, "stuck": stumbled[subject] ?? 0]
            entry["dueReviews"] = due.filter { $0.subject == subject }.count
            entry["locked"] = planner.isLocked(id) || row["locked"] as? Bool == true
            entry["required"] = row["required"] as? Bool == true
            entry["fixed"] = row["fixed"] as? Bool == true
            entry["whole"] = row["wholePaper"] as? Bool == true
            entry["earliest"] = row["earliestStart"] as? String
            if let dateText = row["dueDate"] as? String, let date = TaskDate.dayFormatter.date(from: dateText),
               let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: date).day {
                entry["due"] = (days + 1) * 1440
            }
            items.append(entry)
        }
        if includeReview {
            if let first = due.first, !omitted.contains("$review") {
                items.append(["id": "$review", "kind": "review", "name": "复做到期错题", "subject": first.subject,
                              "plan": min(15,due.count * 3), "dueReviews": due.count, "pinned": pinned == "$review"])
            }
            let count = GeographyPractice.missed(store.spaceFileToken)
            if count > 0 && !omitted.contains("$geo") {
                items.append(["id": "$geo", "kind": "geo", "name": "地理读图再练", "subject": "地理",
                              "plan": min(12,count * 3), "dueReviews": count, "pinned": pinned == "$geo"])
            }
        }
        let payload: [String: Any] = ["tasks": items, "budget": minutes, "start": start, "energy": energy,
                                      "rest": rest, "continuous": continuous, "wrap": evening ? 3 : 0,
                                      "history": history(store, now: now)]
        return try StudyRuntime.shared.run("plan", payload, as: StudioPlan.self)
    }

    static func select(store: LocalStore, subject: String, topic: Int?, count: Int, paper: [ExamQuestion]? = nil) throws -> StudioQuestionSet {
        let runtime = StudyRuntime.shared
        let rows = paper ?? LocalExamBank.shared.questions(subject: subject)
        let defaults = UserDefaults.standard.dictionary(forKey: GeographyPractice.key(store.spaceFileToken))
        var attempts = [[String: Any]]()
        for s in StudyStudioStore.shared.recent(store) where !s.questions.isEmpty {
            for (i,x) in s.splits.enumerated() where s.questions.indices.contains(i) {
                attempts.append(["id": s.questions[i].id, "at": x.at, "seconds": x.seconds,
                                 "target": s.target, "mark": x.mark, "assisted": x.assisted])
            }
        }
        var args: [String: Any] = ["rows": try runtime.json(Array(rows.prefix(1800))), "count": count,
                                   "attempts": attempts, "at": StudioSession.ms(), "subject": subject,
                                   "missed": GeographyPractice.keys(defaults?["missed"]), "paper": paper != nil]
        if let topic { args["topic"] = topic }
        return try runtime.run("pick", args, as: StudioQuestionSet.self)
    }

    static func week(_ store: LocalStore, now: Date = Date()) throws -> StudioWeek {
        let cal = Calendar.current, today = TaskDate.dayKey(for: now)
        let logs = store.rawValue(forKey: "完成记录") as? [[String: Any]] ?? []
        var daily = [String: Double](), done = [String: Int](), finished = Set<String>()
        for r in logs where r["from"] as? String != "school-v1" {
            guard let rawDate = r["completedAt"] as? String, rawDate.count >= 10 else { continue }
            let date = String(rawDate.prefix(10))
            guard date <= today else { continue }
            let duration = (r["minutes"] as? NSNumber)?.doubleValue ?? 0
            guard let status = r["status"] as? String, ["done","已完成","stopped","已终止"].contains(status) else { continue }
            if let uuid = r["taskId"] as? String, !uuid.isEmpty {
                if !finished.insert(uuid).inserted { continue }
            }
            if (0...1440).contains(duration) { daily[date,default: 0] += duration }
            if ["done","已完成"].contains(status) { done[date,default: 0] += 1 }
        }
        var visited = Set<String>()
        for offset in 0..<14 {
            guard let d = cal.date(byAdding: .day, value: -offset, to: now) else { continue }
            let date = TaskDate.dayKey(for: d)
            daily[date,default: 0] += Double(store.schoolSummary(on: d).merged)
            for t in store.todayTasks(on: d) {
                guard visited.insert(t.id).inserted else { continue }
                let timer = store.timer(for: t.id)
                if ["done","stopped","已完成","已终止"].contains(store.status(for: t.id)) {
                    if let uuid = t.taskUUID, finished.contains(uuid) { continue }
                    if logs.contains(where: { $0["task"] as? String == t.name && $0["date"] as? String == t.date && $0["slot"] as? String == t.slot }) { continue }
                    if store.status(for: t.id) == "done" { done[date,default: 0] += 1 }
                }
                daily[date,default: 0] += Double(max(0, timer.elapsedMs(now: now))) / 60000
            }
        }
        let runtime = StudyRuntime.shared
        let records: [[String: Any]] = try StudyStudioStore.shared.recent(store).map { s in
            ["id": s.id, "mode": s.mode, "ids": s.questions.map(\.id), "name": s.name, "subject": s.subject, "ended": s.ended,
             "prior": s.prior, "target": s.target, "ranges": try runtime.json(s.ranges), "splits": try runtime.json(s.splits)]
        }
        let payload: [String: Any] = ["daily": daily, "done": done, "at": StudioSession.ms(now), "records": records,
                                      "due": ExamMistakeStore.dueRecords(from: store).count, "geo": GeographyPractice.missed(store.spaceFileToken)]
        return try runtime.run("digest", payload, as: StudioWeek.self)
    }
}
