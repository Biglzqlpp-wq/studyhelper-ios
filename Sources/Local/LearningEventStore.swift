import Foundation
import Combine

/// P0 统一学习事件与复习证据持久化队列（按账号空间隔离）。
///
/// 职责：
/// 1. 记录 `LearningEventV1`（独立答题、看答案后重做、任务完成），保留最近 500 条供后续分析与 2.0 对账；
/// 2. 对错题重做产生的独立答题证据持久化入队，走 `POST /api/today/review-evidence` 幂等提交；
/// 3. 对旧版 `ReviewSchedulerStore.grade` 的离线失败提供持久化兜底重试，避免评分丢失；
/// 4. 所有写盘均经过原子替换与 JSON 回读校验，损坏文件留档不静默丢弃。
@MainActor
final class LearningEventStore: ObservableObject {
    static let shared = LearningEventStore()

    @Published private(set) var events: [LearningEventV1] = []
    @Published private(set) var pendingReviewEvidence: [LearningEventV1] = []
    @Published private(set) var receipts: [String: TodayReviewReceipt] = [:]
    @Published private(set) var pendingLegacyGrades: [PendingLegacyReviewGrade] = []
    @Published private(set) var lastSyncNote: String?

    private let fileManager = FileManager.default
    private var spaceID: String = LocalStore.anonymousSpace
    private var loadedSpace: String?
    private var isFlushing = false

    private struct SnapshotPayload: Codable {
        var schemaVersion: Int = 1
        var events: [LearningEventV1] = []
        var pendingReviewEvidence: [LearningEventV1] = []
        var receipts: [String: TodayReviewReceipt] = [:]
        var pendingLegacyGrades: [PendingLegacyReviewGrade] = []
    }

    private init() {
        load(spaceID: spaceID)
        loadedSpace = spaceID
    }

    // MARK: - 空间切换

    func prepare(spaceID: String) {
        let clean = spaceID.trimmingCharacters(in: .whitespacesAndNewlines)
        let next = clean.isEmpty ? LocalStore.anonymousSpace : clean
        guard next != loadedSpace else { return }
        self.spaceID = next
        load(spaceID: next)
        loadedSpace = next
    }

    // MARK: - 入队

    func record(_ event: LearningEventV1, enqueueReviewEvidence: Bool = false) {
        if let existing = events.first(where: { $0.eventId == event.eventId }) {
            // 同一 eventId 内容完全相同则幂等忽略；内容冲突直接拒绝覆盖。
            if existing != event { return }
        } else {
            events.append(event)
            if events.count > 500 {
                events.removeFirst(events.count - 500)
            }
        }

        if enqueueReviewEvidence,
           event.isIndependentAnswerEvidence,
           receipts[event.eventId] == nil,
           !pendingReviewEvidence.contains(where: { $0.eventId == event.eventId }) {
            pendingReviewEvidence.append(event)
        }
        persist()
    }

    func enqueueLegacyReviewGrade(key: String, grade: String, minutes: Int) {
        let item = PendingLegacyReviewGrade(
            id: TaskIdentityHelper.makeUUID(),
            key: key,
            grade: grade,
            minutes: max(1, minutes),
            createdAt: LearningEventV1.isoTimestamp()
        )
        pendingLegacyGrades.append(item)
        if pendingLegacyGrades.count > 200 {
            pendingLegacyGrades.removeFirst(pendingLegacyGrades.count - 200)
        }
        persist()
    }

    // MARK: - 联网补发

