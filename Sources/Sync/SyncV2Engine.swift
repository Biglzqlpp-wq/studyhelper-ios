import Foundation
import Combine
import Network

/// 双端同步 v2 的状态机。
///
/// 路线：
/// - `relay`：本机 + 云端逐端点同步，App 是合并点；
/// - `tunnel`：只连云端隧道端点，数据只有一份；
/// - `auto`：优先隧道，隧道不可用回落手机中转。
///
/// 关键点：
/// - 每个端点独立保存 cursor、baseline（含该端点最后一次 ver）；
/// - 中转模式按端点顺序一轮一轮合并，不做跨端点 seq 比较；
/// - 冲突以账号优先级 / 冲突中心为最高优先级，并写审计；
/// - 服务端存档损坏（32768 截断等）时只读，禁用推送，不尝试修复。
@MainActor
final class SyncV2Engine: ObservableObject {

    // MARK: - 对外类型

    enum Route: String, Equatable {
        case offline, local, cloud, tunnel

        var title: String {
            switch self {
            case .offline: return "离线"
            case .local: return "本机"
            case .cloud: return "云端"
            case .tunnel: return "隧道"
            }
        }
    }

    enum Phase: Equatable {
        case idle
        case syncing
        case switching
        case offline
        case conflict
        case failed(String)
    }

    enum ConflictWinner: String {
        case local
        case cloud
    }

    struct Endpoint: Equatable {
        let raw: String
        let url: URL
        let role: SyncEndpointRole
        let writable: Bool

        var id: String { url.absoluteString }
    }

    struct BaselineEntry: Codable, Equatable {
        var hash: String
        var ver: Int
        var updatedAt: String
    }

    struct QueuedOp: Codable, Equatable {
        var endpointID: String
        var op: SyncPushOp
    }

    // MARK: - 对外状态

    @Published private(set) var available = false
    @Published private(set) var writable = true
    @Published private(set) var mode: SyncRouteMode = .auto {
        didSet { if !isLoadingState { saveRoute() } }
    }
    @Published private(set) var priority: SyncPriority = .auto {
        didSet { if !isLoadingState { savePriority() } }
    }
    @Published private(set) var effectiveRoute: Route = .offline
    @Published private(set) var state: Phase = .idle
    @Published private(set) var lastError: String?
    @Published private(set) var lastSyncAt: Date?
    @Published private(set) var conflicts: [SyncConflict] = []
    @Published private(set) var pendingCount = 0
    @Published private(set) var isSwitching = false
    @Published private(set) var auditEntries: [SyncAuditEntry] = []

    let assets: AssetTransferQueue

    // MARK: - 私有

    private let store: LocalStore
    private let sync: SyncEngine
    private weak var auth: AuthStore?

    private let defaults = UserDefaults.standard
    private var cancellables = Set<AnyCancellable>()

    /// endpointID -> 该端点已拉到的全局 seq。
    private var cursors: [String: Int] = [:]
    /// endpointID -> key -> 最后一次与该端点同步后的状态。
    private var baseline: [String: [String: BaselineEntry]] = [:]
    /// 推送失败、等待重试的 op（带目标端点）。
    private var queue: [QueuedOp] = []

    private var isWorking = false
    private var bootstrapping = false
    private var isLoadingState = true

    private var isApplyingRemote = false
    /// 回填远端时主存档会自增 dataVersion；用它吃掉这一次本地变更通知。
    private var suppressLocalChange = false
    private var pendingLocalChange = false
    private var retryCount = 0
    private var nextRetryAt: Date?

    /// 空间切换代数：切换后旧同步任务在每个 await 后自检并退出，避免把旧账号的基线写进新空间。
    private var spaceEpoch = 0
    /// 切换空间时仍有同步在跑：等它退出后再补一次 bootstrap。
    private var pendingSpaceBootstrap = false
    /// key -> 本地最近一次被观察到改动的时间；LWW 只信这个，不再拿基线时间冒充本地时间。
    private var localChangedAt: [String: String] = [:]
    private var monitor: NWPathMonitor?

    /// 旧同步任务在空间切换后用它主动退出，不进入失败/重试流程。
    private enum SyncAbort: Error { case spaceChanged }

    private enum Keys {
        static let route = "fx.sync.v2.route"
        static let priority = "fx.sync.v2.priority"
        static let cursors = "fx.sync.v2.cursors"
        static let baseline = "fx.sync.v2.baseline"
        static let queue = "fx.sync.v2.queue"
        static let conflicts = "fx.sync.v2.conflicts"
        static let audit = "fx.sync.v2.audit"
        static let localChangedAt = "fx.sync.v2.localChangedAt"
    }

    init(store: LocalStore, sync: SyncEngine, auth: AuthStore?) {
        self.store = store
        self.sync = sync
        self.auth = auth
        self.assets = AssetTransferQueue()
        loadState()
        assets.configure(spaceID: store.spaceID)
        observeLocalChanges()
        observeSpaceChange()
        startNetworkMonitor()
    }

    // MARK: - 生命周期

    func bootstrap() async {
        guard !bootstrapping else { return }
        bootstrapping = true
        defer { bootstrapping = false }

        await probeAvailability()
        guard available else {
            effectiveRoute = .offline
            state = .offline
            // v2 不可用时必须把旧整份同步放回来，避免服务端降级后彻底不同步。
            SyncEngine.v2Authoritative = false
            // 冷启动网络抖动时不能就此放弃：退避后重试，避免整份同步长期顶替 v2。
            retryCount += 1
            scheduleRetryIfNeeded()
            return
        }
        await syncNow(reason: "launch")
    }

