import Foundation
import Combine

/// 考点复习的主存档门面。
///
/// - 数据键：`ios.review`，与账号空间、云端快照一起同步；
/// - 自动模式只维护自己写入的任务/日历（`kind = auto`），用户自建条目绝不触碰；
/// - 每次自测都更新 SM-2 状态，并按需重排未来 7 天。
@MainActor
final class ReviewStore: ObservableObject {
    static let storageKey = "ios.review"

    @Published private(set) var doc = ReviewDocument()
    @Published private(set) var lastMessage: String?

    private weak var store: LocalStore?
    private var loadedSpace: String = ""

    // MARK: - 装载

    func prepare(store: LocalStore) {
        self.store = store
        if loadedSpace != store.spaceID {
            loadedSpace = store.spaceID
            reload()
        } else {
            reload()
        }
    }

    func reload() {
        guard let store else { return }
        guard let raw = store.rawValue(forKey: Self.storageKey) else {
            doc = ReviewDocument()
            return
        }
        guard JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let decoded = try? JSONDecoder().decode(ReviewDocument.self, from: data) else {
            doc = ReviewDocument()
            return
        }
        doc = decoded
    }

    private func write() {
        guard let store else { return }
        guard let data = try? JSONEncoder().encode(doc),
              let object = try? JSONSerialization.jsonObject(with: data) else { return }
        store.setRawValue(object, forKey: Self.storageKey)
    }

    private func touch(_ message: String?) {
        lastMessage = message
    }

    // MARK: - 目标

    func targetKey(subject: String, pointID: String) -> String {
        if pointID.contains(":") { return pointID }
        return "\(ReviewSubject.code(for: subject)):\(pointID)"
    }

    var allTargets: [ReviewTarget] {
        doc.targets.values.sorted {
            let ls = ReviewSubject.order($0.subject)
            let rs = ReviewSubject.order($1.subject)
            if ls != rs { return ls < rs }
            return $0.name < $1.name
        }
    }

    func targets(for subject: String) -> [ReviewTarget] {
        allTargets.filter { $0.subject == subject }
    }

    /// 加入复习。`autoSchedule` 为 false 时只进入一次排程，不自动排后续。
    @discardableResult
    func add(points: [KnowledgePoint], subject: String, autoSchedule: Bool) -> Int {
        let today = ReviewDate.key()
        var added = 0
        for point in points {
            let key = targetKey(subject: subject, pointID: point.id)
            if var existing = doc.targets[key] {
                existing.active = true
                existing.autoSchedule = autoSchedule
                existing.name = point.name
                existing.chapter = point.chapterName
                doc.targets[key] = existing
                continue
            }
            var target = ReviewTarget(
                key: key,
                subject: subject,
                subjectCode: ReviewSubject.code(for: subject),
                pointId: point.id,
                name: point.name,
                chapter: point.chapterName
            )
            target.autoSchedule = autoSchedule
            target.addedAt = ReviewDate.now()
            target.ef = doc.settings.algorithm.efStart
            target.strength = doc.settings.algorithm.strengthFloor
            target.nextDue = today
            doc.targets[key] = target
            added += 1
        }
        write()
        materialize()
        touch(added > 0 ? "已加入 \(added) 个考点" : "这些考点已在复习计划里")
        return added
    }

    func removeTarget(key: String) {
        doc.targets.removeValue(forKey: key)
        write()
        materialize()
        touch("已移出复习计划")
    }

    func setAutoSchedule(key: String, value: Bool) {
        guard var target = doc.targets[key] else { return }
        target.autoSchedule = value
        doc.targets[key] = target
        write()
        materialize()
    }

    func setActive(key: String, value: Bool) {
        guard var target = doc.targets[key] else { return }
        target.active = value
        doc.targets[key] = target
        write()
        materialize()
    }

    // MARK: - 自测

    func target(key: String) -> ReviewTarget? {
        doc.targets[key]
    }

    @discardableResult
    func grade(key: String, grade: ReviewGrade, accuracy: Double? = nil, minutes: Int? = nil) -> ReviewLog? {
        guard let store, var target = doc.targets[key] else { return nil }
        let today = ReviewDate.key()
        let beforeStrength = target.strength
        let beforeInterval = target.intervalDays
        let usedMinutes = max(1, minutes ?? doc.settings.minutesPerItem)
        let usedAccuracy = accuracy ?? (grade == .good ? 1.0 : (grade == .hard ? 0.65 : 0.2))

        target = ReviewEngine.apply(grade, to: target, algorithm: doc.settings.algorithm, today: today)
        target.totalMinutes += usedMinutes
        doc.targets[key] = target

        let log = ReviewLog(
            id: "rvw_" + Self.compactStamp() + "_" + UUID().uuidString.prefix(4).lowercased(),
            key: key,
            date: today,
            grade: grade.rawValue,
            accuracy: usedAccuracy,
            minutes: usedMinutes,
            beforeStrength: beforeStrength,
            afterStrength: target.strength,
            beforeInterval: beforeInterval,
            afterInterval: target.intervalDays,
            at: ReviewDate.now()
        )
        doc.logs.insert(log, at: 0)
        if doc.logs.count > 1000 { doc.logs.removeLast(doc.logs.count - 1000) }

        var stat = doc.daily[today] ?? ReviewDayStat()
        stat.done += 1
        stat.minutes += usedMinutes
        switch grade {
        case .again: stat.again += 1
        case .hard: stat.hard += 1
        case .good: stat.good += 1
        }
        doc.daily[today] = stat
        pruneDaily(today: today)

        write()
        SubjectTimeData.add(subject: target.subject, minutes: usedMinutes,
                            date: today, source: "review",
                            note: target.name, store: store)

        if ReviewEngine.todayDueCount(doc, today: today) == 0 {
            completeAutoTasks(on: today, minutes: usedMinutes)
        }
        materialize()
        return log
    }

