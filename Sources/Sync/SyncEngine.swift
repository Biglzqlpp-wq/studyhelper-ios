import Foundation
import Combine
import Network

/// 多候选地址同步引擎。
///
/// - 候选：可保存多条地址（历史局域网 IP + `fxerly.asia` 域名），启动时按顺序探测，
///   选第一个能通的；成功的地址自动置顶，下次优先用。
/// - 通道：只按 ping 结果判定，不用 Wi-Fi SSID（免费账号没有 Access WiFi information 能力）。
/// - 并发：`rev`/`baseRev` 乐观锁。冲突**绝不静默覆盖**，进「待处理」由用户选择。
/// - 离线：本地永远先写；MVP 以整份快照为单位补发，同一时刻只允许一个请求在飞。
@MainActor
final class SyncEngine: ObservableObject {
    enum Channel: String {
        case lan, wan, offline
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
        let version: Int
    }

    /// v2 实体同步接管后为 true：旧的整份 `/api/save` 必须停下，避免与新协议双写。
    /// 由 `SyncV2Engine` 在至少完成一轮同步后置位；v2 不可用（404/405）时保持 false。
    static var v2Authoritative = false

    var isV2Authoritative: Bool { Self.v2Authoritative }

    // MARK: - 对外状态

    @Published private(set) var channel: Channel = .offline
    @Published private(set) var state: SyncState = .idle
    @Published private(set) var lastSyncAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isWorking = false
    @Published private(set) var pendingConflict: ConflictBundle?
    @Published private(set) var retryCount = 0
    /// 当前实际走通的地址（空 = 离线）。
    @Published private(set) var activeAddress: String = ""
    /// 每个候选地址最近一次的探测结果，设置页逐条展示。
    @Published private(set) var probeResults: [String: ProbeResult] = [:]

    // MARK: - 设置（设置页直接绑定）

    /// 候选地址按优先级排列；顺序即探测顺序。
    @Published private(set) var candidates: [String] = [] { didSet { saveSettings() } }
    /// 探测路径默认 `api/ping`，留出配置口子：服务端换了健康检查路径时不用改 App。
    @Published var probePath: String = "api/ping" { didSet { saveSettings() } }

    // MARK: - 私有