    func retryNow() async {
        retryCount = 0
        nextRetryAt = nil
        await syncNow(reason: "manual")
    }

    func setPriority(_ value: SyncPriority) {
        guard value != priority else { return }
        priority = value
        Task { await self.pushPriority(value) }
    }

    func setMode(_ value: SyncRouteMode) {
        guard value != mode else { return }
        mode = value
    }

    // MARK: - 路线文案

    var routeText: String {
        switch effectiveRoute {
        case .offline: return "离线"
        case .tunnel: return "隧道"
        case .local: return "手机中转 · 局域网"
        case .cloud: return "手机中转 · 云端"
        }
    }

    var statusText: String {
        if !available { return "双端同步未启用（服务端没有 /api/sync）" }
        switch state {
        case .idle:
            if !writable { return "只读：服务端存档不可写" }
            if let lastSyncAt { return "已同步 · \(Self.timeFormatter.string(from: lastSyncAt))" }
            return "尚未同步"
        case .syncing:
            return "同步中…"
        case .switching:
            return "正在切换路线并对账…"
        case .offline:
            return pendingCount > 0 ? "离线 · \(pendingCount) 条待发" : "离线"
        case .conflict:
            return "\(conflicts.count) 条冲突待处理"
        case .failed(let message):
            return "同步失败：\(message)"
        }
    }

    // MARK: - 同步主流程

    func syncNow(reason: String = "manual") async {
        guard !isSwitching else { return }
        guard !isWorking else {
            if reason == "local-change" { pendingLocalChange = true }
            return
        }
        if reason != "manual", reason != "local-change", reason != "space",
           let nextRetryAt, nextRetryAt > Date() {
            return
        }

        let epoch = spaceEpoch
        isWorking = true
        state = .syncing
        defer {
            isWorking = false
            // 空间在同步期间切换过：旧任务退出后补跑新空间的 bootstrap。
            if pendingSpaceBootstrap {
                pendingSpaceBootstrap = false
                Task { await self.bootstrap() }
            }
        }

        if !available { await probeAvailability() }
        guard available else {
            effectiveRoute = .offline
            state = .offline
            SyncEngine.v2Authoritative = false
            scheduleRetryIfNeeded()
            return
        }

        let reachable = await probeReachable()
        let targets = selectEndpoints(from: reachable, mode: mode)
        guard !targets.isEmpty else {
            effectiveRoute = .offline
            state = .offline
            lastError = "当前路线没有可达端点"
            retryCount += 1
            scheduleRetryIfNeeded()
            return
        }
        updateEffectiveRoute(targets, mode: mode)

        do {
            try await flushQueue(for: targets, epoch: epoch)
            try await syncRound(targets, epoch: epoch)
            // 中转模式：后一轮可能把某个端点的改动合进本地，需要再推回另一个端点。
            if targets.count > 1 { try await syncRound(targets, epoch: epoch) }
            finishSuccess()
        } catch {
            handle(error)
        }
    }

    private func syncRound(_ targets: [Endpoint], epoch: Int) async throws {
        for endpoint in targets {
            try await syncEndpoint(endpoint, fullPull: false, epoch: epoch)
        }
    }

    // MARK: - 切换握手（方案 4.2）

    func switchRoute(to target: SyncRouteMode) async {
        guard !isWorking else { return }
        let epoch = spaceEpoch
        let previousRoute = effectiveRoute
        isWorking = true
        isSwitching = true
        state = .switching
        let previousMode = mode
        defer {
            isWorking = false
            isSwitching = false
            if pendingSpaceBootstrap {
                pendingSpaceBootstrap = false
                Task { await self.bootstrap() }
            }
        }

        await probeAvailability()
        guard available else {
            // 协议不可用时不改路线，避免 UI 显示已切换但实际无法同步。
            effectiveRoute = previousRoute
            state = .offline
            lastError = "双端同步协议不可用，暂时不能切换路线"
            SyncEngine.v2Authoritative = false
            return
        }

        do {
            let reachable = await probeReachable()
            try checkEpoch(epoch)
            guard !reachable.isEmpty else {
                throw APIError.server("没有可达端点，等网络恢复后再切换")
            }

            // 1. 停写由 isSwitching 保证；2. 先把当前路线的待发/未推完的改动推干净。
            let previousTargets = selectEndpoints(from: reachable, mode: previousMode)
            for endpoint in previousTargets {
                try await syncEndpoint(endpoint, fullPull: false, epoch: epoch)
            }

            // 3/4. 全量拉取所有可达端点，按端点顺序合并进本地。
            let targets = selectEndpoints(from: reachable, mode: target)
            guard !targets.isEmpty else {
                throw APIError.server(target == .tunnel ? "隧道端点不可达，已保留本地数据" : "目标路线不可达")
            }
            updateEffectiveRoute(targets, mode: target)
            for endpoint in reachable {
                try await syncEndpoint(endpoint, fullPull: true, epoch: epoch)
            }

            // 5. 把合并后的本地推回所有可达端点，确保两边收敛。
            for endpoint in reachable {
                try await syncEndpoint(endpoint, fullPull: false, epoch: epoch)
            }

            // 6. 全部成功后才提交路线并保存；中途失败保持原路线。
            mode = target
            saveState()
            // 7. 退出 switching（defer），恢复推送。
            finishSuccess()
        } catch is SyncAbort {
            // 空间已切换：保持安静，交给新空间的 bootstrap。
            state = .idle
        } catch {
            effectiveRoute = previousRoute
            handle(error)
        }
    }

