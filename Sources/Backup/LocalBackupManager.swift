import Foundation
import Combine

/// 本机版本快照：每日自动 + 手动 + 考前 / 恢复前留档。
///
/// 与云端同步互不替代：
/// - 云端解决多设备一致性；
/// - 这里解决「今天误删了」「想回到某次考试前」这类本机时间旅行。
/// 快照落在 Documents/StudyHelper/VersionHistory/<空间>/，卸载重装会随 App 容器一起被系统清掉；
/// 需要跨重装保留时，用页面里的「导出快照」把文件存到「文件」App 或 iCloud Drive。
@MainActor
final class LocalBackupManager: ObservableObject {
    static let shared = LocalBackupManager()

    @Published private(set) var entries: [LocalBackupMeta] = []
    @Published private(set) var lastError: String?

    private let fileManager = FileManager.default
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private var spaceID = LocalStore.anonymousSpace
    private var prepared = false

    private init() {}

    // MARK: - 路径

    private func spaceToken(_ space: String) -> String {
        space
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
    }

    func directory(space: String? = nil) -> URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs
            .appendingPathComponent("StudyHelper", isDirectory: true)
            .appendingPathComponent("VersionHistory", isDirectory: true)
            .appendingPathComponent(spaceToken(space ?? spaceID), isDirectory: true)
    }

    private func metaURL(_ id: String) -> URL {
        directory().appendingPathComponent(id + ".meta.json")
    }

    func payloadURL(_ meta: LocalBackupMeta) -> URL? {
        let url = directory().appendingPathComponent(meta.id + ".json")
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: - 列表

    func prepare(spaceID: String) {
        if prepared && self.spaceID == spaceID {
            reload()
            return
        }
        self.spaceID = spaceID
        prepared = true
        reload()
    }

    func reload() {
        let dir = directory()
        guard let names = try? fileManager.contentsOfDirectory(atPath: dir.path) else {
            entries = []
            return
        }
        var loaded: [LocalBackupMeta] = []
        for name in names where name.hasSuffix(".meta.json") {
            let url = dir.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url),
                  let meta = try? decoder.decode(LocalBackupMeta.self, from: data) else { continue }
            loaded.append(meta)
        }
        entries = loaded.sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: - 创建

    @discardableResult
    func capture(store: LocalStore, note: String, kind: LocalBackupKind) -> LocalBackupMeta? {
        guard store.hasData else { return nil }
        do {
            let payload = try store.snapshotData()
            let dir = directory(space: store.spaceID)
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)

            let stamp = Date()
            let id = Self.idFormatter.string(from: stamp) + "-" + kind.rawValue + "-" + String(UUID().uuidString.prefix(4))
            let payloadURL = dir.appendingPathComponent(id + ".json")
            try payload.write(to: payloadURL, options: .atomic)

            let stats = store.snapshotStats(payload)
            let meta = LocalBackupMeta(id: id,
                                       createdAt: stamp,
                                       note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                       kind: kind,
                                       bytes: payload.count,
                                       rev: store.rev,
                                       taskCount: stats.tasks,
                                       mistakeCount: stats.mistakes)
            let metaData = try encoder.encode(meta)
            try metaData.write(to: dir.appendingPathComponent(id + ".meta.json"), options: .atomic)

            lastError = nil
            prune()
            reload()
            return meta
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// 每天第一次进入 App 时留一份，避免同一天重复占空间。
    func autoCaptureIfNeeded(store: LocalStore) {
        let today = TaskDate.dayKey(for: Date())
        let hasToday = entries.contains { $0.kind == .auto && $0.dayText == today }
        guard !hasToday else { return }
        capture(store: store, note: "每日自动快照", kind: .auto)
    }

    // MARK: - 恢复 / 删除 / 导出

    func restore(_ meta: LocalBackupMeta, store: LocalStore) -> Bool {
        guard spaceID == store.spaceID, entries.contains(where: { $0.id == meta.id }) else {
            lastError = "账号或备份列表已变化，请重新打开备份。"; return false
        }
        guard let url = payloadURL(meta), let data = try? Data(contentsOf: url) else {
            lastError = "快照文件已不存在。"
            return false
        }
        // 恢复前把当前状态留一份，恢复错了还能退回。
        if store.hasData && capture(store: store, note: "恢复「\(meta.dateText)」之前", kind: .beforeRestore) == nil {
            lastError = "当前资料未能备份，已停止恢复。"; return false
        }
        do {
            try store.restoreSnapshotData(data)
            lastError = nil
            reload()
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func delete(_ meta: LocalBackupMeta) {
        try? fileManager.removeItem(at: metaURL(meta.id))
        let payload = directory().appendingPathComponent(meta.id + ".json")
        try? fileManager.removeItem(at: payload)
        reload()
    }

    /// 复制到临时目录并给一个可读文件名，供分享 / 存到文件 App。
    func shareURL(_ meta: LocalBackupMeta) -> URL? {
        guard let source = payloadURL(meta), let data = try? Data(contentsOf: source) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let name = "学习助手快照-\(formatter.string(from: meta.createdAt))-\(meta.kind.rawValue).json"
        let target = fileManager.temporaryDirectory.appendingPathComponent(name)
        do {
            try? fileManager.removeItem(at: target)
            try data.write(to: target, options: .atomic)
            return target
        } catch {
            return nil
        }
    }

    // MARK: - 清理

    /// 最多保留 40 份，且最近 3 份永不自动删除（包括刚创建的恢复前留档）。
    private func prune() {
        reload()
        guard entries.count > 40 else { return }
        for meta in entries.dropFirst(40) {
            try? fileManager.removeItem(at: metaURL(meta.id))
            try? fileManager.removeItem(at: directory().appendingPathComponent(meta.id + ".json"))
        }
        reload()
    }

    private static let idFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
}