    /// 今日到期；`limit` 为 true 时受每日上限约束。
    func dueToday(limit: Bool = true, today: String = ReviewDate.key()) -> [ReviewTarget] {
        let list = ReviewEngine.dueTargets(doc, today: today)
        guard limit else { return list }
        return Array(list.prefix(max(1, doc.settings.dailyLimit)))
    }

    // MARK: - 设置

    func updateSettings(_ body: (inout ReviewSettings) -> Void) {
        body(&doc.settings)
        doc.settings.dailyLimit = max(1, min(200, doc.settings.dailyLimit))
        doc.settings.autoMaterializeDays = max(1, min(14, doc.settings.autoMaterializeDays))
        doc.settings.minutesPerItem = max(1, min(30, doc.settings.minutesPerItem))
        write()
        materialize()
    }

    // MARK: - 任务与日历物化

    /// 重排未来复习任务。只清理自己写的、未完成的、未被用户动过的条目。
    func materialize(today: String = ReviewDate.key()) {
        guard let store else { return }
        let locked = cleanupAutoLinks(today: today)

        guard doc.settings.defaultMode == "auto" else {
            pruneLinks(today: today)
            write()
            return
        }

        let days = max(1, doc.settings.autoMaterializeDays)
        for offset in 0..<days {
            let date = ReviewDate.add(today, days: offset)
            guard !locked.contains(date), !doc.dismissedTaskDates.contains(date) else { continue }

            let keys: [String] = doc.targets.values
                .filter { target in
                    guard target.active, target.autoSchedule else { return false }
                    if offset == 0 { return target.nextDue <= date }
                    return target.nextDue == date
                }
                .sorted { lhs, rhs in
                    if lhs.strength != rhs.strength { return lhs.strength < rhs.strength }
                    return ReviewSubject.order(lhs.subject) < ReviewSubject.order(rhs.subject)
                }
                .prefix(max(1, doc.settings.dailyLimit))
                .map(\.key)

            guard !keys.isEmpty else { continue }
            createLinkedTask(date: date,
                             keys: keys,
                             kind: "auto",
                             slot: doc.settings.taskSlot,
                             time: doc.settings.taskTime)
        }

        pruneLinks(today: today)
        write()
    }

    /// 手动排一次：只写指定日期，不自动排后续。
    func schedule(keys: [String], date: String, slot: String, time: String) {
        guard !keys.isEmpty else { return }
        createLinkedTask(date: date, keys: keys, kind: "manual", slot: slot, time: time)
        write()
        touch("已写入 \(ReviewDate.label(date)) 的复习任务")
    }

    @discardableResult
    private func createLinkedTask(date: String, keys: [String], kind: String,
                                  slot: String, time: String) -> Bool {
        guard let store else { return false }
        let minutes = min(120, max(1, keys.count) * doc.settings.minutesPerItem)
        let name = "考点复习 · \(keys.count)项"
        let taskDate = ReviewDate.monthDay(date)
        let taskID = "\(taskDate)|\(slot)|\(name)"

        if doc.settings.writeTask {
            if !store.allTasks().contains(where: { $0.id == taskID }) {
                store.addTask(date: taskDate, slot: slot, name: name, type: "复习",
                              minutes: minutes,
                              floor: "先做强度最低的 \(min(3, keys.count)) 项",
                              time: time)
            }
            doc.taskLinks[taskID] = ReviewLink(date: date, kind: kind, keys: keys, createdAt: ReviewDate.now())
        }

        if doc.settings.writeCalendar {
            let eventID = "rvw-ev-\(date)-\(kind)"
            let start = dateValue(day: date, time: time)
            let end = start.addingTimeInterval(Double(minutes) * 60)
            var events = CalendarData.load(store)
            if events.contains(where: { $0.id == eventID }) {
                // 同一 id 只更新，避免重复条目；标题/时长随项目数变化。
                if let index = events.firstIndex(where: { $0.id == eventID }) {
                    events[index].title = name
                    events[index].start = start
                    events[index].end = end
                    events[index].note = "review:\(kind):\(date)"
                }
            } else {
                let event = CalendarEvent(id: eventID, title: name, kind: CalendarKind.task.rawValue,
                                          subject: "复习", start: start,
                                          end: end,
                                          allDay: false, remind: [10], done: false,
                                          note: "review:\(kind):\(date)", ekIdentifier: nil)
                events.append(event)
            }
            CalendarData.save(events, to: store)
            doc.eventLinks[eventID] = ReviewLink(date: date, kind: kind, keys: keys, createdAt: ReviewDate.now())
        }
        return true
    }

