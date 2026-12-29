import Foundation

struct TopicLabItem: Codable, Identifiable, Hashable, Sendable {
    struct Check: Codable, Hashable, Sendable {
        let prompt: String
        let options: [String]
        let answer: Int
        let explain: String
    }
    let id, subject, title, sprint, principle, why, example, trap, key: String
    let terms, steps: [String]
    let questions: [Check]

    func matches(_ line:String) -> Bool {
        terms.contains { line.localizedCaseInsensitiveContains($0) } || line.contains(title)
    }
}

struct TopicTrace: Hashable, Codable, Sendable {
    let known: Double
    let date: String
    let right: Int
    let rounds: Int
    let incorrect: [Int]
}

struct TopicFocus: Hashable, Identifiable, Sendable {
    let card: TopicLabItem
    let rank: Int
    let reason: String
    let mastery: Double?
    let due: Int
    let cause: String?
    let trace: TopicTrace?
    var id:String { card.id }
    var state:String {
        guard let mastery else { return due > 0 ? "待复练" : "待测" }
        if mastery < 0.42 { return "先补基础" }
        if mastery < 0.78 || due > 0 || (trace?.right ?? 3) < 3 { return "易错" }
        return "较稳"
    }
}

enum TopicDecision {
    static let subjects = ["物理","化学","数学","地理","语文","英语"]
    static func prior(_ value: Int?) -> Double? {
        guard let value, (0...3).contains(value) else { return nil }
        return [0.20,0.36,0.61,0.83][value]
    }

    // The checks have two options. One same-day retry must not turn a guess into mastery.
    static func trace(_ item:TopicLabItem, answers:[Int], day:String, previous:TopicTrace?, base:Double?) -> TopicTrace? {
        guard answers.count == item.questions.count, !answers.isEmpty,
              answers.allSatisfy({ $0 == 0 || $0 == 1 }) else { return nil }
        let failed = answers.indices.filter { answers[$0] != item.questions[$0].answer }
        let initial = previous?.known ?? base ?? 0.42
        var p = initial
        for i in answers.indices {
            let ok = answers[i] == item.questions[i].answer
            let a = p * (ok ? 0.88 : 0.12)
            let b = (1-p) * 0.50
            let observed = a / (a+b)
            p = observed + (1-observed) * 0.07
        }
        let same = previous?.date == day
        let ceiling = (previous == nil || ((previous?.rounds ?? 0) < 2 && same)) ? 0.74 : 0.97
        let estimate = same ? min(initial,p) : min(ceiling,p)
        return TopicTrace(known:min(0.97,max(0.04,estimate)), date:day,
                          right:answers.count-failed.count, rounds:(previous?.rounds ?? 0)+(same ? 0 : 1), incorrect:failed)
    }

    static func rank(_ item:TopicLabItem, trace:TopicTrace?, base:Double?, errors:Int, overdue:Int,
                     cause:String?, gap:Int?, age:Int, phase:Bool) -> TopicFocus {
        let amount = trace?.known ?? base
        let risk = amount.map { Int((1 - $0) * 48) } ?? 14
        let soon = gap.map { (0...14).contains($0) ? 15-$0 : 0 } ?? 0
        let cold = min(12,max(0,age) * 2)
        let total = risk + min(24,errors*8) + min(18,overdue*9) + soon + (phase ? 7 : 0) + cold
        var reasons:[String] = []
        if overdue > 0 { reasons.append("\(overdue) 道到期") }
        if let cause, !cause.isEmpty { reasons.append(cause) }
        else if errors>0 { reasons.append("\(errors) 条错因记录") }
        if let gap, (0...14).contains(gap) { reasons.append(gap==0 ? "今天考试" : "距考试 \(gap) 天") }
        if let trace { reasons.append("上次 \(trace.right)/3") }
        else if let base, base<0.5 { reasons.append("知识网格待巩固") }
        if reasons.isEmpty { reasons.append(phase ? "本周复习重点" : "先用三题定位") }
        return TopicFocus(card:item,rank:total,reason:reasons.prefix(2).joined(separator:" · "),
                          mastery:amount,due:errors,cause:cause,trace:trace)
    }

    static func priority(_ values:[TopicFocus]) -> [TopicFocus] {
        let sorted=values.sorted { $0.rank == $1.rank ? $0.id < $1.id : $0.rank > $1.rank }
        var picked=[TopicFocus]()
        for value in sorted {
            if picked.count == 3 { break }
            if let best = picked.first(where: { $0.card.subject == value.card.subject }),
               best.rank - value.rank < 16, sorted.contains(where: { row in
                   !picked.contains(where:{ $0.card.subject == row.card.subject }) && row.rank >= value.rank - 5
               }) { continue }
            picked.append(value)
        }
        let seen=Set(picked.map(\.id))
        return picked + sorted.filter { !seen.contains($0.id) }
    }
}
