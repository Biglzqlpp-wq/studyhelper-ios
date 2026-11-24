import Foundation

// MARK: - 学习攻略建议引擎
//
// 复习页、成绩档案、主页攻略卡、数据页共用这一套规则。
// 综合排序权重：成绩 45% · 错题 25% · 记忆强度 20% · 停学天数 10%。

struct StudyAdviceSubject: Identifiable, Equatable {
    var subject: String
    var hasScore: Bool
    var score: Double
    var fullScore: Double
    var ratio: Double
    var wrong7: Int
    var repeatWrong: Int
    var strength: Int
    var due: Int
    var minutes7: Int
    var idleDays: Int
    var risk: Double
    var staleDays: Int

    var id: String { subject }

    var scoreText: String {
        guard hasScore else { return "未填成绩" }
        return "\(StudyAdviceEngine.number(score))/\(StudyAdviceEngine.number(fullScore))"
    }
}

struct StudyAdviceStage: Identifiable, Equatable {
    var id: String { title }
    var title: String
    var window: String
    var focus: String
    var items: [String]
}

struct StudyAdviceReport: Equatable {
    var generatedAt: String
    var confidence: String            // 高 / 中 / 低
    var conclusion: String
    var dailyMinutes: Int
    var prioritySubjects: [String]
    var stages: [StudyAdviceStage]
    var actions: [String]
    var subjects: [StudyAdviceSubject]
    var formula: String
    var daysToExam: Int
    var examLabel: String

    var hasData: Bool { !subjects.isEmpty }
}

@MainActor
enum StudyAdviceEngine {
    static let weights = "成绩 45% · 错题 25% · 记忆强度 20% · 停学天数 10%"

    static func build(store: LocalStore,
                      placement: PlacementDocument,
                      review: ReviewDocument,
                      today: String = ReviewDate.key()) -> StudyAdviceReport {
        let mistakes = ExamMistakeStore.records(from: store)
        let cutoff7 = ReviewDate.add(today, days: -6)
        let cutoff30 = ReviewDate.add(today, days: -29)
        let entries = SubjectTimeData.load(store)

        var list: [StudyAdviceSubject] = []
        for subject in KnowledgeSubject.allCases.map(\.rawValue) {
            let latest = placement.records
                .filter { $0.subject == subject && $0.syncState != "deleted" }
                .sorted { $0.sortKey > $1.sortKey }
                .first
            let hasScore = latest != nil
            let ratio = latest?.ratio ?? 0

            let subjectMistakes = mistakes.filter { $0.subject == subject && !$0.mastered }
            let recent = subjectMistakes.filter { normalize($0.lastWrongAt) >= cutoff7 }
            let repeatWrong = recent.reduce(0) { $0 + max(0, $1.repeatCount - 1) }

            let targets = review.targets.values.filter { $0.subject == subject && $0.active }
            let strength = targets.isEmpty
                ? 0
                : Int((Double(targets.reduce(0) { $0 + $1.strength }) / Double(targets.count)).rounded())
            let due = targets.filter { ReviewEngine.isDue($0, today: today) }.count

            let minutes7 = entries
                .filter { $0.subject == subject && $0.date >= cutoff7 }
                .reduce(0) { $0 + $1.minutes }

            let lastDay = entries.filter { $0.subject == subject }.map(\.date).max()
            let idleDays = lastDay.map { max(0, ReviewDate.gap(from: $0, to: today)) } ?? 30

            let staleDays: Int = {
                guard let latest else { return 999 }
                let base = latest.examDate.isEmpty ? String(latest.createdAt.prefix(10)) : latest.examDate
                return max(0, ReviewDate.gap(from: base, to: today))
            }()

            let scoreFactor = hasScore ? (1 - ratio) : 0.35
            let wrongFactor = min(1, Double(recent.count) / 8.0)
            let strengthFactor = targets.isEmpty ? 0.7 : (1 - Double(strength) / 100.0)
            let idleFactor = min(1, Double(idleDays) / 21.0)
            let risk = 0.45 * scoreFactor + 0.25 * wrongFactor
                + 0.20 * strengthFactor + 0.10 * idleFactor

            list.append(StudyAdviceSubject(subject: subject,
                                           hasScore: hasScore,
                                           score: latest?.score ?? 0,
                                           fullScore: latest?.fullScore ?? 0,
                                           ratio: ratio,
                                           wrong7: recent.count,
                                           repeatWrong: repeatWrong,
                                           strength: strength,
                                           due: due,
                                           minutes7: minutes7,
                                           idleDays: idleDays,
                                           risk: risk,
                                           staleDays: staleDays))
        }

        let scored = list.filter(\.hasScore)
        // 未满足条件时仍返回结构，页面负责显示“待补录”。
        guard scored.count >= 3,
              scored.contains(where: { ["语文", "数学", "英语"].contains($0.subject) }) else {
            return StudyAdviceReport(generatedAt: ReviewDate.now(),
                                     confidence: "低",
                                     conclusion: "先补录至少 3 科成绩（含语文/数学/英语之一），才能按数据给结论。",
                                     dailyMinutes: 45,
                                     prioritySubjects: [],
                                     stages: [],
                                     actions: [],
                                     subjects: list,
                                     formula: weights,
                                     daysToExam: 28,
                                     examLabel: "暂无考试")
        }

        let ranked = list.sorted { $0.risk > $1.risk }
        let priorities = ranked.prefix(3).map(\.subject)

        let totalDue = list.reduce(0) { $0 + $1.due }
        let totalWrong7 = scored.reduce(0) { $0 + $1.wrong7 }

        let confidence: String = {
            let fresh = scored.contains { $0.staleDays <= 60 }
            if scored.count >= 4 && fresh && mistakes.contains(where: { !$0.mastered }) { return "高" }
            if scored.count >= 3 { return "中" }
            return "低"
        }()

        let (examDays, examLabel) = daysToExam(store: store, today: today)
        let baseMinutes = 45
            + totalDue * 2
            + priorities.count * 15
            + min(30, totalWrong7 * 2)
        let dailyMinutes = max(45, min(180, Int((Double(baseMinutes) / 5).rounded()) * 5))

        let conclusion = makeConclusion(priorities: priorities, list: list,
                                        totalDue: totalDue, totalWrong7: totalWrong7)

        let stages = makeStages(priorities: priorities, list: list,
                                days: examDays, dailyMinutes: dailyMinutes)

        let actions = makeActions(priorities: priorities, list: list,
                                  totalDue: totalDue, totalWrong7: totalWrong7,
                                  dailyMinutes: dailyMinutes)

        return StudyAdviceReport(generatedAt: ReviewDate.now(),
                                 confidence: confidence,
                                 conclusion: conclusion,
                                 dailyMinutes: dailyMinutes,
                                 prioritySubjects: priorities,
                                 stages: stages,
                                 actions: actions,
                                 subjects: list,
                                 formula: weights,
                                 daysToExam: examDays,
                                 examLabel: examLabel)
    }

