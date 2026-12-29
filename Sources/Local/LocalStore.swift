import Foundation
import Combine
import SwiftData

/// SwiftData 里只存一份「整份快照」。
/// 理由：MVP 以整份 `Fxerly.json` 为同步单位（见 05 第 4.2 节），
/// 逐字段建模会随着主站字段演进频繁迁移，反而更脆。
@Model
final class SnapshotRecord {
    @Attribute(.unique) var user: String
    var json: Data
    var rev: Int
    var dirty: Bool
    var updatedAt: Date

    init(user: String, json: Data, rev: Int, dirty: Bool, updatedAt: Date = .now) {
        self.user = user
        self.json = json
        self.rev = rev
        self.dirty = dirty
        self.updatedAt = updatedAt
    }
}

/// 本地唯一真源（@MainActor 门面）。
///
/// 设计要点：
/// 1. 内存里持有 `root: [String: Any]`，写回时只改需要的键，**不丢未知字段**；
/// 2. 每次改动立刻落盘（文件 + SwiftData），并置 `dirty`；
/// 3. 拉取远端时先备份旧快照，再原子覆盖；
/// 4. `sleep-Fxerly.json` 是独立文件，不并入主存档（与 Windows 同构）。
@MainActor
final class LocalStore: ObservableObject {
    /// 网络身份：未登录时沿用历史值，账号态由 AuthStore 覆盖。
    let user = "Fxerly"

