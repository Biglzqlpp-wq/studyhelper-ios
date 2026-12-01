import Foundation

// =========================================================
// 双端同步 v2 的协议模型（见 deliverables 方案第 3 节）
// 字段名与服务端约定一致；客户端只消费，不做二次命名映射。
// =========================================================

/// 路线：自动 / 手机中转 / 隧道。
enum SyncRouteMode: String, Codable, CaseIterable, Identifiable {
    case auto
    case relay
    case tunnel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动"
        case .relay: return "手机中转"
        case .tunnel: return "隧道"
        }
    }

    var caption: String {
        switch self {
        case .auto: return "先探隧道，不通再回落到手机中转"
        case .relay: return "同时连本机与云端，逐实体合并"
        case .tunnel: return "只连隧道端点，数据只有一份"
        }
    }
}

/// 账号级冲突优先级。按账号记忆，同时上报服务端 prefs。
enum SyncPriority: String, Codable, CaseIterable, Identifiable {
    case auto
    case local
    case cloud

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动"
        case .local: return "本机优先"
        case .cloud: return "云端优先"
        }
    }

    var caption: String {
        switch self {
        case .auto: return "字段级合并，判不了再进冲突中心"
        case .local: return "冲突时以本机为准"
        case .cloud: return "冲突时以云端为准"
        }
    }
}

/// 端点角色：局域网本机 / 云端 / 隧道（隧道即云端暴露的地址）。
enum SyncEndpointRole: String, Codable, CaseIterable {
    case local
    case cloud
    case tunnel

    var title: String {
        switch self {
        case .local: return "本机"
        case .cloud: return "云端"
        case .tunnel: return "隧道"
        }
    }
}

/// 服务端下发的实体记录。
struct SyncEntity: Codable, Equatable {
    var key: String
    var ver: Int
    var seq: Int
    var deleted: Bool
    var hash: String
    var data: SyncJSONValue
    var updatedAt: String?
    var device: String?

    init(key: String,
         ver: Int,
         seq: Int = 0,
         deleted: Bool = false,
         hash: String,
         data: SyncJSONValue,
         updatedAt: String? = nil,
         device: String? = nil) {
        self.key = key
        self.ver = ver
        self.seq = seq
        self.deleted = deleted
        self.hash = hash
        self.data = data
        self.updatedAt = updatedAt
        self.device = device
    }

    private enum CodingKeys: String, CodingKey {
        case key, ver, seq, deleted, hash, data, updatedAt, device
    }

    /// 容忍服务端少字段：缺少 hash 时按客户端规范化哈希补上。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        ver = try container.decodeIfPresent(Int.self, forKey: .ver) ?? 0
        seq = try container.decodeIfPresent(Int.self, forKey: .seq) ?? 0
        deleted = try container.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        data = try container.decodeIfPresent(SyncJSONValue.self, forKey: .data) ?? .object([:])
        hash = try container.decodeIfPresent(String.self, forKey: .hash) ?? data.stableHash
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        device = try container.decodeIfPresent(String.self, forKey: .device)
    }
}

/// 客户端拆分出来的实体（key 由 codec 生成，hash 在本地计算）。
struct SyncEntityData: Equatable {
    var key: String
    var data: SyncJSONValue
    var hash: String

    init(key: String, data: SyncJSONValue) {
        self.key = key
        self.data = data
        self.hash = data.stableHash
    }
}

/// `GET /api/sync/changes` 的返回。
struct SyncChangePage: Codable, Equatable {
    var ok: Bool
    var cursor: Int
    var more: Bool
    var changes: [SyncEntity]
    var error: String?
    var code: String?

    init(ok: Bool = true,
         cursor: Int = 0,
         more: Bool = false,
         changes: [SyncEntity] = [],
         error: String? = nil,
         code: String? = nil) {
        self.ok = ok
        self.cursor = cursor
        self.more = more
        self.changes = changes
        self.error = error
        self.code = code
    }

    private enum CodingKeys: String, CodingKey {
        case ok, cursor, more, changes, error, code
    }

    /// 首轮可能没有 cursor/changes，缺字段按空页处理。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = try container.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        cursor = try container.decodeIfPresent(Int.self, forKey: .cursor) ?? 0
        more = try container.decodeIfPresent(Bool.self, forKey: .more) ?? false
        changes = try container.decodeIfPresent([SyncEntity].self, forKey: .changes) ?? []
        error = try container.decodeIfPresent(String.self, forKey: .error)
        code = try container.decodeIfPresent(String.self, forKey: .code)
    }
}

