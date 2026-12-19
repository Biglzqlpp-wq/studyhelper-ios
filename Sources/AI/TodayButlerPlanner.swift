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
        var elapsedMs: Int = 0
        var paused = false
        var running = false
        var relevance = 0
        var remaining: Int? {
            guard let estimate, (1...1440).contains(estimate) else { return nil }
            return max(0, estimate * 60_000 - max(0, elapsedMs) + 59_999) / 60_000
        }
        var wholePaper: Bool {
            title.range(of: "整卷|套卷|完整试卷|全真模拟|限时卷|模拟考", options: .regularExpression) != nil
        }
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
        let cap = max(0, min(600, budget))
        let total = candidates.reduce(0) { $0 + ($1.remaining ?? 0) }
        let missing = candidates.filter { $0.remaining == nil }.count
        func overdue(_ t: Candidate) -> Bool { t.scheduledMinute.map { $0 <= nowMinute } ?? false }
        func priority(_ t: Candidate) -> [Int] {
            let fits = t.remaining.map { $0 > 0 && $0 <= cap } ?? false
            let whole = t.wholePaper && !fits && !t.paused
            // 选科由调用方先过滤。不能拆的整卷不挤掉当下能做完的短任务。
            return [t.running ? 0 : 1, t.isLocked ? 0 : 1, whole ? 1 : 0,
                    t.isRequired ? 0 : 1, t.paused ? 0 : 1, overdue(t) ? 0 : 1,
                    preferredSubject == t.subject ? 0 : 1, fits ? 0 : 1, -t.relevance,
                    t.floor == nil ? 1 : 0, t.scheduledMinute ?? 1440, t.remaining ?? Int.max]
        }
        let first = candidates.min {
            let a = priority($0), b = priority($1)
            return a == b ? $0.id < $1.id : a.lexicographicallyPrecedes(b)
        }
        var selected: Recommendation?
        if cap > 0, let first {
            var reasons = [String]()
            if first.running { reasons.append("正在计时") }
            else if first.paused { reasons.append("接着上次做") }
            if first.isLocked { reasons.append("已手动锁定") }
            if first.isRequired { reasons.append("必交或校内任务") }
            if overdue(first), let time = first.scheduledMinute {
                reasons.append(String(format: "原定 %02d:%02d 开始，当前已到该时段", time / 60, time % 60))
            }
            if let left = first.remaining, left > 0, left <= cap {
                reasons.append(first.elapsedMs > 0 ? "扣除已用时间，预计还需 \(left) 分钟" : "预计 \(left) 分钟")
                let round = min(first.wholePaper ? 180 : 45, left)
                if round < left { reasons.append("先做 \(round) 分钟再评估") }
                selected = Recommendation(candidate: first, minutes: round, reasons: reasons, floor: nil)
            } else if first.wholePaper && !first.paused {
                reasons.append(first.remaining == nil ? "先核对整卷限时" : "当前时段放不下整卷")
                selected = Recommendation(candidate: first, minutes: nil, reasons: reasons, floor: nil)
            } else {
                let step = first.floor ?? firstStep(subject: first.subject, overrun: first.remaining == 0)
                reasons.append(first.remaining == nil ? "未填估时，先试一小段" :
                            (first.remaining == 0 ? "已到原预估时长" : "剩余时间只够做一小段"))
                selected = Recommendation(candidate: first, minutes: min(5, cap), reasons: reasons, floor: step)
            }
        }
        return Snapshot(budget: cap, pending: candidates.count, knownMinutes: total, unknownEstimates: missing, recommendation: selected)
    }

    static func firstStep(subject: String, overrun: Bool = false) -> String {
        if overrun { return "标出还差的题号，先收尾一题" }
        switch subject {
        case "数学", "物理": return "圈出已知量，写下第一条关系式"
        case "地理": return "读图名、图例和方向，找两地差异"
        case "化学", "生物": return "列出条件，画一条变化过程"
        case "英语": return "读题干，划出定位词和对应原句"
        case "语文", "历史", "政治": return "圈出设问，用材料写一个得分点"
        default: return "定位到下一页或下一题，先做第一步"
        }
    }

    private static let timePattern = try! NSRegularExpression(pattern: #"(?<![0-9.])(?:(减少|减去|少了?|增加|加上?|多了?)\s*)?(?:(半小时|一刻钟|三刻钟)|([0-9]{1,4}(?:\.[0-9]{1,2})?)\s*(?:个?小时|[hH])\s*(半|[0-9]{1,2}\s*(?:分钟|分|[mM][iI][n]))?|([0-9]{1,4})\s*(?:分钟|[mM][iI][n]|分(?!数|钟|值|析|以上|以下|钱|之)))"#)
    static func budget(_ query: String, base: Int) -> Int {
        let text = query.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? query
        let clean = text.replacingOccurrences(of: "一个半小时", with: "1小时半")
            .replacingOccurrences(of: "两个半小时", with: "2小时半")
            .replacingOccurrences(of: "四十五分钟", with: "45分钟")
            .replacingOccurrences(of: "三十分钟", with: "30分钟")
            .replacingOccurrences(of: "二十五分钟", with: "25分钟")
            .replacingOccurrences(of: "二十分钟", with: "20分钟")
            .replacingOccurrences(of: "十五分钟", with: "15分钟")
            .replacingOccurrences(of: "十分钟", with: "10分钟")
            .replacingOccurrences(of: "五分钟", with: "5分钟")
            .replacingOccurrences(of: "一个小时|一小时", with: "1小时", options: .regularExpression)
            .replacingOccurrences(of: "两个小时|两小时", with: "2小时", options: .regularExpression)
            .replacingOccurrences(of: #"(?:考了?|得了?|成绩|满分|总分|扣了?|拿了?)\s*[0-9]+\s*分(?!钟)"#, with: "", options: .regularExpression)
        guard let match = Self.timePattern.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)) else { return base }
        func part(_ n: Int) -> String {
            guard let range = Range(match.range(at: n), in: clean) else { return "" }
            return String(clean[range])
        }
        let extra = part(4) == "半" ? 30 : (Int(part(4).prefix { $0.isNumber }) ?? Int(part(5)) ?? 0)
        let hours = Int(((Double(part(3)) ?? 0) * 60).rounded())
        let minutes = ["半小时":30, "一刻钟":15, "三刻钟":45][part(2)] ?? (hours + extra)
        let op = part(1)
        if op.isEmpty || clean.contains("多少") { return min(600, minutes) }
        let subtract = op.hasPrefix("少") || op.hasPrefix("减")
        return min(600, max(0, base + (subtract ? -minutes : minutes)))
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
