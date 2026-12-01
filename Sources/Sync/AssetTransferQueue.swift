import Foundation
import Combine
import CryptoKit

/// 资产（图片/音频）分片上传队列。
///
/// - 4MB 一片，`init` 返回的 offset 决定从哪继续，重复提交同一 offset 幂等；
/// - 每个资产的 assetId / offset / sha256 / 名称 / 类型持久化到 UserDefaults，按账号空间隔离；
/// - 上传失败不删任务，保留 offset 下次续传。
@MainActor
final class AssetTransferQueue: ObservableObject {
    struct Job: Codable, Equatable, Identifiable {
        var sha256: String
        var kind: String
        var name: String
        var size: Int
        var path: String
        var assetId: String?
        var offset: Int
        var lastError: String?
        var updatedAt: String

        var id: String { sha256 + "|" + kind }
    }

    static let chunkSize = 4 * 1024 * 1024

    @Published private(set) var jobs: [Job] = []

    var hasPendingJobs: Bool { !jobs.isEmpty }

    private let defaults = UserDefaults.standard
    private var spaceID = LocalStore.anonymousSpace

    private var storageKey: String { "fx.sync.v2.assets." + spaceID }

    // MARK: - 空间

    func configure(spaceID: String) {
        self.spaceID = spaceID
        load()
    }

    // MARK: - 入队

    /// 按文件内容计算 sha256；同一内容同一类型只入队一次。
    @discardableResult
    func enqueue(fileURL: URL, kind: String, name: String? = nil) throws -> Job {
        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if let existing = jobs.first(where: { $0.sha256 == sha && $0.kind == kind }) {
            return existing
        }
        let job = Job(sha256: sha,
                      kind: kind,
                      name: name ?? fileURL.lastPathComponent,
                      size: data.count,
                      path: fileURL.path,
                      assetId: nil,
                      offset: 0,
                      lastError: nil,
                      updatedAt: SyncTime.stamp())
        jobs.append(job)
        save()
        return job
    }

    // MARK: - 续传

    /// 逐个上传未完成任务。provider 返回 nil（离线/不可用）时直接返回，保留任务。
    func resumeAll(provider: @escaping @MainActor () async -> SyncV2Client?) async {
        guard !jobs.isEmpty else { return }
        guard let client = await provider() else { return }
        for job in jobs {
            do {
                try await upload(jobID: job.id, client: client)
            } catch {
                markError(jobID: job.id, message: error.localizedDescription)
            }
        }
    }

    /// 单条重试（设置页/上层再次触发时可指定）。
    func retry(jobID: String, client: SyncV2Client) async {
        do {
            try await upload(jobID: jobID, client: client)
        } catch {
            markError(jobID: jobID, message: error.localizedDescription)
        }
    }

    private func upload(jobID: String, client: SyncV2Client) async throws {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        var job = jobs[index]

        if job.assetId == nil {
            let started = try await client.assetInit(name: job.name,
                                                     size: job.size,
                                                     sha256: job.sha256,
                                                     kind: job.kind)
            job.assetId = started.assetId
            job.offset = max(job.offset, started.offset)
            job.lastError = nil
            job.updatedAt = SyncTime.stamp()
            jobs[index] = job
            save()
        }

        guard let assetId = job.assetId else { return }

        let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: job.path))
        defer { try? handle.close() }
        _ = try handle.seek(toOffset: UInt64(job.offset))

        while job.offset < job.size {
            let remaining = job.size - job.offset
            let length = min(Self.chunkSize, remaining)
            guard let chunk = try handle.read(upToCount: length), !chunk.isEmpty else { break }
            let result = try await client.assetChunk(assetId: assetId, offset: job.offset, data: chunk)
            job.offset = result.offset
            job.updatedAt = SyncTime.stamp()
            if let current = jobs.firstIndex(where: { $0.id == jobID }) {
                jobs[current] = job
            }
            save()
        }

        _ = try await client.assetFinish(assetId: assetId)
        jobs.removeAll { $0.id == jobID }
        save()
    }

    private func markError(jobID: String, message: String) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[index].lastError = message
        jobs[index].updatedAt = SyncTime.stamp()
        save()
    }

    // MARK: - 持久化

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let list = try? JSONDecoder().decode([Job].self, from: data) else {
            jobs = []
            return
        }
        jobs = list
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(jobs) else { return }
        defaults.set(data, forKey: storageKey)
    }
}