/// 一条推送操作。
struct SyncPushOp: Codable, Equatable {
    var key: String
    var baseVer: Int
    var deleted: Bool
    var data: SyncJSONValue?
    var updatedAt: String
    var mutationId: String
    var force: Bool
    var resolution: String

    init(key: String,
         baseVer: Int,
         deleted: Bool,
         data: SyncJSONValue?,
         updatedAt: String,
         mutationId: String = UUID().uuidString,
         force: Bool = false,
         resolution: String = "auto") {
        self.key = key
        self.baseVer = baseVer
        self.deleted = deleted
        self.data = data
        self.updatedAt = updatedAt
        self.mutationId = mutationId
        self.force = force
        self.resolution = resolution
    }
}

struct SyncPushRequest: Codable, Equatable {
    var device: String
    var ops: [SyncPushOp]

    init(device: String = "ios", ops: [SyncPushOp]) {
        self.device = device
        self.ops = ops
    }
}

/// 单条推送结果。
struct SyncPushResult: Codable, Equatable {
    var key: String
    var ver: Int?
    var status: String?
    var error: String?

    init(key: String, ver: Int? = nil, status: String? = nil, error: String? = nil) {
        self.key = key
        self.ver = ver
        self.status = status
        self.error = error
    }
}

/// `POST /api/sync/push` 的返回。
struct SyncPushResponse: Codable, Equatable {
    var ok: Bool
    var cursor: Int?
    var applied: [SyncPushResult]
    var conflicts: [SyncConflict]
    var error: String?
    var code: String?

    init(ok: Bool = true,
         cursor: Int? = nil,
         applied: [SyncPushResult] = [],
         conflicts: [SyncConflict] = [],
         error: String? = nil,
         code: String? = nil) {
        self.ok = ok
        self.cursor = cursor
        self.applied = applied
        self.conflicts = conflicts
        self.error = error
        self.code = code
    }

    private enum CodingKeys: String, CodingKey {
        case ok, cursor, applied, conflicts, error, code
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = try container.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        cursor = try container.decodeIfPresent(Int.self, forKey: .cursor)
        applied = try container.decodeIfPresent([SyncPushResult].self, forKey: .applied) ?? []
        conflicts = try container.decodeIfPresent([SyncConflict].self, forKey: .conflicts) ?? []
        error = try container.decodeIfPresent(String.self, forKey: .error)
        code = try container.decodeIfPresent(String.self, forKey: .code)
    }
}

/// 冲突的一端（服务端 `incoming` / `current`）。
struct SyncConflictSide: Codable, Equatable {
    var deleted: Bool?
    var data: SyncJSONValue?
    var updatedAt: String?
    var device: String?
    var ver: Int?
}

/// 冲突记录。兼容两种形态：
/// - 服务端：`{id,key,baseVer,currentVer,incoming,current,createdAt,device}`
/// - 客户端持久化：本结构直接编码的扁平字段
struct SyncConflict: Codable, Equatable, Identifiable {
    var serverId: String?
    var key: String
    var localVer: Int? = nil
    var remoteVer: Int? = nil
    var localData: SyncJSONValue? = nil
    var remoteData: SyncJSONValue? = nil
    var localUpdatedAt: String? = nil
    var remoteUpdatedAt: String? = nil
    var detectedAt: String? = nil
    var source: String? = nil
    var note: String? = nil

    /// 同一条 key 可能在本机与云端各出现一次，id 必须带来源，避免 UI 去重时丢一条。
    var id: String { [serverId ?? "", source ?? "", key].joined(separator: "|") }

    init(serverId: String? = nil,
         key: String,
         localVer: Int? = nil,
         remoteVer: Int? = nil,
         localData: SyncJSONValue? = nil,
         remoteData: SyncJSONValue? = nil,
         localUpdatedAt: String? = nil,
         remoteUpdatedAt: String? = nil,
         detectedAt: String? = nil,
         source: String? = nil,
         note: String? = nil) {
        self.serverId = serverId
        self.key = key
        self.localVer = localVer
        self.remoteVer = remoteVer
        self.localData = localData
        self.remoteData = remoteData
        self.localUpdatedAt = localUpdatedAt
        self.remoteUpdatedAt = remoteUpdatedAt
        self.detectedAt = detectedAt
        self.source = source
        self.note = note
    }