    func flushPending(using client: APIClient) async {
        guard !isFlushing else { return }
        guard !pendingReviewEvidence.isEmpty || !pendingLegacyGrades.isEmpty else { return }
        isFlushing = true
        defer { isFlushing = false }

        var changed = false

        if !pendingReviewEvidence.isEmpty {
            let queue = pendingReviewEvidence.sorted { $0.timestamp < $1.timestamp }
            var remaining: [LearningEventV1] = []
            var stopForAuth = false
            var serverUnsupported = false

            for event in queue {
                if stopForAuth || serverUnsupported {
                    remaining.append(event)
                    continue
                }
                if receipts[event.eventId] != nil {
                    changed = true
                    continue
                }
                let outcome = await client.postTodayReviewEvidence(event)
                switch outcome {
                case .saved(let disposition, let nextDue, let reviewDate):
                    receipts[event.eventId] = TodayReviewReceipt(
                        eventId: event.eventId,
                        questionId: event.questionId ?? "",
                        disposition: disposition,
                        nextDue: nextDue,
                        reviewDate: reviewDate,
                        code: nil,
                        recordedAt: LearningEventV1.isoTimestamp()
                    )
                    changed = true
                    lastSyncNote = nextDue.map { "复习证据已同步（下次 \($0)）" } ?? "复习证据已记入历史"
                case .rejected(let code):
                    receipts[event.eventId] = TodayReviewReceipt(
                        eventId: event.eventId,
                        questionId: event.questionId ?? "",
                        disposition: "rejected",
                        nextDue: nil,
                        reviewDate: nil,
                        code: code,
                        recordedAt: LearningEventV1.isoTimestamp()
                    )
                    changed = true
                    lastSyncNote = "部分证据未写入远端调度（\(code)）"
                case .authRequired:
                    stopForAuth = true
                    remaining.append(event)
                    lastSyncNote = "登录失效，复习证据已留本地队列"
                case .unsupported:
                    serverUnsupported = true
                    remaining.append(event)
                case .retryable:
                    remaining.append(event)
                }
            }
            if remaining != pendingReviewEvidence {
                pendingReviewEvidence = remaining
                changed = true
            }
        }

        if !pendingLegacyGrades.isEmpty {
            var remainingGrades: [PendingLegacyReviewGrade] = []
            for entry in pendingLegacyGrades {
                do {
                    _ = try await client.reviewGrade(key: entry.key, grade: entry.grade, minutes: entry.minutes)
                    changed = true
                } catch {
                    remainingGrades.append(entry)
                }
            }
            if remainingGrades != pendingLegacyGrades {
                pendingLegacyGrades = remainingGrades
                changed = true
            }
        }

        if changed {
            pruneReceiptsIfNeeded()
            persist()
        }
    }

    // MARK: - 持久化与原子校验

    private var baseDir: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("StudyHelper", isDirectory: true)
    }

    private func fileToken(_ space: String) -> String {
        space
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
    }

    private var storeURL: URL {
        baseDir.appendingPathComponent("p0-events-\(fileToken(spaceID)).json")
    }

    private var backupsDir: URL {
        baseDir.appendingPathComponent("Backups", isDirectory: true)
    }

    private func load(spaceID: String) {
        let url = storeURL
        guard fileManager.fileExists(atPath: url.path) else {
            events = []
            pendingReviewEvidence = []
            receipts = [:]
            pendingLegacyGrades = []
            return
        }
        do {
            let data = try Data(contentsOf: url)
            let decoded = try JSONDecoder().decode(SnapshotPayload.self, from: data)
            events = decoded.events
            pendingReviewEvidence = decoded.pendingReviewEvidence
            receipts = decoded.receipts
            pendingLegacyGrades = decoded.pendingLegacyGrades
        } catch {
            preserveCorruptedFile(at: url)
            events = []
            pendingReviewEvidence = []
            receipts = [:]
            pendingLegacyGrades = []
            lastSyncNote = "学习事件队列文件损坏，已保留现场备份"
        }
    }

    private func persist() {
        do {
            try fileManager.createDirectory(at: baseDir, withIntermediateDirectories: true)
            let payload = SnapshotPayload(
                schemaVersion: 1,
                events: events,
                pendingReviewEvidence: pendingReviewEvidence,
                receipts: receipts,
                pendingLegacyGrades: pendingLegacyGrades
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(payload)
            try data.write(to: storeURL, options: .atomic)
            let readBack = try Data(contentsOf: storeURL)
            _ = try JSONDecoder().decode(SnapshotPayload.self, from: readBack)
        } catch {
            lastSyncNote = "事件队列保存失败：\(error.localizedDescription)"
        }
    }

    private func preserveCorruptedFile(at url: URL) {
        guard fileManager.fileExists(atPath: url.path) else { return }
        do {
            try fileManager.createDirectory(at: backupsDir, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let target = backupsDir.appendingPathComponent("corrupted-events-\(fileToken(spaceID))-\(stamp).json")
            if !fileManager.fileExists(atPath: target.path) {
                try fileManager.copyItem(at: url, to: target)
            }
        } catch {
            // 尽量留档但不阻塞主流程
        }
    }

    private func pruneReceiptsIfNeeded() {
        guard receipts.count > 500 else { return }
        let sorted = receipts.values.sorted { $0.recordedAt > $1.recordedAt }.prefix(400)
        receipts = Dictionary(uniqueKeysWithValues: sorted.map { ($0.eventId, $0) })
    }
}
