import CryptoKit
import SwiftUI

extension Notification.Name {
    static let personalLedgerDidUpdate = Notification.Name("todayos.personalLedgerDidUpdate")
}

// MARK: - 原生记账本共享实时仓库（兼容原 ledger-v1 JSON 格式，增删改 0 延迟实时同步）

struct LedgerPlatformItem: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var opening: Int // 单位：分
    var updatedAt: String? = nil
}

struct LedgerRowItem: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var kind: String        // "out" | "in" | "move"
    var amount: Int         // 整数分
    var platform: String    // 平台 ID
    var to: String?         // 转入平台 ID（kind == "move"）
    var category: String    // 分类
    var note: String        // 备注
    var day: String         // yyyy-MM-dd
    var createdAt: String?  // ISO8601
}

/// 供 iOS ↔ Windows E2EE 端到端加密双端同步的账目记录协议
extension LedgerSyncRecord: E2EESyncable {}

struct MilestoneCelebrationEvent: Identifiable, Equatable {
    let id = UUID()
    let goalTitle: String
    let purpose: String
    let reachedStage: Int
    let totalStages: Int
    let isFinalGoal: Bool
}

@MainActor
final class PersonalLedgerSummaryStore: ObservableObject {
    static let shared = PersonalLedgerSummaryStore()

    struct PlatformSummary: Identifiable, Equatable {
        let id: String
        let name: String
        let cents: Int
    }