    var currentSpace: String { store.spaceID }
    private let store: LocalStore
    /// 账号凭据来源。登录后跟账号 token，未登录回落到设置里手填的 token。
    private weak var auth: AuthStore?
    private var monitor: NWPathMonitor?
    private var nextRetryAt: Date?
    private var isLoadingSettings = true
    private var cancellables = Set<AnyCancellable>()

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let candidates = "fx.sync.candidates"
        static let probePath = "fx.sync.probePath"
        // 已成功推到 /api/sleep 的天，值形如 "7.2|2026/11/23 07:20:00"。
        static let sleepPushed = "fx.sync.sleepPushed"
        // 旧版本单地址配置，仅用于迁移。
        static let legacyLan = "fx.sync.lan"
        static let legacyWan = "fx.sync.wan"
        static let migrated8443 = "fx.sync.migrated8443"
    }

    /// 首次升级时没有候选列表的兜底：先给两条已知局域网地址，再给域名。
    /// 局域网地址只是「历史候选」，DHCP 变了就在设置里加新的、删旧的。
    /// 公网 443 尚未恢复时优先 8443，443 保留为回退。
    private static let seedCandidates = [
        "http://192.168.31.44:8000",
        "http://172.20.10.5:8000",
        "https://fxerly.asia:8443",
        "https://fxerly.asia"
    ]

    init(store: LocalStore) {
        self.store = store
        loadSettings()
        isLoadingSettings = false
        observeLocalChanges()
    }

    /// 任何本地写入（含健康导入、科目用时、词汇、任务）都自动补发一次。
    /// 300ms 合并连续写入；冲突未处理时不自动推送，避免覆盖用户待决策的改动。
    private func observeLocalChanges() {
        store.$dataVersion
            .dropFirst()
            .debounce(for: .seconds(0.3), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.pendingConflict == nil, !SyncEngine.v2Authoritative else { return }
                Task { @MainActor in
                    await self.syncNow(reason: "local-change")
                }
            }
            .store(in: &cancellables)
    }

    /// 与 AuthStore 互相注入（两者都要用到对方的通道/凭据）。
    func attach(auth: AuthStore) {
        self.auth = auth
    }

    // MARK: - 生命周期

    func bootstrap() async {
        startNetworkMonitor()
        await syncNow(reason: "launch")
    }

    /// 设置页改完地址后主动触发一次。
    func applySettingsAndSync() async {
        // v2 接管后旧引擎只保留地址探测，不再整份推送。
        guard !Self.v2Authoritative else { return }
        retryCount = 0
        nextRetryAt = nil
        await syncNow(reason: "settings")
    }

    // MARK: - 候选管理

    /// 返回 nil 表示添加成功，否则返回人话错误。
    @discardableResult
    func addCandidate(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "地址不能为空" }
        guard let canonical = Self.canonical(trimmed) else {
            return "地址格式不对：填 192.168.31.44:8000 或 https://fxerly.asia"
        }
        guard !candidates.contains(canonical) else { return "这个地址已经在列表里了" }
        candidates.append(canonical)
        return nil
    }

    func removeCandidate(_ raw: String) {
        candidates.removeAll { $0 == raw }
        probeResults[raw] = nil
        if activeAddress == raw {
            activeAddress = ""
            channel = .offline
        }
    }

    /// 手动置顶（设置页点「优先」时用）。
    func promoteCandidate(_ raw: String) {
        promote(raw)
    }

    // MARK: - 同步主流程

    private var spaceEpoch = 0
    private func stillHere(_ epoch: Int, _ space: String) -> Bool {
        spaceEpoch == epoch && space == store.spaceID && !Self.v2Authoritative && !Task.isCancelled
    }

    func syncNow(reason: String = "manual") async {
        // v2 可用后旧引擎只保留地址探测，不再整份推送。
        guard !Self.v2Authoritative else { return }
        guard !isWorking else { return }
        if reason != "manual", reason != "local-change", let nextRetryAt, nextRetryAt > Date() { return }

        isWorking = true
        state = .syncing
        defer { isWorking = false }

        let epoch = spaceEpoch, space = store.spaceID
        let pair = await resolveChannel()
        guard stillHere(epoch,space) else { return }
        guard let (resolved,client) = pair else {
            channel = .offline
            state = .offline(pending: store.isDirty)
            scheduleRetryIfNeeded()
            return
        }
        channel = resolved

        do {
            let meta = try await client.meta()
            guard stillHere(epoch,space) else { return }

            // 远端更新：本地干净就直接拉，本地有改动就先拉影子副本等确认。
            if meta.rev > store.rev {
                let version = store.dataVersion
                let remote = try await client.load()
                guard stillHere(epoch,space) else { return }
                let checked = try await client.meta()
                guard stillHere(epoch,space) else { return }
                guard checked.rev == meta.rev else { throw APIError.server("同步期间远端有新版本，将重新核对。") }
                if store.isDirty || version != store.dataVersion {
                    pendingConflict = ConflictBundle(data: remote, rev: meta.rev, detectedAt: Date(), version: store.dataVersion)
                    state = .conflict
                    lastError = nil
                    return
                }
                try store.applyRemote(data: remote, rev: meta.rev)
                // 拉下来的睡眠已在云端，不再回推，避免把网页端手填的记录覆盖掉。
                rememberPulledSleep()
                await completeSync(client)
                return
            }

            if store.isDirty {
                let submitted = store.dataVersion
                let payload = try store.snapshotData()
                let mutationId = saveMutationID(forRev: store.rev, dataVersion: store.dataVersion)
                let result = try await client.save(data: payload, baseRev: store.rev, mutationId: mutationId)
                guard stillHere(epoch,space) else { return }
                if result.ok {
                    clearSaveMutationID()
                    store.markSynced(rev: result.rev,submittedVersion:submitted)
                    if store.isDirty { scheduleNextWrite(epoch:epoch,space:space); return }
                    await completeSync(client)
                } else {
                    clearSaveMutationID()
                    // 推送期间远端又变了：不覆盖，拉影子副本。
                    let remote = try await client.load()
                    guard stillHere(epoch,space) else { return }
                    let checked = try await client.meta()
                    guard stillHere(epoch,space) else { return }
                    guard checked.rev == result.rev else { throw APIError.server("远端版本变化，正在重新核对。") }
                    pendingConflict = ConflictBundle(data: remote, rev: result.rev, detectedAt: Date(), version:store.dataVersion)
                    state = .conflict
                    lastError = nil
                }
            } else {
                await completeSync(client)
            }
        } catch {
            if stillHere(epoch,space) { handle(error) }
        }
    }

    private func scheduleNextWrite(epoch:Int,space:String) {
        state = .offline(pending:true)
        Task { @MainActor [weak self] in
            guard let self, self.stillHere(epoch,space), self.store.isDirty else { return }
            await self.syncNow(reason:"local-change")
        }
    }

    /// 主存档落定后补推睡眠：网页版数据页读的是 `/api/sleep`，
    /// 不推过去就会「iOS 本地有、网页端没有」。
    /// 按天做签名去重，只推新增或改过小时数的记录；失败不吞，交给 handle 显示并重试。
    private func completeSync(_ client: APIClient) async {
        let epoch = spaceEpoch, space = store.spaceID
        do {
            try await pushPendingSleep(client)
            guard stillHere(epoch,space) else { return }
            await LearningEventStore.shared.flushPending(using: client)
            guard stillHere(epoch,space) else { return }
            if store.isDirty { scheduleNextWrite(epoch:epoch,space:space); return }
            finishSuccess()
        } catch {
            if stillHere(epoch,space) { handle(error) }
        }
    }

    private func pushPendingSleep(_ client: APIClient) async throws {
        let epoch = spaceEpoch, space = store.spaceID
        let entries = store.sleepEntries()
        guard !entries.isEmpty else { return }

        let key = sleepPushedKey
        var pushed = (defaults.dictionary(forKey: key) as? [String: String]) ?? [:]
        var dirty = false
        for entry in entries {
            let signature = String(format: "%.1f|%@", entry.hours, entry.at ?? "")
            if pushed[entry.date] == signature { continue }
            try await client.pushSleep(date: entry.date, hours: entry.hours)
            guard stillHere(epoch,space) else { return }
            pushed[entry.date] = signature
            dirty = true
        }
        if dirty {
            defaults.set(pushed, forKey: key)
        }
    }

    /// 睡眠去重签名按账号空间分开记，A 推过的日期不会挡住 B。
    private var sleepPushedKey: String {
        Keys.sleepPushed + "." + store.spaceID
    }

    /// 刚应用完远端快照：把其中的睡眠记成「已推送」，避免回推覆盖网页端手填值。
    private func rememberPulledSleep() {
        let key = sleepPushedKey
        var pushed = (defaults.dictionary(forKey: key) as? [String: String]) ?? [:]
        for entry in store.sleepEntries() where pushed[entry.date] == nil {
            pushed[entry.date] = String(format: "%.1f|%@", entry.hours, entry.at ?? "")
        }
        defaults.set(pushed, forKey: key)
    }

    // MARK: - 冲突处理

    /// 「使用远端」：丢弃本地未推送改动（已保留上一份备份，可恢复）。
    func acceptRemote() {
        guard !Self.v2Authoritative else { return }
        guard let conflict = pendingConflict, !isWorking else { return }
        guard conflict.version == store.dataVersion else {
            lastError = "本机已有新内容，先重新同步并核对。"; return
        }
        do {
            try store.applyRemote(data: conflict.data, rev: conflict.rev)
            clearSaveMutationID()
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
        guard !Self.v2Authoritative else { return }
        guard let conflict = pendingConflict, !isWorking else { return }
        let epoch = spaceEpoch, space = store.spaceID, submitted = store.dataVersion
        isWorking = true
        defer { isWorking = false }
        let pair = await resolveChannel()
        guard stillHere(epoch,space), pendingConflict?.detectedAt == conflict.detectedAt else { return }
        guard submitted == store.dataVersion, submitted == conflict.version else {
            lastError = "本机已有新内容，先重新同步并核对。"; return
        }
        guard let (_,client) = pair else { state = .offline(pending:true); return }
        do {
            let payload = try store.snapshotData()
            let mutationId = saveMutationID(forRev: conflict.rev, dataVersion: store.dataVersion)
            let result = try await client.save(data: payload, baseRev: conflict.rev, mutationId: mutationId)
            guard stillHere(epoch,space) else { return }
            if result.ok {
                clearSaveMutationID()
                store.markSynced(rev: result.rev,submittedVersion:submitted)
                pendingConflict = nil
                if store.isDirty { scheduleNextWrite(epoch:epoch,space:space); return }
                lastError = nil
                await completeSync(client)
            } else {
                clearSaveMutationID()
                pendingConflict = nil
                lastError = "远端已更新，重新拉取后再选择。"
                scheduleNextWrite(epoch:epoch,space:space)
            }
        } catch {
            if stillHere(epoch,space) { handle(error) }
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

    /// 账号/空间切换：清掉上一个空间的冲突、错误与重试，避免把 A 的远端快照确认到 B。
    func resetAfterSpaceSwitch() {
        spaceEpoch &+= 1
        pendingConflict = nil
        lastError = nil
        retryCount = 0
        nextRetryAt = nil
        state = store.isDirty ? .offline(pending: true) : .idle
    }

    // MARK: - 保存幂等键

    private var saveMutationKey: String { "fx.sync.saveMutation." + store.spaceID }

    private func saveMutationID(forRev rev: Int, dataVersion: Int) -> String {
        let fingerprint = "\(rev)|\(dataVersion)"
        if let saved = defaults.string(forKey: saveMutationKey) {
            let parts = saved.split(separator: "|", maxSplits: 2).map(String.init)
            if parts.count == 3, parts[0] + "|" + parts[1] == fingerprint, !parts[2].isEmpty {
                return parts[2]
            }
        }
        let fresh = UUID().uuidString.lowercased()
        defaults.set("\(fingerprint)|\(fresh)", forKey: saveMutationKey)
        return fresh
    }

    private func clearSaveMutationID() {
        defaults.removeObject(forKey: saveMutationKey)
    }

    // MARK: - 通道

    /// 给试卷工坊等独立业务接口复用：返回当前可用的客户端。
    /// 已有通道先探活；失效时回落到按候选顺序重新探测，避免地址过期后一直失败。
    func activeClient() async -> APIClient? {
        if !activeAddress.isEmpty, let url = Self.normalizeBase(activeAddress) {
            let client = makeClient(url)
            if await client.ping() { return client }
        }
        guard let pair = await resolveChannel() else { return nil }
        return pair.1
    }

    /// 按候选顺序逐个探测，第一个通的就是本次通道。
    private func resolveChannel() async -> (Channel, APIClient)? {
        guard !candidates.isEmpty else {
            activeAddress = ""
            channel = .offline
            return nil
        }
        for raw in candidates {
            guard let client = await probeCandidate(raw), let url = Self.normalizeBase(raw) else {
                continue
            }
            activeAddress = raw
            channel = Self.isLocal(url) ? .lan : .wan
            promote(raw)
            return (channel, client)
        }
        activeAddress = ""
        channel = .offline
        return nil
    }

    /// 只探测、不拉数据。「测试连接」会跑完所有候选并保留每一条结果。
    func probeAll() async {
        guard !candidates.isEmpty else {
            probeResults = [:]
            activeAddress = ""
            channel = .offline
            return
        }
        isWorking = true
        defer { isWorking = false }

        var results: [String: ProbeResult] = [:]
        for raw in candidates {
            guard let url = Self.normalizeBase(raw) else {
                results[raw] = .failed(.invalidURL, 0)
                continue
            }
            results[raw] = await makeClient(url).probe(timeout: 3)
        }
        probeResults = results

        if let firstOK = candidates.first(where: { results[$0]?.ok == true }),
           let url = Self.normalizeBase(firstOK) {
            activeAddress = firstOK
            channel = Self.isLocal(url) ? .lan : .wan
            promote(firstOK)
        } else {
            activeAddress = ""
            channel = .offline
        }
    }

    private func probeCandidate(_ raw: String) async -> APIClient? {
        guard let url = Self.normalizeBase(raw) else {
            probeResults[raw] = .failed(.invalidURL, 0)
            return nil
        }
        let client = makeClient(url)
        let result = await client.probe(timeout: 3)
        probeResults[raw] = result
        return result.ok ? client : nil
    }

    func makeClient(_ url: URL) -> APIClient {
        let path = probePath.trimmingCharacters(in: .whitespacesAndNewlines)
        return APIClient(baseURL: url,
                         user: auth?.effectiveUser ?? store.user,
                         token: auth?.effectiveToken,
                         probePath: path.isEmpty ? "api/ping" : path)
    }

    /// 登录/注册用：只解析通道，不要求已有凭据。
    func authClient() async -> APIClient? {
        await activeClient()
    }

    /// 识图 → 题库：复用同一条通道解析与 token，避免另造一套地址选择。
    /// 返回 nil 表示当前所有候选地址都不可达。
    func examEndpoint() async -> (baseURL: URL, user: String, token: String)? {
        guard let (_, client) = await resolveChannel() else { return nil }
        return (client.baseURL, auth?.effectiveUser ?? store.user, auth?.effectiveToken ?? "")
    }

    /// 问 AI：与识图题库共用同一条地址选择与 token，不另造连接策略。
    func chatEndpoint() async -> (baseURL: URL, user: String, token: String)? {
        await examEndpoint()
    }

    private func promote(_ raw: String) {
        guard let index = candidates.firstIndex(of: raw), index > 0 else { return }
        var copy = candidates
        copy.remove(at: index)
        copy.insert(raw, at: 0)
        candidates = copy
    }

    /// 允许只填 `192.168.31.44:8000`：有端口/IP 走 http，纯域名默认 https。
    static func normalizeBase(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let text: String
        if trimmed.contains("://") {
            text = trimmed
        } else if looksLikeIPv4(trimmed) || trimmed.contains(":") {
            text = "http://" + trimmed
        } else if trimmed.contains(".") {
            text = "https://" + trimmed
        } else {
            text = "http://" + trimmed
        }
        guard let url = URL(string: text), url.host != nil else { return nil }
        return url
    }

    static func canonical(_ raw: String) -> String? {
        guard let url = normalizeBase(raw) else { return nil }
        var text = url.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    private static func looksLikeIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { Int($0) != nil }
    }

    static func isLocal(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host == "localhost" || host.hasSuffix(".local") || host.hasPrefix("127.") { return true }
        if host.hasPrefix("10.") || host.hasPrefix("192.168.") { return true }
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count == 4, let second = Int(parts[1]), (16...31).contains(second) { return true }
        }
        return false
    }

    private static func dedupe(_ list: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in list where !seen.contains(item) {
            seen.insert(item)
            result.append(item)
        }
        return result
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
        if let saved = defaults.stringArray(forKey: Keys.candidates), !saved.isEmpty {
            candidates = Self.dedupe(saved)
            migratePublicEndpointIfNeeded()
        } else {
            var seeded: [String] = []
            // 迁移旧版单地址：只保留用户真正改过的，跳过出厂占位值。
            if let old = defaults.string(forKey: Keys.legacyLan),
               !old.trimmingCharacters(in: .whitespaces).isEmpty,
               old != "http://192.168.1.10:8000",
               let value = Self.canonical(old) {
                seeded.append(value)
            }
            if let oldWan = defaults.string(forKey: Keys.legacyWan),
               !oldWan.trimmingCharacters(in: .whitespaces).isEmpty,
               let value = Self.canonical(oldWan) {
                seeded.append(value)
            }
            seeded.append(contentsOf: Self.seedCandidates)
            candidates = Self.dedupe(seeded)
            defaults.set(true, forKey: Keys.migrated8443)
        }
        // 加载期间的 didSet 不会落盘；这里持久化一次性 8443 迁移结果。
        defaults.set(candidates, forKey: Keys.candidates)
        if let saved = defaults.string(forKey: Keys.probePath), !saved.isEmpty {
            probePath = saved
        }
    }

    /// 老用户只保存过 https://fxerly.asia 时，在其前面补上当前可用的 8443。
    /// 只迁移一次，避免用户主动删除 8443 后又被自动加回。
    private func migratePublicEndpointIfNeeded() {
        guard !defaults.bool(forKey: Keys.migrated8443),
              let fallbackIndex = candidates.firstIndex(of: "https://fxerly.asia") else { return }
        let preferred = "https://fxerly.asia:8443"
        if !candidates.contains(preferred) {
            candidates.insert(preferred, at: fallbackIndex)
        }
        defaults.set(true, forKey: Keys.migrated8443)
    }

    private func saveSettings() {
        guard !isLoadingSettings else { return }
        defaults.set(candidates, forKey: Keys.candidates)
        defaults.set(probePath, forKey: Keys.probePath)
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
            let base = pending ? "离线 · 有改动待同步" : "离线"
            if let reason = offlineReason { return "\(base) · \(reason)" }
            return base
        case .conflict:
            return "有更新待确认"
        case .failed(let message):
            return "同步失败：\(message)"
        }
    }

    var channelText: String {
        switch channel {
        case .lan: return activeAddress.isEmpty ? "局域网" : "局域网 · \(hostLabel(activeAddress))"
        case .wan: return activeAddress.isEmpty ? "公网" : "公网 · \(hostLabel(activeAddress))"
        case .offline: return "离线"
        }
    }

    /// 离线时给一句「为什么 + 怎么修」，直接展示在状态卡上。
    var diagnosticAdvice: String? {
        guard channel == .offline || isFailed else { return nil }
        guard !candidates.isEmpty else {
            return "还没有同步地址。到 设置 → 同步地址 添加一条局域网 IP 或 https://fxerly.asia。"
        }
        let failures = candidates.compactMap { raw -> (String, ProbeFailure)? in
            guard let result = probeResults[raw], !result.ok, let failure = result.failure else { return nil }
            return (raw, failure)
        }
        if let first = failures.first {
            if failures.count == candidates.count {
                return "\(candidates.count) 个候选地址都不可达。以 \(first.0) 为例：\(first.1.title)。\(first.1.advice)"
            }
            return "\(first.0)：\(first.1.title)。\(first.1.advice)"
        }
        return "所有候选地址都不可达。检查手机与电脑是否同一网络、8000 端口与防火墙。"
    }

    /// 设置页逐条展示，未探测的也写清楚。
    var diagnosticLines: [String] {
        guard !candidates.isEmpty else { return ["还没有候选地址"] }
        return candidates.map { raw in
            let message = probeResults[raw]?.message ?? "未探测"
            return "\(hostLabel(raw))：\(message)"
        }
    }

    private var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    private var offlineReason: String? {
        if candidates.isEmpty { return "没有候选地址" }
        if let first = candidates.first(where: { probeResults[$0]?.ok == false }),
           let failure = probeResults[first]?.failure {
            return failure.title
        }
        return nil
    }

    private func hostLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.normalizeBase(trimmed) else { return trimmed.isEmpty ? "未填写" : trimmed }
        return (url.host ?? trimmed) + (url.port.map { ":\($0)" } ?? "")
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}
