import Foundation

// MARK: - SM-2 变体 + 保持率曲线
//
// 三档自测（again / hard / good）更新 EF、间隔、强度与下次复习日。
// 所有参数来自 `ReviewAlgorithm`，可在设置里调整。

struct ReviewSubjectStat: Identifiable, Equatable {
    var subject: String
    var total: Int
    var due: Int
    var averageStrength: Int
    var retention: Double

    var id: String { subject }
}

struct ReviewScheduleDay: Identifiable, Equatable {
    var date: String
    var count: Int
    var minutes: Int

    var id: String { date }
}

enum ReviewEngine {
    static let ln09: Double = 0.10536051565782628   // -ln(0.9)

    // MARK: 评分

    static func grade(accuracy: Double, algorithm: ReviewAlgorithm) -> ReviewGrade {
        if accuracy >= algorithm.goodThreshold { return .good }
        if accuracy >= algorithm.hardThreshold { return .hard }
        return .again
    }

    static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(high, max(low, value))
    }

    static func strength(intervalDays: Int, algorithm: ReviewAlgorithm) -> Int {
        let interval = max(0, intervalDays)
        let maxDays = max(1, algorithm.maxIntervalDays)
        let raw = 100 * log(1 + Double(interval)) / log(1 + Double(maxDays))
        return min(100, max(algorithm.strengthFloor, Int(raw.rounded())))
    }

    // MARK: 更新

    static func apply(_ grade: ReviewGrade,
                      to target: ReviewTarget,
                      algorithm: ReviewAlgorithm,
                      today: String) -> ReviewTarget {
        var t = target
        let beforeInterval = t.intervalDays

        switch grade {
        case .good:
            t.reps += 1
            if t.reps == 1 {
                t.intervalDays = 1
            } else if t.reps == 2 {
                t.intervalDays = 3
            } else {
                let grown = Int((Double(beforeInterval) * t.ef).rounded())
                t.intervalDays = min(algorithm.maxIntervalDays,
                                     max(beforeInterval + 1, grown))
            }
            t.ef = clamp(t.ef + algorithm.efGood, algorithm.efMin, algorithm.efMax)

        case .hard:
            t.reps = max(1, t.reps)
            let base = max(1, beforeInterval)
            let shrunk = Int((Double(base) * 0.6).rounded())
            t.intervalDays = max(1, min(base, shrunk))
            t.ef = clamp(t.ef + algorithm.efHard, algorithm.efMin, algorithm.efMax)

        case .again:
            t.reps = 0
            t.lapses += 1
            t.intervalDays = 1
            t.ef = clamp(t.ef + algorithm.efAgain, algorithm.efMin, algorithm.efMax)
        }

        t.intervalDays = min(algorithm.maxIntervalDays, max(1, t.intervalDays))
        t.strength = strength(intervalDays: t.intervalDays, algorithm: algorithm)
        t.lastGrade = grade.rawValue
        t.lastReviewedAt = today
        t.nextDue = ReviewDate.add(today, days: t.intervalDays)
        t.reviewCount += 1
        if grade == .again { t.againCount += 1 }
        return t
    }

    // MARK: 到期

    static func isDue(_ target: ReviewTarget, today: String) -> Bool {
        guard target.active else { return false }
        guard !target.nextDue.isEmpty else { return true }
        if target.lastReviewedAt == today { return false }
        return target.nextDue <= today
    }

    static func dueTargets(_ doc: ReviewDocument, today: String) -> [ReviewTarget] {
        doc.targets.values
            .filter { isDue($0, today: today) }
            .sorted { lhs, rhs in
                let lo = ReviewDate.gap(from: lhs.nextDue, to: today)
                let ro = ReviewDate.gap(from: rhs.nextDue, to: today)
                if lo != ro { return lo > ro }
                if lhs.strength != rhs.strength { return lhs.strength < rhs.strength }
                let ls = ReviewSubject.order(lhs.subject)
                let rs = ReviewSubject.order(rhs.subject)
                if ls != rs { return ls < rs }
                return lhs.name < rhs.name
            }
    }

    static func activeTargets(_ doc: ReviewDocument) -> [ReviewTarget] {
        doc.targets.values.filter(\.active)
    }

    // MARK: 保持率

    static func retention(_ target: ReviewTarget,
                          on date: String,
                          today: String,
                          algorithm: ReviewAlgorithm) -> Double {
        let base = target.lastReviewedAt.isEmpty ? today : target.lastReviewedAt
        let interval = max(1, target.intervalDays)
        let tau = Double(interval) / ln09
        let elapsed = max(0, ReviewDate.gap(from: base, to: date))
        return exp(-Double(elapsed) / max(1, tau))
    }

    /// 未来 N 天的聚合保持率（0…1）。
    static func aggregateRetention(_ doc: ReviewDocument,
                                   today: String,
                                   days: Int,
                                   algorithm: ReviewAlgorithm) -> [Double] {
        let targets = activeTargets(doc)
        guard !targets.isEmpty, days > 0 else { return [] }
        return (0..<days).map { offset in
            let date = ReviewDate.add(today, days: offset)
            let sum = targets.reduce(0.0) { partial, target in
                partial + retention(target, on: date, today: today, algorithm: algorithm)
            }
            return sum / Double(targets.count)
        }
    }

    static func subjectStats(_ doc: ReviewDocument, today: String) -> [ReviewSubjectStat] {
        let grouped = Dictionary(grouping: activeTargets(doc), by: \.subject)
        var stats: [ReviewSubjectStat] = []
        for (subject, list) in grouped {
            let avg = list.isEmpty ? 0 : Int((Double(list.reduce(0) { $0 + $1.strength }) / Double(list.count)).rounded())
            let due = list.filter { isDue($0, today: today) }.count
            let retentionRate = list.isEmpty ? 0 : list.reduce(0.0) { partial, target in
                partial + Self.retention(target, on: today, today: today, algorithm: doc.settings.algorithm)
            } / Double(list.count)
            stats.append(ReviewSubjectStat(subject: subject, total: list.count,
                                           due: due, averageStrength: avg,
                                           retention: retentionRate))
        }
        return stats.sorted { ReviewSubject.order($0.subject) < ReviewSubject.order($1.subject) }
    }

    /// 未来 N 天的复习负荷；逾期的都算在第 0 天。
    static func schedule(_ doc: ReviewDocument,
                         today: String,
                         days: Int,
                         algorithm: ReviewAlgorithm) -> [ReviewScheduleDay] {
        let active = activeTargets(doc)
        return (0..<max(0, days)).map { offset in
            let date = ReviewDate.add(today, days: offset)
            var count = active.filter { target in
                if offset == 0 { return target.nextDue <= date }
                return target.nextDue == date
            }.count
            count = min(count, doc.settings.dailyLimit)
            return ReviewScheduleDay(date: date, count: count,
                                     minutes: min(120, count * doc.settings.minutesPerItem))
        }
    }

    static func overdueCount(_ doc: ReviewDocument, today: String) -> Int {
        activeTargets(doc).filter { !$0.nextDue.isEmpty && $0.nextDue < today }.count
    }

    /// 今天还剩多少到期项（不受每日上限影响，用于进度显示）。
    static func todayDueCount(_ doc: ReviewDocument, today: String) -> Int {
        dueTargets(doc, today: today).count
    }
}