    // MARK: - 单端点同步

    private func syncEndpoint(_ endpoint: Endpoint, fullPull: Bool, epoch: Int) async throws {
        let startVersion = store.dataVersion
        let originalRoot = try currentRoot()
        // 防误删：本地如果是空存档（例如刚换空间、读取失败），绝不允许向服务端推墓碑。
        if originalRoot.isEmpty, !(baseline[endpoint.id] ?? [:]).isEmpty {
            throw APIError.server("本地存档为空，已阻止向服务端推送删除")
        }
        let localEntities = SyncEntityCodec.split(root: originalRoot)
        var workingRoot = originalRoot
        var epBaseline = baseline[endpoint.id] ?? [:]
        var remoteChanges: [String: SyncEntity] = [:]
        var cursor = fullPull ? 0 : (cursors[endpoint.id] ?? 0)
        var more = true
        var pages = 0

        while more && pages < 200 {
            let page = try await makeClient(endpoint.url).changes(since: cursor, limit: 500)
            try checkEpoch(epoch)
            if page.ok == false { throw APIError.server(page.error ?? "增量拉取失败") }
            for entity in page.changes {
                remoteChanges[entity.key] = entity
                // 记录该端点在这个 key 上的最新版本。
                let old = epBaseline[entity.key]
                if old == nil || entity.ver >= (old?.ver ?? 0) {
                    epBaseline[entity.key] = BaselineEntry(hash: old?.hash ?? "",
                                                           ver: entity.ver,
                                                           updatedAt: entity.updatedAt ?? old?.updatedAt ?? SyncTime.stamp())
                }
            }
            cursor = page.cursor
            more = page.more
            pages += 1
        }

        try checkEpoch(epoch)
        guard !more else { throw APIError.server("同步页数超限，已暂停写回。") }
        let stamp = SyncTime.stamp()

        // 记录本地改动时间（首次观察到差异时盖章），LWW 只信这个时间。
        for (key, entity) in localEntities {
            if baseline[endpoint.id]?[key]?.hash == entity.hash {
                localChangedAt.removeValue(forKey: key)
            } else if localChangedAt[key] == nil {
                localChangedAt[key] = stamp
            }
        }

        var ops: [SyncPushOp] = []
        var newConflicts: [SyncConflict] = []
        var audits: [SyncAuditEntry] = []
        var appliedKeys = Set<String>()

        // 先把服务端已有的冲突拉进来，保证“另一端推上来的冲突”也能在 App 里看到。
        // 拉取失败时不清理本地列表，避免网络抖动把待处理项误删。
        if let fetched = try? await makeClient(endpoint.url).conflicts() {
            try checkEpoch(epoch)
            // 只清理“服务端已确认存在”的旧冲突；本地刚判出来、还没推上去的冲突要保留。
            conflicts.removeAll { $0.source == endpoint.id && $0.serverId != nil }
            for conflict in fetched {
                var copy = conflict
                copy.source = endpoint.id
                newConflicts.append(copy)
            }
        }

        try checkEpoch(epoch)
        for key in remoteChanges.keys.sorted() {
            guard let remote = remoteChanges[key] else { continue }
            let local = localEntities[key]
            let base = baseline[endpoint.id]?[key]
            let remoteHash = remote.deleted ? "" : remote.data.stableHash

            if remote.deleted {
                if let local {
                    if base?.hash == local.hash {
                        // 本机没改：接受云端删除。
                        workingRoot = applyEntity(remote, to: workingRoot)
                        epBaseline[key] = BaselineEntry(hash: "", ver: remote.ver, updatedAt: remote.updatedAt ?? stamp)
                    } else {
                        switch priority {
                        case .cloud:
                            workingRoot = applyEntity(remote, to: workingRoot)
                            epBaseline[key] = BaselineEntry(hash: "", ver: remote.ver, updatedAt: remote.updatedAt ?? stamp)
                            audits.append(makeAudit(key: key, rule: "manual-cloud", winner: "cloud",
                                                    from: remote.ver, to: remote.ver,
                                                    note: "账号优先级：云端删除生效", stamp: stamp))
                        case .local, .auto:
                            ops.append(makeOp(key: key, baseVer: remote.ver, deleted: false, data: local.data,
                                              force: true, resolution: "delete-vs-edit"))
                            audits.append(makeAudit(key: key, rule: "delete-vs-edit", winner: "local",
                                                    from: remote.ver, to: remote.ver + 1,
                                                    note: "云端删除，本机有改动，保留本机", stamp: stamp))
                        }
                    }
                } else {
                    epBaseline[key] = BaselineEntry(hash: "", ver: remote.ver, updatedAt: remote.updatedAt ?? stamp)
                }
                continue
            }

            guard let local else {
                if let base, !base.hash.isEmpty {
                    // 本机删了、云端改了：编辑胜出，采用云端。
                    workingRoot = applyEntity(remote, to: workingRoot)
                    epBaseline[key] = BaselineEntry(hash: remoteHash, ver: remote.ver, updatedAt: remote.updatedAt ?? stamp)
                    audits.append(makeAudit(key: key, rule: "edit-vs-delete", winner: "cloud",
                                            from: remote.ver, to: remote.ver,
                                            note: "本机已删除，云端有编辑，保留云端", stamp: stamp))
                } else if let base, base.hash.isEmpty {
                    ops.append(makeOp(key: key, baseVer: remote.ver, deleted: true, data: nil,
                                      force: false, resolution: "auto"))
                } else {
                    workingRoot = applyEntity(remote, to: workingRoot)
                    epBaseline[key] = BaselineEntry(hash: remoteHash, ver: remote.ver, updatedAt: remote.updatedAt ?? stamp)
                }
                continue
            }

            if local.hash == remoteHash {
                epBaseline[key] = BaselineEntry(hash: remoteHash, ver: remote.ver,
                                                updatedAt: remote.updatedAt ?? base?.updatedAt ?? stamp)
                continue
            }

            let localChanged = (base?.hash != local.hash)
            let remoteChanged = (base?.hash != remoteHash)
            if !localChanged {
                // 只有远端变了：直接采用。
                workingRoot = applyEntity(remote, to: workingRoot)
                epBaseline[key] = BaselineEntry(hash: remoteHash, ver: remote.ver, updatedAt: remote.updatedAt ?? stamp)
                continue
            }
            if !remoteChanged {
                // 只有本地变了：推过去。
                ops.append(makeOp(key: key, baseVer: remote.ver, deleted: false, data: local.data,
                                  force: false, resolution: "auto"))
                continue
            }

            switch priority {
            case .cloud:
                workingRoot = applyEntity(remote, to: workingRoot)
                epBaseline[key] = BaselineEntry(hash: remoteHash, ver: remote.ver, updatedAt: remote.updatedAt ?? stamp)
                audits.append(makeAudit(key: key, rule: "manual-cloud", winner: "cloud",
                                        from: remote.ver, to: remote.ver,
                                        note: "账号优先级：以云端为准", stamp: stamp))
            case .local:
                ops.append(makeOp(key: key, baseVer: remote.ver, deleted: false, data: local.data,
                                  force: true, resolution: "manual-local"))
                audits.append(makeAudit(key: key, rule: "manual-local", winner: "local",
                                        from: remote.ver, to: remote.ver + 1,
                                        note: "账号优先级：以本机为准", stamp: stamp))
            case .auto:
                switch resolveAuto(key: key, local: local, remote: remote, base: base,
                                   localAt: localChangedAt[key], endpoint: endpoint, stamp: stamp) {
                case .takeRemote(let entity):
                    workingRoot = applyEntity(entity, to: workingRoot)
                    epBaseline[key] = BaselineEntry(hash: entity.deleted ? "" : entity.data.stableHash,
                                                    ver: entity.ver, updatedAt: entity.updatedAt ?? stamp)
                case .keepLocal(let rule):
                    ops.append(makeOp(key: key, baseVer: remote.ver, deleted: false, data: local.data,
                                      force: true, resolution: rule))
                    audits.append(makeAudit(key: key, rule: rule, winner: "local",
                                            from: remote.ver, to: remote.ver + 1,
                                            note: "自动规则：本机胜出", stamp: stamp))
                case .merged(let entity, let rule):
                    workingRoot = applyEntity(entity, to: workingRoot)
                    ops.append(makeOp(key: key, baseVer: remote.ver, deleted: false, data: entity.data,
                                      force: true, resolution: rule))
                    audits.append(makeAudit(key: key, rule: rule, winner: "merged",
                                            from: remote.ver, to: remote.ver + 1,
                                            note: "字段级合并", stamp: stamp))
                case .conflict(let conflict):
                    newConflicts.append(conflict)
                case .nothing:
                    break
                }
            }
        }

        let finalEntities = SyncEntityCodec.split(root: workingRoot)

        // 未裁决的冲突 key：本轮和历史上都不允许自动推送本机值，否则下一轮会把云端改动覆盖掉。
        var blockedKeys = Set(conflicts.filter { $0.source == endpoint.id }.map(\.key))
        blockedKeys.formUnion(newConflicts.map(\.key))

        // 本地新增/修改、且这一轮远端没提到的实体。
        for (key, entity) in finalEntities where remoteChanges[key] == nil && !blockedKeys.contains(key) {
            let base = epBaseline[key]
            if base?.hash == entity.hash { continue }
            ops.append(makeOp(key: key, baseVer: base?.ver ?? 0, deleted: false, data: entity.data,
                              force: false, resolution: "auto"))
        }
        // 本地删除、且这一轮远端没提到的实体。
        for (key, base) in epBaseline where finalEntities[key] == nil && remoteChanges[key] == nil && !blockedKeys.contains(key) {
            if base.hash.isEmpty { continue }
            ops.append(makeOp(key: key, baseVer: base.ver, deleted: true, data: nil,
                              force: false, resolution: "auto"))
        }

        // 同步期间本地又有写入：本轮作废，交给下一轮，避免覆盖用户刚做的改动。
        if store.dataVersion != startVersion {
            pendingLocalChange = true
            return
        }

        let workingHash = SyncJSONValue.from(workingRoot).stableHash
        if workingHash != SyncJSONValue.from(originalRoot).stableHash {
            try checkEpoch(epoch)
            try applyRemoteRoot(workingRoot)
        }

        if !ops.isEmpty, endpoint.writable {
            do {
                    let response = try await makeClient(endpoint.url).push(ops: ops)
                    try checkEpoch(epoch)
                    if !response.ok { throw APIError.server(response.error ?? "推送失败") }

                    for result in response.applied {
                        if result.status == "conflict" { continue }
                        guard let op = ops.first(where: { $0.key == result.key }) else { continue }
                        appliedKeys.insert(op.key)
                        let hash = op.deleted ? "" : (finalEntities[op.key]?.hash ?? op.data?.stableHash ?? "")
                        epBaseline[op.key] = BaselineEntry(hash: hash,
                                                           ver: result.ver ?? (op.baseVer + 1),
                                                           updatedAt: op.updatedAt)
                    }
                    // 服务端已经通过这些 op 解决了旧冲突。
                    conflicts.removeAll { $0.source == endpoint.id && appliedKeys.contains($0.key) }

                    for conflict in response.conflicts {
                        var copy = conflict
                        if copy.source == nil || copy.source == "ios" { copy.source = endpoint.id }
                        if copy.localData == nil { copy.localData = finalEntities[conflict.key]?.data }
                        if copy.detectedAt == nil { copy.detectedAt = stamp }
                        newConflicts.append(copy)
                    }
                    // Advance the pull cursor only after reading changes. A push cursor can include concurrent remote edits.
                } catch {
                    // 空间已切换：不要把旧账号的待发队列写进新空间。
                    try checkEpoch(epoch)
                    if error is SyncAbort { throw error }
                    enqueue(ops: ops, endpointID: endpoint.id)
                    throw error
                }
        }

        try checkEpoch(epoch)
        cursors[endpoint.id] = max(cursors[endpoint.id] ?? 0, cursor)
        baseline[endpoint.id] = epBaseline
        // 本地与基线已一致的 key 不再保留改动时间。
        for (key, entity) in finalEntities where epBaseline[key]?.hash == entity.hash {
            localChangedAt.removeValue(forKey: key)
        }
        for key in appliedKeys { localChangedAt.removeValue(forKey: key) }

        // 本地冲突列表按 (source,key) 去重；新的服务端冲突覆盖旧的。
        for conflict in newConflicts where !appliedKeys.contains(conflict.key) {
            conflicts.removeAll { $0.source == conflict.source && $0.key == conflict.key }
        }
        for conflict in newConflicts where !appliedKeys.contains(conflict.key) && !conflicts.contains(where: { $0.id == conflict.id }) {
            conflicts.append(conflict)
        }

        if !audits.isEmpty {
            auditEntries = Array((audits + auditEntries).prefix(200))
        }
        saveState()
    }