    // MARK: 结论

    private static func makeConclusion(priorities: [String],
                                       list: [StudyAdviceSubject],
                                       totalDue: Int,
                                       totalWrong7: Int) -> String {
        var parts: [String] = []
        for subject in priorities.prefix(2) {
            guard let item = list.first(where: { $0.subject == subject }) else { continue }
            var piece = "\(subject)得分率 \(Int((item.ratio * 100).rounded()))%"
            if item.wrong7 > 0 {
                piece += "、近 7 天错题 \(item.wrong7) 道"
                if item.repeatWrong > 0 { piece += "（重复 \(item.repeatWrong) 道）" }
            }
            if item.strength > 0 {
                piece += "、记忆强度 \(item.strength)"
            }
            if item.due > 0 {
                piece += "、\(item.due) 项到期"
            }
            parts.append(piece)
        }
        let tail: String
        if totalDue > 0 {
            tail = "今天先把到期的 \(totalDue) 个考点过一遍，再补最弱的两科。"
        } else if totalWrong7 > 0 {
            tail = "今天没有到期考点，先把近 7 天 \(totalWrong7) 道错题重做一遍。"
        } else {
            tail = "数据平稳，按计划推进，不要一次加太多新考点。"
        }
        let head = parts.isEmpty ? "当前没有明显短板" : "优先补 \(priorities.prefix(2).joined(separator: "、"))"
        return head + "：" + parts.joined(separator: "；") + "。" + tail
    }

    // MARK: 阶段

