import Foundation
import Combine
import UIKit

/// 成绩档案门面：本地先写、后台补传、按账号拉回。
@MainActor
final class PlacementStore: ObservableObject {
    static let storageKey = "ios.placement"

    @Published private(set) var doc = PlacementDocument()
    @Published private(set) var lastMessage: String?
    @Published private(set) var syncing = false
    /// 首次登录 / 老账号缺数据时的补录提示；不阻断使用。
    @Published var showOnboarding = false

    private weak var store: LocalStore?
    private weak var sync: SyncEngine?
    private weak var auth: AuthStore?

    // MARK: - 装载

    func prepare(store: LocalStore, sync: SyncEngine, auth: AuthStore) {
        self.store = store
        self.sync = sync
        self.auth = auth
        reload()
    }

    func reload() {
        guard let store else { return }
        guard let raw = store.rawValue(forKey: Self.storageKey),
              JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let decoded = try? JSONDecoder().decode(PlacementDocument.self, from: data) else {
            doc = PlacementDocument()
            return
        }
        doc = decoded
        migrateLegacyImages()
    }

    /// 旧版本把 base64 塞在 JSON 里；这里一次性搬到本机文件，之后 JSON 只留引用。
    private func migrateLegacyImages() {
        var changed = false
        for index in doc.records.indices {
            guard let legacy = doc.records[index].image?.legacyData else { continue }
            let id = doc.records[index].id
            if let data = Data(base64Encoded: legacy),
               let name = PlacementFileStore.save(data, id: id, space: space) {
                doc.records[index].image?.fileName = name
                doc.records[index].image?.bytes = data.count
                doc.records[index].image?.mime = PlacementFileStore.mime(of: data)
                doc.records[index].image?.pendingUpload = doc.records[index].syncState != "synced"
            }
            doc.records[index].image?.legacyData = nil
            changed = true
        }
        if changed { write() }
    }

    private func write() {
        guard let store else { return }
        guard let data = try? JSONEncoder().encode(doc),
              let object = try? JSONSerialization.jsonObject(with: data) else { return }
        store.setRawValue(object, forKey: Self.storageKey)
    }

    // MARK: - 查询

    /// 当前账号空间，用于隔离本机卷子文件。
    private var space: String { store?.spaceID ?? "local" }

    /// 读本机原图；没有文件时返回 nil。
    func imageData(for id: String) -> Data? {
        guard let name = doc.records.first(where: { $0.id == id })?.image?.fileName,
              !name.isEmpty else { return nil }
        return PlacementFileStore.load(name, space: space)
    }

    func image(for id: String) -> UIImage? {
        guard let data = imageData(for: id) else { return nil }
        return UIImage(data: data)
    }

    private func hasLocalImage(_ image: PlacementImage?) -> Bool {
        guard let name = image?.fileName, !name.isEmpty else { return false }
        let path = PlacementFileStore.directory(space: space).appendingPathComponent(name).path
        return FileManager.default.fileExists(atPath: path)
    }

    var visibleRecords: [PlacementRecord] {
        doc.records.filter { $0.syncState != "deleted" }
    }

    var hasAny: Bool { !visibleRecords.isEmpty }

    func latest(for subject: String) -> PlacementRecord? {
        visibleRecords
            .filter { $0.subject == subject }
            .sorted { $0.sortKey > $1.sortKey }
            .first
    }

    var completedSubjects: [String] {
        var seen: Set<String> = []
        for record in visibleRecords.sorted(by: { $0.sortKey > $1.sortKey }) {
            seen.insert(record.subject)
        }
        return KnowledgeSubject.allCases.map(\.rawValue).filter { seen.contains($0) }
    }

    /// 至少 3 科、且包含语文/数学/英语之一。
    var canGenerateAdvice: Bool {
        let done = Set(completedSubjects)
        guard done.count >= 3 else { return false }
        return done.contains("语文") || done.contains("数学") || done.contains("英语")
    }

