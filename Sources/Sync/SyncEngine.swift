import Foundation
import Combine
import Network

/// 双通道同步引擎。
///
/// - 通道：局域网 `http://<IP>:8000` 优先，失败切公网 `https://fxerly.asia`；
///   不用 Wi-Fi SSID 判断（免费账号没有 Access WiFi information 能力），只用 `/api/ping` 探测。
/// - 并发：`rev`/`baseRev` 乐观锁。冲突**绝不静默覆盖**，进「待处理」由用户选择。
/// - 离线：本地永远先写；MVP 以整份快照为单位补发，同一时刻只允许一个请求在飞。
@MainActor
final class SyncEngine: ObservableObject {
    enum Channel: String {
        case lan, wan, offline
    }

    enum Mode: String, CaseIterable, Identifiable {
        case auto, lanOnly, wanOnly
        var id: String { rawValue }
        var title: String {
            switch self {
            case .auto: return "自动（先局域网，再公网）"
            case .lanOnly: return "仅局域网"
            case .wanOnly: return "仅公网"
            }
        }
    }

    enum SyncState: Equatable {
        case idle
        case syncing
        case offline(pending: Bool)
        case conflict
        case failed(String)
    }

    struct ConflictBundle {
        let data: Data
        let rev: Int
        let detectedAt: Date
    }

    // MARK: - 对外状态

    @Published private(set) var channel: Channel = .offline
    @Published private(set) var state: SyncState = .idle
    @Published private(set) var lastSyncAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isWorking = false
    @Published private(set) var pendingConflict: ConflictBundle?
    @Published private(set) var retryCount = 0

    // MARK: - 设置（设置页直接绑定）

    @Published var mode: Mode = .auto { didSet { saveSettings() } }
    @Published var lanBase: String = "http://192.168.1.10:8000" { didSet { saveSettings() } }
    @Published var wanBase: String = "https://fxerly.asia" { didSet { saveSettings() } }
    /// D4 已拍板：服务端加 token 前公网通道保持关闭。默认 false，需在设置里手动打开。
    @Published var wanEnabled: Bool = false { didSet { saveSettings() } }
    @Published var token: String = "" {
        didSet {
            guard !isLoadingSettings else { return }
            tokenStore.save(token)
        }
    }

    // MARK: - 私有

