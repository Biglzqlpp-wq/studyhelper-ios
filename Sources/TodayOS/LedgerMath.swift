import Foundation

struct LedgerSyncRecord: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var kind: String
    var amount: Int
    var platform: String
    var to: String
    var category: String
    var note: String
    var day: String
    var updatedAt: String
    var daily: [String: Int]? = nil
}

struct SavingSource: Codable, Equatable, Sendable {
    var cents: Int
    var daily: [String: Int]
    var updatedAt: String
}

/// 存钱目标（支持“为了什么”心愿寄语 + 将长期目标拆分为多个短阶段里程碑）
struct SavingsGoalItem: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var title: String
    var purpose: String
    var targetCents: Int
    var savedCents: Int
    var stageCount: Int         // 2...6 个短阶段
    var dailyDeposits: [String: Int]? = nil
    var achievedStage: Int
    var updatedAt: String? = nil
    var sources: [String: SavingSource]? = nil

    /// 同一心愿在每台设备上独立累计。同步重复到达不会再加一遍。
    var components: [String: SavingSource] {
        if let sources { return sources }
        guard savedCents > 0 else { return [:] }
        return ["seed": SavingSource(cents: savedCents, daily: dailyDeposits ?? [:], updatedAt: LedgerMath.legacy)]
    }

    mutating func apply(_ cents: Int, from key: String, day: String, at timestamp: String) {
        var parts = components
        var part = parts[key] ?? SavingSource(cents: 0, daily: [:], updatedAt: timestamp)
        // 两端离线取回同一笔预留时，下次存入从零起算。
        let adjustment = max(0, -parts.values.reduce(0) { $0 + $1.cents })
        part.cents += cents + adjustment
        part.daily[day, default: 0] += cents
        part.updatedAt = timestamp
        if part.daily.count > 90 {
            for old in part.daily.keys.sorted().dropLast(90) { part.daily.removeValue(forKey: old) }
        }
        parts[key] = part
        setSources(parts)
    }

    mutating func setSources(_ parts: [String: SavingSource]) {
        sources = parts
        var history = [String: Int]()
        savedCents = max(0, parts.values.reduce(0) { $0 + $1.cents })
        for part in parts.values {
            for (day, value) in part.daily { history[day, default: 0] += value }
        }
        dailyDeposits = history
        achievedStage = currentStageReached
    }

    var progress: Double {
        guard targetCents > 0 else { return 0 }
        return min(1.0, Double(savedCents) / Double(targetCents))
    }

    var currentStageReached: Int {
        guard targetCents > 0, stageCount > 0 else { return 0 }
        return min(savedCents, targetCents) * stageCount / targetCents
    }

    var nextStageTargetCents: Int {
        let nextStage = min(stageCount, currentStageReached + 1)
        return (targetCents * nextStage + stageCount - 1) / max(1, stageCount)
    }

    var remainToNextStageCents: Int {
        max(0, nextStageTargetCents - savedCents)
    }
}

enum LedgerMath {
    static let legacy = "2000-01-01T00:00:00.000Z"
    static let maxCents = 99_999_999_999

    static func parse(_ text: String, signed: Bool = false) -> Int? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard value.range(of: #"^-?[0-9]{1,9}(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        let negative = value.hasPrefix("-")
        if negative && !signed { return nil }
        let pieces = value.dropFirst(negative ? 1 : 0).split(separator: ".")
        guard let first = pieces.first, let yuan = Int(first) else { return nil }
        let fen = pieces.count == 2 ? Int((String(pieces[1]) + "0").prefix(2)) ?? 0 : 0
        return (negative ? -1 : 1) * (yuan * 100 + fen)
    }

    /// 预算已经扣过本月消费，账户余额也包含全部流水，取两者中较小的可支配额。
    static func allowance(budget: Int, spent: Int, free: Int, days: Int) -> Int? {
        guard budget > 0 else { return nil }
        return max(0, min(free, budget - spent)) / max(1, days)
    }

    static func recentRate(_ history: [String: Int], through now: Date, calendar: Calendar = .current) -> Int? {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.timeZone = calendar.timeZone
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        var offsets: [Int] = []
        var net = 0
        for n in 0..<30 {
            guard let date = calendar.date(byAdding: .day, value: -n, to: now),
                  let value = history[fmt.string(from: date)] else { continue }
            net += value
            if value > 0 { offsets.append(n) }
        }
        guard net > 0, let first = offsets.first, let last = offsets.last, last - first >= 7 else { return nil }
        return net
    }