    var pendingCount: Int {
        doc.records.filter {
            $0.syncState == "pending" || $0.syncState == "failed"
                || $0.syncState == "deleted" || $0.image?.pendingUpload == true
        }.count
    }

    /// 数据不足（少于 3 科或缺语数英之一）且不在免打扰期时才提示补录。
    var shouldPrompt: Bool {
        guard !canGenerateAdvice else { return false }
        let today = ReviewDate.key()
        return doc.snoozeUntil.isEmpty || doc.snoozeUntil < today
    }

    // MARK: - 写入

    @discardableResult
    func addRecord(subject: String,
                   score: Double,
                   fullScore: Double,
                   examName: String,
                   examDate: String,
                   source: String,
                   imageData: Data?,
                   removeImage: Bool = false,
                   editingID: String? = nil) -> PlacementRecord? {
        guard PlacementDefaults.validSubject(subject) else {
            lastMessage = "科目不在七科范围内"
            return nil
        }
        guard fullScore >= 1, fullScore <= 750, score >= 0, score <= fullScore else {
            lastMessage = "分数需满足 0 ≤ 分数 ≤ 满分（满分 1–750）"
            return nil
        }

        let now = ReviewDate.now()
        let existing = editingID.flatMap { id in doc.records.first { $0.id == id } }
        let id = existing?.id ?? ("plc_" + Self.stamp() + "_" + UUID().uuidString.prefix(4).lowercased())

        var image = existing?.image
        if let data = imageData, !data.isEmpty {
            let name = PlacementFileStore.save(data, id: id, space: space)
            if let name {
                image = PlacementImage(mime: PlacementFileStore.mime(of: data),
                                       bytes: data.count,
                                       fileName: name,
                                       dropped: false,
                                       pendingUpload: true)
            }
        } else if removeImage {
            if let name = image?.fileName { PlacementFileStore.remove(name, space: space) }
            PlacementFileStore.removeAll(id: id, space: space)
            image = nil
        }

        var record = PlacementRecord(
            id: id,
            subject: subject,
            subjectCode: KnowledgeSubject(rawValue: subject)?.serverCode ?? subject,
            score: score,
            fullScore: fullScore,
            examName: examName.trimmingCharacters(in: .whitespacesAndNewlines),
            examDate: examDate,
            source: source,
            image: image,
            imageRemoved: removeImage ? true : (image != nil ? false : existing?.imageRemoved),
            createdAt: existing?.createdAt ?? now,
            updatedAt: now,
            syncState: "pending"
        )
        if record.createdAt.isEmpty { record.createdAt = now }

        if let index = doc.records.firstIndex(where: { $0.id == id }) {
            doc.records[index] = record
        } else {
            doc.records.append(record)
        }

        // 每科只留最新 1 张卷子图片：旧记录的本地原图一并清掉。
        for index in doc.records.indices where doc.records[index].subject == subject && doc.records[index].id != id {
            guard doc.records[index].image != nil else { continue }
            if let name = doc.records[index].image?.fileName {
                PlacementFileStore.remove(name, space: space)
            }
            PlacementFileStore.removeAll(id: doc.records[index].id, space: space)
            doc.records[index].image?.fileName = ""
            doc.records[index].image?.bytes = 0
            doc.records[index].image?.pendingUpload = false
            doc.records[index].image?.dropped = true
        }

        trimRecords()
        write()
        lastMessage = "已保存 \(subject) 成绩"
        Task { await self.upload(id: id) }
        return record
    }

    func deleteRecord(id: String) {
        guard let index = doc.records.firstIndex(where: { $0.id == id }) else { return }
        if let name = doc.records[index].image?.fileName {
            PlacementFileStore.remove(name, space: space)
        }
        PlacementFileStore.removeAll(id: id, space: space)
        doc.records[index].image?.fileName = ""
        doc.records[index].image?.pendingUpload = false
        doc.records[index].syncState = "deleted"
        doc.records[index].updatedAt = ReviewDate.now()
        write()
        Task { await self.upload(id: id) }
    }

