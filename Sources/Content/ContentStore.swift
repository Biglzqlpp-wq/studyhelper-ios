import Foundation

/// 内容热更新状态机：只处理纯数据（词库 / 考点讲解 / 题库）。
///
/// 设计原则：
/// - 任何失败都不抛出、不清空缓存、不阻塞界面；最差退回安装包内置内容。
/// - 只下载版本变化的数据集；单个数据集失败不影响其他数据集。
/// - 服务端只加字段不改语义，未知 kind / 更高 schemaVersion 一律跳过。
@MainActor
final class ContentStore: ObservableObject {
    enum Phase: Equatable {
        case idle
        case syncing
        case done
        case partial
        case offline
        case failed
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var summary: String = "尚未同步"
    @Published private(set) var lastSyncAt: Date?
    @Published private(set) var updatedCount: Int = 0
    @Published private(set) var cachedDatasets: Int = 0

    private weak var sync: SyncEngine?
    private var working = false

    private static let lastSyncKey = "content.lastSyncAt"
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    init(sync: SyncEngine) {
        self.sync = sync
        cachedDatasets = ContentCache.shared.allMeta().count
        if let at = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date {
            lastSyncAt = at
            summary = "上次同步 " + Self.stamp.string(from: at)
        }
    }

    /// 启动后调用：失败也不影响主流程。
    func bootstrap() async {
        await syncNow()
    }

    func syncNow() async {
        guard !working else { return }
        working = true
        defer { working = false }

        phase = .syncing
        summary = "正在同步内容…"

        guard let client = await sync?.activeClient() else {
            phase = .offline
            summary = ContentCache.shared.allMeta().isEmpty ? "离线 · 使用内置内容" : "离线 · 使用本地缓存"
            return
        }

        var updated = 0
        var failed = 0
        do {
            let state = ContentCache.shared.manifestState()
            let manifestFetch = try await client.contentManifest(etag: state.etag.isEmpty ? nil : state.etag)
            if manifestFetch.notModified {
                finish(updated: 0, failed: 0)
                return
            }

            let manifest = try JSONDecoder().decode(ContentManifest.self, from: manifestFetch.data)
            for info in manifest.datasets {
                guard !info.id.isEmpty, let kind = info.kind else { continue }
                guard ["vocab", "kb", "exam", "quote", "recite"].contains(kind) else { continue }
                let schema = info.schemaVersion ?? 1
                guard schema <= 1 else { continue }

                let local = ContentCache.shared.meta(for: info.id)
                if let local, local.version == info.version, local.schemaVersion == schema { continue }

                do {
                    let fetch = try await client.contentDataset(id: info.id,
                                                                etag: (local?.version.isEmpty == false) ? local?.version : nil)
                    if fetch.notModified { continue }
                    if store(fetch.data, info: info, kind: kind, schema: schema) {
                        updated += 1
                        if kind == "vocab" { VocabLibrary.invalidateContentCache() }
                        if kind == "recite" { ReciteLibrary.invalidateContentCache() }
                    } else {
                        failed += 1
                    }
                } catch {
                    failed += 1
                }
            }

            var version = manifestFetch.etag ?? ""
            version = version.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if version.hasPrefix("sha256:") { version = String(version.dropFirst(7)) }
            ContentCache.shared.saveManifest(version: version, etag: manifestFetch.etag ?? "")
            finish(updated: updated, failed: failed)
        } catch {
            phase = .failed
            summary = "内容同步失败：" + Self.describe(error)
        }
        cachedDatasets = ContentCache.shared.allMeta().count
    }

    // MARK: - 私有

    private func store(_ data: Data, info: ContentManifest.DatasetInfo, kind: String, schema: Int) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        if let id = obj["id"] as? String, id != info.id { return false }
        if let version = obj["version"] as? String, let expected = info.version, version != expected { return false }
        let items = obj["items"] as? [Any]
        if let count = info.count, let items, items.count != count { return false }
        let payloadSchema = obj["schemaVersion"] as? Int ?? schema
        guard payloadSchema <= 1 else { return false }

        let version = info.version ?? (obj["version"] as? String) ?? ""
        let meta = ContentCache.Meta(id: info.id,
                                     kind: kind,
                                     version: version,
                                     schemaVersion: payloadSchema,
                                     count: items?.count ?? 0,
                                     file: "")
        return ContentCache.shared.write(data: data, meta: meta)
    }

    private func finish(updated: Int, failed: Int) {
        updatedCount = updated
        cachedDatasets = ContentCache.shared.allMeta().count
        lastSyncAt = Date()
        UserDefaults.standard.set(lastSyncAt, forKey: Self.lastSyncKey)
        if failed > 0 {
            phase = .partial
            summary = updated > 0
                ? "部分更新：成功 \(updated) 项，失败 \(failed) 项"
                : "同步失败：\(failed) 项未更新，继续使用本地缓存"
        } else {
            phase = .done
            summary = updated > 0 ? "已更新 \(updated) 项内容" : "内容已是最新"
        }
    }

    private static func describe(_ error: Error) -> String {
        if let api = error as? APIError { return api.localizedDescription }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return "网络不可用或服务端未响应" }
        return ns.localizedDescription
    }
}
