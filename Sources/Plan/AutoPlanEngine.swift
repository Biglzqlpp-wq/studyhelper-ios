import Foundation

struct AutoPlanSleepPolicy: Equatable {
    let maxStudyMinutes: Int
    let breakMinutes: Int
    let reason: String
}

struct AutoPlanCandidate: Identifiable, Equatable {
    enum Source: String, Equatable {
        case plan, mistake, dailyThree, knowledge

        var title: String {
            switch self {
            case .plan: return "未完成计划"
            case .mistake: return "到期错题"
            case .dailyThree: return "今日三题"
            case .knowledge: return "薄弱知识"
            }
        }
    }

    let id: String
    let source: Source
    let subject: String?
    let taskName: String
    let taskType: String
    let reason: String
    var goalPriority = 0.0
}

struct AutoPlanSourceCount: Identifiable, Equatable {
    let id: String
    let count: Int
}

struct AutoPlanBlock: Identifiable, Equatable {
    let id: String
    let name: String
    let type: String
    let slot: String
    let startMinute: Int
    let endMinute: Int
    let isRest: Bool
    let reason: String

    var minutes: Int { endMinute - startMinute }
    var timeText: String { AutoPlanEngine.timeText(startMinute) }
    var rangeText: String { "\(timeText)–\(AutoPlanEngine.timeText(endMinute))" }
}

struct AutoPlanPreview: Equatable {
    let request: AutoPlanRequest
    let sleepHours: Double?
    let sleepDate: String?
    let policy: AutoPlanSleepPolicy
    let blocks: [AutoPlanBlock]
    let candidateReasons: [AutoPlanCandidate]
    let sourceCounts: [AutoPlanSourceCount]
    let conflicts: [String]
    let issues: [String]
    let warnings: [String]
    let windowStart: Int?
    let windowEnd: Int?

    var studyMinutes: Int { blocks.filter { !$0.isRest }.reduce(0) { $0 + $1.minutes } }
    var restMinutes: Int { blocks.filter(\.isRest).reduce(0) { $0 + $1.minutes } }
    var canConfirm: Bool { issues.isEmpty && studyMinutes > 0 }

    var tasks: [PlanTask] {
        blocks.map { block in
            PlanTask(date: TaskDate.taskKey(for: request.date),
                     slot: block.slot,
                     name: block.name,
                     type: block.type,
                     plannedMinutes: block.minutes,
                     floor: block.isRest ? "智能排：休息" : "智能排：\(block.reason)",
                     time: block.timeText,
                     reminderEnabled: false,
                     reminderTime: "")
        }
    }
}