    // MARK: - 自动冲突规则（方案 3.4）

    private enum AutoResolution {
        case takeRemote(SyncEntity)
        case keepLocal(String)
        case merged(SyncEntity, String)
        case conflict(SyncConflict)
        case nothing
    }

    private enum LWWDecision {
        case local, remote, undecided
    }

    private func resolveAuto(key: String,
                             local: SyncEntityData,
                             remote: SyncEntity,
                             base: BaselineEntry?,
                             localAt: String?,
                             endpoint: Endpoint,
                             stamp: String) -> AutoResolution {
        // 规则 3：两边都是对象且字段不重叠 -> 合并；重叠字段按 LWW（规则 6）。
        if let localObject = local.data.objectValue, let remoteObject = remote.data.objectValue {
            var merged = localObject
            var usedLWW = false
            var undecided = false

            for (field, remoteValue) in remoteObject {
                guard let localValue = merged[field] else {
                    merged[field] = remoteValue
                    continue
                }
                if localValue == remoteValue { continue }
                switch decideLWW(localAt: localAt, remoteAt: remote.updatedAt,
                                 localDevice: "ios", remoteDevice: remote.device) {
                case .local:
                    usedLWW = true
                case .remote:
                    merged[field] = remoteValue
                    usedLWW = true
                case .undecided:
                    undecided = true
                }
            }

            // 有基线时，远端缺失的本地字段可能是“远端删除”也可能是“本地新增”，无法判定时交给冲突中心。
            if base != nil {
                for field in localObject.keys where remoteObject[field] == nil {
                    undecided = true
                }
            }

            if undecided {
                return .conflict(makeConflict(key: key, local: local, remote: remote,
                                              base: base, endpoint: endpoint, stamp: stamp,
                                              note: "字段重叠且无法按时间判定"))
            }

            let mergedValue = SyncJSONValue.object(merged)
            if mergedValue.stableHash == remote.data.stableHash { return .takeRemote(remote) }
            if mergedValue.stableHash == local.hash { return .keepLocal("field-merge") }
            let entity = SyncEntity(key: key,
                                    ver: remote.ver,
                                    seq: remote.seq,
                                    deleted: false,
                                    hash: mergedValue.stableHash,
                                    data: mergedValue,
                                    updatedAt: stamp,
                                    device: "ios")
            return .merged(entity, usedLWW ? "field-merge-lww" : "field-merge")
        }

        switch decideLWW(localAt: localAt, remoteAt: remote.updatedAt,
                         localDevice: "ios", remoteDevice: remote.device) {
        case .local:
            return .keepLocal("lww-local")
        case .remote:
            return .takeRemote(remote)
        case .undecided:
            return .conflict(makeConflict(key: key, local: local, remote: remote,
                                          base: base, endpoint: endpoint, stamp: stamp,
                                          note: "两侧都有改动且时间无法判定"))
        }
    }