    /// 每科保留最新 1 条，总量上限 24 条。
    private func trimRecords() {
        let subjects = KnowledgeSubject.allCases.map(\.rawValue)
        var keep = Set<String>()
        for subject in subjects {
            if let latest = doc.records.filter({ $0.subject == subject && $0.syncState != "deleted" })
                .max(by: { $0.sortKey < $1.sortKey }) {
                keep.insert(latest.id)
            }
        }
        while doc.records.count > 24 {
            let removable = doc.records.indices.filter { !keep.contains(doc.records[$0].id) }
            guard let index = removable.min(by: { doc.records[$0].sortKey < doc.records[$1].sortKey }) else { break }
            let removed = doc.records.remove(at: index)
            if let name = removed.image?.fileName {
                PlacementFileStore.remove(name, space: space)
            }
            PlacementFileStore.removeAll(id: removed.id, space: space)
        }
    }

    // MARK: - 提示

    func maybePrompt() {
        // v2.0 修复：不再在冷启动/重装时强制弹全屏填写成绩，避免反复打扰；
        // 已有记录或曾关闭过则永久静默，用户可随时在「成长 → 成绩档案」主动录入。
        if !doc.records.isEmpty || doc.onboardedAt != nil {
            showOnboarding = false
            return
        }
        showOnboarding = false
    }

    func snooze(days: Int = 7) {
        doc.snoozeUntil = ReviewDate.add(ReviewDate.key(), days: days)
        write()
        showOnboarding = false
    }

    func markOnboarded() {
        doc.onboardedAt = ReviewDate.now()
        doc.snoozeUntil = ReviewDate.add(ReviewDate.key(), days: 30)
        write()
        showOnboarding = false
    }

    // MARK: - 同步

    func bootstrap() async {
        reload()
        await syncNow()
        maybePrompt()
    }

