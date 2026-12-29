import Foundation

struct CalendarDayInfo {
    var tasks: [PlanTask] = []
    var events: [CalendarEvent] = []
    var records: [StudyRecord] = []
    var exams: [String] = []
    var minutes: Double?
    var done = 0
    var reviews = 0
    var total: Int { tasks.count + events.count }
    var hasContent: Bool { total > 0 || !records.isEmpty || !exams.isEmpty || minutes != nil }
    var snapshot: String {
        let focus = minutes.map { "专注 \(Int($0.rounded())) 分钟" } ?? "专注时长未记录"
        return "\(focus) · 已完成 \(done) / \(total)"
    }
}

/// 只在存档或月份变化时重建。写日记时不重复扫计划、计时与完成记录。
struct CalendarStudyIndex {
    var days: [String: CalendarDayInfo] = [:]
    var minutes: Double?
    var done = 0
    var total = 0

    init() {}

    @MainActor
    init(store: LocalStore, anchor: Date, calendar: Calendar, now: Date = Date()) {
        guard let month = calendar.dateInterval(of: .month, for: anchor) else { return }
        let today = EventDate.dayKey(now)
        let logs = store.rawValue(forKey: "完成记录") as? [[String: Any]] ?? []
        let history = CompletionHistory.weeklyLog(logs, today: today)
        let tasks = store.allTasks()
        let reviews = Dictionary(grouping:ExamMistakeStore.records(from:store).filter { !$0.mastered && !$0.nextReview.isEmpty }) {
            max($0.nextReview,today)
        }
        let records = Dictionary(grouping: StudyRecord.load(store), by: \.dayKey)
        let events = Dictionary(grouping: CalendarData.load(store), by: \.dayKey)
        let exams = ExamSprintCatalog.defaultExamDates
        // 周视图可以跨月；月份指标只统计当前月。
        let count = calendar.range(of: .day, in: .month, for: anchor)?.count ?? 31
        for offset in -6..<(count + 6) {
            guard let date = calendar.date(byAdding: .day, value: offset, to: month.start) else { continue }
            let key = EventDate.dayKey(date)
            var info = CalendarDayInfo()
            info.reviews = reviews[key]?.count ?? 0
            info.records = records[key] ?? []
            info.events = (events[key] ?? []).sorted { $0.start < $1.start }
            info.exams = exams.compactMap { subject, day in
                guard day == key, !info.events.contains(where: {
                    $0.kind == "exam" && ($0.subject == subject || $0.title.contains(subject))
                }) else { return nil }
                return subject
            }.sorted()
            info.done = info.events.filter(\.done).count
            info.minutes = history.daily[key]
            if key <= today {
                let school = store.schoolSummary(on: date).merged
                if school > 0 { info.minutes = (info.minutes ?? 0) + Double(school) }
            }
            for task in tasks {
                guard let shown = task.matchesDay(date) ? task : task.onSegmentDay(key) else { continue }
                info.tasks.append(shown)
                let timer = store.timer(for: task.id)
                if timer.status == "done" || task.markedComplete { info.done += 1 }
                // 分段任务只在计划所属日补一次计时。已落完成日志的计时不重复累计。
                guard key <= today, task.matchesDay(date),
                      !history.finished.contains(task.stableId),
                      !info.records.contains(where: { $0.task == task.name }) else { continue }
                let elapsed = timer.elapsedMs(now: now)
                if elapsed > 0 { info.minutes = (info.minutes ?? 0) + Double(elapsed) / 60_000 }
            }
            days[key] = info
            if month.contains(date) {
                if let value = info.minutes { minutes = (minutes ?? 0) + value }
                done += info.done
                total += info.total
            }
        }
    }
}