    private func decideLWW(localAt: String?, remoteAt: String?, localDevice: String, remoteDevice: String?) -> LWWDecision {
        guard let remoteAt, let remoteDate = SyncTime.parse(remoteAt) else { return .undecided }
        guard let localAt, let localDate = SyncTime.parse(localAt) else { return .undecided }
        if localDate > remoteDate { return .local }
        if remoteDate > localDate { return .remote }
        let other = remoteDevice ?? ""
        if localDevice == other { return .undecided }
        return localDevice < other ? .local : .remote
    }

    private func makeConflict(key: String,
                              local: SyncEntityData,
                              remote: SyncEntity,
                              base: BaselineEntry?,
                              endpoint: Endpoint,
                              stamp: String,
                              note: String) -> SyncConflict {
        SyncConflict(serverId: nil,
                     key: key,
                     localVer: base?.ver,
                     remoteVer: remote.ver,
                     localData: local.data,
                     remoteData: remote.data,
                     localUpdatedAt: localChangedAt[key] ?? base?.updatedAt,
                     remoteUpdatedAt: remote.updatedAt,
                     detectedAt: stamp,
                     source: endpoint.id,
                     note: note)
    }

    // MARK: - 冲突裁决

    func resolveConflict(id: String, winner: ConflictWinner, note: String) async {
        guard !isWorking, !isSwitching else { return }
        guard let index = conflicts.firstIndex(where: { $0.id == id }) else { return }
        let version = store.dataVersion
        let conflict = conflicts[index]
        let epoch = spaceEpoch

        isWorking = true
        state = .syncing
        defer {
            isWorking = false
            if pendingSpaceBootstrap {
                pendingSpaceBootstrap = false
                Task { await self.bootstrap() }
            }
        }

        do {
            guard available else { throw APIError.server("同步协议不可用，稍后重试") }
            let reachable = await probeReachable()
            try checkEpoch(epoch)
            let targets = selectEndpoints(from: reachable, mode: mode).filter { $0.id == conflict.source && $0.writable }
            guard targets.count == 1, store.dataVersion == version, conflicts.contains(conflict) else {
                throw APIError.server("冲突来源不可用或本机已更新，请先重新同步。")
            }

            var root = try currentRoot()
            let stamp = SyncTime.stamp()
            var data: SyncJSONValue?
            var deleted = false

            switch winner {
            case .local:
                let localEntity = SyncEntityCodec.split(root: root)[conflict.key]
                data = localEntity?.data
                deleted = (localEntity == nil)
            case .cloud:
                guard let remote = conflict.remoteData else {
                    throw APIError.server("云端值暂不可用，请先同步一次再裁决")
                }
                data = remote
                let entity = SyncEntity(key: conflict.key,
                                        ver: conflict.remoteVer ?? 0,
                                        deleted: false,
                                        hash: remote.stableHash,
                                        data: remote,
                                        updatedAt: stamp,
                                        device: "cloud")
                root = SyncEntityCodec.apply(entities: [entity], to: root)
            }

            for endpoint in targets {
                let baseVer = baseline[endpoint.id]?[conflict.key]?.ver ?? (conflict.remoteVer ?? 0)
                let op = makeOp(key: conflict.key,
                                baseVer: baseVer,
                                deleted: deleted,
                                data: data,
                                force: true,
                                resolution: "manual-\(winner.rawValue)")
                let response = try await makeClient(endpoint.url).push(ops: [op])
                try checkEpoch(epoch)
                if !response.ok { throw APIError.server(response.error ?? "冲突处理推送失败") }
                guard store.dataVersion == version, !response.conflicts.contains(where: { $0.key == conflict.key }),
                      let result = response.applied.first(where: { $0.key == conflict.key }),
                      result.status != "conflict", result.error?.isEmpty != false, result.ver != nil else {
                    throw APIError.server("这条记录尚未确认，已保留冲突。")
                }
                if winner == .cloud { try applyRemoteRoot(root) }
                do {
                    baseline[endpoint.id, default: [:]][conflict.key] =
                        BaselineEntry(hash: deleted ? "" : (data?.stableHash ?? ""),
                                      ver: result.ver ?? (baseVer + 1),
                                      updatedAt: op.updatedAt)
                }
            }

            conflicts.removeAll { $0.id == conflict.id }
            localChangedAt.removeValue(forKey: conflict.key)
            auditEntries.insert(makeAudit(key: conflict.key,
                                          rule: "manual-\(winner.rawValue)",
                                          winner: winner.rawValue,
                                          from: conflict.remoteVer ?? 0,
                                          to: (conflict.remoteVer ?? 0) + 1,
                                          note: note,
                                          stamp: stamp),
                                at: 0)
            saveState()
            finishSuccess()
        } catch is SyncAbort {
            state = .idle
        } catch {
            handle(error)
        }
    }