    /// 返回被用户占用（计时中/已停止）的日期，跳过重建。
    private func cleanupAutoLinks(today: String) -> Set<String> {
        guard let store else { return [] }
        var locked: Set<String> = []
        var keptTasks: [String: ReviewLink] = [:]

        for (id, link) in doc.taskLinks {
            guard link.date >= today else { continue }
            let status = store.status(for: id)
            if link.kind == "auto" {
                if status == "todo" {
                    store.removeTask(id: id)
                } else if status == "done" {
                    // 已完成的历史任务保留，不再重建当天。
                    locked.insert(link.date)
                    keptTasks[id] = link
                } else {
                    locked.insert(link.date)
                    keptTasks[id] = link
                }
            } else {
                keptTasks[id] = link
            }
        }
        doc.taskLinks = keptTasks

        var events = CalendarData.load(store)
        var keptEvents: [String: ReviewLink] = [:]
        for (id, link) in doc.eventLinks {
            if link.kind == "auto", link.date >= today,
               !doc.settings.writeCalendar || !locked.contains(link.date) {
                events.removeAll { $0.id == id }
            } else {
                keptEvents[id] = link
            }
        }
        CalendarData.save(events, to: store)
        doc.eventLinks = keptEvents
        return locked
    }

    private func completeAutoTasks(on date: String, minutes: Int) {
        guard let store else { return }
        for (id, link) in doc.taskLinks where link.kind == "auto" && link.date == date {
            if store.status(for: id) != "done" {
                store.writeTimer(id: id, status: "done",
                                 elapsedMs: minutes * 60_000, lastStart: nil)
            }
        }
    }

    /// 用户删掉当天的自动复习任务后，当天不再重建。
    func dismiss(date: String = ReviewDate.key()) {
        if !doc.dismissedTaskDates.contains(date) {
            doc.dismissedTaskDates.append(date)
        }
        if let store {
            var events = CalendarData.load(store)
            for (id, link) in doc.eventLinks where link.kind == "auto" && link.date == date {
                events.removeAll { $0.id == id }
                doc.eventLinks.removeValue(forKey: id)
            }
            CalendarData.save(events, to: store)
            for (id, link) in doc.taskLinks where link.kind == "auto" && link.date == date {
                if store.status(for: id) == "todo" { store.removeTask(id: id) }
                doc.taskLinks.removeValue(forKey: id)
            }
        }
        write()
        touch("今天不再提示复习")
    }

    private func pruneLinks(today: String) {
        let cutoff = ReviewDate.add(today, days: -60)
        doc.taskLinks = doc.taskLinks.filter { $0.value.date >= cutoff }
        doc.eventLinks = doc.eventLinks.filter { $0.value.date >= cutoff }
        doc.dismissedTaskDates = doc.dismissedTaskDates.filter { $0 >= cutoff }
    }

    private func pruneDaily(today: String) {
        let cutoff = ReviewDate.add(today, days: -179)
        doc.daily = doc.daily.filter { $0.key >= cutoff }
    }

    // MARK: - 派生

    func recentLogs(limit: Int = 20) -> [ReviewLog] {
        Array(doc.logs.prefix(max(1, limit)))
    }

    func subjectStats(today: String = ReviewDate.key()) -> [ReviewSubjectStat] {
        ReviewEngine.subjectStats(doc, today: today)
    }

    func aggregateRetention(days: Int = 14, today: String = ReviewDate.key()) -> [Double] {
        ReviewEngine.aggregateRetention(doc, today: today, days: days, algorithm: doc.settings.algorithm)
    }

    func schedulePreview(days: Int = 14, today: String = ReviewDate.key()) -> [ReviewScheduleDay] {
        ReviewEngine.schedule(doc, today: today, days: days, algorithm: doc.settings.algorithm)
    }

    var todayDone: Int { doc.daily[ReviewDate.key()]?.done ?? 0 }

    var averageStrength: Int {
        let active = ReviewEngine.activeTargets(doc)
        guard !active.isEmpty else { return 0 }
        return Int((Double(active.reduce(0) { $0 + $1.strength }) / Double(active.count)).rounded())
    }

    // MARK: - 工具

    private func dateValue(day: String, time: String) -> Date {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        let hour = parts.count > 0 ? parts[0] : 20
        let minute = parts.count > 1 ? parts[1] : 30
        guard let base = ReviewDate.parse(day) else { return Date() }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: base)
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return Calendar.current.date(from: comps) ?? base
    }

    private static func compactStamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd_HHmm"
        return f.string(from: Date())
    }
}