/// 从本机存档取候选，再在指定窗口内确定性切分学习/休息块。
@MainActor
enum AutoPlanEngine {
    static func preview(request: AutoPlanRequest, store: LocalStore,
                        now: Date = Date(), calendar: Calendar = .current) -> AutoPlanPreview {
        let policy = sleepPolicy(entries: store.sleepEntries(), targetDay: TaskDate.dayKey(for: request.date))
        let sleep = store.sleepEntries()
            .filter { $0.date <= TaskDate.dayKey(for: request.date) && $0.hours.isFinite && $0.hours >= 0 && $0.hours <= 24 }
            .sorted { $0.date > $1.date }
            .first
        let existing = store.allTasks()
        let candidates = Self.candidates(request: request, store: store, existing: existing, now: now)
        let sourceCounts = AutoPlanCandidate.Source.allCases.compactMap { source -> AutoPlanSourceCount? in
            let count = candidates.filter { $0.source == source }.count
            return count > 0 ? AutoPlanSourceCount(id: source.rawValue, count: count) : nil
        }
        let start: Int
        if let explicit = request.startMinute {
            start = explicit
        } else if calendar.isDate(request.date, inSameDayAs: now) {
            let earliest = max(8 * 60, ceilToFiveMinutes(calendar.component(.hour, from: now) * 60
                + calendar.component(.minute, from: now)))
            start = max(request.period?.defaultStart ?? earliest, earliest)
        } else {
            start = request.period?.defaultStart ?? 8 * 60
        }

        let nowMinute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        guard !calendar.isDate(request.date, inSameDayAs: now) || start >= nowMinute else {
            return AutoPlanPreview(request: request,
                                   sleepHours: sleep?.hours,
                                   sleepDate: sleep?.date,
                                   policy: policy,
                                   blocks: [],
                                   candidateReasons: Array(candidates.prefix(8)),
                                   sourceCounts: sourceCounts,
                                   conflicts: [],
                                   issues: ["这个开始时间已经过去，请选择更晚的时间或日期。"],
                                   warnings: [],
                                   windowStart: start,
                                   windowEnd: start + request.totalMinutes)
        }

        guard !candidates.isEmpty else {
            let subjectNote = request.subjects.isEmpty ? "" : "匹配「\(request.subjects.joined(separator: "、"))」的"
            return AutoPlanPreview(request: request,
                                   sleepHours: sleep?.hours,
                                   sleepDate: sleep?.date,
                                   policy: policy,
                                   blocks: [],
                                   candidateReasons: [],
                                   sourceCounts: [],
                                   conflicts: [],
                                   issues: ["当前没有\(subjectNote)可安排内容。请先添加未完成计划，或补充错题、薄弱知识数据后再试。"],
                                   warnings: [],
                                   windowStart: start,
                                   windowEnd: start + request.totalMinutes)
        }

        let period = request.period ?? Self.period(for: start)
        let latestStart = request.period == nil
            ? 24 * 60 - request.totalMinutes
            : period.bounds.upperBound - request.totalMinutes + 1
        guard start <= latestStart else {
            let available = max(0, period.bounds.upperBound - start + 1)
            return AutoPlanPreview(request: request,
                                   sleepHours: sleep?.hours,
                                   sleepDate: sleep?.date,
                                   policy: policy,
                                   blocks: [],
                                   candidateReasons: Array(candidates.prefix(8)),
                                   sourceCounts: sourceCounts,
                                   conflicts: [],
                                   issues: [available <= 0
                                       ? "这个开始时间已经过去，请选择更晚的时段或日期。"
                                       : "从 \(timeText(start)) 起只剩 \(available) 分钟，放不下含休息的 \(request.totalMinutes) 分钟窗口。"],
                                   warnings: [],
                                   windowStart: start,
                                   windowEnd: min(period.bounds.upperBound + 1, start + request.totalMinutes))
        }
        let end = start + request.totalMinutes
        let occupied = occupiedIntervals(existing, on: request.date, window: start..<end)
        let conflicts = occupied.flatMap { interval -> [String] in
            interval.names.map { "\($0) \(timeText(max(start, interval.start)))–\(timeText(min(end, interval.end)))" }
        }
        let free = freeIntervals(start: start, end: end, occupied: occupied)
        let ordered = orderedCandidates(candidates)
        var blocks: [AutoPlanBlock] = []
        var usedIDs = Set(existing.map(\.id))
        var candidateIndex = 0
        var untimedCount = 0
        var assumedDurationCount = 0
        var invalidTimeCount = 0

        for task in existing where task.date == TaskDate.taskKey(for: request.date) {
            if task.time == nil || task.time?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                untimedCount += 1
            } else if parseTime(task.time) == nil {
                invalidTimeCount += 1
            } else if task.plannedMinutes == nil || task.plannedMinutes! <= 0 {
                assumedDurationCount += 1
            }
        }

        for gap in free {
            var cursor = gap.lowerBound
            while cursor < gap.upperBound {
                let remaining = gap.upperBound - cursor
                let studyMinutes: Int
                if remaining <= policy.maxStudyMinutes {
                    studyMinutes = remaining
                } else if remaining <= policy.maxStudyMinutes + policy.breakMinutes {
                    // 放不下「满额学习 + 完整休息 + 后续学习」时，平衡分成两段学习。
                    studyMinutes = max(1, (remaining - policy.breakMinutes) / 2)
                } else {
                    studyMinutes = policy.maxStudyMinutes
                }
                guard studyMinutes > 0 else { break }
                let candidate = ordered[candidateIndex % ordered.count]
                candidateIndex += 1
                blocks.append(makeBlock(baseName: candidate.taskName,
                                        date: request.date,
                                        type: candidate.taskType,
                                        start: cursor,
                                        end: cursor + studyMinutes,
                                        isRest: false,
                                        reason: candidate.reason,
                                        usedIDs: &usedIDs))
                cursor += studyMinutes
                let afterStudy = gap.upperBound - cursor
                guard afterStudy > policy.breakMinutes else { break }
                blocks.append(makeBlock(baseName: "休息 · 放松一下",
                                        date: request.date,
                                        type: "休息",
                                        start: cursor,
                                        end: cursor + policy.breakMinutes,
                                        isRest: true,
                                        reason: "连续学习 \(studyMinutes) 分钟后休息 \(policy.breakMinutes) 分钟",
                                        usedIDs: &usedIDs))
                cursor += policy.breakMinutes
            }
        }