    // MARK: - 端点探测

    private func probeAvailability() async {
        let roots = sync.candidates.compactMap { SyncEngine.normalizeBase($0) }
        guard !roots.isEmpty else {
            available = false
            writable = true
            return
        }

        var anyOK = false
        var anyWritable = false
        var reason: String?

        for url in roots {
            do {
                let status = try await makeClient(url).status()
                guard status.ok else { continue }
                anyOK = true
                let isWritable = status.health?.writable ?? status.writable ?? true
                if isWritable { anyWritable = true }
                else if reason == nil { reason = status.health?.error }
            } catch {
                continue
            }
        }

        available = anyOK
        writable = anyOK ? anyWritable : true
        if !available {
            SyncEngine.v2Authoritative = false
        }
        // 探测成功不等于同步成功：v2 权威标记只在 finishSuccess 里置位。
        if !writable {
            lastError = "已禁用推送：\(reason ?? "服务端存档不可写")"
        }
    }

    private func probeReachable() async -> [Endpoint] {
        var list: [Endpoint] = []
        var seen = Set<String>()

        for raw in sync.candidates {
            guard let url = SyncEngine.normalizeBase(raw) else { continue }
            guard seen.insert(url.absoluteString).inserted else { continue }
            do {
                let status = try await makeClient(url).status()
                guard status.ok else { continue }
                let isWritable = status.health?.writable ?? status.writable ?? true
                let role: SyncEndpointRole = SyncEngine.isLocal(url) ? .local : .cloud
                list.append(Endpoint(raw: raw, url: url, role: role, writable: isWritable))
                if !isWritable, let err = status.health?.error {
                    lastError = "该端点存档不可写：\(err)"
                }
            } catch {
                continue
            }
        }
        return list
    }