    private static func makeStages(priorities: [String],
                                   list: [StudyAdviceSubject],
                                   days: Int,
                                   dailyMinutes: Int) -> [StudyAdviceStage] {
        let first = priorities.first ?? "数学"
        let second = priorities.dropFirst().first ?? "物理"
        let firstItem = list.first { $0.subject == first }
        let secondItem = list.first { $0.subject == second }

        if days <= 14 {
            return [
                StudyAdviceStage(title: "第一阶段 · 先补洞",
                                 window: "第 1–7 天",
                                 focus: "只补 \(first) 和 \(second) 的高频失分点",
                                 items: [
                                    "每天 \(dailyMinutes) 分钟：\(Int(Double(dailyMinutes) * 0.6)) 分钟给 \(first)，其余给 \(second)。",
                                    "先做 \(firstItem?.wrong7 ?? 0) 道近期错题的重做，再做新题。",
                                    "复习到期考点 \(firstItem?.due ?? 0) + \(secondItem?.due ?? 0) 项，忘了的当天再记一遍。"
                                 ]),
                StudyAdviceStage(title: "第二阶段 · 限时与复盘",
                                 window: "第 8–\(max(8, days)) 天",
                                 focus: "用整卷节奏检验补洞效果",
                                 items: [
                                    "隔天一套限时训练，只统计 \(first)、\(second) 的失分。",
                                    "错题当天归类到考点，第二天先重做再刷新题。",
                                    "考前 2 天不再加新考点，只看到期与错题。"
                                 ])
            ]
        }

        let p1 = max(7, Int(Double(days) * 0.4))
        let p2 = max(p1 + 7, Int(Double(days) * 0.8))
        return [
            StudyAdviceStage(title: "第一阶段 · 补基础",
                             window: "第 1–\(p1) 天",
                             focus: "\(first)、\(second) 的失分点逐个过",
                             items: [
                                "每天 \(dailyMinutes) 分钟，\(Int(Double(dailyMinutes) * 0.5)) 分钟给 \(first)。",
                                "每个考点先自测三档，忘了的当天重学，不堆积。",
                                "错题只做近 7 天的，先解决重复错 \(firstItem?.repeatWrong ?? 0) 道。"
                             ]),
            StudyAdviceStage(title: "第二阶段 · 提强度",
                             window: "第 \(p1 + 1)–\(p2) 天",
                             focus: "把记忆强度从低位拉到 45 以上",
                             items: [
                                "每天复习到期项，优先强度低于 40 的考点。",
                                "\(second) 每周至少 2 次限时训练，错题当天归因。",
                                "保持每天 \(dailyMinutes) 分钟，不再盲目加新考点。"
                             ]),
            StudyAdviceStage(title: "第三阶段 · 冲刺与保持",
                             window: "第 \(p2 + 1)–\(days) 天",
                             focus: "稳住已有强度，减少遗忘",
                             items: [
                                "只看到期项和错题，不再开新章节。",
                                "每两天一次整卷或半卷，按 \(first)、\(second) 统计失分率。",
                                "考前 2 天把每日投入降到 \(max(30, dailyMinutes - 30)) 分钟，保证睡眠。"
                             ])
        ]
    }

    // MARK: 今日动作

    private static func makeActions(priorities: [String],
                                    list: [StudyAdviceSubject],
                                    totalDue: Int,
                                    totalWrong7: Int,
                                    dailyMinutes: Int) -> [String] {
        var actions: [String] = []
        if totalDue > 0 {
            actions.append("先复习今天到期的 \(totalDue) 个考点，按强度从低到高。")
        } else {
            actions.append("今天没有到期考点，用 10 分钟自测 \(priorities.first ?? "数学") 的 3 个考点。")
        }
        if totalWrong7 > 0 {
            actions.append("重做近 7 天错题 \(totalWrong7) 道，先挑重复错的。")
        }
        actions.append("今日总投入控制在 \(dailyMinutes) 分钟，分 2–3 段完成。")
        if let weakest = list.filter(\.hasScore).min(by: { $0.ratio < $1.ratio }) {
            actions.append("\(weakest.subject) 得分率最低（\(Int((weakest.ratio * 100).rounded()))%），排在今天第一段。")
        }
        return actions
    }

    // MARK: 考试倒计时

    private static func daysToExam(store: LocalStore, today: String) -> (Int, String) {
        let events = CalendarData.load(store).filter { $0.kind == CalendarKind.exam.rawValue }
        let upcoming = events
            .filter { EventDate.dayKey($0.start) >= today }
            .sorted { $0.start < $1.start }
        guard let next = upcoming.first else { return (28, "暂无考试") }
        let days = max(1, ReviewDate.gap(from: today, to: EventDate.dayKey(next.start)))
        return (min(60, days), "最近考试 \(EventDate.dayKey(next.start))")
    }

    private static func normalize(_ stamp: String) -> String {
        String(stamp.prefix(10)).replacingOccurrences(of: "/", with: "-")
    }

    nonisolated static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}