    static func validDay(_ value: String) -> Bool {
        guard value.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else { return false }
        let numbers = value.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return false }
        let date = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2])
        return date.isValidDate(in: Calendar(identifier: .gregorian))
    }

    static func validID(_ id: String, maxLength: Int = 80) -> Bool {
        !id.isEmpty && id.utf8.count <= maxLength &&
        id.range(of: #"^[a-zA-Z0-9_.-]+$"#, options: .regularExpression) != nil
    }

    struct Reserve {
        let protectedCents: Int
        let excess: Int?
        let modeled: Bool
        let days: Int
    }

    /// 只以实际有支出的日子估计生活费，周末样本不足时回退到全周的稳健分位数。
    static func reserve(_ daily: [String: Int], free: Int, budget: Int, spent: Int,
                        now: Date = Date(), calendar: Calendar = .current) -> Reserve {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        func group(_ d: Date) -> Int {
            let weekday = calendar.component(.weekday, from: d)
            return weekday == 1 || weekday == 7 ? 1 : 0
        }
        var samples = [[Int](), [Int]()], all = [Int](), offsets = [Int]()
        for n in 1...28 {
            guard let d = calendar.date(byAdding: .day, value: -n, to: now),
                  let amount = daily[formatter.string(from: d)], amount > 0 else { continue }
            samples[group(d)].append(amount)
            all.append(amount)
            offsets.append(n)
        }
        let modeled = all.count >= 6 && (offsets.last ?? 0) - (offsets.first ?? 0) >= 7
        func quantile(_ a: [Int]) -> Int { a.isEmpty ? 0 : a.sorted()[(3 * a.count - 1) / 5] }
        let prior = quantile(all)
        let typical: [Int] = samples.map { a in
            let weighted = quantile(a) * a.count + 4 * prior
            return weighted / (a.count + 4)
        }
        var forecast = 0
        if modeled {
            forecast = max(0, typical[group(now)] - (daily[formatter.string(from: now)] ?? 0)) + prior
            for n in 1...31 {
                guard let date = calendar.date(byAdding: .day, value: n, to: now),
                      calendar.isDate(date, equalTo: now, toGranularity: .month) else { break }
                forecast += typical[group(date)]
            }
        }
        let keep = max(0, budget - spent, forecast)
        return Reserve(protectedCents: keep, excess: modeled || budget > 0 ? max(0, free - keep) : nil,
                       modeled: modeled, days: all.count)
    }

    struct Savings: Equatable, Codable {
        var goals: [SavingsGoalItem]
        var budget: Int
        var budgetAt: String?

        func records() -> [LedgerSyncRecord] {
            var rows = [LedgerSyncRecord]()
            if budget > 0 || budgetAt != nil {
                rows.append(LedgerSyncRecord(id: "budget.monthly", kind: "budget", amount: budget, platform: "", to: "", category: "", note: "", day: "", updatedAt: budgetAt ?? LedgerMath.legacy))
            }
            for g in goals {
                rows.append(LedgerSyncRecord(id: "goal." + g.id, kind: "goal", amount: g.targetCents, platform: g.id, to: String(g.stageCount), category: g.purpose, note: g.title, day: "", updatedAt: g.updatedAt ?? LedgerMath.legacy))
                for (key, part) in g.components {
                    rows.append(LedgerSyncRecord(id: "part.\(g.id).\(key)", kind: "saving", amount: part.cents, platform: g.id, to: "", category: key, note: "", day: "", updatedAt: part.updatedAt, daily: part.daily))
                }
            }
            return rows
        }
    }

    static func savings(from records: [LedgerSyncRecord]) -> Savings? {
        var goals = [String: SavingsGoalItem]()
        var parts = [String: [String: SavingSource]]()
        var result = Savings(goals: [], budget: 0, budgetAt: nil)
        let deleted = Set(records.filter { $0.kind == "removed" }.map { $0.id })
        for row in records {
            guard validID(row.id), !row.updatedAt.isEmpty, (-maxCents...maxCents).contains(row.amount) else { return nil }
            switch row.kind {
            case "budget":
                guard row.id == "budget.monthly", row.amount >= 0 else { return nil }
                result.budget = row.amount
                result.budgetAt = row.updatedAt
            case "goal":
                guard row.id == "goal." + row.platform, validID(row.platform, maxLength: 50), row.amount > 0,
                      !row.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, row.note.utf16.count <= 120,
                      row.category.utf16.count <= 500, let count = Int(row.to), (2...6).contains(count) else { return nil }
                goals[row.platform] = SavingsGoalItem(id: row.platform, title: row.note, purpose: row.category, targetCents: row.amount,
                                                       savedCents: 0, stageCount: count, achievedStage: 0, updatedAt: row.updatedAt)
            case "saving":
                guard row.id == "part.\(row.platform).\(row.category)", validID(row.platform, maxLength: 50),
                      validID(row.category, maxLength: 20), let daily = row.daily, daily.count <= 3660,
                      daily.allSatisfy({ validDay($0.key) && (-maxCents...maxCents).contains($0.value) }) else { return nil }
                parts[row.platform, default: [:]][row.category] = SavingSource(cents: row.amount, daily: daily, updatedAt: row.updatedAt)
            case "in", "out", "move", "account", "removed": break
            default: return nil
            }
        }
        for id in parts.keys where goals[id] == nil && !deleted.contains("goal." + id) { return nil }
        for var goal in goals.values where !deleted.contains("goal." + goal.id) {
            goal.setSources(parts[goal.id] ?? [:])
            result.goals.append(goal)
        }
        result.goals.sort { ($0.updatedAt ?? "", $0.id) > ($1.updatedAt ?? "", $1.id) }
        return result
    }
}