    private enum CodingKeys: String, CodingKey {
        case serverId, id, key
        case localVer, remoteVer, localData, remoteData
        case localUpdatedAt, remoteUpdatedAt, detectedAt, source, note
        // 服务端形态
        case baseVer, currentVer, incoming, current, createdAt, device
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decodeIfPresent(String.self, forKey: .key) ?? ""

        serverId = try container.decodeIfPresent(String.self, forKey: .serverId)
        if serverId == nil { serverId = try container.decodeIfPresent(String.self, forKey: .id) }

        let incoming = try container.decodeIfPresent(SyncConflictSide.self, forKey: .incoming)
        let current = try container.decodeIfPresent(SyncConflictSide.self, forKey: .current)

        localData = try container.decodeIfPresent(SyncJSONValue.self, forKey: .localData) ?? incoming?.data
        remoteData = try container.decodeIfPresent(SyncJSONValue.self, forKey: .remoteData) ?? current?.data
        localUpdatedAt = try container.decodeIfPresent(String.self, forKey: .localUpdatedAt) ?? incoming?.updatedAt
        remoteUpdatedAt = try container.decodeIfPresent(String.self, forKey: .remoteUpdatedAt) ?? current?.updatedAt

        localVer = try container.decodeIfPresent(Int.self, forKey: .localVer)
        if localVer == nil { localVer = try container.decodeIfPresent(Int.self, forKey: .baseVer) }
        remoteVer = try container.decodeIfPresent(Int.self, forKey: .remoteVer)
        if remoteVer == nil { remoteVer = try container.decodeIfPresent(Int.self, forKey: .currentVer) }
        if remoteVer == nil { remoteVer = current?.ver }

        detectedAt = try container.decodeIfPresent(String.self, forKey: .detectedAt)
        if detectedAt == nil { detectedAt = try container.decodeIfPresent(String.self, forKey: .createdAt) }

        source = try container.decodeIfPresent(String.self, forKey: .source)
        if source == nil { source = try container.decodeIfPresent(String.self, forKey: .device) }

        note = try container.decodeIfPresent(String.self, forKey: .note)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(serverId, forKey: .serverId)
        try container.encode(key, forKey: .key)
        try container.encodeIfPresent(localVer, forKey: .localVer)
        try container.encodeIfPresent(remoteVer, forKey: .remoteVer)
        try container.encodeIfPresent(localData, forKey: .localData)
        try container.encodeIfPresent(remoteData, forKey: .remoteData)
        try container.encodeIfPresent(localUpdatedAt, forKey: .localUpdatedAt)
        try container.encodeIfPresent(remoteUpdatedAt, forKey: .remoteUpdatedAt)
        try container.encodeIfPresent(detectedAt, forKey: .detectedAt)
        try container.encodeIfPresent(source, forKey: .source)
        try container.encodeIfPresent(note, forKey: .note)
    }
}

/// 审计记录（本地保留最近 200 条，服务端保留 5000 条）。
struct SyncAuditEntry: Codable, Equatable, Identifiable {
    var ts: String
    var actor: String
    var key: String
    var rule: String
    var winner: String
    var fromVer: Int?
    var toVer: Int?
    var note: String?

    var id: String { [ts, key, rule, winner].joined(separator: "|") }

    init(ts: String,
         actor: String = "ios",
         key: String,
         rule: String,
         winner: String,
         fromVer: Int? = nil,
         toVer: Int? = nil,
         note: String? = nil) {
        self.ts = ts
        self.actor = actor
        self.key = key
        self.rule = rule
        self.winner = winner
        self.fromVer = fromVer
        self.toVer = toVer
        self.note = note
    }