    @Published private(set) var totalCents: Int = 0
    @Published private(set) var monthInCents: Int = 0
    @Published private(set) var monthOutCents: Int = 0
    @Published private(set) var platforms: [PlatformSummary] = []
    private var removed: [String: String] = [:]
    private static func timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date())
    }
    @Published private(set) var rawPlatforms: [LedgerPlatformItem] = []
    @Published private(set) var rows: [LedgerRowItem] = []
    @Published private(set) var hasLedgerFile: Bool = false
    @Published private(set) var lastSaveError: String? = nil
    @Published var monthlyBudgetCents: Int = 0
    @Published private(set) var savingsGoals: [SavingsGoalItem] = []

    private var activeSpaceID: String = ""
    private var budgetAt: String?
    @Published private(set) var needsSync = false
    @Published private(set) var changeSerial = 0
    @Published private(set) var readOnly = false
    private var savings: LedgerMath.Savings {
        LedgerMath.Savings(goals: savingsGoals, budget: monthlyBudgetCents, budgetAt: budgetAt)
    }
    private static var sourceID: String {
        let key = "todayos.savings.installation.v2"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)).lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    init() {}

    static func goalsKey(for spaceID: String) -> String {
        let token = SHA256.hash(data: Data(spaceID.utf8)).map { String(format: "%02x", $0) }.joined()
        return "todayos.ledger.goals.v1.\(token)"
    }

    func addSavingsGoal(spaceID: String, title: String, purpose: String, targetCents: Int, stageCount: Int) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard activeSpaceID == spaceID, !readOnly, !cleanTitle.isEmpty, cleanTitle.utf16.count <= 120,
              purpose.utf16.count <= 500, (1...LedgerMath.maxCents).contains(targetCents) else { return }
        let item = SavingsGoalItem(
            id: "goal-" + UUID().uuidString,
            title: cleanTitle,
            purpose: purpose.trimmingCharacters(in: .whitespacesAndNewlines),
            targetCents: targetCents,
            savedCents: 0,
            stageCount: min(6, max(2, stageCount)),
            achievedStage: 0, updatedAt: Self.timestamp()
        )
        savingsGoals.insert(item, at: 0)
        persist(spaceID: spaceID)
    }

    /// 往指定存钱目标存入一笔钱，若恰好跨过一个或多个短阶段里程碑，返回庆祝事件触发动效
    func depositToGoal(spaceID: String, goalID: String, addCents: Int) -> MilestoneCelebrationEvent? {
        guard addCents > 0, let idx = savingsGoals.firstIndex(where: { $0.id == goalID }) else { return nil }
        guard activeSpaceID == spaceID, !readOnly, addCents <= depositLimit(savingsGoals[idx]) else { return nil }
        let prevStage = savingsGoals[idx].currentStageReached
        savingsGoals[idx].apply(addCents, from: Self.sourceID, day: Self.todayString(), at: Self.timestamp())
        let nowStage = savingsGoals[idx].currentStageReached
        var event: MilestoneCelebrationEvent? = nil
        if nowStage > prevStage {
            savingsGoals[idx].achievedStage = nowStage
            event = MilestoneCelebrationEvent(
                goalTitle: savingsGoals[idx].title,
                purpose: savingsGoals[idx].purpose,
                reachedStage: nowStage,
                totalStages: savingsGoals[idx].stageCount,
                isFinalGoal: nowStage >= savingsGoals[idx].stageCount
            )
        }
        persist(spaceID: spaceID)
        return event
    }

    func withdraw(spaceID: String, goalID: String, cents: Int) {
        guard activeSpaceID == spaceID, !readOnly, cents > 0,
              let idx = savingsGoals.firstIndex(where: { $0.id == goalID }),
              cents <= savingsGoals[idx].savedCents else { return }
        savingsGoals[idx].apply(-cents, from: Self.sourceID, day: Self.todayString(), at: Self.timestamp())
        persist(spaceID: spaceID)
    }

    func deleteSavingsGoal(spaceID: String, id: String) {
        guard activeSpaceID == spaceID, !readOnly, savingsGoals.contains(where: { $0.id == id }) else { return }
        savingsGoals.removeAll { $0.id == id }
        removed["goal." + id] = Self.timestamp()
        persist(spaceID: spaceID)
    }

    static func ledgerFileURL(for spaceID: String) -> URL {
        let token = SHA256.hash(data: Data(spaceID.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory.appendingPathComponent("ledger-v1-\(token).json")
    }

    static func mirrorKey(for spaceID: String) -> String {
        let token = SHA256.hash(data: Data(spaceID.utf8)).map { String(format: "%02x", $0) }.joined()
        return "todayos.ledger.mirror.v1.\(token)"
    }

    static func budgetKey(for spaceID: String) -> String {
        let token = SHA256.hash(data: Data(spaceID.utf8)).map { String(format: "%02x", $0) }.joined()
        return "todayos.ledger.budget.v1.\(token)"
    }

    func setMonthlyBudget(spaceID: String, cents: Int) {
        guard activeSpaceID == spaceID, !readOnly, (0...LedgerMath.maxCents).contains(cents) else { return }
        monthlyBudgetCents = cents
        budgetAt = Self.timestamp()
        persist(spaceID: spaceID)
    }

    /// 本月剩余天数日均可用金额（单位：分）
    var dailyAllowanceCents: Int? {
        guard monthlyBudgetCents > 0 else { return nil }
        let cal = Calendar.current
        let now = Date()
        let range = cal.range(of: .day, in: .month, for: now)
        let totalDays = range?.count ?? 30
        let todayDay = cal.component(.day, from: now)
        let leftDays = max(1, totalDays - todayDay + 1)
        return LedgerMath.allowance(budget: monthlyBudgetCents, spent: monthOutCents, free: availableSavings, days: leftDays)
    }

    /// 近 7 天每日收支趋势数据（用于多维度工业柱状图）
    var recent7DayTrend: [(label: String, inCents: Int, outCents: Int)] {
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let shortFmt = DateFormatter()
        shortFmt.dateFormat = "MM/dd"
        var result: [(String, Int, Int)] = []
        for offset in stride(from: -6, through: 0, by: 1) {
            guard let d = cal.date(byAdding: .day, value: offset, to: Date()) else { continue }
            let key = fmt.string(from: d)
            let dayIn = rows.filter { $0.day == key && $0.kind == "in" }.reduce(0) { $0 + $1.amount }
            let dayOut = rows.filter { $0.day == key && $0.kind == "out" }.reduce(0) { $0 + $1.amount }
            result.append((shortFmt.string(from: d), dayIn, dayOut))
        }
        return result
    }

    struct GoalFeasibility {
        let statusTag: String
        let detailText: String
        let isHealthy: Bool
        let estimatedDays: Int?
    }

    var availableSavings: Int {
        totalCents - savingsGoals.reduce(0) { $0 + $1.savedCents }
    }

    var spendingReserve: LedgerMath.Reserve {
        var daily = [String: Int]()
        for r in rows where r.kind == "out" { daily[r.day, default: 0] += r.amount }
        return LedgerMath.reserve(daily, free: availableSavings, budget: monthlyBudgetCents, spent: monthOutCents)
    }

    var suggestedGoal: SavingsGoalItem? {
        guard !readOnly, let room = spendingReserve.excess, room > 0,
              !savingsGoals.contains(where: { ($0.dailyDeposits?[Self.todayString()] ?? 0) > 0 }) else { return nil }
        return savingsGoals.filter { $0.remainToNextStageCents > 0 }.min { $0.remainToNextStageCents < $1.remainToNextStageCents }
    }

    func depositLimit(_ goal: SavingsGoalItem) -> Int {
        max(0, min(availableSavings, goal.targetCents - goal.savedCents))
    }

    func evaluateGoalFeasibility(_ goal: SavingsGoalItem) -> GoalFeasibility {
        let remain = goal.targetCents - goal.savedCents
        if availableSavings < 0 {
            return GoalFeasibility(statusTag: "预留不足", detailText: "先核对余额，或取回部分预留。", isHealthy: false, estimatedDays: nil)
        }
        guard remain > 0 else {
            return GoalFeasibility(statusTag: "已达成", detailText: "目标已存满", isHealthy: true, estimatedDays: 0)
        }
        let cal = Calendar.current
        let now = Date()
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        guard let total = LedgerMath.recentRate(goal.dailyDeposits ?? [:], through: now) else {
            return GoalFeasibility(statusTag: "还差 " + Self.formatYuan(remain), detailText: "近 30 天净存入为正且两次存入相隔满 7 天后估算", isHealthy: false, estimatedDays: nil)
        }
        let days = (remain * 30 + total - 1) / total
        guard days <= 3650, let eta = cal.date(byAdding: .day, value: days, to: now) else {
            return GoalFeasibility(statusTag: "长期目标", detailText: "按近 30 天净存入速度需超过10年", isHealthy: false, estimatedDays: nil)
        }
        return GoalFeasibility(statusTag: "约 \(days) 天", detailText: "按近 30 天净存入速度，预计 \(fmt.string(from: eta)) 达成", isHealthy: true, estimatedDays: days)
    }

    /// 本月消费分类占比排行
    var monthCategoryBreakdown: [(category: String, cents: Int, ratio: Double)] {
        let mp = Self.monthPrefix()
        let outs = rows.filter { $0.kind == "out" && $0.day.hasPrefix(mp) }
        guard !outs.isEmpty else { return [] }
        let total = max(1, outs.reduce(0) { $0 + $1.amount })
        var buckets: [String: Int] = [:]
        for r in outs { buckets[r.category, default: 0] += r.amount }
        return buckets.map { (category: $0.key, cents: $0.value, ratio: Double($0.value) / Double(total)) }
            .sorted { $0.cents > $1.cents }
    }

    func reload(spaceID: String) {
        activeSpaceID = spaceID
        budgetAt = nil
        readOnly = false
        lastSaveError = nil
        needsSync = UserDefaults.standard.bool(forKey: Self.mirrorKey(for: spaceID) + ".dirty")
        monthlyBudgetCents = UserDefaults.standard.integer(forKey: Self.budgetKey(for: spaceID))
        if let gData = UserDefaults.standard.data(forKey: Self.goalsKey(for: spaceID)),
           let decodedGoals = try? JSONDecoder().decode([SavingsGoalItem].self, from: gData) {
            savingsGoals = decodedGoals
        } else {
            savingsGoals = []
        }
        let file = Self.ledgerFileURL(for: spaceID)
        let mirror = Self.mirrorKey(for: spaceID)
        let disk = try? Data(contentsOf: file)
        let spare = UserDefaults.standard.data(forKey: mirror)
        // 文件保护或磁盘写入失败时，热备比旧文件新。先尝试上一次写入成功的副本。
        let pending = UserDefaults.standard.bool(forKey: mirror + ".pending")
        let copies = pending ? [spare, disk] : [disk, spare]
        let candidates: [[String: Any]] = copies.compactMap { raw -> [String: Any]? in
            guard let raw, let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
                  obj["rows"] is [[String: Any]], obj["platforms"] is [[String: Any]] else { return nil }
            return obj
        }
        guard let root = candidates.first else {
            readOnly = disk != nil || spare != nil || FileManager.default.fileExists(atPath: file.path)
            if readOnly { lastSaveError = "账本暂时无法读取。请解锁设备后重新打开，原文件已保留。" }
            hasLedgerFile = false
            removed = [:]
            rawPlatforms = Self.defaultPlatforms
            rows = []
            recompute()
            return
        }
        hasLedgerFile = true
        if let raw = root["savingsV2"] as? [String: Any] {
            if let obj = try? JSONSerialization.data(withJSONObject: raw),
               let decoded = try? JSONDecoder().decode(LedgerMath.Savings.self, from: obj) {
                monthlyBudgetCents = decoded.budget
                budgetAt = decoded.budgetAt
                savingsGoals = decoded.goals
            } else {
                readOnly = true
                lastSaveError = "存钱目标无法读取，已暂停写入。请保留原账本并检查备份。"
            }
        }
        removed = root["removed"] as? [String: String] ?? [:]
        var parsedPlatforms: [LedgerPlatformItem] = []
        if let arr = root["platforms"] as? [[String: Any]] {
            for p in arr {
                guard let pid = p["id"] as? String else { continue }
                let name = (p["name"] as? String) ?? "默认"
                let opening = Self.intVal(p["opening"])
                parsedPlatforms.append(LedgerPlatformItem(id: pid, name: name, opening: opening, updatedAt: p["updatedAt"] as? String))
            }
        }
        if parsedPlatforms.isEmpty { parsedPlatforms = Self.defaultPlatforms }
        rawPlatforms = parsedPlatforms

        var parsedRows: [LedgerRowItem] = []
        if let arr = root["rows"] as? [[String: Any]] {
            for (idx, r) in arr.enumerated() {
                let rid = (r["id"] as? String) ?? "row-\(idx)-\(Self.intVal(r["amount"]))"
                let kind = (r["kind"] as? String) ?? "out"
                let amt = Self.intVal(r["amount"])
                let p = (r["platform"] as? String) ?? (parsedPlatforms.first?.id ?? "p0")
                let to = r["to"] as? String
                let cat = (r["category"] as? String) ?? (kind == "in" ? "零花/收入" : (kind == "move" ? "账户互转" : "日常消费"))
                let note = (r["note"] as? String) ?? ""
                let day = (r["day"] as? String) ?? Self.todayString()
                let created = r["createdAt"] as? String
                parsedRows.append(LedgerRowItem(
                    id: rid, kind: kind, amount: amt, platform: p, to: to,
                    category: cat, note: note, day: day, createdAt: created
                ))
            }
        }
        rows = parsedRows.sorted { a, b in
            if a.day != b.day { return a.day > b.day }
            return (a.createdAt ?? a.id) > (b.createdAt ?? b.id)
        }
        recompute()
    }

    func wristCampus(owner:String) -> Int? {
        if activeSpaceID != owner { reload(spaceID:owner) }
        guard activeSpaceID==owner, !readOnly else{return nil}
        return platforms.first(where:{$0.id=="p2" || $0.name.contains("校园卡") || $0.name.contains("饭卡")})?.cents
    }
    func wristAdd(_ x:WristEvent,owner:String) -> Bool {
        if activeSpaceID != owner {reload(spaceID:owner)}
        let id="watch."+x.id
        guard !readOnly,activeSpaceID==owner,let cents=x.cents,let kind=x.kind else{return false}
        if rows.contains(where:{$0.id==id}) || removed[id] != nil{return true}
        let campus=rawPlatforms.first(where:{$0.id=="p2" || $0.name.contains("校园卡") || $0.name.contains("饭卡")})
        if campus==nil {
            guard removed["acct.p2"]==nil else{return false}
            rawPlatforms.append(LedgerPlatformItem(id:"p2",name:"校园卡",opening:0,updatedAt:Self.timestamp()))
        }
        rows.insert(LedgerRowItem(id:id,kind:"out",amount:cents,platform:campus?.id ?? "p2",to:nil,
            category:["打印":"学习","食堂":"餐饮"][kind] ?? kind,note:"手表 · "+kind,day:x.day,createdAt:Self.timestamp()),at:0)
        recompute();persist(spaceID:owner)
        return lastSaveError==nil || UserDefaults.standard.bool(forKey:Self.mirrorKey(for:owner)+".pending")
    }

    func addTransaction(
        spaceID: String,
        kind: String,
        amountCents: Int,
        platformID: String,
        toPlatformID: String? = nil,
        category: String,
        note: String,
        day: String? = nil
    ) {
        if activeSpaceID != spaceID { reload(spaceID: spaceID) }
        guard !readOnly, ["in", "out", "move"].contains(kind), (1...LedgerMath.maxCents).contains(amountCents), rawPlatforms.contains(where: { $0.id == platformID }), kind != "move" || (toPlatformID != platformID && rawPlatforms.contains(where: { $0.id == toPlatformID })) else { return }
        let row = LedgerRowItem(
            id: "r-" + UUID().uuidString,
            kind: kind,
            amount: amountCents,
            platform: platformID,
            to: kind == "move" ? toPlatformID : nil,
            category: category.isEmpty ? (kind == "in" ? "收入" : (kind == "move" ? "互转" : "消费")) : category,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            day: day ?? Self.todayString(),
            createdAt: Self.timestamp()
        )
        rows.insert(row, at: 0)
        recompute()
        persist(spaceID: spaceID)
    }

    func correct(_ original: LedgerRowItem, value: LedgerRowItem, spaceID: String) -> Bool {
        guard spaceID == activeSpaceID, !readOnly, original.id == value.id,
              let idx = rows.firstIndex(of: original), (1...LedgerMath.maxCents).contains(value.amount),
              LedgerMath.validDay(value.day), value.note.utf16.count <= 100,
              rawPlatforms.contains(where: { $0.id == value.platform }),
              value.kind != "move" || (value.to != value.platform && rawPlatforms.contains(where: { $0.id == value.to })) else { return false }
        var row = value
        row.createdAt = Self.timestamp()
        rows[idx] = row
        rows.sort { ($0.day, $0.createdAt ?? "") > ($1.day, $1.createdAt ?? "") }
        recompute()
        persist(spaceID: spaceID)
        return true
    }

    func deleteTransaction(spaceID: String, id: String) {
        if activeSpaceID != spaceID { reload(spaceID: spaceID) }
        guard !readOnly, rows.contains(where: { $0.id == id }) else { return }
        removed[id] = Self.timestamp()
        rows.removeAll { $0.id == id }
        recompute()
        persist(spaceID: spaceID)
    }

    func addPlatform(spaceID: String, name: String, openingCents: Int) {
        if activeSpaceID != spaceID { reload(spaceID: spaceID) }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !readOnly, !clean.isEmpty, clean.utf16.count <= 16 else { return }
        let newID = "p-" + UUID().uuidString
        rawPlatforms.append(LedgerPlatformItem(id: newID, name: clean, opening: openingCents, updatedAt: Self.timestamp()))
        recompute()
        persist(spaceID: spaceID)
    }

    func updatePlatformOpening(spaceID: String, id: String, openingCents: Int) {
        if activeSpaceID != spaceID { reload(spaceID: spaceID) }
        guard !readOnly, let idx = rawPlatforms.firstIndex(where: { $0.id == id }) else { return }
        rawPlatforms[idx].opening = openingCents
        rawPlatforms[idx].updatedAt = Self.timestamp()
        recompute()
        persist(spaceID: spaceID)
    }

    func platformName(for id: String) -> String {
        rawPlatforms.first(where: { $0.id == id })?.name ?? "默认"
    }

    /// 通过 AES-256-GCM E2EE 通道与 Windows 端双向合并记账本流水
    func syncWithDesktop(client: APIClient, passphrase: String, spaceID: String) async throws -> Int {
        if activeSpaceID != spaceID { reload(spaceID: spaceID) }
        guard !readOnly else { throw E2EEError.serverMessage("本机账本无法读取，已暂停同步") }
        let snapshot = rows, accounts = rawPlatforms, deletions = removed, amounts = savings
        var localRecords: [LedgerSyncRecord] = rows.map { r in
            LedgerSyncRecord(
                id: r.id,
                kind: r.kind,
                amount: r.amount,
                platform: r.platform,
                to: r.to ?? "",
                category: r.category,
                note: r.note,
                day: r.day,
                updatedAt: r.createdAt ?? (r.day + "T00:00:00.000Z")
            )
        }
        for p in accounts {
            let stamp = p.updatedAt ?? (p.opening == 0 ? "1970-01-01T00:00:00.000Z" : "2000-01-01T00:00:00.000Z")
            localRecords.append(LedgerSyncRecord(id: "acct." + p.id, kind: "account", amount: p.opening, platform: p.id, to: "", category: "", note: p.name, day: "", updatedAt: stamp))
        }
        for (id, stamp) in deletions {
            localRecords.append(LedgerSyncRecord(id: id, kind: "removed", amount: 0, platform: "", to: "", category: "", note: "", day: "", updatedAt: stamp))
        }
        localRecords.append(contentsOf: amounts.records())
        guard localRecords.count <= 500, Set(localRecords.map(\.id)).count == localRecords.count,
              LedgerMath.savings(from: localRecords) != nil else {
            throw E2EEError.serverMessage("请核对账本记录及 500 条同步上限。本机账本已保留。")
        }
        let merged = try await E2EEVaultClient.syncNamespace("ledger", localItems: localRecords, client: client, passphrase: passphrase) { [weak self] in
            guard let self, self.activeSpaceID == spaceID else { return false }
            return E2EEKeychain.load(user: client.user).utf8.elementsEqual(passphrase.utf8)
        }
        guard E2EEKeychain.load(user: client.user).utf8.elementsEqual(passphrase.utf8),
              activeSpaceID == spaceID, rows == snapshot, rawPlatforms == accounts, removed == deletions, savings == amounts else {
            throw E2EEError.serverMessage("账本已变化，请重新同步")
        }
        let synced = merged.filter { $0.kind == "account" }.sorted { $0.platform < $1.platform }
        let ids = Set(synced.map { $0.platform })
        let entries = merged.filter { ["in", "out", "move"].contains($0.kind) }
        guard let mergedSavings = LedgerMath.savings(from: merged),
              !ids.isEmpty, ids.count == synced.count,
              synced.allSatisfy({ $0.id == "acct." + $0.platform && !$0.note.isEmpty && $0.note.utf16.count <= 16 }),
              entries.allSatisfy({ record in
                  record.amount > 0 && ids.contains(record.platform) && record.note.utf16.count <= 100 &&
                  LedgerMath.validDay(record.day) &&
                  (record.kind == "move" ? (ids.contains(record.to) && record.to != record.platform) : record.to.isEmpty)
              }) else {
            throw E2EEError.serverMessage("请检查流水、目标及关联账户，已保留本机账本")
        }
        savingsGoals = mergedSavings.goals
        monthlyBudgetCents = mergedSavings.budget
        budgetAt = mergedSavings.budgetAt
        rawPlatforms = synced.map { LedgerPlatformItem(id: $0.platform, name: $0.note, opening: $0.amount, updatedAt: $0.updatedAt) }
        removed = merged.filter { $0.kind == "removed" }.reduce(into: [:]) { $0[$1.id] = $1.updatedAt }
        rows = entries.map { rec in
            LedgerRowItem(
                id: rec.id,
                kind: rec.kind,
                amount: rec.amount,
                platform: rec.platform,
                to: rec.to.isEmpty ? nil : rec.to,
                category: rec.category,
                note: rec.note,
                day: rec.day,
                createdAt: rec.updatedAt
            )
        }.sorted { a, b in
            if a.day != b.day { return a.day > b.day }
            return (a.createdAt ?? a.id) > (b.createdAt ?? b.id)
        }
        recompute()
        persist(spaceID: spaceID, synced: true)
        return rows.count
    }

    private func recompute() {
        var balMap: [String: Int] = [:]
        for p in rawPlatforms { balMap[p.id] = p.opening }

        let monthPrefix = Self.monthPrefix()
        var mIn = 0
        var mOut = 0

        for r in rows {
            switch r.kind {
            case "in":
                balMap[r.platform, default: 0] += r.amount
                if r.day.hasPrefix(monthPrefix) { mIn += r.amount }
            case "out":
                balMap[r.platform, default: 0] -= r.amount
                if r.day.hasPrefix(monthPrefix) { mOut += r.amount }
            case "move":
                balMap[r.platform, default: 0] -= r.amount
                if let to = r.to, !to.isEmpty { balMap[to, default: 0] += r.amount }
            default:
                break
            }
        }

        var list: [PlatformSummary] = []
        var total = 0
        for p in rawPlatforms {
            let b = balMap[p.id] ?? 0
            total += b
            list.append(PlatformSummary(id: p.id, name: p.name, cents: b))
        }
        platforms = list
        totalCents = total
        monthInCents = mIn
        monthOutCents = mOut
    }

    private func persist(spaceID: String, synced: Bool = false) {
        guard activeSpaceID == spaceID, !readOnly,
              let data = try? JSONEncoder().encode(savings),
              let goalObject = try? JSONSerialization.jsonObject(with: data) else { return }
        let file = Self.ledgerFileURL(for: spaceID)
        let payload: [String: Any] = [
            "v": 1,
            "removed": removed,
            "savingsV2": goalObject,
            "platforms": rawPlatforms.map { p -> [String: Any] in
                var value: [String: Any] = ["id": p.id, "name": p.name, "opening": p.opening]
                if let stamp = p.updatedAt { value["updatedAt"] = stamp }
                return value
            },
            "rows": rows.map { r -> [String: Any] in
                var d: [String: Any] = [
                    "id": r.id,
                    "kind": r.kind,
                    "amount": r.amount,
                    "platform": r.platform,
                    "category": r.category,
                    "note": r.note,
                    "day": r.day
                ]
                if let to = r.to { d["to"] = to }
                if let c = r.createdAt { d["createdAt"] = c }
                return d
            }
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) {
            let defaults = UserDefaults.standard
            let mirror = Self.mirrorKey(for: spaceID)
            needsSync = !synced
            if !synced { changeSerial &+= 1 }
            defaults.set(data, forKey: mirror)
            defaults.set(true, forKey: mirror + ".pending")
            defaults.set(needsSync, forKey: mirror + ".dirty")
            if let old = try? JSONEncoder().encode(savingsGoals) { defaults.set(old, forKey: Self.goalsKey(for: spaceID)) }
            defaults.set(monthlyBudgetCents, forKey: Self.budgetKey(for: spaceID))
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file, options: [.atomic])
                defaults.removeObject(forKey: mirror + ".pending")
                hasLedgerFile = true
                lastSaveError = nil
            } catch {
                lastSaveError = "主文件写入受限，已安全保存至本机热备：\(error.localizedDescription)"
            }
        }
        NotificationCenter.default.post(name: .personalLedgerDidUpdate, object: nil)
    }

    static func formatYuan(_ cents: Int) -> String {
        let sign = cents < 0 ? "-" : ""
        let absVal = abs(cents)
        return String(format: "%@¥%.2f", sign, Double(absVal) / 100.0)
    }

    private static var defaultPlatforms: [LedgerPlatformItem] {
        [
            LedgerPlatformItem(id: "p0", name: "微信", opening: 0),
            LedgerPlatformItem(id: "p1", name: "支付宝", opening: 0),
            LedgerPlatformItem(id: "p2", name: "校园卡", opening: 0),
            LedgerPlatformItem(id: "p3", name: "现金", opening: 0)
        ]
    }

    private static func todayString() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private static func monthPrefix() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f.string(from: Date())
    }

    private static func intVal(_ any: Any?) -> Int {
        if let v = any as? Int { return v }
        if let v = any as? Double, v.isFinite, abs(v) <= Double(LedgerMath.maxCents) { return Int(v.rounded()) }
        if let s = any as? String, let v = Int(s) { return v }
        return 0
    }
}

