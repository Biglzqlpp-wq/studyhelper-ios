import Foundation
import CryptoKit

/// 模拟卷成绩先落本机，再补传服务端。主观题、缺答案、未交完的结果一律不归档。
@MainActor
enum ExamScoreArchive {
    static let storageKey = "ios.exam.scores.v1"
    private static let uploadLimit = 12

    static func load(store: LocalStore) -> [ExamScoreEntry] {
        guard let raw = store.rawValue(forKey: storageKey),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }

        // 一行损坏不应让整份成绩档案消失。
        var byID: [String: ExamScoreEntry] = [:]
        for row in rows {
            guard let data = try? JSONSerialization.data(withJSONObject: row),
                  let entry = try? JSONDecoder().decode(ExamScoreEntry.self, from: data),
                  entry.isValid else { continue }
            if let existing = byID[entry.id] {
                byID[entry.id] = existing.mergingMetadata(from: entry)
            } else {
                byID[entry.id] = entry
            }
        }
        return byID.values.sorted(by: chronological(<))
    }

    static func visibleEntries(store: LocalStore) -> [ExamScoreEntry] {
        load(store: store)
    }

    /// 拉取完整数组；保留未上传的本机行，也允许清除服务端已不存在的已同步行。
    @discardableResult
    static func refresh(client: APIClient, store: LocalStore) async -> [ExamScoreEntry] {
        do {
            let remote = try await client.examScores()
            let merged = reconcile(remote: remote, local: load(store: store),
                                   removeMissingSynced: true)
            save(merged, store: store)
            return merged
        } catch {
            return load(store: store)
        }
    }

    /// 每次最多处理 12 行、每行只 POST 一次，避免弱网下无限重试。
    @discardableResult
    static func syncPending(client: APIClient, store: LocalStore) async -> Int {
        let pending = load(store: store)
            .filter { $0.syncState == .pending || $0.syncState == .failed }
            .prefix(uploadLimit)
        var uploaded = 0

        for entry in pending {
            do {
                let rows = try await client.examScoreAdd(
                    name: entry.name,
                    subject: entry.subject,
                    score: entry.score,
                    full: entry.full,
                    date: entry.date,
                    clientID: entry.id
                )
                let merged = reconcile(remote: rows, local: load(store: store),
                                       removeMissingSynced: true)
                save(merged, store: store)
                if merged.contains(where: { $0.id == entry.id && $0.syncState == .synced }) {
                    uploaded += 1
                }
            } catch {
                var entries = load(store: store)
                if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                    // 失败只改变同步标记，不删除已经成功交卷的成绩。
                    entries[index].syncState = .failed
                    save(entries, store: store)
                }
            }
        }
        return uploaded
    }

    @discardableResult
    static func record(result: ExamSubmitResult, paper: ExamPaper,
                       client: APIClient?, store: LocalStore) async -> ExamScoreEntry? {
        let subject = result.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = Double(result.totalScore)
        guard result.ok,
              ExamScoreGoals.subjectOrder.contains(subject),
              full > 0, full <= 750,
              result.score.isFinite, result.score >= 0, result.score <= full,
              result.pendingCount == 0,
              result.answerMissingCount == 0,
              !result.items.contains(where: { $0.pending || $0.answerMissing }) else {
            return nil
        }

        let id = deterministicID(paperID: paper.id, submitted: result.submitted)
        let submitted = result.submitted.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = String(submitted.prefix(10))
        let name = result.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = ExamScoreEntry(
            id: id,
            name: name.isEmpty ? paper.title : name,
            subject: subject,
            score: result.score,
            full: full,
            date: date,
            at: submitted.isEmpty ? Self.timestamp() : submitted,
            paperId: paper.id,
            syncState: .pending,
            typeBreakdown: aggregate(result.items) { $0.typeLabel },
            knowledgeBreakdown: aggregate(result.items) {
                let point = $0.point.trimmingCharacters(in: .whitespacesAndNewlines)
                return point.isEmpty ? "未归类" : point
            }
        )

        var entries = load(store: store)
        if let index = entries.firstIndex(where: { $0.id == id }) {
            let existing = entries[index]
            let serverFieldsChanged = existing.name != entry.name
                || existing.subject != entry.subject || existing.score != entry.score
                || existing.full != entry.full || existing.date != entry.date
            let needsUpload = existing.syncState != .synced || serverFieldsChanged
            entries[index] = entry
            if !entry.typeBreakdown.isEmpty { entries[index].typeBreakdown = entry.typeBreakdown }
            else { entries[index].typeBreakdown = existing.typeBreakdown }
            if !entry.knowledgeBreakdown.isEmpty { entries[index].knowledgeBreakdown = entry.knowledgeBreakdown }
            else { entries[index].knowledgeBreakdown = existing.knowledgeBreakdown }
            entries[index].syncState = needsUpload ? .pending : .synced
            save(entries, store: store)
            guard needsUpload, let client else { return entries[index] }
            return await upload(entry: entries[index], client: client, store: store)
        }

        // 关键顺序：网络请求之前先写入，交卷成功不会被断网或服务端错误吞掉。
        entries.removeAll { $0.id == id }
        entries.append(entry)
        save(entries, store: store)
        guard let client else { return entry }
        return await upload(entry: entry, client: client, store: store)
    }

    private static func upload(entry: ExamScoreEntry, client: APIClient,
                               store: LocalStore) async -> ExamScoreEntry {
        do {
            let rows = try await client.examScoreAdd(
                name: entry.name,
                subject: entry.subject,
                score: entry.score,
                full: entry.full,
                date: entry.date,
                clientID: entry.id
            )
            let merged = reconcile(remote: rows, local: load(store: store),
                                   removeMissingSynced: true)
            save(merged, store: store)
            return merged.first(where: { $0.id == entry.id }) ?? entry
        } catch {
            // 包括无网络、超时与服务端拒绝；均保留 pending，等待下次明确重试。
            var entries = load(store: store)
            if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                entries[index].syncState = .pending
                save(entries, store: store)
                return entries[index]
            }
            return entry
        }
    }

    private static func deterministicID(paperID: String, submitted: String) -> String {
        var digest = SHA256()
        digest.update(data: Data("\(paperID)\u{0}\(submitted)".utf8))
        return "ios_" + digest.finalize().prefix(24).map { String(format: "%02x", $0) }.joined()
    }

    private static func aggregate(_ items: [ExamSubmitResult.Item],
                                  label: (ExamSubmitResult.Item) -> String) -> [ExamScoreBreakdownRow] {
        var order: [String] = []
        var values: [String: (total: Int, correct: Int, score: Double, full: Double)] = [:]
        for item in items {
            let key = label(item)
            if values[key] == nil { order.append(key) }
            var value = values[key] ?? (0, 0, 0, 0)
            value.total += 1
            if item.ok == true { value.correct += 1 }
            value.score += Double(item.score)
            value.full += Double(item.full)
            values[key] = value
        }
        return order.map {
            let value = values[$0] ?? (0, 0, 0, 0)
            return ExamScoreBreakdownRow(label: $0, total: value.total, correct: value.correct,
                                         score: value.score, full: value.full)
        }
    }

    private static func reconcile(remote: [ExamScoreEntry], local: [ExamScoreEntry],
                                  removeMissingSynced: Bool) -> [ExamScoreEntry] {
        var localByID: [String: ExamScoreEntry] = [:]
        for entry in local {
            if let existing = localByID[entry.id] {
                localByID[entry.id] = existing.mergingMetadata(from: entry)
            } else {
                localByID[entry.id] = entry
            }
        }

        var remoteByID: [String: ExamScoreEntry] = [:]
        for entry in remote where entry.isValid {
            if remoteByID[entry.id] == nil { remoteByID[entry.id] = entry }
        }

        var usedLocal = Set<String>()
        var merged: [ExamScoreEntry] = []

        for remoteID in remoteByID.keys.sorted() {
            let row = remoteByID[remoteID]!
            var targetID = remoteID
            if localByID[remoteID] == nil {
                // 旧服务端忽略 clientId，但返回完整 rows。按内容找回这次已接收的成绩，
                // 保留本机确定性 id 与报告，避免同一份交卷出现两条。
                let aliases = localByID.filter {
                    !$0.value.paperId.isEmpty && $0.value.contentKey == row.contentKey
                }
                if aliases.count == 1, let alias = aliases.first {
                    targetID = alias.key
                }
            }

            if let existing = localByID[targetID] {
                var entry = row
                entry.id = targetID
                entry = entry.preservingMetadata(from: existing)
                entry.syncState = .synced
                merged.append(entry)
                usedLocal.insert(targetID)
            } else {
                var entry = row
                entry.syncState = .synced
                merged.append(entry)
            }
        }

        for (id, entry) in localByID where !usedLocal.contains(id) {
            if entry.syncState != .synced || !removeMissingSynced {
                merged.append(entry)
            }
        }
        return deduplicated(merged).sorted(by: chronological(<))
    }

    private static func deduplicated(_ entries: [ExamScoreEntry]) -> [ExamScoreEntry] {
        var byID: [String: ExamScoreEntry] = [:]
        for entry in entries where entry.isValid {
            if let existing = byID[entry.id] {
                byID[entry.id] = existing.mergingMetadata(from: entry)
            } else {
                byID[entry.id] = entry
            }
        }
        return Array(byID.values)
    }

    private static func chronological(_ lhs: ExamScoreEntry, _ rhs: ExamScoreEntry) -> Bool {
        let left = lhs.date + "\u{0}" + lhs.at + "\u{0}" + lhs.id
        let right = rhs.date + "\u{0}" + rhs.at + "\u{0}" + rhs.id
        return left < right
    }

    private static func save(_ entries: [ExamScoreEntry], store: LocalStore) {
        guard let data = try? JSONEncoder().encode(entries),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return
        }
        store.setRawValue(raw, forKey: storageKey)
    }

    private static func timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date())
    }
}

private extension ExamScoreEntry {
    func preservingMetadata(from local: ExamScoreEntry) -> ExamScoreEntry {
        var merged = self
        if !local.paperId.isEmpty { merged.paperId = local.paperId }
        if !local.typeBreakdown.isEmpty { merged.typeBreakdown = local.typeBreakdown }
        if !local.knowledgeBreakdown.isEmpty { merged.knowledgeBreakdown = local.knowledgeBreakdown }
        return merged
    }

    func mergingMetadata(from other: ExamScoreEntry) -> ExamScoreEntry {
        var merged = self
        if merged.paperId.isEmpty { merged.paperId = other.paperId }
        if merged.typeBreakdown.isEmpty { merged.typeBreakdown = other.typeBreakdown }
        if merged.knowledgeBreakdown.isEmpty { merged.knowledgeBreakdown = other.knowledgeBreakdown }
        if merged.syncState == .synced && other.syncState != .synced {
            merged.syncState = other.syncState
        }
        return merged
    }
}