    private enum CodingKeys: String, CodingKey {
        case ts, actor, key, rule, winner, fromVer, toVer, note
        // 服务端 audit.log 使用 action / resolution
        case action, resolution
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ts = try container.decodeIfPresent(String.self, forKey: .ts) ?? ""
        actor = try container.decodeIfPresent(String.self, forKey: .actor) ?? "ios"
        key = try container.decodeIfPresent(String.self, forKey: .key) ?? ""
        rule = try container.decodeIfPresent(String.self, forKey: .rule)
            ?? container.decodeIfPresent(String.self, forKey: .action)
            ?? ""
        winner = try container.decodeIfPresent(String.self, forKey: .winner)
            ?? container.decodeIfPresent(String.self, forKey: .resolution)
            ?? ""
        fromVer = try container.decodeIfPresent(Int.self, forKey: .fromVer)
        toVer = try container.decodeIfPresent(Int.self, forKey: .toVer)
        note = try container.decodeIfPresent(String.self, forKey: .note)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(ts, forKey: .ts)
        try container.encode(actor, forKey: .actor)
        try container.encode(key, forKey: .key)
        try container.encode(rule, forKey: .rule)
        try container.encode(winner, forKey: .winner)
        try container.encodeIfPresent(fromVer, forKey: .fromVer)
        try container.encodeIfPresent(toVer, forKey: .toVer)
        try container.encodeIfPresent(note, forKey: .note)
    }
}

/// 主存档里的资产引用（图片/音频不进实体 JSON）。
struct SyncAssetRef: Codable, Equatable {
    var assetId: String
    var name: String
    var size: Int
    var sha256: String
    var kind: String

    init(assetId: String, name: String, size: Int, sha256: String, kind: String) {
        self.assetId = assetId
        self.name = name
        self.size = size
        self.sha256 = sha256
        self.kind = kind
    }
}

// MARK: - 服务端状态与健康

struct SyncUserFile: Codable, Equatable {
    var state: String?
    var bytes: Int?
    var rev: Int?
    var error: String?
    var writable: Bool?
    var path: String?
    var backups: [SyncBackupInfo]?

    init(state: String? = nil,
         bytes: Int? = nil,
         rev: Int? = nil,
         error: String? = nil,
         writable: Bool? = nil,
         path: String? = nil,
         backups: [SyncBackupInfo]? = nil) {
        self.state = state
        self.bytes = bytes
        self.rev = rev
        self.error = error
        self.writable = writable
        self.path = path
        self.backups = backups
    }
}

/// `/api/sync/status`：服务端把健康信息放在嵌套 `health` 里。
struct SyncStatusResponse: Codable, Equatable {
    var ok: Bool
    var cursor: Int?
    var entities: Int?
    var conflicts: Int?
    var prefs: SyncPrefsPayload?
    var health: SyncUserFile?
    var writable: Bool?
    var error: String?
    var code: String?

    init(ok: Bool = true,
         cursor: Int? = nil,
         entities: Int? = nil,
         conflicts: Int? = nil,
         prefs: SyncPrefsPayload? = nil,
         health: SyncUserFile? = nil,
         writable: Bool? = nil,
         error: String? = nil,
         code: String? = nil) {
        self.ok = ok
        self.cursor = cursor
        self.entities = entities
        self.conflicts = conflicts
        self.prefs = prefs
        self.health = health
        self.writable = writable
        self.error = error
        self.code = code
    }

    private enum CodingKeys: String, CodingKey {
        case ok, cursor, entities, conflicts, prefs, health, writable, error, code
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = try container.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        cursor = try container.decodeIfPresent(Int.self, forKey: .cursor)
        entities = try container.decodeIfPresent(Int.self, forKey: .entities)
        conflicts = try container.decodeIfPresent(Int.self, forKey: .conflicts)
        prefs = try container.decodeIfPresent(SyncPrefsPayload.self, forKey: .prefs)
        health = try container.decodeIfPresent(SyncUserFile.self, forKey: .health)
        writable = try container.decodeIfPresent(Bool.self, forKey: .writable)
        if writable == nil { writable = health?.writable }
        error = try container.decodeIfPresent(String.self, forKey: .error)
        code = try container.decodeIfPresent(String.self, forKey: .code)
    }
}

struct SyncBackupInfo: Codable, Equatable {
    var path: String?
    var bytes: Int?
    var valid: Bool?
    var time: String?

    init(path: String? = nil, bytes: Int? = nil, valid: Bool? = nil, time: String? = nil) {
        self.path = path
        self.bytes = bytes
        self.valid = valid
        self.time = time
    }
}

/// `GET /api/sync/health`：只读体检结果。writable=false 时客户端禁用推送。
struct SyncHealthResponse: Codable, Equatable {
    var ok: Bool
    var writable: Bool
    var health: SyncUserFile?
    var error: String?
    var code: String?

    init(ok: Bool = true,
         writable: Bool = true,
         health: SyncUserFile? = nil,
         error: String? = nil,
         code: String? = nil) {
        self.ok = ok
        self.writable = writable
        self.health = health
        self.error = error
        self.code = code
    }