// MARK: - 独立全屏原生记账本页面（统一白狼星轨鎏金风格 · 0 延迟实时刷新）

struct PersonalLedgerPage: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var ledger = PersonalLedgerSummaryStore.shared

    var quick = false

    @State private var syncingDesktop = false

    @State private var kind: String = "out" // out | in | move
    @State private var amountText: String = ""
    @State private var selectedPlatformID: String = "p0"
    @State private var toPlatformID: String = "p1"
    @State private var selectedCategory: String = "餐饮"
    @State private var noteText: String = ""
    @State private var filterKind: String = "all" // all | out | in | move
    @State private var showAddPlatform = false
    @State private var newPlatformName = ""
    @State private var newPlatformOpening = ""
    @State private var showBudgetAlert = false
    @State private var budgetInputText = ""
    @State private var showNewGoalSheet = false
    @State private var newGoalTitle = ""
    @State private var newGoalPurpose = ""
    @State private var newGoalTarget = ""
    @State private var newGoalStages = 4
    @State private var depositGoalTarget: SavingsGoalItem?
    @State private var withdrawing = false
    @State private var removeGoal: SavingsGoalItem?
    @State private var removeRow: LedgerRowItem?
    @State private var correction: LedgerRowItem?
    @State private var entryDate = Date()
    @State private var rowLimit = 60
    @State private var syncMessage = ""
    @State private var queueSync = false
    @State private var searchText = ""
    @State private var goalValidation = ""
    @State private var depositAmountText = ""
    @State private var celebrationEvent: MilestoneCelebrationEvent? = nil
    @State private var feedbackMsg: String?

    private var outCategories: [String] { ["餐饮", "学习资料", "交通", "零食饮品", "日用", "娱乐", "其他"] }
    private var inCategories: [String] { ["零花钱", "奖学金", "兼职/红包", "退费", "其他收入"] }

    private var activeCategories: [String] {
        kind == "in" ? inCategories : (kind == "move" ? ["账户互转"] : outCategories)
    }

    private var filteredRows: [LedgerRowItem] {
        let word = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return ledger.rows.filter { row in
            guard filterKind == "all" || row.kind == filterKind else { return false }
            guard !word.isEmpty else { return true }
            let fields = [row.day, row.category, row.note, ledger.platformName(for: row.platform),
                          row.to.map { ledger.platformName(for: $0) } ?? "", PersonalLedgerSummaryStore.formatYuan(row.amount)]
            return fields.contains { $0.localizedCaseInsensitiveContains(word) }
        }
    }

    var body: some View {
        content
            .sheet(item: $correction) { row in
                LedgerCorrectionView(row: row, accounts: ledger.rawPlatforms) { replacement in
                    ledger.correct(row, value: replacement, spaceID: store.spaceID)
                }
            }
            .confirmationDialog("删除这笔流水并重算余额？", isPresented: Binding(get: { removeRow != nil }, set: { if !$0 { removeRow = nil } }),
                                titleVisibility: .visible, presenting: removeRow) { row in
                Button("删除 " + PersonalLedgerSummaryStore.formatYuan(row.amount), role: .destructive) {
                    guard ledger.rows.contains(row) else { feedbackMsg = "流水已变化，请重新确认"; return }
                    ledger.deleteTransaction(spaceID: store.spaceID, id: row.id)
                }
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("删除目标会释放预留，不改变总余额。", isPresented: Binding(get: { removeGoal != nil }, set: { if !$0 { removeGoal = nil } }),
                                titleVisibility: .visible, presenting: removeGoal) { item in
                Button("删除「\(item.title)」", role: .destructive) {
                    guard ledger.savingsGoals.contains(item) else { feedbackMsg = "目标已变化，请重新确认"; return }
                    ledger.deleteSavingsGoal(spaceID: store.spaceID, id: item.id)
                }
                Button("取消", role: .cancel) {}
            }
            .onReceive(NotificationCenter.default.publisher(for: .verifiedVaultChanged)) { note in
                guard (note.object as? String) == auth.effectiveUser.lowercased() else { return }
                syncMessage = ""
                Task { await syncLedgerWithDesktop(silent: true) }
            }
            .onChange(of: ledger.changeSerial) { _, _ in
                Task { await syncLedgerWithDesktop(silent: true) }
            }
    }

    private var content: some View {
        LSPage(no: "05L", en: "LEDGER", title: "个人记账本",
               subtitle: "",
               sideTop: "LOCAL", sideBottom: "\(ledger.rows.count) 笔", back: !quick) {

            // 1. Nano Banana 3 鎏金星轨总资产卡
            assetHeroCard
            if !syncMessage.isEmpty || ledger.needsSync {
                Text(syncMessage.isEmpty ? "已保存到本机，待同步" : syncMessage)
                    .font(.footnote).foregroundStyle(ledger.needsSync ? DS.Palette.warning : DS.Palette.text2)
            }

            if let saveErr = ledger.lastSaveError {
                Text(saveErr)
                    .font(.caption)
                    .foregroundStyle(DS.Palette.warning)
                    .padding(DS.Spacing.control)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.warning.opacity(0.45), lineWidth: 1))
            }

            // 1.5 月度预算与日均可用卡片 + 分类消费占比
            budgetAndCategoryCard

            // 1.8 存钱目标与多阶段里程碑（达成即触发星芒庆祝动效）
            savingsGoalsSection

            // 2. 各平台余额横滑条 + 新增账户
            platformStrip

            // 3. 快速记一笔（支出 / 收入 / 互转）
            LSSection(index: "01", title: "记一笔", trailing: kind == "out" ? "支出" : (kind == "in" ? "收入" : "互转"))
            quickEntryCard
            if !quick { LedgerMonthView(rows:ledger.rows) }

            // 4. 账目流水与筛选
            LSSection(index: "02", title: "账目明细", trailing: "\(filteredRows.count) 笔")
            historySection
        }
        .onAppear {
            ledger.reload(spaceID: store.spaceID)
            if let first = ledger.rawPlatforms.first {
                selectedPlatformID = first.id
                toPlatformID = ledger.rawPlatforms.dropFirst().first?.id ?? first.id
            }
        }
        .onChange(of: store.spaceID) { _, newSpace in
            correction = nil
            removeGoal = nil; removeRow = nil; depositGoalTarget = nil; celebrationEvent = nil
            showNewGoalSheet = false; showAddPlatform = false; showBudgetAlert = false
            selectedPlatformID = "p0"; toPlatformID = "p1"
            amountText = ""; noteText = ""; newGoalTitle = ""; newGoalTarget = ""; newGoalPurpose = ""
            depositAmountText = ""; searchText = ""; budgetInputText = ""; newPlatformName = ""; newPlatformOpening = ""
            feedbackMsg = nil; syncMessage = ""; queueSync = false
            ledger.reload(spaceID: newSpace)
            validateSelection()
        }
        .task(id: store.spaceID) {
            guard !quick, !ledger.readOnly, !Task.isCancelled else { return }
            await syncLedgerWithDesktop(silent: true)
        }
        .alert("设置本月生活费预算", isPresented: $showBudgetAlert) {
            TextField("月预算金额（元，如 1200）", text: $budgetInputText)
                .keyboardType(.decimalPad)
            Button("取消", role: .cancel) { budgetInputText = "" }
            Button("保存预算") {
                guard let cents = LedgerMath.parse(budgetInputText) else {
                    syncMessage = "预算请填非负金额，最多两位小数。填 0 可关闭预算。"
                    return
                }
                ledger.setMonthlyBudget(spaceID: store.spaceID, cents: cents)
                    SchoolBudgetNotice.check(ledger,owner:store.spaceID)
                budgetInputText = ""
            }
        }
        .alert("新增资金账户", isPresented: $showAddPlatform) {
            TextField("账户名称（如 银行卡）", text: $newPlatformName)
            TextField("初始余额（元，如 500）", text: $newPlatformOpening)
                .keyboardType(.decimalPad)
            Button("取消", role: .cancel) { newPlatformName = ""; newPlatformOpening = "" }
            Button("添加") {
                guard let cents = LedgerMath.parse(newPlatformOpening.isEmpty ? "0" : newPlatformOpening, signed: true),
                      newPlatformName.utf16.count <= 16, !newPlatformName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    syncMessage = "请核对期初余额，账户名需为 1 至 16 字。"
                    return
                }
                ledger.addPlatform(spaceID: store.spaceID, name: newPlatformName, openingCents: cents)
                newPlatformName = ""
                newPlatformOpening = ""
            }
        }
        .sheet(isPresented: $showNewGoalSheet) {
            newSavingsGoalSheet.studyToneColorScheme()
        }
        .alert((withdrawing ? "取回预留" : "存入目标") + " · \(depositGoalTarget?.title ?? "")", isPresented: Binding(
            get: { depositGoalTarget != nil }, set: { if !$0 { depositGoalTarget = nil } }
        ), presenting: depositGoalTarget) { goal in
            TextField("金额（元）", text: $depositAmountText).keyboardType(.decimalPad)
            Button("取消", role: .cancel) { depositAmountText = "" }
            Button(withdrawing ? "确认取回" : "确认存入") { changeSavings(goal) }
        } message: { goal in
            let amount = withdrawing ? goal.savedCents : ledger.depositLimit(goal)
            Text("最多 " + PersonalLedgerSummaryStore.formatYuan(amount) + "，只调整预留，总余额不变。")
        }
        .overlay {
            if let celeb = celebrationEvent {
                MilestoneCelebrationOverlay(event: celeb) {
                    withAnimation(.easeOut(duration: 0.22)) {
                        celebrationEvent = nil
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
    }

    private var assetHeroCard: some View {
        let isLight = (colorScheme == .light)
        return VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("TOTAL BALANCE · 我的总余额")
                        .font(DS.Typography.tag)
                        .foregroundStyle(isLight ? Color(hex: 0x8A5E0A) : DS.Palette.brass)
                    Text(PersonalLedgerSummaryStore.formatYuan(ledger.totalCents))
                        .font(.system(size: 30, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(isLight ? Color(hex: 0x101926) : .white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer()
                Button {
                    Task { await syncLedgerWithDesktop() }
                } label: {
                    HStack(spacing: DS.Spacing.xs) {
                        Image(systemName: syncingDesktop ? "arrow.triangle.2.circlepath" : "laptopcomputer.and.iphone")
                            .font(.caption2.weight(.bold))
                        Text(syncingDesktop ? "同步中" : "同步电脑")
                            .font(DS.Typography.micro.weight(.bold))
                    }
                    .foregroundStyle(isLight ? Color(hex: 0x101926) : DS.Palette.brass)
                    .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.tight)
                    .background((isLight ? Color.white : Color.black).opacity(0.45))
                    .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(syncingDesktop || ledger.readOnly)
                if quick {
                    Button("完成") { dismiss() }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                        .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                        .background(DS.Palette.card3)
                }
            }

            HStack(spacing: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("本月支出")
                        .font(DS.Typography.micro.weight(.semibold))
                        .foregroundStyle(isLight ? Color(hex: 0x4A5E74) : Color.white.opacity(0.68))
                    Text(PersonalLedgerSummaryStore.formatYuan(ledger.monthOutCents))
                        .font(.system(size: 14, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(DS.Palette.danger)
                }
                Spacer()
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("本月收入")
                        .font(DS.Typography.micro.weight(.semibold))
                        .foregroundStyle(isLight ? Color(hex: 0x4A5E74) : Color.white.opacity(0.68))
                    Text(PersonalLedgerSummaryStore.formatYuan(ledger.monthInCents))
                        .font(.system(size: 14, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(DS.Palette.success)
                }
                Spacer()
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("本月结余")
                        .font(DS.Typography.micro.weight(.semibold))
                        .foregroundStyle(isLight ? Color(hex: 0x4A5E74) : Color.white.opacity(0.68))
                    Text(PersonalLedgerSummaryStore.formatYuan(ledger.monthInCents - ledger.monthOutCents))
                        .font(.system(size: 14, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(isLight ? Color(hex: 0x101926) : DS.Palette.brass)
                }
            }
        }
        .padding(DS.Layout.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Color.clear
                .overlay {
                    Image(isLight ? "StarWolfLedgerBannerDay" : "StarWolfLedgerBanner")
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: isLight
                            ? [Color.white.opacity(0.92), Color.white.opacity(0.68)]
                            : [Color(hex: 0x0B111C, opacity: 0.88), Color(hex: 0x0B111C, opacity: 0.42)],
                        startPoint: .leading, endPoint: .trailing
                    )
                }
                .allowsHitTesting(false)
        }
        .clipShape(CutCornerShape(cut: 12))
        .contentShape(CutCornerShape(cut: 12))
        .overlay { CutCornerShape(cut: 12).stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1).allowsHitTesting(false) }
    }

    private var spendingSlices: [StudyCashWheel.Slice] {
        let palette = [DS.Palette.accent, DS.Palette.success, DS.Palette.brass, DS.Palette.cold,
                       DS.Palette.rust, DS.Palette.active, DS.Palette.text3]
        return ledger.monthCategoryBreakdown.enumerated().compactMap { index, item in
            guard item.cents > 0 else { return nil }
            return StudyCashWheel.Slice(category:item.category, value:item.cents, tint:palette[index % palette.count])
        }
    }

    private var budgetAndCategoryCard: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack {
                    Label("本月预算与日均可用", systemImage: "chart.pie.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    Spacer()
                    Button(ledger.monthlyBudgetCents > 0 ? "改预算" : "设月预算") {
                        DSHaptics.tap()
                        budgetInputText = ledger.monthlyBudgetCents > 0 ? String(format: "%.2f", Double(ledger.monthlyBudgetCents) / 100.0) : ""
                        showBudgetAlert = true
                    }
                    .font(DS.Typography.micro.weight(.bold))
                    .foregroundStyle(DS.Palette.brass)
                    .buttonStyle(.plain)
                }

                if let daily = ledger.dailyAllowanceCents {
                    let ratio = min(1.0, Double(ledger.monthOutCents) / Double(max(1, ledger.monthlyBudgetCents)))
                    HStack {
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text("剩余日均可用")
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.text3)
                            Text(PersonalLedgerSummaryStore.formatYuan(daily))
                                .font(.system(size: 18, weight: .bold, design: .monospaced).monospacedDigit())
                                .foregroundStyle(ledger.monthOutCents > ledger.monthlyBudgetCents ? DS.Palette.danger : DS.Palette.success)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: DS.Spacing.xxs) {
                            Text("预算 \(PersonalLedgerSummaryStore.formatYuan(ledger.monthlyBudgetCents))")
                                .font(DS.Typography.micro.monospaced())
                                .foregroundStyle(DS.Palette.text3)
                            Text(ledger.monthOutCents > ledger.monthlyBudgetCents
                                 ? "已超出 " + PersonalLedgerSummaryStore.formatYuan(ledger.monthOutCents - ledger.monthlyBudgetCents)
                                 : "已用 \(Int(ratio * 100))%")
                                .font(DS.Typography.small.monospaced().weight(.bold))
                                .foregroundStyle(ratio > 0.85 ? DS.Palette.danger : DS.Palette.brass)
                        }
                    }
                    LSProgressBar(value: ratio, tint: ratio > 0.85 ? DS.Palette.danger : DS.Palette.brass, height: 4)
                } else {
                    Text("设置月预算后显示每天可用金额。")
                        .font(DS.Typography.micro)
                        .foregroundStyle(DS.Palette.text3)
                }

                if !ledger.monthCategoryBreakdown.isEmpty {
                    Text("钱花在哪").font(DS.Typography.cardTitle)
                    StudyCashWheel(slices: spendingSlices)
                }

                // 近 7 日收支双柱迷你工业图表
                let trend = ledger.recent7DayTrend
                let maxVal = max(100, trend.map { max($0.inCents, $0.outCents) }.max() ?? 100)
                Divider()
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    HStack {
                        Text("近 7 日收支节奏")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(DS.Palette.text2)
                        Spacer()
                        HStack(spacing: DS.Spacing.sm) {
                            Label("收", systemImage: "circle.fill").font(DS.Typography.micro).foregroundStyle(DS.Palette.success)
                            Label("支", systemImage: "circle.fill").font(DS.Typography.micro).foregroundStyle(DS.Palette.danger)
                        }
                    }
                    HStack(alignment: .bottom, spacing: DS.Spacing.tight) {
                        ForEach(trend, id: \.label) { pt in
                            VStack(spacing: DS.Spacing.xxs) {
                                HStack(alignment: .bottom, spacing: DS.Spacing.xxs) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(DS.Palette.success.opacity(pt.inCents > 0 ? 0.88 : 0.16))
                                        .frame(width: 6, height: max(4, CGFloat(pt.inCents) / CGFloat(maxVal) * 38))
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(DS.Palette.danger.opacity(pt.outCents > 0 ? 0.88 : 0.16))
                                        .frame(width: 6, height: max(4, CGFloat(pt.outCents) / CGFloat(maxVal) * 38))
                                }
                                .frame(height: 40, alignment: .bottom)
                                Text(pt.label.suffix(2))
                                    .font(DS.Typography.micro.monospaced())
                                    .foregroundStyle(DS.Palette.text4)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 存钱目标与多阶段里程碑模块

    private var savingsGoalsSection: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack {
                    Label("存钱心愿与阶段里程碑", systemImage: "star.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    Spacer()
                    Button {
                        DSHaptics.tap()
                        goalValidation = ""; showNewGoalSheet = true
                    } label: {
                        Label("新建目标", systemImage: "plus")
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, DS.Spacing.sm).padding(.vertical, DS.Spacing.xs)
                            .background(DS.Palette.brass)
                    }
                    .buttonStyle(.plain)
                }

                Text((ledger.availableSavings < 0 ? "预留缺口 " : "未预留余额 ") + PersonalLedgerSummaryStore.formatYuan(abs(ledger.availableSavings)))
                .font(.caption)
                .foregroundStyle(DS.Palette.text3)
                if !ledger.savingsGoals.isEmpty {
                    let reserve = ledger.spendingReserve
                    if let room = reserve.excess {
                        Text("生活费留足 " + PersonalLedgerSummaryStore.formatYuan(reserve.protectedCents)
                             + " · 可再存 " + PersonalLedgerSummaryStore.formatYuan(room))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.Palette.brass)
                        Text(reserve.modeled ? "按近 28 天的 \(reserve.days) 个支出日区分平日、周末，多留一天，与剩余预算取较高值。" : "支出记录较少，先留足本月未用预算。")
                            .font(.caption2).foregroundStyle(DS.Palette.text3)
                    } else {
                        Text("记录 6 个支出日并跨满一周，或先设置预算，再估算可存金额。")
                            .font(.caption).foregroundStyle(DS.Palette.text3)
                    }
                }
                if ledger.savingsGoals.isEmpty {
                    Text("新建目标后可以分阶段预留。存入和取回都不会改变总余额。")
                        .font(DS.Typography.micro)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                } else {
                    VStack(spacing: DS.Spacing.control) {
                        ForEach(ledger.savingsGoals) { goal in
                            savingsGoalCard(goal)
                        }
                    }
                }
            }
        }
    }

    private func savingsGoalCard(_ goal: SavingsGoalItem) -> some View {
        let reached = goal.currentStageReached
        let isDone = reached >= goal.stageCount
        return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    HStack(spacing: DS.Spacing.tight) {
                        Text(goal.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                        Text("阶段 \(reached)/\(goal.stageCount)")
                            .font(DS.Typography.micro.monospaced().weight(.bold))
                            .foregroundStyle(isDone ? DS.Palette.success : DS.Palette.brass)
                            .padding(.horizontal, DS.Spacing.xs).padding(.vertical, 1.5)
                            .background((isDone ? DS.Palette.success : DS.Palette.brass).opacity(0.16))
                    }
                    if !goal.purpose.isEmpty {
                        Text("为了：\(goal.purpose)")
                            .font(DS.Typography.micro)
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(1)
                    }
                    let eval = ledger.evaluateGoalFeasibility(goal)
                    HStack(spacing: DS.Spacing.xs) {
                        Text(eval.statusTag)
                            .font(DS.Typography.micro.weight(.bold))
                            .foregroundStyle(eval.isHealthy ? DS.Palette.success : DS.Palette.warning)
                            .padding(.horizontal, DS.Spacing.xs).padding(.vertical, 1.5)
                            .background((eval.isHealthy ? DS.Palette.success : DS.Palette.warning).opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: DS.Layout.marker))
                        Text(eval.detailText)
                            .font(DS.Typography.micro)
                            .foregroundStyle(DS.Palette.text4)
                            .lineLimit(2)
                    }
                    .padding(.top, DS.Spacing.xxs)
                }
                Spacer(minLength: 4)
                Button {
                    DSHaptics.tap()
                    withdrawing = false
                    let suggested = min(ledger.spendingReserve.excess ?? 0, goal.remainToNextStageCents)
                    depositAmountText = suggested > 0 ? String(format: "%.2f", Double(suggested) / 100) : ""
                    depositGoalTarget = goal
                } label: {
                    Text(isDone ? "已存满" : ledger.depositLimit(goal) > 0 ? "+ 存入" : "余额不足")
                        .font(DS.Typography.micro.weight(.bold))
                        .foregroundStyle(isDone ? DS.Palette.success : .black)
                        .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.xs)
                        .background(isDone ? DS.Palette.success.opacity(0.16) : DS.Palette.brass)
                }
                .buttonStyle(.plain)

                .disabled(ledger.depositLimit(goal) == 0)

                Button(role: .destructive) {
                    removeGoal = goal
                } label: {
                    Image(systemName: "trash")
                        .font(DS.Typography.micro)
                        .foregroundStyle(DS.Palette.text4)
                        .padding(DS.Spacing.xs)
                }
                .buttonStyle(.plain)
            }

            if goal.savedCents > 0 {
                HStack {
                    if goal.savedCents > goal.targetCents {
                        Text("预留超出目标 " + PersonalLedgerSummaryStore.formatYuan(goal.savedCents - goal.targetCents))
                            .font(.caption).foregroundStyle(DS.Palette.warning)
                    }
                    Spacer()
                    Button("取回部分预留") {
                        withdrawing = true; depositAmountText = ""; depositGoalTarget = goal
                    }.font(.caption).buttonStyle(.plain).foregroundStyle(DS.Palette.cold)
                }
            }
            // 分段短阶段里程碑星轨条
            HStack(spacing: DS.Spacing.xs) {
                ForEach(1...max(1, goal.stageCount), id: \.self) { stage in
                    let stageStart = Double(stage - 1) / Double(goal.stageCount)
                    let stageEnd = Double(stage) / Double(goal.stageCount)
                    let localFill = min(1.0, max(0.0, (goal.progress - stageStart) / max(0.001, stageEnd - stageStart)))
                    let unlocked = (reached >= stage)
                    VStack(spacing: DS.Spacing.xxs) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(DS.Palette.separator)
                                Rectangle()
                                    .fill(unlocked ? DS.Palette.success : DS.Palette.brass)
                                    .frame(width: g.size.width * localFill)
                            }
                        }
                        .frame(height: 5)
                        HStack(spacing: DS.Spacing.xxs) {
                            FourPointStarShape()
                                .fill(unlocked ? DS.Palette.brass : DS.Palette.text5)
                                .frame(width: 7, height: 7)
                            Text("S\(stage)")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(unlocked ? DS.Palette.brass : DS.Palette.text4)
                        }
                    }
                }
            }

            HStack {
                Text("已存 \(PersonalLedgerSummaryStore.formatYuan(goal.savedCents)) / \(PersonalLedgerSummaryStore.formatYuan(goal.targetCents))")
                    .font(DS.Typography.micro.monospaced().weight(.semibold))
                    .foregroundStyle(DS.Palette.text2)
                Spacer()
                if isDone {
                    Text("已达成终极心愿")
                        .font(DS.Typography.micro.weight(.bold))
                        .foregroundStyle(DS.Palette.success)
                } else {
                    Text("距第 \(reached + 1) 阶段差 \(PersonalLedgerSummaryStore.formatYuan(goal.remainToNextStageCents))")
                        .font(DS.Typography.micro.monospaced())
                        .foregroundStyle(DS.Palette.cold)
                }
            }
        }
        .padding(DS.Spacing.control)
        .background(DS.Palette.card3)
        .overlay(Rectangle().stroke(isDone ? DS.Palette.success.opacity(0.45) : DS.Palette.separator, lineWidth: 1))
    }

    private var newSavingsGoalSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("存钱目标名称")
                            .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text2)
                        TextField("如：降噪耳机 / 毕业旅行 / 机械键盘", text: $newGoalTitle)
                            .font(.subheadline)
                            .padding(DS.Spacing.control).studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("为了什么（心愿动力）")
                            .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text2)
                        TextField("如：奖励自己模考进步 30 名", text: $newGoalPurpose)
                            .font(.subheadline)
                            .padding(DS.Spacing.control).studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("目标总金额（元）")
                            .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text2)
                        TextField("如：1200", text: $newGoalTarget)
                            .keyboardType(.decimalPad)
                            .font(DS.Typography.reading.monospaced().weight(.bold))
                            .padding(DS.Spacing.control).background(DS.Palette.card)
                            .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
                    }

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        HStack {
                            Text("拆分为短阶段里程碑")
                                .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text2)
                            Spacer()
                            Text("\(newGoalStages) 个阶段")
                                .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.brass)
                        }
                        HStack(spacing: DS.Spacing.sm) {
                            ForEach([2, 3, 4, 5, 6], id: \.self) { n in
                                Button("\(n) 阶段") {
                                    DSHaptics.tap()
                                    newGoalStages = n
                                }
                                .font(.caption.weight(.bold))
                                .foregroundStyle(newGoalStages == n ? .black : DS.Palette.text2)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(newGoalStages == n ? DS.Palette.brass : DS.Palette.card)
                                .overlay(Rectangle().stroke(newGoalStages == n ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                                .buttonStyle(.plain)
                            }
                        }
                        if let total = LedgerMath.parse(newGoalTarget), total > 0 {
                            let step = (total + newGoalStages - 1) / newGoalStages
                            Text("首个阶段需存入 " + PersonalLedgerSummaryStore.formatYuan(step))
                                .font(.footnote).foregroundStyle(DS.Palette.cold)
                        }
                    }
                    if !goalValidation.isEmpty {
                        Text(goalValidation).font(.footnote).foregroundStyle(DS.Palette.warning)
                    }
                    Button {
                        guard let cents = LedgerMath.parse(newGoalTarget), cents > 0, newGoalTitle.utf16.count <= 120, newGoalPurpose.utf16.count <= 500,
                              !newGoalTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            goalValidation = "请输入目标名称和大于零的金额，最多两位小数。"
                            return
                        }
                        ledger.addSavingsGoal(
                            spaceID: store.spaceID,
                            title: newGoalTitle,
                            purpose: newGoalPurpose,
                            targetCents: cents,
                            stageCount: newGoalStages
                        )
                        newGoalTitle = ""
                        newGoalPurpose = ""
                        newGoalTarget = ""
                        newGoalStages = 4
                        showNewGoalSheet = false
                    } label: {
                        Text("创建存钱目标")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .padding(.top, DS.Spacing.sm)
                }
                .padding(DS.Spacing.airy)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("新建存钱目标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showNewGoalSheet = false }
                }
            }
        }
    }

    private var platformStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.sm) {
                ForEach(ledger.platforms) { p in
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text(p.name)
                            .font(DS.Typography.micro.weight(.semibold))
                            .foregroundStyle(DS.Palette.text2)
                        Text(PersonalLedgerSummaryStore.formatYuan(p.cents))
                            .font(.system(size: 13, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundStyle(p.cents < 0 ? DS.Palette.danger : DS.Palette.text1)
                    }
                    .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.sm)
                    .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                    .overlay(alignment: .topLeading) { Rectangle().fill(DS.Palette.brass).frame(width: 18, height: 2) }
                }

                Button {
                    DSHaptics.tap()
                    showAddPlatform = true
                } label: {
                    VStack(spacing: DS.Spacing.xxs) {
                        Image(systemName: "plus")
                            .font(.caption.weight(.bold))
                        Text("加账户")
                            .font(DS.Typography.micro.weight(.semibold))
                    }
                    .foregroundStyle(DS.Palette.brass)
                    .padding(.horizontal, DS.Spacing.md).padding(.vertical, DS.Spacing.sm)
                    .background(DS.Palette.card3)
                    .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func applyPreset(_ name:String) {
        if name == "充值" && ledger.rawPlatforms.count < 2 {
            feedbackMsg = "请先添加一个转入账户。"
            return
        }
        kind = name == "充值" ? "move" : "out"
        switch name {
        case "早餐","午晚餐": selectedCategory = "餐饮"
        case "资料打印","教辅": selectedCategory = "学习资料"
        case "充值": selectedCategory = "账户互转"
        default: selectedCategory = "交通"
        }
        if noteText.isEmpty || ["早餐","午晚餐","资料打印","教辅","交通","充值"].contains(noteText) { noteText = name }
        validateSelection()
        if kind == "move", let card = ledger.rawPlatforms.first(where:{ $0.id != selectedPlatformID && ($0.name.contains("校园") || $0.name.contains("饭卡")) }) {
            toPlatformID = card.id
        }
        feedbackMsg = kind == "move" ? "充值按互转记录，请核对转入账户。" : nil
    }

    private var quickEntryCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:DS.Spacing.sm) {
                        ForEach(["早餐","午晚餐","资料打印","教辅","交通","充值"],id:\.self) { label in
                            Button(label) { applyPreset(label) }
                                .buttonStyle(.bordered)
                                .disabled(ledger.readOnly)
                        }
                    }
                }
                // 类型分段：支出 / 收入 / 互转
                HStack(spacing: DS.Spacing.tight) {
                    kindButton("out", title: "支出", tint: DS.Palette.danger)
                    kindButton("in", title: "收入", tint: DS.Palette.success)
                    kindButton("move", title: "账户互转", tint: DS.Palette.cold)
                }

                DatePicker("记账日期", selection: $entryDate, in: ...Date(), displayedComponents: .date)
                    .font(.subheadline).environment(\.locale, Locale(identifier: "zh_CN"))
                // 金额输入 + 账户选择
                HStack(spacing: DS.Spacing.sm) {
                    HStack(spacing: DS.Spacing.xs) {
                        Text("¥")
                            .font(DS.Typography.reading.monospaced().weight(.bold))
                            .foregroundStyle(DS.Palette.brass)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(DS.Typography.headline.monospaced().weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                    }
                    .padding(.horizontal, DS.Spacing.control).frame(height: 42)
                    .background(DS.Palette.card3)
                    .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))

                    Picker("账户", selection: $selectedPlatformID) {
                        ForEach(ledger.rawPlatforms) { p in
                            Text(p.name).tag(p.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(.horizontal, DS.Spacing.sm).frame(height: 42)
                    .studyPanel(DS.Palette.card3)
                }

                if kind == "move" {
                    HStack {
                        Text("转入目标账户")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                        Spacer()
                        Picker("转入", selection: $toPlatformID) {
                            ForEach(ledger.rawPlatforms) { p in
                                Text(p.name).tag(p.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(activeCategories, id: \.self) { cat in
                                let picked = (selectedCategory == cat)
                                Button {
                                    DSHaptics.tap()
                                    selectedCategory = cat
                                } label: {
                                    Text(cat)
                                        .font(.system(size: 11, weight: picked ? .bold : .medium))
                                        .foregroundStyle(picked ? DS.Palette.brass : DS.Palette.text2)
                                        .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                                        .background(picked ? DS.Palette.brass.opacity(0.16) : DS.Palette.card3)
                                        .overlay(Rectangle().stroke(picked ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                HStack(spacing: DS.Spacing.sm) {
                    TextField("备注（如 食堂午饭 / 数学练习册）", text: $noteText)
                        .font(DS.Typography.caption)
                        .padding(.horizontal, DS.Spacing.control).frame(height: 38)
                        .studyPanel(DS.Palette.card3)

                    Button {
                        submitEntry()
                    } label: {
                        Text("入账")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, DS.Layout.gutter).frame(height: 38)
                            .background(DS.Palette.brass)
                    }
                    .buttonStyle(.plain)
                }

                if let feedbackMsg {
                    Text(feedbackMsg)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.success)
                }
            }
        }
    }

    private func kindButton(_ code: String, title: String, tint: Color) -> some View {
        let active = (kind == code)
        return Button {
            DSHaptics.tap()
            kind = code
            selectedCategory = activeCategories.first ?? "其他"
        } label: {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(active ? tint : DS.Palette.text2)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(active ? tint.opacity(0.16) : DS.Palette.card3)
                .overlay(Rectangle().stroke(active ? tint : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func submitEntry() {
        guard !ledger.readOnly else { return }
        guard let cents = LedgerMath.parse(amountText), cents > 0, noteText.utf16.count <= 100 else {
            feedbackMsg = "金额须大于 0 且最多两位小数，备注限 100 字"
            return
        }
        guard ledger.rawPlatforms.contains(where: { $0.id == selectedPlatformID }),
              kind != "move" || ledger.rawPlatforms.contains(where: { $0.id == toPlatformID }) else {
            feedbackMsg = "请重新选择有效账户"
            return
        }
        if kind == "move" && selectedPlatformID == toPlatformID {
            feedbackMsg = "转出与转入账户不能相同"
            return
        }
        let day = LedgerCorrectionView.formatter.string(from: entryDate)
        let before = ledger.rows.count
        ledger.addTransaction(
            spaceID: store.spaceID,
            kind: kind,
            amountCents: cents,
            platformID: selectedPlatformID,
            toPlatformID: kind == "move" ? toPlatformID : nil,
            category: selectedCategory,
            note: noteText, day: day
        )
        guard ledger.rows.count == before + 1 else {
            feedbackMsg = "未记入，请检查金额、账户和账本状态。"
            return
        }
        DSHaptics.success()
        SchoolBudgetNotice.check(ledger,owner:store.spaceID)
        amountText = ""
        noteText = ""
        entryDate = Date()
        feedbackMsg = "已实时入账，当前总余额 \(PersonalLedgerSummaryStore.formatYuan(ledger.totalCents))"
    }

    private func validateSelection() {
        if !ledger.rawPlatforms.contains(where: { $0.id == selectedPlatformID }) {
            selectedPlatformID = ledger.rawPlatforms.first?.id ?? ""
        }
        if selectedPlatformID == toPlatformID || !ledger.rawPlatforms.contains(where: { $0.id == toPlatformID }) {
            toPlatformID = ledger.rawPlatforms.first { $0.id != selectedPlatformID }?.id ?? selectedPlatformID
        }
    }

    private func changeSavings(_ goal: SavingsGoalItem) {
        guard !ledger.readOnly, let current = ledger.savingsGoals.first(where: { $0.id == goal.id }) else { return }
        let limit = withdrawing ? current.savedCents : ledger.depositLimit(current)
        guard let cents = LedgerMath.parse(depositAmountText), cents > 0, cents <= limit else {
            syncMessage = "请填大于零的金额，最多 " + PersonalLedgerSummaryStore.formatYuan(limit)
            return
        }
        depositAmountText = ""
        if withdrawing {
            ledger.withdraw(spaceID: store.spaceID, goalID: current.id, cents: cents)
        } else if let event = ledger.depositToGoal(spaceID: store.spaceID, goalID: current.id, addCents: cents) {
            DSHaptics.success()
            withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { celebrationEvent = event }
        }
    }

    private func syncLedgerWithDesktop(silent: Bool = false) async {
        guard !syncingDesktop else { queueSync = true; return }
        let space = store.spaceID
        let user = auth.effectiveUser.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        syncingDesktop = true
        defer { syncingDesktop = false }
        repeat {
            queueSync = false
            syncMessage = ""
            let pass = E2EEKeychain.load(user: auth.effectiveUser)
            guard !pass.isEmpty else {
                if !silent { syncMessage = "在「我的 → 账号与加密同步」设置与电脑相同的密钥。" }
                return
            }
            guard LocalStore.space(space, matchesAccount: user) else {
                if !silent { syncMessage = "请先切换到登录账号的账本。" }
                return
            }
            guard let client = await sync.activeClient(), client.user.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == user,
                  store.spaceID == space else {
                if store.spaceID == space { syncMessage = "未连接到同一账号的同步服务，请联网后重试。" }
                return
            }
            guard pass.utf8.elementsEqual(E2EEKeychain.load(user: user).utf8) else {
                queueSync = true
                continue
            }
            do {
                let total = try await ledger.syncWithDesktop(client: client, passphrase: pass, spaceID: space)
                guard store.spaceID == space else { return }
                validateSelection()
                syncMessage = "已同步 \(total) 笔流水、\(ledger.savingsGoals.count) 个目标及预算"
            } catch {
                guard store.spaceID == space else { return }
                if !pass.utf8.elementsEqual(E2EEKeychain.load(user: user).utf8) {
                    queueSync = true
                    continue
                }
                if !Task.isCancelled {
                    syncMessage = (error as? E2EEError)?.errorDescription ?? "本机记录已保留，请检查网络和登录状态后再同步。"
                }
            }
        } while queueSync && store.spaceID == space && !Task.isCancelled
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.control) {
            HStack(spacing: DS.Spacing.tight) {
                filterChip("all", title: "全部")
                filterChip("out", title: "支出")
                filterChip("in", title: "收入")
                filterChip("move", title: "互转")
            }

            TextField("查备注、分类、账户或日期", text: $searchText)
                .textFieldStyle(.roundedBorder).onChange(of: searchText) { _, _ in rowLimit = 60 }
            if filteredRows.isEmpty {
                DSCard(padding: DS.Layout.gutter) {
                    VStack(spacing: DS.Spacing.tight) {
                        Image(systemName: "tray")
                            .font(.title3)
                            .foregroundStyle(DS.Palette.text3)
                        Text("暂无对应账目，在上方输入金额即可实时记账")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text3)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                DSCard(padding: DS.Spacing.control) {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredRows.prefix(rowLimit).enumerated()), id: \.element.id) { idx, row in
                            HStack(spacing: DS.Spacing.control) {
                                Circle()
                                    .fill(row.kind == "in" ? DS.Palette.success : (row.kind == "move" ? DS.Palette.cold : DS.Palette.danger))
                                    .frame(width: 7, height: 7)
                                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                    HStack(spacing: DS.Spacing.tight) {
                                        Text(row.category)
                                            .font(DS.Typography.bodyStrong)
                                            .foregroundStyle(DS.Palette.text1)
                                        Text(row.kind == "move"
                                             ? "\(ledger.platformName(for: row.platform)) → \(ledger.platformName(for: row.to ?? ""))"
                                             : ledger.platformName(for: row.platform))
                                            .font(DS.Typography.micro.weight(.semibold))
                                            .foregroundStyle(DS.Palette.text3)
                                            .padding(.horizontal, DS.Spacing.xs).padding(.vertical, 1)
                                            .background(DS.Palette.card3)
                                    }
                                    HStack(spacing: DS.Spacing.tight) {
                                        Text(row.day)
                                            .font(DS.Typography.micro.monospaced())
                                            .foregroundStyle(DS.Palette.text4)
                                        if !row.note.isEmpty {
                                            Text("· \(row.note)")
                                                .font(DS.Typography.micro)
                                                .foregroundStyle(DS.Palette.text3)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                Spacer(minLength: 4)
                                Text((row.kind == "in" ? "+" : (row.kind == "move" ? "⇄ " : "-")) + PersonalLedgerSummaryStore.formatYuan(row.amount))
                                    .font(.system(size: 13, weight: .bold, design: .monospaced).monospacedDigit())
                                    .foregroundStyle(row.kind == "in" ? DS.Palette.success : (row.kind == "move" ? DS.Palette.cold : DS.Palette.text1))

                                Menu {
                                    Button("修改流水") { correction = row }
                                    Button("删除流水", role: .destructive) { removeRow = row }
                                } label: {
                                    Image(systemName: "ellipsis.circle").frame(width: 36, height: 40)
                                }.accessibilityLabel("编辑这笔流水")
                            }
                            .padding(.vertical, DS.Spacing.sm)

                            if idx < min(filteredRows.count, rowLimit) - 1 {
                                Rectangle().fill(DS.Palette.separator).frame(height: 0.5)
                            }
                        }
                        if filteredRows.count > rowLimit {
                            Button("继续显示 \(min(60, filteredRows.count - rowLimit)) 笔") { rowLimit += 60 }
                        }
                    }
                }
            }
        }
    }

    private func filterChip(_ code: String, title: String) -> some View {
        let active = (filterKind == code)
        return Button {
            DSHaptics.tap()
            filterKind = code
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? DS.Palette.brass : DS.Palette.text2)
                .padding(.horizontal, DS.Spacing.control).padding(.vertical, DS.Spacing.tight)
                .background(active ? DS.Palette.brass.opacity(0.16) : DS.Palette.card)
                .overlay(Rectangle().stroke(active ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}


// MARK: - 存钱阶段达成专属星芒礼花庆祝动效（零常驻性能开销，触发时单次绽放）

private struct MilestoneCelebrationOverlay: View {
    let event: MilestoneCelebrationEvent
    let onDismiss: () -> Void

    @State private var burst = false

    private let particles: [(angle: Double, dist: CGFloat, size: CGFloat, isGold: Bool)] = [
        (0, 96, 11, true), (30, 82, 8, false), (60, 104, 12, true),
        (90, 86, 9, false), (120, 102, 11, true), (150, 80, 7, false),
        (180, 98, 12, true), (210, 84, 8, false), (240, 106, 11, true),
        (270, 88, 9, false), (300, 100, 12, true), (330, 82, 8, false)
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            ZStack {
                // 星芒扩散粒子环
                ForEach(0..<particles.count, id: \.self) { idx in
                    let p = particles[idx]
                    let rad = p.angle * Double.pi / 180.0
                    FourPointStarShape()
                        .fill(p.isGold ? DS.Palette.brass : (event.isFinalGoal ? DS.Palette.success : DS.Palette.cold))
                        .frame(width: p.size, height: p.size)
                        .offset(
                            x: burst ? CGFloat(cos(rad)) * p.dist : 0,
                            y: burst ? CGFloat(sin(rad)) * p.dist : 0
                        )
                        .scaleEffect(burst ? 1.0 : 0.2)
                        .opacity(burst ? 0.0 : 1.0)
                        .animation(.easeOut(duration: 1.15).delay(Double(idx % 3) * 0.05), value: burst)
                }

                // 中央神圣星狐庆祝卡
                VStack(spacing: DS.Spacing.md) {
                    ZStack {
                        Circle()
                            .stroke((event.isFinalGoal ? DS.Palette.success : DS.Palette.brass).opacity(0.45), lineWidth: 1.5)
                            .frame(width: 72, height: 72)
                            .scaleEffect(burst ? 1.25 : 0.7)
                            .opacity(burst ? 0.25 : 0.9)
                            .animation(.easeOut(duration: 0.9), value: burst)

                        FourPointStarShape()
                            .fill(event.isFinalGoal ? DS.Palette.success : DS.Palette.brass)
                            .frame(width: 40, height: 40)
                            .scaleEffect(burst ? 1.08 : 0.45)
                            .animation(.spring(response: 0.45, dampingFraction: 0.58), value: burst)
                    }

                    Text(event.isFinalGoal
                         ? "GOAL COMPLETE · 终极心愿达成！"
                         : "STAGE \(event.reachedStage) / \(event.totalStages) · 阶段里程碑达成！")
                        .font(DS.Typography.micro.monospaced().weight(.black))
                        .foregroundStyle(event.isFinalGoal ? DS.Palette.success : DS.Palette.brass)

                    Text(event.goalTitle)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                        .multilineTextAlignment(.center)

                    if !event.purpose.isEmpty {
                        Text("「为了：\(event.purpose)」")
                            .font(.caption)
                            .foregroundStyle(DS.Palette.text2)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        DSHaptics.tap()
                        onDismiss()
                    } label: {
                        Text(event.isFinalGoal ? "收下这份成就感" : "向下一阶段继续出发")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(event.isFinalGoal ? DS.Palette.success : DS.Palette.brass)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, DS.Spacing.xs)
                }
                .padding(DS.Layout.section)
                .frame(maxWidth: 300)
                .background(DS.Palette.card)
                .clipShape(CutCornerShape(cut: 14))
                .overlay { CutCornerShape(cut: 14).stroke(DS.Palette.brass.opacity(0.55), lineWidth: 1.2) }
                .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
            }
        }
        .onAppear {
            burst = true
        }
    }
}

private struct LedgerCorrectionView: View {
    @Environment(\.dismiss) private var dismiss
    let row: LedgerRowItem
    let accounts: [LedgerPlatformItem]
    let submit: (LedgerRowItem) -> Bool
    @State private var draft: LedgerRowItem
    @State private var amount: String
    @State private var date: Date
    @State private var error = ""

    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init(row: LedgerRowItem, accounts: [LedgerPlatformItem], submit: @escaping (LedgerRowItem) -> Bool) {
        self.row = row
        self.accounts = accounts
        self.submit = submit
        _draft = State(initialValue: row)
        _date = State(initialValue: Self.formatter.date(from: row.day) ?? Date())
        _amount = State(initialValue: String(format: "%.2f", Double(row.amount) / 100))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("金额（元）", text: $amount).keyboardType(.decimalPad)
                DatePicker("日期", selection: $date, in: ...Date(), displayedComponents: .date)
                Picker("账户", selection: $draft.platform) {
                    ForEach(accounts) { p in Text(p.name).tag(p.id) }
                }
                if row.kind == "move" {
                    Picker("转入", selection: $draft.to) {
                        ForEach(accounts) { p in Text(p.name).tag(Optional(p.id)) }
                    }
                }
                TextField("分类", text: $draft.category)
                TextField("备注", text: $draft.note)
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("修改流水")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let cents = LedgerMath.parse(amount), cents > 0, draft.note.utf16.count <= 100,
                              draft.category.utf16.count <= 24, !draft.category.trimmingCharacters(in: .whitespaces).isEmpty,
                              row.kind != "move" || draft.to != draft.platform else {
                            error = "请核对金额、账户和分类，转出与转入不能相同。"
                            return
                        }
                        draft.amount = cents
                        draft.day = Self.formatter.string(from: date)
                        if submit(draft) { dismiss() } else { error = "账本已变化，请返回核对再修改。" }
                    }
                }
            }
        }.environment(\.locale, Locale(identifier: "zh_CN"))
    }
}