    /// 未登录空间沿用历史命名（Fxerly），老数据、老文件名零迁移。
    static let anonymousSpace = "Fxerly"
    static func accountSpace(_ account: String) -> String {
        "account-" + account.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 校验服务端登录账号是否归属当前本地空间（兼容未登录 `Fxerly` 与登录后 `account-<user>` 前缀）
    static func space(_ spaceID: String, matchesAccount user: String) -> Bool {
        let u = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { return false }
        return spaceID.caseInsensitiveCompare(u) == .orderedSame
            || spaceID.caseInsensitiveCompare(accountSpace(u)) == .orderedSame
    }

    func matchesAccount(_ user: String) -> Bool {
        Self.space(spaceID, matchesAccount: user)
    }

    /// 当前本地存档分区：未登录 = `Fxerly`，登录后 = `account-<用户名>`。
    @Published private(set) var spaceID: String = LocalStore.anonymousSpace

    @Published private(set) var rev: Int = 0
    @Published private(set) var isDirty: Bool = false
    @Published private(set) var hasData: Bool = false
    @Published private(set) var lastSavedAt: Date?
    @Published private(set) var lastError: String?
    /// 每次本地写入自增。`isDirty` 只会在第一次改动时翻转，
    /// 后续改动靠这个计数让词汇卡 / 用时卡 / 日历重新取值。
    @Published private(set) var dataVersion: Int = 0
    /// 睡眠文件不在主存档里，单独发一次变更通知，数据页/健康页才能立即刷新。
    @Published private(set) var sleepUpdatedAt: Date?

    private var parsedTasks: [PlanTask]?
    private var root: [String: Any] = [:] {
        didSet { parsedTasks = nil }
    }
    private var context: ModelContext?
    private let fileManager = FileManager.default
    /// 是否已经装载过某个空间。冷启动时 AuthStore 先切空间、后 bootstrap，
    /// 未装载前不能回写，否则会拿空档覆盖磁盘上的匿名存档。
    private var loaded = false

    init() {
        let schema = Schema([SnapshotRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        if let container = try? ModelContainer(for: schema, configurations: [config]) {
            context = ModelContext(container)
        }
    }

    // MARK: - 路径

    private var baseDir: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("StudyHelper", isDirectory: true)
    }

    /// 供版本备份 / 打印导出等旁路模块复用的根目录。
    var localBaseDirectory: URL { baseDir }

    /// 空间名进文件名前做最小净化；账号名本身只允许字母/数字/下划线/中文。
    private static func fileToken(_ space: String) -> String {
        space
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
    }

    /// 供头像等旁路文件复用同一个空间命名，保证「一个账号一套文件」。
    var spaceFileToken: String { Self.fileToken(spaceID) }

    private func snapshotURL(for space: String) -> URL {
        baseDir.appendingPathComponent("snapshots/\(Self.fileToken(space)).json")
    }

    var snapshotURL: URL { snapshotURL(for: spaceID) }
    var sleepURL: URL { baseDir.appendingPathComponent("sleep-\(Self.fileToken(spaceID)).json") }
    private var backupsDir: URL { baseDir.appendingPathComponent("Backups", isDirectory: true) }

    /// 旧版「覆盖远端前自动留档」目录，版本备份页会一起展示。
    var legacyBackupsDirectory: URL { backupsDir }

    /// 从本机版本快照恢复。恢复前先留一份当前档，恢复后标脏，下一次同步会上传。
    func restoreSnapshotData(_ data: Data) throws {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StoreError.invalidJSON
        }
        guard !object.isEmpty else { throw StoreError.noData }
        try replaceDocument(object,revision:0,dirty:true)
    }

    /// 当前存档的轻量统计，版本列表用。
    func snapshotStats(_ data: Data) -> (tasks: Int, mistakes: Int) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (0, 0)
        }
        let tasks = (object["计划"] as? [String: Any])?["任务"] as? [[String: Any]] ?? []
        let mistakes = object["ios.exam.mistakes"] as? [[String: Any]] ?? []
        return (tasks.count, mistakes.count)
    }

    // MARK: - 启动

    /// 冷启动：SwiftData → 文件快照 → 空档案。
    func bootstrap() {
        loadSnapshot()
        loaded = true
        reconcileSleepWithSnapshot()
    }

    // MARK: - 账号空间

    struct SpaceOutcome {
        /// 是否真的换了空间（同名切换为 false）。
        let switched: Bool
        /// 是否把匿名空间的数据归到了新账号名下。
        let claimed: Bool
    }

    /// 切换本地存档分区。
    ///
    /// - 已有存档的账号：直接装载它自己的计划/任务/词汇/健康等；
    /// - 首次登录的账号（`claimingCurrentData` 且当前是匿名空间）：把当前匿名数据
    ///   复制一份归到该账号名下，并标记待上传，让云端也按这个账号落库；
    /// - 其余情况：开一份空档案，等首次写入或云端拉取。
    ///
    /// 匿名空间在「认领」后保留原样，退出登录仍能回到原来的匿名存档。
    @discardableResult
    func activateSpace(_ target: String, claimingCurrentData: Bool = false) -> SpaceOutcome {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let next = trimmed.isEmpty ? LocalStore.anonymousSpace : trimmed
        guard next != spaceID else { return SpaceOutcome(switched: false, claimed: false) }

        // 先固化当前空间，避免切换丢掉最后一次未落盘的写入。
        if loaded { try? persist() }

        // 只有这台设备还没有任何账号存档时，才允许把匿名数据认领给首个账号。
        // 否则每建一个账号都会复制同一份匿名数据，看起来像没隔离。
        let canClaim = claimingCurrentData && !hasAnyAccountSpace()

        let previous = spaceID
        spaceID = next
        lastError = nil
        var claimed = false

        if let record = fetchRecord(space: next) {
            applyLoaded(data: record.json, rev: record.rev, dirty: record.dirty)
            loaded = true
            lastSavedAt = record.updatedAt
            reconcileSleepWithSnapshot()
        } else if let data = try? Data(contentsOf: snapshotURL(for: next)) {
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               !object.isEmpty {
                root = object
                rev = 0
                isDirty = false
                hasData = true
                loaded = true
                lastSavedAt = nil
                reconcileSleepWithSnapshot()
            } else {
                preserveCorruptedSnapshot(data: data, space: next, reason: "空间快照 JSON 损坏")
                root = Self.emptyDocument
                rev = 0
                isDirty = false
                hasData = false
                loaded = true
                lastSavedAt = nil
            }
        } else if canClaim, previous == LocalStore.anonymousSpace, hasData {
            rev = 0
            isDirty = true
            loaded = true
            lastSavedAt = Date()
            do {
                try persist()
                try writeSleepFile(snapshot: root[Self.sleepKey] as? [String: Any] ?? [:])
            } catch {
                lastError = error.localizedDescription
            }
            claimed = true
        } else {
            root = Self.emptyDocument
            rev = 0
            isDirty = false
            hasData = false
            loaded = true
            lastSavedAt = nil
        }

        dataVersion &+= 1
        return SpaceOutcome(switched: true, claimed: claimed)
    }

    private func loadSnapshot() {
        if let record = fetchRecord() {
            if (try? JSONSerialization.jsonObject(with: record.json) as? [String: Any]) != nil {
                applyLoaded(data: record.json, rev: record.rev, dirty: record.dirty)
                return
            }
            preserveCorruptedSnapshot(data: record.json, space: spaceID, reason: "SwiftData 快照损坏")
        }
        if let data = try? Data(contentsOf: snapshotURL) {
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                root = object
                hasData = !object.isEmpty
                isDirty = false
                return
            }
            preserveCorruptedSnapshot(data: data, space: spaceID, reason: "磁盘快照 JSON 损坏")
        }
        root = Self.emptyDocument
    }

    private static var emptyDocument: [String: Any] {
        [
            "version": 1,
            "计划": ["计划名称": "我的计划", "任务": []],
            "任务状态": [:],
            "任务计时": [:],
            "完成记录": [],
            "错题本": [],
            "已删除错题": [],
            "放弃建议": [],
            "激励": ["points": 0, "streak": 0, "badges": []]
        ]
    }

    // MARK: - 同步出入口

    func snapshotData() throws -> Data {
        try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    /// 用远端数据覆盖本地。调用前已确认「本地无未同步改动」或用户选择「使用远端」。
    func applyRemote(data: Data, rev: Int) throws {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StoreError.invalidJSON
        }
        // `/api/load` 在用户不存在或文件丢失时返回 `{}`。宁可报错，也不要用空档案覆盖本地。
        guard !object.isEmpty else { throw StoreError.noData }
        try replaceDocument(object,revision:rev,dirty:false)
    }

    private func replaceDocument(_ object: [String: Any], revision: Int, dirty: Bool) throws {
        let previous = root, previousRev = rev, previousDirty = isDirty
        if hasData { try backupCurrentSnapshot() }
        root = object; rev = revision; isDirty = dirty
        do { try persist() }
        catch {
            root = previous; rev = previousRev; isDirty = previousDirty
            lastError = error.localizedDescription
            throw error
        }
        hasData = true; lastSavedAt = Date(); lastError = nil
        dataVersion &+= 1
        try? writeSleepFile(snapshot: root[Self.sleepKey] as? [String: Any] ?? [:])
    }

    /// 推送成功：记录新 rev，清除 dirty。
    func markSynced(rev: Int, submittedVersion: Int? = nil) {
        self.rev = rev
        isDirty = submittedVersion.map { $0 != dataVersion } ?? false
        lastSavedAt = Date()
        try? persist()
    }

    /// 所有本地写操作的唯一入口。
    func mutate(_ body: (inout [String: Any]) -> Void) {
        body(&root)
        hasData = true
        isDirty = true
        dataVersion &+= 1
        do {
            try persist()
        } catch {
            lastError = error.localizedDescription
        }
    }

    struct StudyEditReceipt {
        let owner: String
        let version: Int
        fileprivate let values: [String: Any]
        fileprivate let keys: Set<String>
    }
    enum StudyChangeError: LocalizedError {
        case stale, invalid, storage
        var errorDescription: String? {
            switch self {
            case .stale: return "账号或计划已更新，请重新核对。"
            case .invalid: return "任务有重复、冲突或已开始，请在计划中核对。"
            case .storage: return "本机存储未能确认写入，请检查可用空间。"
            }
        }
    }

    /// Commit selected top-level objects together. The in-memory receipt is invalidated by any newer edit.
    @discardableResult
    func commitStudyEdit(owner: String, version: Int, keys: Set<String>,
                         _ edit: (inout [String: Any]) throws -> Void) throws -> StudyEditReceipt {
        guard owner == spaceID, version == dataVersion else { throw StudyChangeError.stale }
        let before = root, dirty = isDirty
        var next = root.filter { keys.contains($0.key) }
        try edit(&next)
        guard Set(next.keys).isSubset(of: keys), JSONSerialization.isValidJSONObject(next) else { throw StudyChangeError.invalid }
        let previous = before.filter { keys.contains($0.key) }
        for key in keys { root[key] = next[key] }
        isDirty = true
        do { try persist() }
        catch {
            root = before
            isDirty = dirty
            lastError = error.localizedDescription
            throw StudyChangeError.storage
        }
        hasData = true
        dataVersion &+= 1
        return StudyEditReceipt(owner: owner, version: dataVersion, values: previous, keys: keys)
    }

    func undoStudyEdit(_ receipt: StudyEditReceipt) throws {
        try commitStudyEdit(owner: receipt.owner, version: receipt.version, keys: receipt.keys) { data in
            data = receipt.values
        }
    }

    // MARK: - 计划任务

    func allTasks() -> [PlanTask] {
        if let parsedTasks { return parsedTasks }
        guard let plan = root["计划"] as? [String: Any],
              let raw = plan["任务"] as? [[String: Any]] else { return [] }
        let values = raw.compactMap(Self.parseTask)
        parsedTasks = values
        return values
    }

    func tasks(onTaskDate date: String) -> [PlanTask] {
        allTasks().compactMap { $0.date == date ? $0 : $0.onSegmentDay(date) }
    }

    func todayTasks(on date: Date = Date()) -> [PlanTask] {
        let iso = TaskDate.dayKey(for: date)
        return allTasks().compactMap { $0.matchesDay(date) ? $0 : $0.onSegmentDay(iso) }
    }

    /// 计划里出现过的日期，倒序（最近的在最前）。
    func planDates() -> [String] {
        Array(Set(allTasks().map(\.date))).sorted(by: >)
    }

    /// 新增任务。
    /// - reminderEnabled：是否排到点提醒。存档写 `提醒`，缺省视为开启（兼容旧数据）。
    /// - reminderTime：单独的提醒时间 HH:mm；留空则沿用任务时间。
    @discardableResult
    func addTask(date: String, slot: String, name: String,
                 type: String = "作业", subject: String = "", minutes: Int? = nil,
                 floor: String = "", time: String = "",
                 reminderEnabled: Bool = true, reminderTime: String = "", dueDate: String? = nil, dueTime: String? = nil) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let reminder = reminderTime.trimmingCharacters(in: .whitespacesAndNewlines)
        let legacyKey = "\(date)|\(slot)|\(trimmed)"
        let uuid = TaskIdentityHelper.makeUUID()
        let fullDate = Self.resolvedFullDate(from: date)
        let resolvedSubject = subject=="其他" ? subject : QuickWeekEngine.subject(trimmed, explicit: subject, kind: type)
        do {
          try commitStudyEdit(owner:spaceID,version:dataVersion,keys:["计划"]) { root in
            guard root["计划"] == nil || root["计划"] is [String:Any] else {throw StudyChangeError.invalid}
            var plan = root["计划"] as? [String: Any] ?? ["计划名称": "我的计划"]
            guard plan["任务"] == nil || plan["任务"] is [[String:Any]] else {throw StudyChangeError.invalid}
            var tasks = plan["任务"] as? [[String: Any]] ?? []
            guard !tasks.contains(where:{Self.taskID($0)==legacyKey}) else {throw StudyChangeError.invalid}
            var item: [String: Any] = [
                "id": uuid,
                "taskId": uuid,
                "legacyRefs": [legacyKey],
                "日期": date, "时段": slot, "名称": trimmed,
                "类型": type, "subject": resolvedSubject, "保底": floor, "时间": time,
                "提醒": reminderEnabled
            ]
            if !subject.isEmpty { item["subjectLocked"]=true }
            if let fullDate { item["fullDate"] = fullDate }
            if let dueDate { item["dueDate"] = dueDate }
            if let dueTime { item["dueTime"] = dueTime }
            if reminderEnabled, !reminder.isEmpty { item["提醒时间"] = reminder }
            if let minutes { item["预计分钟"] = minutes }
            tasks.append(item)
            plan["任务"] = tasks
            root["计划"] = plan
          }
          return true
        } catch {
            lastError=error.localizedDescription
            GlobalToastCenter.shared.show(error.localizedDescription)
            return false
        }
    }

    /// 批量新增任务：整批只走一次 `mutate`，保持计划里的未知字段不变。
    /// 写入持久 `id` (UUID) 与 `legacyRefs`，兼容旧键「日期|时段|名称」去重；已有任务和本批重复项都不会再次插入。
    /// - Returns: 实际新增的任务数（不含被去重跳过的任务）。
    @discardableResult
    func addTasks(_ tasks: [PlanTask]) -> Int {
        let drafts = tasks.compactMap { task -> [String: Any]? in
            let name = task.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let legacyKey = "\(task.date)|\(task.slot)|\(name)"
            let uuid = TaskIdentityHelper.normalizedUUID(task.taskUUID) ?? TaskIdentityHelper.makeUUID()
            let refs = TaskIdentityHelper.mergedLegacyRefs(task.legacyRefs, currentKey: legacyKey)
            let fullDate = Self.resolvedFullDate(from: task.date)
            let resolvedSubject = QuickWeekEngine.subject(name, explicit: task.subject, kind: task.type)
            var item: [String: Any] = [
                "id": uuid,
                "taskId": uuid,
                "legacyRefs": refs,
                "日期": task.date, "时段": task.slot, "名称": name,
                "类型": task.type ?? "作业", "subject": resolvedSubject, "保底": task.floor ?? "",
                "时间": task.time ?? "", "提醒": task.reminderEnabled
            ]
            if let fullDate { item["fullDate"] = fullDate }
            if let minutes = task.plannedMinutes { item["预计分钟"] = minutes }
            let reminder = task.reminderTime?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if task.reminderEnabled, !reminder.isEmpty { item["提醒时间"] = reminder }
            return item
        }
        guard !drafts.isEmpty else { return 0 }

        var inserted = 0
        mutate { root in
            var plan = root["计划"] as? [String: Any] ?? ["计划名称": "我的计划"]
            var existing = plan["任务"] as? [[String: Any]] ?? []
            var ids = Set(existing.map(Self.taskID))
            for draft in drafts where ids.insert(Self.taskID(draft)).inserted {
                existing.append(draft)
                inserted += 1
            }
            plan["任务"] = existing
            root["计划"] = plan
        }
        return inserted
    }

    /// 勾选/取消勾选完成。
    /// 勾上走 `finishTask`：结算当前这段并补一条完成记录（与计时页「完成」一致）；
    /// 取消只把状态退回待办，已累计时长保留，避免误点丢数据。
    func toggleTaskDone(_ task: PlanTask, assisted: Bool? = nil) {
        let timer = timer(for: task.id)
        let elapsed = timer.elapsedMs(now: Date())
        if timer.status == "done" {
            writeTimer(id: task.id, status: "todo", elapsedMs: elapsed, lastStart: nil)
        } else {
            finishTask(task, status: "done", elapsedMs: elapsed, assisted:assisted)
        }
    }

    func changeSubject(_ task:PlanTask, to selected:String, owner:String) throws {
        guard selected.isEmpty || selected=="其他" || QuickWeekEngine.knownSubjects.contains(selected) else {throw StudyChangeError.invalid}
        try commitStudyEdit(owner:owner,version:dataVersion,keys:["计划","完成记录"]) { root in
            guard var plan=root["计划"] as? [String:Any],var tasks=plan["任务"] as? [[String:Any]],
                  root["完成记录"] == nil || root["完成记录"] is [[String:Any]] else {throw StudyChangeError.invalid}
            let hits=tasks.indices.filter{ Self.taskID(tasks[$0])==task.id }
            guard hits.count==1,let i=hits.first, let live=Self.parseTask(tasks[i]),live.stableId==task.stableId,
                  live.subject==task.subject,live.subjectLocked==task.subjectLocked else {throw StudyChangeError.stale}
            let subject=selected.isEmpty ? QuickWeekEngine.subject(task.name,kind:task.type) : selected
            tasks[i]["subject"]=subject
            tasks[i]["subjectLocked"] = !selected.isEmpty
            plan["任务"]=tasks
            root["计划"]=plan
            if var rows=root["完成记录"] as? [[String:Any]] {
                for j in rows.indices {
                    let savedID=rows[j]["taskId"] as? String ?? ""
                    guard !savedID.isEmpty,let uuid=live.taskUUID,uuid.caseInsensitiveCompare(savedID) == .orderedSame else {continue}
                    rows[j]["subject"]=subject
                    rows[j]["subjectLocked"] = !selected.isEmpty
                }
                root["完成记录"]=rows
            }
        }
    }

    func setReminder(_ task: PlanTask, enabled: Bool, at: String) throws {
        guard at.isEmpty || ReminderLogic.minute(at) != nil else { throw StudyChangeError.invalid }
        try commitStudyEdit(owner:spaceID, version:dataVersion, keys:["计划"]) { data in
            guard var plan = data["计划"] as? [String:Any], var rows = plan["任务"] as? [[String:Any]] else { throw StudyChangeError.invalid }
            let matches = rows.indices.filter { Self.parseTask(rows[$0]) == task }
            guard matches.count == 1, let i = matches.first else { throw StudyChangeError.stale }
            rows[i]["提醒"] = enabled
            if enabled {
                if at.isEmpty { rows[i].removeValue(forKey:"提醒时间") }
                else { rows[i]["提醒时间"] = at }
            }
            plan["任务"] = rows
            data["计划"] = plan
        }
    }

    func removeTask(id: String) {
        mutate { root in
            if var plan = root["计划"] as? [String: Any],
               var tasks = plan["任务"] as? [[String: Any]] {
                tasks.removeAll { Self.taskID($0) == id }
                plan["任务"] = tasks
                root["计划"] = plan
            }
            if var states = root["任务状态"] as? [String: Any] {
                states.removeValue(forKey: id)
                root["任务状态"] = states
            }
            if var timers = root["任务计时"] as? [String: Any] {
                timers.removeValue(forKey: id)
                root["任务计时"] = timers
            }
        }
    }

    // MARK: - 任务计时 / 状态

    func timer(for id: String) -> TaskTimer {
        let timers = root["任务计时"] as? [String: Any] ?? [:]
        let dict = timers[id] as? [String: Any] ?? [:]
        let statusMap = root["任务状态"] as? [String: Any] ?? [:]
        let saved = statusMap[id] as? String ?? "todo"
        let base = dict["status"] as? String ?? saved
        let status = ["done","已完成"].contains(saved) || ["done","已完成"].contains(base) ? "done" : base
        return TaskTimer(
            status: status,
            elapsedMs: Self.intValue(dict["elapsedMs"]) ?? 0,
            lastStart: Self.intValue(dict["lastStart"]),
            note: dict["note"] as? String ?? "",
            teachRewarded: (dict["teachRewarded"] as? Bool) ?? false,
            roundTargetMs: Self.intValue(dict["roundTargetMs"]),
            roundMinutes: Self.intValue(dict["roundMinutes"]),
            timerDevice: dict["timerDevice"] as? String
        )
    }

    func status(for id: String) -> String {
        timer(for: id).status
    }

    /// 写入计时快照。`lastStart` 用 epoch 毫秒，与主站 `Date.now()` 完全一致。
    func writeTimer(id: String, status: String, elapsedMs: Int, lastStart: Int?, note: String? = nil,
                    roundMinutes: Int? = nil) {
        mutate { root in
            Self.setTimer(&root, id:id, status:status, elapsedMs:elapsedMs, lastStart:lastStart, note:note, roundMinutes:roundMinutes)
        }
    }

    private static func setTimer(_ root: inout [String:Any], id: String, status: String, elapsedMs: Int, lastStart: Int?,
                                 note: String? = nil, roundMinutes: Int? = nil) {
        var states = root["任务状态"] as? [String: Any] ?? [:]
        states[id] = status
        root["任务状态"] = states

        var timers = root["任务计时"] as? [String: Any] ?? [:]
        var entry = timers[id] as? [String: Any] ?? [:]
        entry["status"] = status
        entry["elapsedMs"] = elapsedMs
        if let lastStart {
            entry["lastStart"] = lastStart
        } else {
            entry["lastStart"] = NSNull()
        }
        if status == "running" {
            entry["timerDevice"] = "ios"
            if elapsedMs == 0 || entry["studyHour"] == nil { entry["studyHour"] = Calendar.current.component(.hour, from: Date()) }
            if let roundMinutes {
                let minutes = max(0,min(480,roundMinutes))
                entry["roundMinutes"] = minutes
                if minutes > 0 {
                    entry["roundTargetMs"] = min(Int.max - 28_800_000, max(0,elapsedMs)) + minutes * 60_000
                } else { entry.removeValue(forKey: "roundTargetMs") }
            }
            entry.removeValue(forKey: "roundFinishedAt")
        } else if status == "paused" {
            if roundMinutes == 0 {
                for key in ["roundTargetMs", "roundMinutes", "roundFinishedAt"] { entry.removeValue(forKey: key) }
            } else if let target = entry["roundTargetMs"] as? Int, elapsedMs >= target {
                entry.removeValue(forKey: "roundTargetMs")
                entry["roundFinishedAt"] = Int(Date().timeIntervalSince1970 * 1000)
            }
        } else {
            for k in ["roundTargetMs","roundFinishedAt","roundMinutes"] { entry.removeValue(forKey: k) }
            if status == "todo" {
                entry.removeValue(forKey: "studyHour")
                if elapsedMs == 0, var plan = root["计划"] as? [String: Any],
                   var rows = plan["任务"] as? [[String: Any]], let i = rows.firstIndex(where: { Self.taskID($0) == id }),
                   rows[i]["studyMaterialV1"] != nil {
                    for k in ["studyMaterialV1","remainingAtMs","remainingMin"] { rows[i].removeValue(forKey: k) }
                    plan["任务"] = rows; root["计划"] = plan
                }
            }
        }
        if entry["note"] == nil { entry["note"] = "" }
        if let note { entry["note"] = note }
        if entry["teach"] == nil { entry["teach"] = NSNull() }
        if entry["teachRewarded"] == nil { entry["teachRewarded"] = false }
        timers[id] = entry
        root["任务计时"] = timers
    }

    /// Commit status, timer, stable identity and the completion record together.
    @discardableResult
    func finishTask(_ task: PlanTask, status: String, elapsedMs: Int, from: String = "ios", assisted: Bool? = nil) -> Bool {
        let current = timer(for:task.id)
        guard ["done","stopped"].contains(status), elapsedMs >= 0,
              !(current.isRunning && current.timerDevice == "windows"),
              !["done","stopped"].contains(current.status), !task.markedComplete else { return false }
        let resolvedTaskUUID = TaskIdentityHelper.normalizedUUID(task.taskUUID) ?? TaskIdentityHelper.makeUUID()
        do {
            try commitStudyEdit(owner:spaceID,version:dataVersion,keys:["计划","任务状态","任务计时","完成记录"]) { root in
                guard var plan = root["计划"] as? [String:Any], var tasks = plan["任务"] as? [[String:Any]],
                      root["完成记录"] == nil || root["完成记录"] is [[String:Any]],
                      root["任务计时"] == nil || root["任务计时"] is [String:Any],
                      root["任务状态"] == nil || root["任务状态"] is [String:Any] else { throw StudyChangeError.invalid }
                if let entry = (root["任务计时"] as? [String:Any])?[task.id], !(entry is [String:Any]) { throw StudyChangeError.invalid }
                let hits = tasks.indices.filter { Self.taskID(tasks[$0]) == task.id }
                guard hits.count == 1, let index = hits.first, let live = Self.parseTask(tasks[index]),
                      live.stableId == task.stableId, task.fullDate == live.fullDate, !live.markedComplete else { throw StudyChangeError.stale }
                if live.taskUUID == nil {
                    tasks[index]["id"] = resolvedTaskUUID
                    if tasks[index]["taskId"] == nil { tasks[index]["taskId"] = resolvedTaskUUID }
                    let refs = tasks[index]["legacyRefs"] as? [String] ?? []
                    tasks[index]["legacyRefs"] = TaskIdentityHelper.mergedLegacyRefs(refs,currentKey:task.id)
                    plan["任务"] = tasks
                    root["计划"] = plan
                }
                Self.setTimer(&root,id:task.id,status:status,elapsedMs:elapsedMs,lastStart:nil)
                let resolvedSubject = QuickWeekEngine.subject(for: live)
                var records = root["完成记录"] as? [[String:Any]] ?? []
                var record: [String:Any] = [
                    "id":UUID().uuidString, "taskId":resolvedTaskUUID, "task":task.name, "date":task.date,
                    "slot":task.slot, "type":task.type ?? "", "subject":resolvedSubject, "status":status == "done" ? "已完成" : "已终止",
                    "completedAt":TaskDate.stampFormatter.string(from:Date()),
                    "minutes":(Double(elapsedMs) / 60_000 * 10).rounded() / 10, "from":from
                ]
                if live.subjectLocked { record["subjectLocked"]=true }
                if let estimate = task.plannedMinutes { record["plannedMinutes"] = estimate }
                if let source = live.independentReviewOf { record["independentReviewOf"] = source }
                if status == "done" {
                    CompletionHistory.set(assisted, in:&record)
                    if let sample = Self.completedSample(task: task, root: root, elapsedMs: elapsedMs) { record["studySampleV1"] = sample }
                }
                records.append(record)
                root["完成记录"] = records
            }
        } catch {
            lastError = error.localizedDescription
            GlobalToastCenter.shared.show(error.localizedDescription)
            return false
        }
        let actionResult: LearningActionResult = status == "done" ? .completed : .endedEarly
        let eventSubject = QuickWeekEngine.subject(for: task)
        if let event = LearningEventV1.actionEnded(taskId: resolvedTaskUUID,
                                                  subject: eventSubject == "其他" ? task.type : eventSubject,
                                                  result: actionResult,
                                                  durationSec: max(0, elapsedMs / 1000)) {
            LearningEventStore.shared.record(event, enqueueReviewEvidence: false)
        }
        return true
    }

    // MARK: - 睡眠（主存档 ios.sleep + 独立文件）

    /// 睡眠既写进主存档 `ios.sleep`（随 `/api/save` 上传到云端），
    /// 也保留一份 `sleep-<空间>.json`（与 Windows 端同构，老版本仍可读）。
    /// 早先只写独立文件，导致「本地能看、云端没有」——以主存档为准。
    static let sleepKey = "ios.sleep"

    func sleepEntries() -> [SleepEntry] {
        let object: [String: Any]
        if let snapshot = root[Self.sleepKey] as? [String: Any] {
            object = snapshot
        } else {
            object = legacySleepDictionary()
        }
        return object.compactMap { key, value in
            guard let dict = value as? [String: Any],
                  let hours = Self.doubleValue(dict["hours"]) else { return nil }
            return SleepEntry(date: key,
                              hours: hours,
                              at: dict["at"] as? String,
                              source: dict["source"] as? String)
        }
        .sorted { $0.date > $1.date }
    }

    /// 同一天的时长没变时保留来源与时间戳，避免把重读当作一次新修改。
    @discardableResult
    func writeSleepDays(_ days: [String: Double], source: String) throws -> Int {
        guard !days.isEmpty else { return 0 }
        var rows = root[Self.sleepKey] as? [String: Any] ?? legacySleepDictionary()
        let stamp = TaskDate.stampFormatter.string(from: Date())
        var changes = 0
        for (day, hours) in days where hours.isFinite && hours > 0 && hours <= 24 {
            if let previous = rows[day] as? [String: Any], Self.doubleValue(previous["hours"]) == hours { continue }
            rows[day] = ["hours": hours, "at": stamp, "source": source] as [String: Any]
            changes += 1
        }
        guard changes > 0 else { return 0 }
        try commitStudyEdit(owner: spaceID, version: dataVersion, keys: [Self.sleepKey]) {
            $0[Self.sleepKey] = rows
        }
        // 主存档已写入；旧版镜像失败时保留主存档，重启后按主存档补齐。
        do { try writeSleepFile(snapshot: rows) }
        catch { lastError = "睡眠已保存，旧版副本写入失败。请检查空间后重启。" }
        return changes
    }

    private func legacySleepDictionary() -> [String: Any] {
        guard let data = try? Data(contentsOf: sleepURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }

    private func writeSleepFile(snapshot: [String: Any]) throws {
        try ensureDirectories()
        let data = try JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys, .prettyPrinted])
        try data.write(to: sleepURL, options: .atomic)
        sleepUpdatedAt = Date()
    }

    /// 启动时对齐两处：主存档有 `ios.sleep` 就刷新独立文件；
    /// 只有独立文件（老版本导入的健康数据）就并入主存档并标脏，下一次同步自动上传。
    private func reconcileSleepWithSnapshot() {
        if let snapshot = root[Self.sleepKey] as? [String: Any] {
            try? writeSleepFile(snapshot: snapshot)
            return
        }
        let legacy = legacySleepDictionary()
        guard !legacy.isEmpty else { return }
        mutate { $0[Self.sleepKey] = legacy }
    }

    // MARK: - 持久化

    private func persist() throws {
        try ensureDirectories()
        guard !root.isEmpty, JSONSerialization.isValidJSONObject(root) else {
            throw StoreError.invalidJSON
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
        guard data.count >= 2,
              let verified = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              !verified.isEmpty else {
            throw StoreError.invalidJSON
        }
        try data.write(to: snapshotURL, options: .atomic)
        let readBack = try Data(contentsOf: snapshotURL)
        guard let diskObject = try? JSONSerialization.jsonObject(with: readBack) as? [String: Any],
              !diskObject.isEmpty else {
            throw StoreError.invalidJSON
        }
        upsertRecord(json: data)
    }

    private func preserveCorruptedSnapshot(data: Data, space: String, reason: String) {
        do {
            try fileManager.createDirectory(at: backupsDir, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let target = backupsDir.appendingPathComponent("corrupted-\(Self.fileToken(space))-\(stamp).json")
            if !fileManager.fileExists(atPath: target.path) {
                try data.write(to: target, options: .atomic)
            }
            lastError = "检测到损坏存档（\(reason)），已保留现场备份"
        } catch {
            lastError = "检测到损坏存档（\(reason)）"
        }
    }

    private func ensureDirectories() throws {
        try fileManager.createDirectory(at: snapshotURL.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
    }

    /// 本机是否已经存在任何「账号空间」存档。
    /// 匿名数据只允许被本机第一个账号认领一次；之后再登录新账号一律从空档开始，
    /// 否则每个新账号都会拿到同一份匿名存档，看起来像没做隔离。
    private func hasAnyAccountSpace() -> Bool {
        let prefix = "account-"
        if let context,
           let all = try? context.fetch(FetchDescriptor<SnapshotRecord>()),
           all.contains(where: { $0.user.hasPrefix(prefix) }) {
            return true
        }
        let dir = baseDir.appendingPathComponent("snapshots", isDirectory: true)
        if let names = try? fileManager.contentsOfDirectory(atPath: dir.path),
           names.contains(where: { $0.hasPrefix(prefix) }) {
            return true
        }
        return false
    }

    private func fetchRecord() -> SnapshotRecord? { fetchRecord(space: spaceID) }

    private func fetchRecord(space: String) -> SnapshotRecord? {
        guard let context else { return nil }
        var descriptor = FetchDescriptor<SnapshotRecord>(predicate: #Predicate<SnapshotRecord> { $0.user == space })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    private func upsertRecord(json: Data) {
        guard let context else { return }
        if let record = fetchRecord(space: spaceID) {
            record.json = json
            record.rev = rev
            record.dirty = isDirty
            record.updatedAt = Date()
        } else {
            context.insert(SnapshotRecord(user: spaceID, json: json, rev: rev, dirty: isDirty))
        }
        try? context.save()
    }

    private func applyLoaded(data: Data, rev: Int, dirty: Bool) {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root = object
            hasData = !object.isEmpty
        } else {
            // 存档坏了也不能把上一个空间的残留留在内存里。
            root = Self.emptyDocument
            hasData = false
        }
        self.rev = rev
        isDirty = dirty
    }

    /// 覆盖远端前保留最近 10 份本地快照，供设置页「恢复上一份」。
    private func backupCurrentSnapshot() throws {
        try fileManager.createDirectory(at: backupsDir, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let prefix = Self.fileToken(spaceID) + "-"
        let suffix = stamp + "-" + UUID().uuidString + ".json"
        let target = backupsDir.appendingPathComponent(prefix + suffix)
        let bytes = try snapshotData()
        try bytes.write(to: target, options: .atomic)
        guard try Data(contentsOf: target) == bytes else { throw StudyChangeError.storage }

        // Exact ownership, including when one account name is a prefix of another.
        let files = try fileManager.contentsOfDirectory(at: backupsDir, includingPropertiesForKeys: [.creationDateKey])
            .filter { url in
                let name = url.lastPathComponent
                return name.hasPrefix(prefix) && name.hasSuffix(".json") && name.count == prefix.count + suffix.count &&
                    UUID(uuidString:String(name.dropLast(5).suffix(36))) != nil
            }.sorted {
                let a = try? $0.resourceValues(forKeys:[.creationDateKey]).creationDate
                let b = try? $1.resourceValues(forKeys:[.creationDateKey]).creationDate
                return (a ?? Date.distantPast) > (b ?? Date.distantPast)
            }
        for old in files.dropFirst(10) where old != target { try? fileManager.removeItem(at: old) }
    }

    // MARK: - 解析辅助

    private static func parseTask(_ dict: [String: Any]) -> PlanTask? {
        guard let date = dict["日期"] as? String,
              let name = dict["名称"] as? String else { return nil }
        let taskUUID = TaskIdentityHelper.normalizedUUID(dict["id"] as? String ?? dict["taskId"] as? String)
        let legacyRefs = (dict["legacyRefs"] as? [String]) ?? []
        let rawType = dict["类型"] as? String
        let rawSubject = (dict["subject"] as? String) ?? (dict["科目"] as? String)
        let locked = Self.boolValue(dict["subjectLocked"]) == true
        let resolvedSubject = locked && rawSubject == "其他" ? "其他" : QuickWeekEngine.subject(name, explicit: rawSubject, kind: rawType)
        return PlanTask(
            date: date,
            slot: dict["时段"] as? String ?? "",
            name: name,
            type: rawType,
            subject: resolvedSubject,
            plannedMinutes: Self.intValue(dict["预计分钟"]),
            floor: dict["保底"] as? String,
            time: dict["时间"] as? String,
            reminderEnabled: Self.boolValue(dict["提醒"]) ?? true,
            reminderTime: dict["提醒时间"] as? String,
            taskUUID: taskUUID,
            legacyRefs: legacyRefs,
            fullDate: dict["fullDate"] as? String ?? dict["dateKey"] as? String,
            studySegments: ((dict["weekSegments"] as? [[String: Any]]) ?? []).prefix(144).compactMap { part in
                guard let iso = part["date"] as? String, iso.count == 10, let begin = part["start"] as? Int,
                      let end = part["end"] as? Int, begin >= 0, end > begin, end <= 1440 else { return nil }
                return PlanTask.StudySegment(date: iso, start: begin, end: end)
            },
            dueDate: dict["dueDate"] as? String,
            dueTime: dict["dueTime"] as? String,
            markedComplete: Self.boolValue(dict["completed"]) ?? false,
            independentReviewOf: dict["independentReviewOf"] as? String,
            subjectLocked:locked,
            vocabBatch:dict["vocabBatch"] as? String
        )
    }

    /// 兼容 Win 端跨年 fullDate (YYYY-MM-DD)：仅对合法 ISO 日期或当前年份的新建 M.d 任务写入，绝不盲猜历史年份。
    private static func resolvedFullDate(from raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count == 10, s[s.index(s.startIndex, offsetBy: 4)] == "-", s[s.index(s.startIndex, offsetBy: 7)] == "-" {
            return s
        }
        let parts = s.split(separator: ".")
        guard parts.count == 2,
              let m = Int(parts[0]), (1...12).contains(m),
              let d = Int(parts[1]), (1...31).contains(d) else {
            return nil
        }
        let year = Calendar.current.component(.year, from: Date())
        return String(format: "%04d-%02d-%02d", year, m, d)
    }

    private static func taskID(_ dict: [String: Any]) -> String {
        let date = dict["日期"] as? String ?? ""
        let slot = dict["时段"] as? String ?? ""
        let name = dict["名称"] as? String ?? ""
        return "\(date)|\(slot)|\(name)"
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let number = any as? NSNumber { return number.intValue }
        if let text = any as? String { return Int(text) }
        return nil
    }

    /// 兼容 JSON 里的 bool / 0-1 数字 / "true" 字符串。
    private static func boolValue(_ any: Any?) -> Bool? {
        if let value = any as? Bool { return value }
        if let number = any as? NSNumber { return number.boolValue }
        if let text = any as? String {
            switch text.lowercased() {
            case "true", "1", "yes", "on": return true
            case "false", "0", "no", "off": return false
            default: return nil
            }
        }
        return nil
    }

    private static func doubleValue(_ any: Any?) -> Double? {
        if let number = any as? NSNumber { return number.doubleValue }
        if let text = any as? String { return Double(text) }
        return nil
    }

    // MARK: - 扩展键（PRD 6.5 的 ios.* 对象）

    /// 词汇、日历等新对象以 `ios.` 前缀直接挂在主存档上，
    /// 桌面端未接入前不参与解析，读取方按默认值兜底。
    func rawValue(forKey key: String) -> Any? { root[key] }

    func setRawValue(_ value: Any, forKey key: String) {
        mutate { $0[key] = value }
    }
}