    private func selectEndpoints(from reachable: [Endpoint], mode: SyncRouteMode) -> [Endpoint] {
        switch mode {
        case .tunnel:
            return Array(reachable.filter { $0.role == .cloud }.prefix(1))
        case .relay:
            return reachable
        case .auto:
            if let cloud = reachable.first(where: { $0.role == .cloud && $0.writable }) {
                return [cloud]
            }
            return reachable
        }
    }

    private func updateEffectiveRoute(_ endpoints: [Endpoint], mode: SyncRouteMode) {
        guard !endpoints.isEmpty else {
            effectiveRoute = .offline
            return
        }
        switch mode {
        case .tunnel:
            effectiveRoute = .tunnel
        case .relay:
            effectiveRoute = endpoints.contains(where: { $0.role == .local }) ? .local : .cloud
        case .auto:
            if endpoints.count == 1, endpoints[0].role == .cloud {
                effectiveRoute = .tunnel
            } else {
                effectiveRoute = endpoints.contains(where: { $0.role == .local }) ? .local : .cloud
            }
        }
    }

    // MARK: - 结果与重试

    private func finishSuccess() {
        lastSyncAt = Date()
        retryCount = 0
        nextRetryAt = nil
        if writable { lastError = nil }
        state = conflicts.isEmpty ? .idle : .conflict
        SyncEngine.v2Authoritative = true
        resumeAssets()

        if pendingLocalChange {
            pendingLocalChange = false
            Task { await self.syncNow(reason: "local-change") }
        }
    }