    private enum CodingKeys: String, CodingKey {
        case ok, writable, health, error, code
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = try container.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        health = try container.decodeIfPresent(SyncUserFile.self, forKey: .health)
        writable = try container.decodeIfPresent(Bool.self, forKey: .writable) ?? health?.writable ?? true
        error = try container.decodeIfPresent(String.self, forKey: .error)
        code = try container.decodeIfPresent(String.self, forKey: .code)
    }
}

struct SyncPrefsPayload: Codable, Equatable {
    var priority: SyncPriority?
    var updatedAt: String?
}

struct SyncPrefsResponse: Codable, Equatable {
    var ok: Bool
    var prefs: SyncPrefsPayload?
    var priority: SyncPriority?
    var error: String?
    var code: String?

    init(ok: Bool = true,
         prefs: SyncPrefsPayload? = nil,
         priority: SyncPriority? = nil,
         error: String? = nil,
         code: String? = nil) {
        self.ok = ok
        self.prefs = prefs
        self.priority = priority ?? prefs?.priority
        self.error = error
        self.code = code
    }

    private enum CodingKeys: String, CodingKey {
        case ok, prefs, priority, error, code
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ok = try container.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        prefs = try container.decodeIfPresent(SyncPrefsPayload.self, forKey: .prefs)
        priority = try container.decodeIfPresent(SyncPriority.self, forKey: .priority) ?? prefs?.priority
        error = try container.decodeIfPresent(String.self, forKey: .error)
        code = try container.decodeIfPresent(String.self, forKey: .code)
    }
}

struct SyncAuditResponse: Codable, Equatable {
    var ok: Bool
    var entries: [SyncAuditEntry]
    var error: String?
    var code: String?

    init(ok: Bool = true,
         entries: [SyncAuditEntry] = [],
         error: String? = nil,
         code: String? = nil) {
        self.ok = ok
        self.entries = entries
        self.error = error
        self.code = code
    }
}

struct SyncResolveResponse: Codable, Equatable {
    var ok: Bool
    var ver: Int?
    var error: String?
    var code: String?

    init(ok: Bool = true, ver: Int? = nil, error: String? = nil, code: String? = nil) {
        self.ok = ok
        self.ver = ver
        self.error = error
        self.code = code
    }
}

// MARK: - 资产接口

struct SyncAssetInit: Codable, Equatable {
    var ok: Bool?
    var assetId: String
    var offset: Int
    var chunkSize: Int?
    var error: String?

    init(ok: Bool? = true, assetId: String, offset: Int = 0, chunkSize: Int? = nil, error: String? = nil) {
        self.ok = ok
        self.assetId = assetId
        self.offset = offset
        self.chunkSize = chunkSize
        self.error = error
    }
}

struct SyncAssetChunk: Codable, Equatable {
    var ok: Bool?
    var offset: Int
    var error: String?

    init(ok: Bool? = true, offset: Int, error: String? = nil) {
        self.ok = ok
        self.offset = offset
        self.error = error
    }
}

struct SyncAssetFinish: Codable, Equatable {
    var ok: Bool?
    var size: Int?
    var sha256: String?
    var error: String?

    init(ok: Bool? = true, size: Int? = nil, sha256: String? = nil, error: String? = nil) {
        self.ok = ok
        self.size = size
        self.sha256 = sha256
        self.error = error
    }
}

struct SyncAssetStatus: Codable, Equatable {
    var ok: Bool?
    var offset: Int?
    var size: Int?
    var complete: Bool?
    var error: String?

    init(ok: Bool? = true, offset: Int? = nil, size: Int? = nil, complete: Bool? = nil, error: String? = nil) {
        self.ok = ok
        self.offset = offset
        self.size = size
        self.complete = complete
        self.error = error
    }
}

// MARK: - 时间

/// 同步用的时间格式。服务端是 `yyyy-MM-dd HH:mm:ss`，本地存档是 `yyyy/MM/dd HH:mm:ss`。
enum SyncTime {
    static let localFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy/MM/dd HH:mm:ss"
        return formatter
    }()

    static let serverFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func parse(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let date = localFormatter.date(from: trimmed) { return date }
        return serverFormatter.date(from: trimmed)
    }

    static func stamp(_ date: Date = Date()) -> String {
        localFormatter.string(from: date)
    }
}