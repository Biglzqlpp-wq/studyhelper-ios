import Foundation

/// Deterministic Tonight recommendation. Uses only confirmed local plan fields.
enum TodayButlerPlanner {
    struct Candidate {
        let id: String
        let title: String
        let subject: String
        let isLocked: Bool
        let isRequired: Bool
        let scheduledMinute: Int?
        let estimate: Int?
        let floor: String?
    }

    struct Recommendation {
        let candidate: Candidate
        let minutes: Int?
        let reasons: [String]
        let floor: String?
    }

    struct Snapshot {
        let budget: Int
        let pending: Int
        let knownMinutes: Int
        let unknownEstimates: Int
        let recommendation: Recommendation?
    }

    static func recommend(_ candidates: [Candidate], budget: Int, nowMinute: Int, preferredSubject: String?) -> Snapshot {
        let cap = max(0, budget)
        let total = candidates.reduce(0) { $0 + ($1.estimate ?? 0) }
        let missing = candidates.filter { $0.estimate == nil }.count
        func overdue(_ candidate: Candidate) -> Bool {
            candidate.scheduledMinute.map { $0 <= nowMinute } ?? false
        }
        func priority(_ candidate: Candidate) -> [Int] {
            let matches = preferredSubject == candidate.subject
            let fits = candidate.estimate.map { $0 <= cap } ?? false
            return [candidate.isLocked ? 0 : 1, candidate.isRequired ? 0 : 1, overdue(candidate) ? 0 : 1,
                    matches ? 0 : 1, fits ? 0 : 1, candidate.floor == nil ? 1 : 0,
                    candidate.scheduledMinute ?? 1440, candidate.estimate ?? Int.max]
        }
        let sorted = candidates.sorted {
            let a = priority($0), b = priority($1)
            if a == b { return $0.id < $1.id }
            return a.lexicographicallyPrecedes(b)
        }
        var selected: Recommendation?
        if cap > 0, let first = sorted.first {
            var reasons = [String]()
            if first.isLocked { reasons.append("已手动锁定") }
            if first.isRequired { reasons.append("计划类型为学校任务") }
            if overdue(first), let time = first.scheduledMinute {
                reasons.append(String(format: "原定 %02d:%02d 开始，当前已到该时段", time / 60, time % 60))
            }
            if preferredSubject == first.subject { reasons.append("符合你刚选的科目") }
            if let estimate = first.estimate, estimate <= cap { reasons.append("整项可放进当前预算") }
            if reasons.isEmpty { reasons.append("在今日未完成任务中排最前") }

            if let estimate = first.estimate, estimate <= cap {
                selected = Recommendation(candidate: first, minutes: estimate, reasons: reasons, floor: nil)
            } else {
                let floor = first.floor
                reasons.append(first.estimate == nil ? "原任务未填写预计时长" : "整项超出当前预算")
                if floor != nil { reasons.append("只建议启动保底，不算完成整项") }
                selected = Recommendation(candidate: first, minutes: floor.map { _ in min(5, cap) }, reasons: reasons, floor: floor)
            }
        }
        return Snapshot(budget: cap, pending: candidates.count, knownMinutes: total, unknownEstimates: missing, recommendation: selected)
    }

    static func scheduledMinute(_ value: String?) -> Int? {
        guard let value else { return nil }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }

    /// The only user-derived input to the explicit cloud preview is this visible field.
    static func questionOnly(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
    }
}
