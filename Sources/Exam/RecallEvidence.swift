import Foundation

struct RecallEvidence {
    enum Kind: String { case original, variant, delayed }
    enum Result: String { case correct, wrong, assisted }
    static let storeKey = "study.review.v1"
    let stage: Int
    let readyAt: Int
    let count: Int
    let due: String
    let cause: String
    var verified: Bool { stage == 3 }
    var ready: Bool { readyAt > 0 && stage >= 2 && Int(Date().timeIntervalSince1970 * 1000) >= readyAt }
    var summary: String {
        let state = ["待独立作答","原题已通过，练一道变式","变式已通过，等待复测","已通过延迟复测"][max(0,min(3,stage))]
        return state + (ready ? " · 现在可复测" : due.isEmpty ? "" : " · 下次 " + due)
    }
    init(_ value: [String: Any]) {
        stage = value["stage"] as? Int ?? 0
        readyAt = value["readyAt"] as? Int ?? 0
        count = value["count"] as? Int ?? 0
        due = value["due"] as? String ?? ""
        cause = value["cause"] as? String ?? ""
    }

    static func next(_ old: [String: Any], kind: Kind, result: Result, cause: String, now: Date, id: String) throws -> [String: Any] {
        let p = RecallEvidence(old)
        let at = Int(now.timeIntervalSince1970 * 1000)
        let day = 86_400_000
        guard (0...3).contains(p.stage), (0...10_000_000).contains(p.count),
              kind != .variant || p.stage >= 1,
              kind != .delayed || (p.stage >= 2 && p.readyAt > 0 && at >= p.readyAt),
              result != .wrong || !cause.isEmpty else { throw LocalStore.StudyChangeError.invalid }
        var stage = p.stage, ready = p.readyAt
        var next = old
        if result == .wrong {
            stage = kind == .variant && p.stage >= 1 ? 1 : 0
            next.removeValue(forKey: "verifiedAt")
            next.removeValue(forKey: "variantAt")
            if stage == 0 { next.removeValue(forKey: "firstAt") }
        } else if result == .correct {
            switch kind {
            case .original:
                if stage == 0 { stage = 1 }
                if stage == 1 { next["firstAt"] = at }
            case .variant:
                stage = max(2,stage)
                if stage == 2 { next["variantAt"] = at }
            case .delayed:
                stage = 3; next["verifiedAt"] = at
            }
        }
        if stage < 2 { ready = 0 }
        else if stage == 3 && kind == .delayed && result == .correct { ready = at + 7 * day }
        else { ready = max(ready,at + day) }
        let nextDate = Date(timeIntervalSince1970: Double(stage >= 2 ? ready : at + day) / 1000)
        next["version"] = 1
        next["stage"] = stage
        next["count"] = min(10_000_000,p.count + 1)
        next["lastAt"] = at
        next["readyAt"] = ready
        next["eventId"] = id
        next["lastKind"] = kind.rawValue
        next["last"] = result.rawValue
        next["due"] = TaskDate.dayKey(for: nextDate)
        if !cause.isEmpty { next["cause"] = String(cause.prefix(100)) }
        return next
    }
}

extension LocalStore {
    func recall(_ key: String) -> RecallEvidence {
        let map = rawValue(forKey: RecallEvidence.storeKey) as? [String: Any]
        return RecallEvidence(map?[key] as? [String: Any] ?? [:])
    }

    func desktopRecallItems() -> [ExamMistakeRecord] {
        let records = rawValue(forKey: "错题本") as? [[String: Any]] ?? []
        return records.reversed().compactMap { item in
            guard let id = item["id"] as? String, !id.isEmpty else { return nil }
            var entry = ExamMistakeRecord(id: id, subject: item["subject"] as? String ?? "综合",
                                          point: item["point"] as? String ?? "", source: "windows",
                                          reason: item["reason"] as? String ?? "",
                                          stem: item["stem"] as? String ?? item["question"] as? String ?? "",
                                          answer: item["answer"] as? String ?? "", analysis: item["analysis"] as? String ?? "")
            entry.nextReview = item["nextReview"] as? String ?? ""
            entry.mastered = item["status"] as? String == "已解决"
            return entry
        }
    }

    @discardableResult
    func saveRecall(_ key: String, kind: RecallEvidence.Kind, result: RecallEvidence.Result,
                    cause: String, owner: String, version: Int, id: String) throws -> RecallEvidence {
        typealias Row = [String: Any]
        let desktop = key.hasPrefix("win:")
        guard desktop || key.hasPrefix("ios:"), !id.isEmpty else { throw StudyChangeError.invalid }
        let recordKey = desktop ? "错题本" : ExamMistakeStore.key
        let sourceID = String(key.dropFirst(4))
        let now = Date()
        try commitStudyEdit(owner: owner, version: version, keys: [recordKey,RecallEvidence.storeKey]) { data in
            guard var rows = data[recordKey] as? [Row],
                  data[RecallEvidence.storeKey] == nil || data[RecallEvidence.storeKey] is Row else { throw StudyChangeError.invalid }
            let hits = rows.indices.filter { (rows[$0]["id"] as? String) == sourceID }
            guard hits.count == 1, let i = hits.first else { throw StudyChangeError.invalid }
            var map = data[RecallEvidence.storeKey] as? Row ?? [:]
            guard map[key] == nil || map[key] is Row else { throw StudyChangeError.invalid }
            let before = map[key] as? Row ?? [:]
            guard before["eventId"] as? String != id else { throw StudyChangeError.stale }
            let next = try RecallEvidence.next(before, kind: kind, result: result, cause: cause, now: now, id: id)
            let p = RecallEvidence(next)
            map[key] = next
            rows[i]["nextReview"] = p.due
            if desktop {
                rows[i]["status"] = p.verified ? "已解决" : "未解决"
                if p.verified { rows[i]["solvedFrom"] = "verified" }
                else if rows[i]["solvedFrom"] as? String == "verified" { rows[i].removeValue(forKey: "solvedFrom") }
            } else {
                rows[i]["mastered"] = p.verified
                rows[i]["masteredAt"] = p.verified ? TaskDate.stampFormatter.string(from: now) : ""
                rows[i]["reviewStage"] = p.stage
                rows[i]["reviewCount"] = p.count
                rows[i]["lastReviewResult"] = result.rawValue
                if result == .wrong {
                    let count = rows[i]["repeatCount"] as? Int ?? 1
                    rows[i]["repeatCount"] = min(1_000_000, max(1,count)) + 1
                    rows[i]["lastWrongAt"] = TaskDate.stampFormatter.string(from: now)
                }
            }
            data[RecallEvidence.storeKey] = map
            data[recordKey] = rows
        }
        return recall(key)
    }
}