        var issues: [String] = []
        var warnings: [String] = []
        let plannedStudy = blocks.filter { !$0.isRest }.reduce(0) { $0 + $1.minutes }
        if plannedStudy == 0 { issues.append("请求窗口已被现有任务占满，没有可写入的学习时间。") }
        if untimedCount > 0 {
            warnings.append("\(untimedCount) 个未填时间的同日任务不参与时段冲突计算。")
        }
        if assumedDurationCount > 0 {
            warnings.append("\(assumedDurationCount) 个已有任务未填有效预计分钟，按 30 分钟预留。")
        }
        if invalidTimeCount > 0 {
            warnings.append("\(invalidTimeCount) 个同日任务的时间格式无效，未参与冲突计算。")
        }
        return AutoPlanPreview(request: request,
                               sleepHours: sleep?.hours,
                               sleepDate: sleep?.date,
                               policy: policy,
                               blocks: blocks,
                               candidateReasons: Array(ordered.prefix(8)),
                               sourceCounts: sourceCounts,
                               conflicts: conflicts,
                               issues: issues,
                               warnings: warnings,
                               windowStart: start,
                               windowEnd: end)
    }

    // MARK: - 候选来源

    private static func candidates(request: AutoPlanRequest, store: LocalStore,
                                   existing: [PlanTask], now: Date) -> [AutoPlanCandidate] {
        let targetDay = TaskDate.dayKey(for: request.date)
        let today = TaskDate.dayKey(for: now)
        let gaps = scoreGoalGaps(store: store, asOf: min(targetDay, today))
        var rows: [AutoPlanCandidate] = []

        for task in existing where !isGenerated(task)
            && ["todo", "running", "paused"].contains(store.status(for: task.id)) {
            let subject = subject(in: task.name)
            rows.append(AutoPlanCandidate(id: "plan|\(task.id)",
                                          source: .plan,
                                          subject: subject,
                                          taskName: "补进度 · \(task.name)",
                                          taskType: task.type ?? "作业",
                                          reason: "\(task.date) 的原任务仍未完成；生成块不会移动或删除它"))
        }

        let dueMistakes = ExamMistakeStore.records(from: store).filter {
            !$0.mastered && ($0.nextReview.isEmpty || $0.nextReview <= targetDay)
        }
        let groupedMistakes = Dictionary(grouping: dueMistakes) { "\($0.subjectText)|\($0.pointText)" }
        for group in groupedMistakes.values {
            guard let first = group.first else { continue }
            let repeats = group.reduce(0) { $0 + $1.repeatCount }
            let due = group.compactMap { $0.nextReview.isEmpty ? nil : $0.nextReview }.sorted().first ?? "未设日期"
            rows.append(AutoPlanCandidate(id: "mistake|\(first.subjectText)|\(first.pointText)",
                                          source: .mistake,
                                          subject: first.subjectText,
                                          taskName: "错题复习 · \(first.subjectText) · \(first.pointText)",
                                          taskType: "复习",
                                          reason: "\(group.count) 道未掌握错题到期 · 重错 \(repeats) 次 · 复习日 \(due)"))
        }

        if let daily = DailyThreePersistence.load(store: store), daily.dateKey == today {
            let remaining = daily.questions.filter { daily.results[$0.id] == nil }.count
            if !daily.completed && remaining > 0 {
                let subject = daily.subject.isEmpty ? DailyThreeSupport.preferredSubject(store: store) : daily.subject
                rows.append(AutoPlanCandidate(id: "daily|\(subject)",
                                              source: .dailyThree,
                                              subject: subject,
                                              taskName: "每日三题 · \(subject)",
                                              taskType: "每日三题",
                                              reason: "今日已判 \(daily.judgedCount)/\(daily.questions.count) 题 · 还剩 \(remaining) 题"))
            }
        }

        let weakSubjects = request.subjects.isEmpty
            ? Set(gaps.keys).union([DailyThreeSupport.preferredSubject(store: store)]).sorted()
            : request.subjects
        for subject in weakSubjects {
            for point in DailyThreeSupport.weakKnowledgeNames(store: store, subject: subject).sorted() {
                rows.append(AutoPlanCandidate(id: "knowledge|\(subject)|\(point)",
                                              source: .knowledge,
                                              subject: subject,
                                              taskName: "薄弱巩固 · \(subject) · \(point)",
                                              taskType: "复习",
                                              reason: "\(subject) 本机掌握度不高于 1 · 知识点 \(point)"))
            }
        }

        var seen = Set<String>()
        let unique = rows.filter { seen.insert($0.id).inserted }.map { candidate in
            guard candidate.source == .mistake || candidate.source == .knowledge,
                  let subject = candidate.subject, let gap = gaps[subject] else { return candidate }
            return AutoPlanCandidate(id: candidate.id, source: candidate.source,
                                     subject: subject, taskName: candidate.taskName,
                                     taskType: candidate.taskType,
                                     reason: "\(candidate.reason) · \(subject)目标 \(gap.target) 分，近期折算 \(String(format: "%.1f", gap.recent)) 分（\(gap.samples) 次）",
                                     goalPriority: gap.priority)
        }
        guard !request.subjects.isEmpty else { return unique }
        let requested = Set(request.subjects)
        return unique.filter { $0.subject.map { requested.contains($0) } ?? false }
    }

    private struct ScoreGoalGap {
        let target: Int
        let recent: Double
        let samples: Int
        let priority: Double
    }

    private static func scoreGoalGaps(store: LocalStore, asOf day: String) -> [String: ScoreGoalGap] {
        let goals = ExamScoreGoals.goals(from: store.rawValue(forKey: ExamScoreGoals.key))
        guard !goals.isEmpty else { return [:] }
        let entries = ExamScoreArchive.load(store: store).filter { !$0.date.isEmpty && $0.date <= day }
        let bySubject = Dictionary(grouping: entries, by: \.subject)
        var gaps: [String: ScoreGoalGap] = [:]
        for (subject, target) in goals {
            guard let fullMark = ExamScoreGoals.fullMarks[subject],
                  let entries = bySubject[subject] else { continue }
            let recent = entries.suffix(3).map { $0.score / $0.full * Double(fullMark) }.sorted()
            let score = (recent[recent.count / 2] + recent[(recent.count - 1) / 2]) / 2
            guard score < Double(target) else { continue }
            gaps[subject] = ScoreGoalGap(target: target, recent: score, samples: recent.count,
                                         priority: (Double(target) - score) / Double(fullMark))
        }
        return gaps
    }

    private static func orderedCandidates(_ rows: [AutoPlanCandidate]) -> [AutoPlanCandidate] {
        let sourceRank: [AutoPlanCandidate.Source: Int] = [.dailyThree: 0, .mistake: 1, .plan: 2, .knowledge: 3]
        let groups = Dictionary(grouping: rows) { sourceRank[$0.source]! }
        let sortedGroups = groups.mapValues { group in
            group.sorted {
                if $0.subject != $1.subject { return ($0.subject ?? "") < ($1.subject ?? "") }
                return $0.id < $1.id
            }
        }
        var output: [AutoPlanCandidate] = []
        var indices = Dictionary(uniqueKeysWithValues: sortedGroups.keys.map { ($0, 0) })
        while output.count < rows.count {
            var advanced = false
            for rank in sortedGroups.keys.sorted() {
                let group = sortedGroups[rank]!
                let index = indices[rank]!
                if index < group.count {
                    output.append(group[index])
                    indices[rank] = index + 1
                    advanced = true
                }
            }
            if !advanced { break }
        }
        // 保留原计划候选的位置，只在练习候选间分配目标优先级。
        let practice = output.enumerated().filter { $0.element.source != .plan }.sorted {
            if $0.element.goalPriority != $1.element.goalPriority {
                return $0.element.goalPriority > $1.element.goalPriority
            }
            return $0.offset < $1.offset
        }
        var nextPractice = 0
        return output.map { candidate in
            guard candidate.source != .plan else { return candidate }
            defer { nextPractice += 1 }
            return practice[nextPractice].element
        }
    }

    private static func isGenerated(_ task: PlanTask) -> Bool {
        if let floor = task.floor, floor.hasPrefix("智能排：") { return true }
        return task.type == "休息" || task.name.hasPrefix("补进度 · ") || task.name.hasPrefix("错题复习 · ")
            || task.name.hasPrefix("每日三题 · ") || task.name.hasPrefix("薄弱巩固 · ")
            || task.name.hasPrefix("休息 · ")
    }

    private static func subject(in name: String) -> String? {
        AutoPlanParser.subjectOrder.first { name.contains($0) }
    }

    // MARK: - 睡眠与冲突

    private static func sleepPolicy(entries: [SleepEntry], targetDay: String) -> AutoPlanSleepPolicy {
        guard let sleep = entries.filter({ $0.date <= targetDay && $0.hours.isFinite && $0.hours >= 0 && $0.hours <= 24 })
            .sorted(by: { $0.date > $1.date }).first else {
            return AutoPlanSleepPolicy(maxStudyMinutes: 25, breakMinutes: 10,
                                       reason: "暂无睡眠记录，按低睡眠保护：连续学习不超过 25 分钟，休息 10 分钟")
        }
        let hours = sleep.hours
        let prefix = "\(sleep.date) 睡眠 \(Self.formatHours(hours)) 小时"
        if hours < 6 {
            return AutoPlanSleepPolicy(maxStudyMinutes: 25, breakMinutes: 10,
                                       reason: "\(prefix)（<6h）：连续学习不超过 25 分钟，休息 10 分钟")
        }
        if hours < 7 {
            return AutoPlanSleepPolicy(maxStudyMinutes: 35, breakMinutes: 10,
                                       reason: "\(prefix)（6–<7h）：连续学习不超过 35 分钟，休息 10 分钟")
        }
        return AutoPlanSleepPolicy(maxStudyMinutes: 45, breakMinutes: 5,
                                   reason: "\(prefix)（≥7h）：连续学习不超过 45 分钟，休息 5 分钟")
    }

    private struct OccupiedInterval {
        var start: Int
        var end: Int
        var names: [String]
    }

    private static func occupiedIntervals(_ tasks: [PlanTask], on date: Date,
                                          window: Range<Int>) -> [OccupiedInterval] {
        let key = TaskDate.taskKey(for: date)
        var intervals: [(Int, Int, String)] = []
        for task in tasks where task.date == key {
            guard let start = parseTime(task.time) else { continue }
            let duration = task.plannedMinutes.map { max(1, $0) } ?? 30
            let end = min(24 * 60, start + duration)
            guard end > window.lowerBound, start < window.upperBound else { continue }
            intervals.append((max(start, window.lowerBound), min(end, window.upperBound), task.name))
        }
        intervals.sort { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
        var merged: [OccupiedInterval] = []
        for interval in intervals {
            if let lastIndex = merged.indices.last, merged[lastIndex].end >= interval.0 {
                merged[lastIndex].start = min(merged[lastIndex].start, interval.0)
                merged[lastIndex].end = max(merged[lastIndex].end, interval.1)
                if !merged[lastIndex].names.contains(interval.2) { merged[lastIndex].names.append(interval.2) }
            } else {
                merged.append(OccupiedInterval(start: interval.0, end: interval.1, names: [interval.2]))
            }
        }
        return merged
    }

    private static func freeIntervals(start: Int, end: Int,
                                      occupied: [OccupiedInterval]) -> [Range<Int>] {
        var output: [Range<Int>] = []
        var cursor = start
        for interval in occupied {
            if cursor < interval.start { output.append(cursor..<interval.start) }
            cursor = max(cursor, interval.end)
        }
        if cursor < end { output.append(cursor..<end) }
        return output
    }

    // MARK: - 输出辅助

    private static func makeBlock(baseName: String, date: Date, type: String,
                                  start: Int, end: Int, isRest: Bool, reason: String,
                                  usedIDs: inout Set<String>) -> AutoPlanBlock {
        let dateKey = TaskDate.taskKey(for: date)
        let slot = period(for: start).slot
        let normalizedBaseName = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = normalizedBaseName
        var suffix = 2
        while usedIDs.contains("\(dateKey)|\(slot)|\(name)") {
            name = "\(normalizedBaseName) · \(suffix)"
            suffix += 1
        }
        let id = "\(dateKey)|\(slot)|\(name)"
        usedIDs.insert(id)
        return AutoPlanBlock(id: id, name: name, type: type, slot: slot,
                             startMinute: start, endMinute: end, isRest: isRest, reason: reason)
    }

    private static func parseTime(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    static func period(for minute: Int) -> AutoPlanRequest.DayPeriod {
        if minute >= 6 * 60 && minute < 12 * 60 { return .morning }
        if minute >= 12 * 60 && minute < 18 * 60 { return .afternoon }
        return .evening
    }

    nonisolated static func timeText(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    nonisolated static func formatHours(_ hours: Double) -> String {
        hours == hours.rounded() ? String(Int(hours)) : String(format: "%.1f", hours)
    }

    private static func ceilToFiveMinutes(_ minute: Int) -> Int {
        ((minute + 4) / 5) * 5
    }
}

private extension AutoPlanCandidate.Source {
    static var allCases: [Self] { [.plan, .mistake, .dailyThree, .knowledge] }
}