    private func handle(_ error: Error) {
        if error is SyncAbort {
            state = .idle
            return
        }
        lastError = error.localizedDescription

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

    /// 每个网络 await 之后自检空间代数；切换过空间就立刻退出，不再写回旧账号状态。
    private func checkEpoch(_ epoch: Int) throws {
        if epoch != spaceEpoch { throw SyncAbort.spaceChanged }
    }

    /// 网络恢复时重新探测 v2：冷启动离线后不必等下一次冷启动才接管。
    private func startNetworkMonitor() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                guard let self, !self.isWorking, !self.available || self.state == .offline else { return }
                self.retryCount = 0
                self.nextRetryAt = nil
                await self.syncNow(reason: "network")
            }
        }
        monitor.start(queue: DispatchQueue(label: "asia.fxerly.sync.v2.network"))
        self.monitor = monitor
    }

    // MARK: - 待发队列

    private func enqueue(ops: [SyncPushOp], endpointID: String) {
        for op in ops where !queue.contains(where: { $0.op.mutationId == op.mutationId }) {
            queue.append(QueuedOp(endpointID: endpointID, op: op))
        }
        pendingCount = queue.count
        saveState()
    }

    private func flushQueue(for endpoints: [Endpoint], epoch: Int) async throws {
        guard !queue.isEmpty else { return }
        for endpoint in endpoints where endpoint.writable {
            // A receipt carries a key, not a mutation ID. Send only the oldest pending change per key.
            var seen = Set<String>()
            let items = queue.filter { $0.endpointID == endpoint.id && seen.insert($0.op.key).inserted }
            guard !items.isEmpty else { continue }
            let response = try await makeClient(endpoint.url).push(ops: items.map { $0.op })
            try checkEpoch(epoch)
            if !response.ok { throw APIError.server(response.error ?? "待发队列推送失败") }
            var acknowledged = Set<String>()
            let blocked = Set(response.conflicts.map(\.key))
            for result in response.applied {
                guard result.error?.isEmpty != false, result.status != "conflict",
                      !blocked.contains(result.key), result.ver != nil else { continue }
                guard let item = items.first(where: { $0.op.key == result.key }) else { continue }
                acknowledged.insert(item.op.mutationId)
                let hash = item.op.deleted ? "" : (item.op.data?.stableHash ?? "")
                baseline[endpoint.id, default: [:]][item.op.key] =
                    BaselineEntry(hash: hash,
                                  ver: result.ver ?? (item.op.baseVer + 1),
                                  updatedAt: item.op.updatedAt)
            }
            for var conflict in response.conflicts {
                guard let item = items.first(where: { $0.op.key == conflict.key }) else { continue }
                conflict.source = endpoint.id
                if conflict.localData == nil { conflict.localData = item.op.data }
                conflicts.removeAll { $0.source == endpoint.id && $0.key == conflict.key }
                conflicts.append(conflict)
                acknowledged.insert(item.op.mutationId)
            }
            queue.removeAll { $0.endpointID == endpoint.id && acknowledged.contains($0.op.mutationId) }
            pendingCount = queue.count
            saveState()
            guard acknowledged.count == items.count else { throw APIError.server("部分待发记录缺少确认，已保留供重试。") }
        }
    }

    // MARK: - 本地变更与空间切换

    private func observeLocalChanges() {
        store.$dataVersion
            .dropFirst()
            .debounce(for: .seconds(0.5), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    if self.suppressLocalChange {
                        self.suppressLocalChange = false
                        return
                    }
                    guard self.available, !self.isApplyingRemote, !self.isSwitching else { return }
                    await self.syncNow(reason: "local-change")
                }
            }
            .store(in: &cancellables)
    }

    private func observeSpaceChange() {
        store.$spaceID
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    await self.handleSpaceChange()
                }
            }
            .store(in: &cancellables)
    }

    private func handleSpaceChange() async {
        // 先让旧空间的在途同步在下一个 await 后自检退出，再载入新空间状态。
        spaceEpoch += 1
        if isWorking { pendingSpaceBootstrap = true }
        loadState()
        assets.configure(spaceID: store.spaceID)
        available = false
        writable = true
        effectiveRoute = .offline
        state = .idle
        conflicts = []
        pendingCount = queue.count
        lastError = nil
        lastSyncAt = nil
        retryCount = 0
        nextRetryAt = nil
        SyncEngine.v2Authoritative = false
        if !isWorking {
            await bootstrap()
        }
    }

    // MARK: - 数据转换

    private func currentRoot() throws -> [String: Any] {
        let data = try store.snapshotData()
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.badPayload
        }
        return root
    }

    private func applyEntity(_ entity: SyncEntity, to root: [String: Any]) -> [String: Any] {
        SyncEntityCodec.apply(entities: [entity], to: root)
    }

    private func applyRemoteRoot(_ root: [String: Any]) throws {
        guard !root.isEmpty else { return }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        isApplyingRemote = true
        suppressLocalChange = true
        defer { isApplyingRemote = false }
        try store.applyRemote(data: data, rev: store.rev)
    }

    private func makeClient(_ url: URL) -> SyncV2Client {
        SyncV2Client(baseURL: url,
                     user: auth?.effectiveUser ?? store.user,
                     token: auth?.effectiveToken)
    }

    private func makeOp(key: String,
                        baseVer: Int,
                        deleted: Bool,
                        data: SyncJSONValue?,
                        force: Bool,
                        resolution: String) -> SyncPushOp {
        SyncPushOp(key: key,
                   baseVer: baseVer,
                   deleted: deleted,
                   data: data,
                   updatedAt: SyncTime.stamp(),
                   mutationId: UUID().uuidString,
                   force: force,
                   resolution: resolution)
    }

    private func makeAudit(key: String,
                           rule: String,
                           winner: String,
                           from: Int,
                           to: Int,
                           note: String,
                           stamp: String) -> SyncAuditEntry {
        SyncAuditEntry(ts: stamp,
                       actor: "ios",
                       key: key,
                       rule: rule,
                       winner: winner,
                       fromVer: from,
                       toVer: to,
                       note: note)
    }

    private func pushPriority(_ value: SyncPriority) async {
        guard available else { return }
        let reachable = await probeReachable()
        guard let endpoint = selectEndpoints(from: reachable, mode: mode).first else { return }
        do {
            _ = try await makeClient(endpoint.url).setPriority(value)
        } catch {
            lastError = "优先级已保存在本机，云端稍后重试：\(error.localizedDescription)"
        }
    }

    private func resumeAssets() {
        guard assets.hasPendingJobs else { return }
        Task {
            await self.assets.resumeAll(provider: { [weak self] in
                guard let self else { return nil }
                let reachable = await self.probeReachable()
                guard let endpoint = self.selectEndpoints(from: reachable, mode: self.mode).first else {
                    return nil
                }
                return self.makeClient(endpoint.url)
            })
        }
    }

    // MARK: - 持久化

    private func loadState() {
        isLoadingState = true
        mode = SyncRouteMode(rawValue: defaults.string(forKey: Keys.route + "." + store.spaceID) ?? "") ?? .auto
        priority = SyncPriority(rawValue: defaults.string(forKey: Keys.priority + "." + store.spaceID) ?? "") ?? .auto
        cursors = loadJSON([String: Int].self, key: Keys.cursors) ?? [:]
        baseline = loadJSON([String: [String: BaselineEntry]].self, key: Keys.baseline) ?? [:]
        queue = loadJSON([QueuedOp].self, key: Keys.queue) ?? []
        conflicts = loadJSON([SyncConflict].self, key: Keys.conflicts) ?? []
        auditEntries = loadJSON([SyncAuditEntry].self, key: Keys.audit) ?? []
        localChangedAt = loadJSON([String: String].self, key: Keys.localChangedAt) ?? [:]
        pendingCount = queue.count
        isLoadingState = false
    }

    private func saveState() {
        saveJSON(cursors, key: Keys.cursors)
        saveJSON(baseline, key: Keys.baseline)
        saveJSON(queue, key: Keys.queue)
        saveJSON(conflicts, key: Keys.conflicts)
        saveJSON(auditEntries, key: Keys.audit)
        saveJSON(localChangedAt, key: Keys.localChangedAt)
    }

    private func saveRoute() {
        defaults.set(mode.rawValue, forKey: Keys.route + "." + store.spaceID)
    }

    private func savePriority() {
        defaults.set(priority.rawValue, forKey: Keys.priority + "." + store.spaceID)
    }

    private func saveJSON<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key + "." + store.spaceID)
    }

    private func loadJSON<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = defaults.data(forKey: key + "." + store.spaceID) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}