    private let store: LocalStore
    private let tokenStore = TokenStore()
    private var monitor: NWPathMonitor?
    private var nextRetryAt: Date?
    private var isLoadingSettings = true

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let mode = "fx.sync.mode"
        static let lan = "fx.sync.lan"
        static let wan = "fx.sync.wan"
        static let wanEnabled = "fx.sync.wan.enabled"
    }

    init(store: LocalStore) {
        self.store = store
        loadSettings()
        isLoadingSettings = false
        token = tokenStore.ensure()
    }

    // MARK: - 生命周期

    func bootstrap() async {
        startNetworkMonitor()
        await syncNow(reason: "launch")
    }

    /// 设置页改完地址后主动触发一次。
    func applySettingsAndSync() async {
        retryCount = 0
        nextRetryAt = nil
        await syncNow(reason: "settings")
    }

    // MARK: - 同步主流程

    func syncNow(reason: String = "manual") async {
        guard !isWorking else { return }
        if reason != "manual", let nextRetryAt, nextRetryAt > Date() { return }

        isWorking = true
        state = .syncing
        defer { isWorking = false }

        guard let (resolved, client) = await resolveChannel() else {
            channel = .offline
            state = .offline(pending: store.isDirty)
            scheduleRetryIfNeeded()
            return
        }
        channel = resolved

        do {
            let meta = try await client.meta()

            // 远端更新：本地干净就直接拉，本地有改动就先拉影子副本等确认。
            if meta.rev > store.rev {
                if store.isDirty {
                    let remote = try await client.load()
                    pendingConflict = ConflictBundle(data: remote, rev: meta.rev, detectedAt: Date())
                    state = .conflict
                    lastError = nil
                    return
                }
                let remote = try await client.load()
                try store.applyRemote(data: remote, rev: meta.rev)
                finishSuccess()
                return
            }

            if store.isDirty {
                let payload = try store.snapshotData()
                let result = try await client.save(data: payload, baseRev: store.rev)
                if result.ok {
                    store.markSynced(rev: result.rev)
                    finishSuccess()
                } else {
                    // 推送期间远端又变了：不覆盖，拉影子副本。
                    let remote = (try? await client.load()) ?? Data()
                    pendingConflict = ConflictBundle(data: remote, rev: result.rev, detectedAt: Date())
                    state = .conflict
                    lastError = nil
                }
            } else {
                finishSuccess()
            }
        } catch {
            handle(error)
        }
    }

    // MARK: - 冲突处理

    /// 「使用远端」：丢弃本地未推送改动（已保留上一份备份，可恢复）。
    func acceptRemote() {
        guard let conflict = pendingConflict else { return }
        do {
            try store.applyRemote(data: conflict.data, rev: conflict.rev)
            pendingConflict = nil
            lastError = nil
            finishSuccess()
        } catch {
            lastError = error.localizedDescription
            state = .failed(error.localizedDescription)
        }
    }

    /// 「保留本地」：以远端 rev 为 base 再推一次，覆盖远端。用户明确点击才会走这里。
    func keepLocal() async {
        guard let conflict = pendingConflict else { return }
        guard let (_, client) = await resolveChannel() else {
            state = .offline(pending: true)
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let payload = try store.snapshotData()
            let result = try await client.save(data: payload, baseRev: conflict.rev)
            if result.ok {
                store.markSynced(rev: result.rev)
                pendingConflict = nil
                lastError = nil
                finishSuccess()
            } else {
                pendingConflict = ConflictBundle(data: conflict.data, rev: result.rev, detectedAt: Date())
                state = .conflict
            }
        } catch {
            handle(error)
        }
    }

    /// 「稍后处理」：保留冲突标记，顶栏常驻提示。
    func keepForLater() {
        state = .conflict
    }

    func discardConflict() {
        pendingConflict = nil
        state = store.isDirty ? .offline(pending: true) : .idle
    }

    // MARK: - 通道

    private func resolveChannel() async -> (Channel, APIClient)? {
        switch mode {
        case .lanOnly:
            return await probe(lanBase, channel: .lan)
        case .wanOnly:
            guard wanEnabled else { return nil }
            return await probe(wanBase, channel: .wan)
        case .auto:
            if let lan = await probe(lanBase, channel: .lan) { return lan }
            guard wanEnabled else { return nil }
            if let wan = await probe(wanBase, channel: .wan) { return wan }
            return nil
        }
    }

    private func probe(_ base: String, channel: Channel) async -> (Channel, APIClient)? {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              url.scheme != nil else { return nil }
        let client = APIClient(baseURL: url, user: store.user, token: token)
        return await client.ping() ? (channel, client) : nil
    }

    // MARK: - 结果与重试

    private func finishSuccess() {
        lastSyncAt = Date()
        lastError = nil
        retryCount = 0
        nextRetryAt = nil
        state = .idle
    }

    private func handle(_ error: Error) {
        lastError = error.localizedDescription

        // 401/403 不是网络抖动，重试没有意义，直接停下等用户改配置。
        if let apiError = error as? APIError {
            switch apiError {
            case .unauthorized, .forbidden, .badURL, .badPayload:
                retryCount = 0
                nextRetryAt = nil
                state = .failed(apiError.localizedDescription)
                return
            default:
                break
            }
        }

        retryCount += 1
        state = .failed(error.localizedDescription)
        scheduleRetryIfNeeded()
    }

    private func scheduleRetryIfNeeded() {
        guard retryCount > 0, nextRetryAt == nil else { return }
        let delays: [TimeInterval] = [5, 15, 60, 300, 900]
        let delay = delays[min(retryCount - 1, delays.count - 1)]
        nextRetryAt = Date().addingTimeInterval(delay)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self else { return }
            self.nextRetryAt = nil
            await self.syncNow(reason: "retry")
        }
    }

    private func startNetworkMonitor() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                await self?.syncNow(reason: "network")
            }
        }
        monitor.start(queue: DispatchQueue(label: "asia.fxerly.sync.network"))
        self.monitor = monitor
    }

    // MARK: - 设置持久化

    private func loadSettings() {
        if let raw = defaults.string(forKey: Keys.mode), let saved = Mode(rawValue: raw) {
            mode = saved
        }
        if let saved = defaults.string(forKey: Keys.lan), !saved.isEmpty { lanBase = saved }
        if let saved = defaults.string(forKey: Keys.wan), !saved.isEmpty { wanBase = saved }
        wanEnabled = defaults.bool(forKey: Keys.wanEnabled)   // 未写入时默认 false
    }

    private func saveSettings() {
        guard !isLoadingSettings else { return }
        defaults.set(mode.rawValue, forKey: Keys.mode)
        defaults.set(lanBase, forKey: Keys.lan)
        defaults.set(wanBase, forKey: Keys.wan)
        defaults.set(wanEnabled, forKey: Keys.wanEnabled)
    }

    // MARK: - 展示辅助

    var statusText: String {
        switch state {
        case .idle:
            if let lastSyncAt {
                return "已同步 · \(Self.timeFormatter.string(from: lastSyncAt))"
            }
            return "尚未同步"
        case .syncing:
            return "同步中…"
        case .offline(let pending):
            return pending ? "离线 · 有改动待同步" : "离线"
        case .conflict:
            return "有更新待确认"
        case .failed(let message):
            return "同步失败：\(message)"
        }
    }

    var channelText: String {
        switch channel {
        case .lan: return "局域网"
        case .wan: return "公网"
        case .offline: return "离线"
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}