    func syncNow() async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }

        guard let sync, let endpoint = await sync.examEndpoint() else {
            lastMessage = "连不上服务，成绩已保存在本机，稍后自动补传。"
            return
        }
        let api = PlacementAPI(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)

        await pushPending(api: api)
        await pull(api: api)
    }

    private func upload(id: String) async {
        guard let sync, let endpoint = await sync.examEndpoint(),
              let record = doc.records.first(where: { $0.id == id }) else { return }
        let api = PlacementAPI(baseURL: endpoint.baseURL, user: endpoint.user, token: endpoint.token)
        await push(record: record, api: api)
    }

    private func pushPending(api: PlacementAPI) async {
        let pending = doc.records.filter {
            $0.syncState == "pending" || $0.syncState == "failed" || $0.syncState == "deleted"
                || $0.image?.pendingUpload == true
        }
        for record in pending.prefix(8) {
            await push(record: record, api: api)
        }
    }

    private func push(record: PlacementRecord, api: PlacementAPI) async {
        if record.syncState == "deleted" {
            do {
                let result = try await api.delete(id: record.id)
                // 服务端本来就没有这条（ok=false 且无 error）也算删除成功，别留墓碑。
                if result.ok || result.error == nil {
                    if let name = record.image?.fileName {
                        PlacementFileStore.remove(name, space: space)
                    }
                    PlacementFileStore.removeAll(id: record.id, space: space)
                    doc.records.removeAll { $0.id == record.id }
                    write()
                }
            } catch {
                // 服务端不可达时保留墓碑，下次继续。
            }
            return
        }

        do {
            let result = try await api.save(record: record)
            guard let index = doc.records.firstIndex(where: { $0.id == record.id }) else { return }
            guard result.ok || result.stale == true else {
                doc.records[index].syncState = "failed"
                write()
                return
            }
            doc.records[index].syncState = "synced"
            if let updated = result.updatedAt { doc.records[index].updatedAt = updated }

            // 原图走独立文件接口；失败就标待补传，下次继续，不阻塞成绩本身。
            if doc.records[index].image?.pendingUpload == true,
               let name = doc.records[index].image?.fileName,
               let data = PlacementFileStore.load(name, space: space) {
                do {
                    let uploaded = try await api.uploadImage(
                        id: record.id,
                        data: data,
                        mime: doc.records[index].image?.mime ?? "image/jpeg"
                    )
                    if uploaded.ok || uploaded.error == nil {
                        doc.records[index].image?.pendingUpload = false
                        doc.records[index].image?.bytes = data.count
                        doc.records[index].image?.remoteUpdatedAt = uploaded.updatedAt ?? ""
                    } else {
                        doc.records[index].syncState = "failed"
                    }
                } catch {
                    doc.records[index].syncState = "failed"
                }
            }
            write()
        } catch {
            if let index = doc.records.firstIndex(where: { $0.id == record.id }) {
                doc.records[index].syncState = "failed"
                write()
            }
        }
    }

    private func pull(api: PlacementAPI) async {
        guard let response = try? await api.fetch(), response.ok else { return }
        doc.serverUpdatedAt = response.updatedAt ?? doc.serverUpdatedAt

        for remote in response.records where !remote.id.isEmpty {
            if let index = doc.records.firstIndex(where: { $0.id == remote.id }) {
                let local = doc.records[index]
                let remoteUpdated = remote.updatedAt ?? ""
                if local.syncState == "synced" && remoteUpdated >= local.updatedAt {
                    var merged = Self.local(from: remote)
                    merged.imageRemoved = local.imageRemoved
                    if hasLocalImage(local.image) {
                        merged.image = local.image
                    }
                    merged.syncState = "synced"
                    doc.records[index] = merged
                }
            } else {
                var record = Self.local(from: remote)
                record.syncState = "synced"
                doc.records.append(record)
            }
        }

        trimRecords()
        write()

        // 只补拉每科最新 1 张图，避免一次拉太多；服务端换过图也重新拉。
        for subject in KnowledgeSubject.allCases.map(\.rawValue) {
            guard let latest = latest(for: subject),
                  let remote = response.records.first(where: { $0.id == latest.id }),
                  remote.hasImage == true,
                  latest.image?.pendingUpload != true else { continue }
            let remoteAt = remote.imageUpdatedAt ?? ""
            let needsFetch = !hasLocalImage(latest.image)
                || (!remoteAt.isEmpty && remoteAt != (latest.image?.remoteUpdatedAt ?? ""))
            guard needsFetch else { continue }
            if let data = try? await api.image(id: latest.id),
               let name = PlacementFileStore.save(data, id: latest.id, space: space),
               let index = doc.records.firstIndex(where: { $0.id == latest.id }) {
                doc.records[index].image = PlacementImage(mime: PlacementFileStore.mime(of: data),
                                                          bytes: data.count,
                                                          fileName: name,
                                                          dropped: false,
                                                          pendingUpload: false,
                                                          remoteUpdatedAt: remoteAt)
                write()
            }
        }
    }

    private static func local(from remote: PlacementRemoteRecord) -> PlacementRecord {
        PlacementRecord(
            id: remote.id,
            subject: remote.subject,
            subjectCode: remote.subjectCode.isEmpty
                ? (KnowledgeSubject(rawValue: remote.subject)?.serverCode ?? "")
                : remote.subjectCode,
            score: remote.score,
            fullScore: remote.fullScore,
            examName: remote.examName ?? "",
            examDate: remote.examDate ?? "",
            source: remote.source ?? "manual",
            image: nil,
            createdAt: remote.createdAt ?? "",
            updatedAt: remote.updatedAt ?? "",
            syncState: "synced"
        )
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd_HHmm"
        return f.string(from: Date())
    }
}
