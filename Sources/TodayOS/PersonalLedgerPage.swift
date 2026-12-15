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
struct LedgerSyncRecord: E2EESyncable, Equatable {
    let id: String
    var kind: String
    var amount: Int
    var platform: String
    var to: String
    var category: String
    var note: String
    var day: String
    var updatedAt: String
}

/// 存钱目标（支持“为了什么”心愿寄语 + 将长期目标拆分为多个短阶段里程碑）
struct SavingsGoalItem: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var title: String
    var purpose: String
    var targetCents: Int
    var savedCents: Int
    var stageCount: Int         // 2...6 个短阶段
    var achievedStage: Int      // 已解锁的最高阶段数

    var progress: Double {
        guard targetCents > 0 else { return 0 }
        return min(1.0, Double(savedCents) / Double(targetCents))
    }

    var currentStageReached: Int {
        guard targetCents > 0, stageCount > 0 else { return 0 }
        let ratio = Double(savedCents) / Double(targetCents)
        return min(stageCount, Int(floor(ratio * Double(stageCount) + 1e-9)))
    }

    var nextStageTargetCents: Int {
        let nextStage = min(stageCount, currentStageReached + 1)
        return Int((Double(targetCents) * Double(nextStage) / Double(max(1, stageCount))).rounded())
    }

    var remainToNextStageCents: Int {
        max(0, nextStageTargetCents - savedCents)
    }
}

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
    @Published private(set) var rawPlatforms: [LedgerPlatformItem] = []
    @Published private(set) var rows: [LedgerRowItem] = []
    @Published private(set) var hasLedgerFile: Bool = false
    @Published private(set) var lastSaveError: String? = nil
    @Published var monthlyBudgetCents: Int = 0
    @Published private(set) var savingsGoals: [SavingsGoalItem] = []

    private var activeSpaceID: String = ""

    init() {}

    static func goalsKey(for spaceID: String) -> String {
        let token = SHA256.hash(data: Data(spaceID.utf8)).map { String(format: "%02x", $0) }.joined()
        return "todayos.ledger.goals.v1.\(token)"
    }

    func addSavingsGoal(spaceID: String, title: String, purpose: String, targetCents: Int, stageCount: Int) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, targetCents > 0 else { return }
        let item = SavingsGoalItem(
            id: "goal-" + UUID().uuidString.prefix(8),
            title: cleanTitle,
            purpose: purpose.trimmingCharacters(in: .whitespacesAndNewlines),
            targetCents: targetCents,
            savedCents: 0,
            stageCount: min(6, max(2, stageCount)),
            achievedStage: 0
        )
        savingsGoals.insert(item, at: 0)
        persistGoals(spaceID: spaceID)
    }

    /// 往指定存钱目标存入一笔钱，若恰好跨过一个或多个短阶段里程碑，返回庆祝事件触发动效
    func depositToGoal(spaceID: String, goalID: String, addCents: Int) -> MilestoneCelebrationEvent? {
        guard addCents > 0, let idx = savingsGoals.firstIndex(where: { $0.id == goalID }) else { return nil }
        let prevStage = savingsGoals[idx].achievedStage
        savingsGoals[idx].savedCents += addCents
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
        persistGoals(spaceID: spaceID)
        return event
    }

    func deleteSavingsGoal(spaceID: String, id: String) {
        savingsGoals.removeAll { $0.id == id }
        persistGoals(spaceID: spaceID)
    }

    private func persistGoals(spaceID: String) {
        if let data = try? JSONEncoder().encode(savingsGoals) {
            UserDefaults.standard.set(data, forKey: Self.goalsKey(for: spaceID))
            UserDefaults.standard.synchronize()
        }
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
        monthlyBudgetCents = max(0, cents)
        UserDefaults.standard.set(monthlyBudgetCents, forKey: Self.budgetKey(for: spaceID))
    }

    /// 本月剩余天数日均可用金额（单位：分）
    var dailyAllowanceCents: Int? {
        guard monthlyBudgetCents > 0 else { return nil }
        let remainBudget = monthlyBudgetCents - monthOutCents
        let cal = Calendar.current
        let now = Date()
        let range = cal.range(of: .day, in: .month, for: now)
        let totalDays = range?.count ?? 30
        let todayDay = cal.component(.day, from: now)
        let leftDays = max(1, totalDays - todayDay + 1)
        return remainBudget / leftDays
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

    /// 根据当前月收入/支出净储蓄速率，实时动态评估存钱目标预计达成时间与可行性
    func evaluateGoalFeasibility(_ goal: SavingsGoalItem) -> GoalFeasibility {
        let remain = max(0, goal.targetCents - goal.savedCents)
        if remain == 0 {
            return GoalFeasibility(statusTag: "已达成", detailText: "心愿资金已全部到位 ✦", isHealthy: true, estimatedDays: 0)
        }
        let cal = Calendar.current
        let dayOfMonth = max(1, cal.component(.day, from: Date()))
        // 本月日均净储蓄（分/天）；若无收入则结合本月预算余量做保守估算
        let netMonth = monthInCents - monthOutCents
        var dailySaveRate: Double = Double(netMonth) / Double(dayOfMonth)
        if dailySaveRate <= 0, monthlyBudgetCents > 0 {
            let budgetLeft = monthlyBudgetCents - monthOutCents
            if budgetLeft > 0 {
                dailySaveRate = Double(budgetLeft) / Double(max(1, 30 - dayOfMonth + 1)) * 0.35
            }
        }
        if dailySaveRate <= 50 { // 低于 0.5 元/天
            let suggestCut = max(5, Int((Double(remain) / 6000.0).rounded(.up)))
            return GoalFeasibility(
                statusTag: "偏紧 · 需调整",
                detailText: "当前净储蓄偏低，建议先录入本月生活费/收入或日均缩减约 ¥\(suggestCut) 非必要开支",
                isHealthy: false,
                estimatedDays: nil
            )
        }
        let estDays = max(1, Int((Double(remain) / dailySaveRate).rounded(.up)))
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let etaDate = cal.date(byAdding: .day, value: min(estDays, 1800), to: Date()).map { fmt.string(from: $0) } ?? ""
        if estDays <= 45 {
            return GoalFeasibility(
                statusTag: "充裕 · 可轻松达成",
                detailText: "按当前日均净存 \(Self.formatYuan(Int(dailySaveRate))) 测算，约 \(estDays) 天（\(etaDate)）达成",
                isHealthy: true,
                estimatedDays: estDays
            )
        } else if estDays <= 120 {
            return GoalFeasibility(
                statusTag: "稳健 · 节奏良好",
                detailText: "按当前储蓄速率测算，约 \(estDays) 天（\(etaDate)）达成，保持预算即可",
                isHealthy: true,
                estimatedDays: estDays
            )
        } else {
            return GoalFeasibility(
                statusTag: "长线 · 建议提速",
                detailText: "按当前速率需约 \(estDays) 天，建议适当提高单次存入或控制日均开支",
                isHealthy: false,
                estimatedDays: estDays
            )
        }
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
        monthlyBudgetCents = UserDefaults.standard.integer(forKey: Self.budgetKey(for: spaceID))
        if let gData = UserDefaults.standard.data(forKey: Self.goalsKey(for: spaceID)),
           let decodedGoals = try? JSONDecoder().decode([SavingsGoalItem].self, from: gData) {
            savingsGoals = decodedGoals
        } else {
            savingsGoals = []
        }
        let file = Self.ledgerFileURL(for: spaceID)
        // 双写热备读取：优先沙盒 JSON 文件，若缺失则自动从 UserDefaults 镜像无损恢复
        let rawData: Data? = (try? Data(contentsOf: file)) ?? UserDefaults.standard.data(forKey: Self.mirrorKey(for: spaceID))
        guard let data = rawData,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            hasLedgerFile = false
            rawPlatforms = Self.defaultPlatforms
            rows = []
            recompute()
            return
        }
        hasLedgerFile = true

        var parsedPlatforms: [LedgerPlatformItem] = []
        if let arr = root["platforms"] as? [[String: Any]] {
            for p in arr {
                guard let pid = p["id"] as? String else { continue }
                let name = (p["name"] as? String) ?? "默认"
                let opening = Self.intVal(p["opening"])
                parsedPlatforms.append(LedgerPlatformItem(id: pid, name: name, opening: opening))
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
        guard amountCents > 0 else { return }
        let row = LedgerRowItem(
            id: "r-" + UUID().uuidString.prefix(10),
            kind: kind,
            amount: amountCents,
            platform: platformID,
            to: kind == "move" ? toPlatformID : nil,
            category: category.isEmpty ? (kind == "in" ? "收入" : (kind == "move" ? "互转" : "消费")) : category,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            day: day ?? Self.todayString(),
            createdAt: ISO8601DateFormatter().string(from: Date())
        )
        rows.insert(row, at: 0)
        recompute()
        persist(spaceID: spaceID)
    }

    func deleteTransaction(spaceID: String, id: String) {
        if activeSpaceID != spaceID { reload(spaceID: spaceID) }
        rows.removeAll { $0.id == id }
        recompute()
        persist(spaceID: spaceID)
    }

    func addPlatform(spaceID: String, name: String, openingCents: Int) {
        if activeSpaceID != spaceID { reload(spaceID: spaceID) }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let newID = "p\(rawPlatforms.count)-\(Int(Date().timeIntervalSince1970) % 10000)"
        rawPlatforms.append(LedgerPlatformItem(id: newID, name: clean, opening: openingCents))
        recompute()
        persist(spaceID: spaceID)
    }

    func updatePlatformOpening(spaceID: String, id: String, openingCents: Int) {
        if activeSpaceID != spaceID { reload(spaceID: spaceID) }
        guard let idx = rawPlatforms.firstIndex(where: { $0.id == id }) else { return }
        rawPlatforms[idx].opening = openingCents
        recompute()
        persist(spaceID: spaceID)
    }

    func platformName(for id: String) -> String {
        rawPlatforms.first(where: { $0.id == id })?.name ?? "默认"
    }

    /// 通过 AES-256-GCM E2EE 通道与 Windows 端双向合并记账本流水
    func syncWithDesktop(client: APIClient, passphrase: String, spaceID: String) async throws -> Int {
        if activeSpaceID != spaceID { reload(spaceID: spaceID) }
        let localRecords: [LedgerSyncRecord] = rows.map { r in
            LedgerSyncRecord(
                id: r.id,
                kind: r.kind,
                amount: r.amount,
                platform: r.platform,
                to: r.to ?? "",
                category: r.category,
                note: r.note,
                day: r.day,
                updatedAt: r.createdAt ?? ISO8601DateFormatter().string(from: Date())
            )
        }
        let merged = try await E2EEVaultClient.syncNamespace("ledger", localItems: localRecords, client: client, passphrase: passphrase)
        rows = merged.map { rec in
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
        persist(spaceID: spaceID)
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

    private func persist(spaceID: String) {
        let file = Self.ledgerFileURL(for: spaceID)
        let payload: [String: Any] = [
            "v": 1,
            "platforms": rawPlatforms.map { ["id": $0.id, "name": $0.name, "opening": $0.opening] },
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
            // 1. 写入 UserDefaults 热备镜像（同步持久，永不因沙盒保护锁失败）
            UserDefaults.standard.set(data, forKey: Self.mirrorKey(for: spaceID))
            UserDefaults.standard.synchronize()
            // 2. 原子写入 ApplicationSupport 独立 JSON 文件
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file, options: [.atomic])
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
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private static func monthPrefix() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        return f.string(from: Date())
    }

    private static func intVal(_ any: Any?) -> Int {
        if let v = any as? Int { return v }
        if let v = any as? Double { return Int(v.rounded()) }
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
    @State private var depositGoalTarget: SavingsGoalItem? = nil
    @State private var depositAmountText = ""
    @State private var celebrationEvent: MilestoneCelebrationEvent? = nil
    @State private var feedbackMsg: String?

    private var outCategories: [String] { ["餐饮", "学习资料", "交通", "零食饮品", "日用", "娱乐", "其他"] }
    private var inCategories: [String] { ["零花钱", "奖学金", "兼职/红包", "退费", "其他收入"] }

    private var activeCategories: [String] {
        kind == "in" ? inCategories : (kind == "move" ? ["账户互转"] : outCategories)
    }

    private var filteredRows: [LedgerRowItem] {
        guard filterKind != "all" else { return ledger.rows }
        return ledger.rows.filter { $0.kind == filterKind }
    }

    var body: some View {
        LSPage(no: "05L", en: "LEDGER", title: "个人记账本",
               subtitle: "本机独立加密账本 · 增删账目即时同步主页总余额。",
               sideTop: "LOCAL", sideBottom: "\(ledger.rows.count) 笔", back: !quick) {

            // 1. Nano Banana 3 鎏金星轨总资产卡
            assetHeroCard

            if let saveErr = ledger.lastSaveError {
                Text(saveErr)
                    .font(.caption)
                    .foregroundStyle(DS.Palette.warning)
                    .padding(10)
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
            ledger.reload(spaceID: newSpace)
        }
        .alert("设置本月生活费预算", isPresented: $showBudgetAlert) {
            TextField("月预算金额（元，如 1200）", text: $budgetInputText)
                .keyboardType(.decimalPad)
            Button("取消", role: .cancel) { budgetInputText = "" }
            Button("保存预算") {
                let cents = Int(((Double(budgetInputText) ?? 0) * 100.0).rounded())
                ledger.setMonthlyBudget(spaceID: store.spaceID, cents: cents)
                budgetInputText = ""
            }
        }
        .alert("新增资金账户", isPresented: $showAddPlatform) {
            TextField("账户名称（如 银行卡）", text: $newPlatformName)
            TextField("初始余额（元，如 500）", text: $newPlatformOpening)
                .keyboardType(.decimalPad)
            Button("取消", role: .cancel) { newPlatformName = ""; newPlatformOpening = "" }
            Button("添加") {
                let cents = Int(((Double(newPlatformOpening) ?? 0) * 100.0).rounded())
                ledger.addPlatform(spaceID: store.spaceID, name: newPlatformName, openingCents: cents)
                newPlatformName = ""
                newPlatformOpening = ""
            }
        }
        .sheet(isPresented: $showNewGoalSheet) {
            newSavingsGoalSheet.studyToneColorScheme()
        }
        .alert("存入目标：\(depositGoalTarget?.title ?? "")", isPresented: Binding(
            get: { depositGoalTarget != nil },
            set: { if !$0 { depositGoalTarget = nil; depositAmountText = "" } }
        )) {
            TextField("本次存入金额（元，如 50）", text: $depositAmountText)
                .keyboardType(.decimalPad)
            Button("取消", role: .cancel) { depositGoalTarget = nil; depositAmountText = "" }
            Button("确认存入") {
                if let g = depositGoalTarget, let val = Double(depositAmountText.replacingOccurrences(of: ",", with: ".")), val > 0 {
                    let cents = Int((val * 100.0).rounded())
                    DSHaptics.tap()
                    if let celeb = ledger.depositToGoal(spaceID: store.spaceID, goalID: g.id, addCents: cents) {
                        DSHaptics.success()
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                            celebrationEvent = celeb
                        }
                    } else {
                        feedbackMsg = "已存入 \(PersonalLedgerSummaryStore.formatYuan(cents)) 到「\(g.title)」"
                    }
                }
                depositGoalTarget = nil
                depositAmountText = ""
            }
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
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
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
                    HStack(spacing: 4) {
                        Image(systemName: syncingDesktop ? "arrow.triangle.2.circlepath" : "laptopcomputer.and.iphone")
                            .font(.caption2.weight(.bold))
                        Text(syncingDesktop ? "同步中" : "同步电脑")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(isLight ? Color(hex: 0x101926) : DS.Palette.brass)
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background((isLight ? Color.white : Color.black).opacity(0.45))
                    .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(syncingDesktop)
                if quick {
                    Button("完成") { dismiss() }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(DS.Palette.card3)
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("本月支出")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isLight ? Color(hex: 0x4A5E74) : Color.white.opacity(0.68))
                    Text(PersonalLedgerSummaryStore.formatYuan(ledger.monthOutCents))
                        .font(.system(size: 14, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(DS.Palette.danger)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    Text("本月收入")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isLight ? Color(hex: 0x4A5E74) : Color.white.opacity(0.68))
                    Text(PersonalLedgerSummaryStore.formatYuan(ledger.monthInCents))
                        .font(.system(size: 14, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(DS.Palette.success)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    Text("本月结余")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isLight ? Color(hex: 0x4A5E74) : Color.white.opacity(0.68))
                    Text(PersonalLedgerSummaryStore.formatYuan(ledger.monthInCents - ledger.monthOutCents))
                        .font(.system(size: 14, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(isLight ? Color(hex: 0x101926) : DS.Palette.brass)
                }
            }
        }
        .padding(16)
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

    private var budgetAndCategoryCard: some View {
        DSCard(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("本月预算与日均可用", systemImage: "chart.pie.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    Spacer()
                    Button(ledger.monthlyBudgetCents > 0 ? "改预算" : "设月预算") {
                        DSHaptics.tap()
                        budgetInputText = ledger.monthlyBudgetCents > 0 ? String(format: "%.0f", Double(ledger.monthlyBudgetCents) / 100.0) : ""
                        showBudgetAlert = true
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(DS.Palette.brass)
                    .buttonStyle(.plain)
                }

                if let daily = ledger.dailyAllowanceCents {
                    let ratio = min(1.0, Double(ledger.monthOutCents) / Double(max(1, ledger.monthlyBudgetCents)))
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("剩余日均可用")
                                .font(.system(size: 10))
                                .foregroundStyle(DS.Palette.text3)
                            Text(PersonalLedgerSummaryStore.formatYuan(daily))
                                .font(.system(size: 18, weight: .bold, design: .monospaced).monospacedDigit())
                                .foregroundStyle(daily < 0 ? DS.Palette.danger : DS.Palette.success)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("预算 \(PersonalLedgerSummaryStore.formatYuan(ledger.monthlyBudgetCents))")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(DS.Palette.text3)
                            Text("已用 \(Int(ratio * 100))%")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(ratio > 0.85 ? DS.Palette.danger : DS.Palette.brass)
                        }
                    }
                    LSProgressBar(value: ratio, tint: ratio > 0.85 ? DS.Palette.danger : DS.Palette.brass, height: 4)
                } else {
                    Text("设置本月生活费/零花钱预算，自动帮你算出「剩余每天还能花多少钱」。")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.text3)
                }

                let cats = ledger.monthCategoryBreakdown
                if !cats.isEmpty {
                    Divider()
                    VStack(spacing: 5) {
                        ForEach(cats.prefix(4), id: \.category) { c in
                            HStack(spacing: 8) {
                                Text(c.category)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(DS.Palette.text2)
                                    .frame(width: 56, alignment: .leading)
                                LSProgressBar(value: c.ratio, tint: DS.Palette.cold, height: 3.5)
                                Text(PersonalLedgerSummaryStore.formatYuan(c.cents))
                                    .font(.system(size: 10.5, design: .monospaced).monospacedDigit())
                                    .foregroundStyle(DS.Palette.text2)
                                    .frame(width: 62, alignment: .trailing)
                            }
                        }
                    }
                }

                // 近 7 日收支双柱迷你工业图表
                let trend = ledger.recent7DayTrend
                let maxVal = max(100, trend.map { max($0.inCents, $0.outCents) }.max() ?? 100)
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("近 7 日收支节奏")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DS.Palette.text2)
                        Spacer()
                        HStack(spacing: 8) {
                            Label("收", systemImage: "circle.fill").font(.system(size: 9.5)).foregroundStyle(DS.Palette.success)
                            Label("支", systemImage: "circle.fill").font(.system(size: 9.5)).foregroundStyle(DS.Palette.danger)
                        }
                    }
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(trend, id: \.label) { pt in
                            VStack(spacing: 3) {
                                HStack(alignment: .bottom, spacing: 2) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(DS.Palette.success.opacity(pt.inCents > 0 ? 0.88 : 0.16))
                                        .frame(width: 6, height: max(4, CGFloat(pt.inCents) / CGFloat(maxVal) * 38))
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(DS.Palette.danger.opacity(pt.outCents > 0 ? 0.88 : 0.16))
                                        .frame(width: 6, height: max(4, CGFloat(pt.outCents) / CGFloat(maxVal) * 38))
                                }
                                .frame(height: 40, alignment: .bottom)
                                Text(pt.label.suffix(2))
                                    .font(.system(size: 9, design: .monospaced))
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
        DSCard(padding: 13) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Label("存钱心愿与阶段里程碑", systemImage: "star.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.Palette.brass)
                    Spacer()
                    Button {
                        DSHaptics.tap()
                        showNewGoalSheet = true
                    } label: {
                        Label("新建目标", systemImage: "plus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(DS.Palette.brass)
                    }
                    .buttonStyle(.plain)
                }

                if ledger.savingsGoals.isEmpty {
                    Text("把大心愿（如新耳机、毕业旅行、外设）拆成 3~5 个短阶段小目标，每达成一阶段都会触发专属星芒庆祝动效。")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                } else {
                    VStack(spacing: 10) {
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
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(goal.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                        Text("阶段 \(reached)/\(goal.stageCount)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(isDone ? DS.Palette.success : DS.Palette.brass)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background((isDone ? DS.Palette.success : DS.Palette.brass).opacity(0.16))
                    }
                    if !goal.purpose.isEmpty {
                        Text("为了：\(goal.purpose)")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(1)
                    }
                    let eval = ledger.evaluateGoalFeasibility(goal)
                    HStack(spacing: 5) {
                        Text(eval.statusTag)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(eval.isHealthy ? DS.Palette.success : DS.Palette.warning)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background((eval.isHealthy ? DS.Palette.success : DS.Palette.warning).opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                        Text(eval.detailText)
                            .font(.system(size: 10))
                            .foregroundStyle(DS.Palette.text4)
                            .lineLimit(2)
                    }
                    .padding(.top, 2)
                }
                Spacer(minLength: 4)
                Button {
                    DSHaptics.tap()
                    depositGoalTarget = goal
                } label: {
                    Text(isDone ? "再存" : "+ 存入")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(isDone ? DS.Palette.success : .black)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(isDone ? DS.Palette.success.opacity(0.16) : DS.Palette.brass)
                }
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    ledger.deleteSavingsGoal(spaceID: store.spaceID, id: goal.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Palette.text4)
                        .padding(5)
                }
                .buttonStyle(.plain)
            }

            // 分段短阶段里程碑星轨条
            HStack(spacing: 5) {
                ForEach(1...max(1, goal.stageCount), id: \.self) { stage in
                    let stageStart = Double(stage - 1) / Double(goal.stageCount)
                    let stageEnd = Double(stage) / Double(goal.stageCount)
                    let localFill = min(1.0, max(0.0, (goal.progress - stageStart) / max(0.001, stageEnd - stageStart)))
                    let unlocked = (reached >= stage)
                    VStack(spacing: 3) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(DS.Palette.separator)
                                Rectangle()
                                    .fill(unlocked ? DS.Palette.success : DS.Palette.brass)
                                    .frame(width: g.size.width * localFill)
                            }
                        }
                        .frame(height: 5)
                        HStack(spacing: 2) {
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
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DS.Palette.text2)
                Spacer()
                if isDone {
                    Text("已达成终极心愿")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(DS.Palette.success)
                } else {
                    Text("距第 \(reached + 1) 阶段差 \(PersonalLedgerSummaryStore.formatYuan(goal.remainToNextStageCents))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DS.Palette.cold)
                }
            }
        }
        .padding(11)
        .background(DS.Palette.card3)
        .overlay(Rectangle().stroke(isDone ? DS.Palette.success.opacity(0.45) : DS.Palette.separator, lineWidth: 1))
    }

    private var newSavingsGoalSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("存钱目标名称")
                            .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text2)
                        TextField("如：降噪耳机 / 毕业旅行 / 机械键盘", text: $newGoalTitle)
                            .font(.subheadline)
                            .padding(10).background(DS.Palette.card)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("为了什么（心愿动力）")
                            .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text2)
                        TextField("如：奖励自己模考进步 30 名", text: $newGoalPurpose)
                            .font(.subheadline)
                            .padding(10).background(DS.Palette.card)
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("目标总金额（元）")
                            .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text2)
                        TextField("如：1200", text: $newGoalTarget)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 18, weight: .bold, design: .monospaced))
                            .padding(10).background(DS.Palette.card)
                            .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("拆分为短阶段里程碑")
                                .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.text2)
                            Spacer()
                            Text("\(newGoalStages) 个阶段")
                                .font(.caption.weight(.bold)).foregroundStyle(DS.Palette.brass)
                        }
                        HStack(spacing: 8) {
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
                        if let total = Double(newGoalTarget), total > 0 {
                            Text(String(format: "每存够 ¥%.2f 即解锁一个阶段并触发星芒庆祝动效", total / Double(newGoalStages)))
                                .font(.system(size: 11))
                                .foregroundStyle(DS.Palette.cold)
                        }
                    }

                    Button {
                        let cents = Int(((Double(newGoalTarget.replacingOccurrences(of: ",", with: ".")) ?? 0) * 100.0).rounded())
                        guard !newGoalTitle.trimmingCharacters(in: .whitespaces).isEmpty, cents > 0 else { return }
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
                    .padding(.top, 8)
                }
                .padding(20)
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
            HStack(spacing: 8) {
                ForEach(ledger.platforms) { p in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.name)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DS.Palette.text2)
                        Text(PersonalLedgerSummaryStore.formatYuan(p.cents))
                            .font(.system(size: 13, weight: .bold, design: .monospaced).monospacedDigit())
                            .foregroundStyle(p.cents < 0 ? DS.Palette.danger : DS.Palette.text1)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(DS.Palette.card)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    .overlay(alignment: .topLeading) { Rectangle().fill(DS.Palette.brass).frame(width: 18, height: 2) }
                }

                Button {
                    DSHaptics.tap()
                    showAddPlatform = true
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.caption.weight(.bold))
                        Text("加账户")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(DS.Palette.brass)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(DS.Palette.card3)
                    .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var quickEntryCard: some View {
        DSCard(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                // 类型分段：支出 / 收入 / 互转
                HStack(spacing: 6) {
                    kindButton("out", title: "支出", tint: DS.Palette.danger)
                    kindButton("in", title: "收入", tint: DS.Palette.success)
                    kindButton("move", title: "账户互转", tint: DS.Palette.cold)
                }

                // 金额输入 + 账户选择
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Text("¥")
                            .font(.system(size: 18, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.brass)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 20, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.Palette.text1)
                    }
                    .padding(.horizontal, 10).frame(height: 42)
                    .background(DS.Palette.card3)
                    .overlay(Rectangle().stroke(DS.Palette.brass.opacity(0.45), lineWidth: 1))

                    Picker("账户", selection: $selectedPlatformID) {
                        ForEach(ledger.rawPlatforms) { p in
                            Text(p.name).tag(p.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(.horizontal, 8).frame(height: 42)
                    .background(DS.Palette.card3)
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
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
                        HStack(spacing: 6) {
                            ForEach(activeCategories, id: \.self) { cat in
                                let picked = (selectedCategory == cat)
                                Button {
                                    DSHaptics.tap()
                                    selectedCategory = cat
                                } label: {
                                    Text(cat)
                                        .font(.system(size: 11, weight: picked ? .bold : .medium))
                                        .foregroundStyle(picked ? DS.Palette.brass : DS.Palette.text2)
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(picked ? DS.Palette.brass.opacity(0.16) : DS.Palette.card3)
                                        .overlay(Rectangle().stroke(picked ? DS.Palette.brass : DS.Palette.separator, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("备注（如 食堂午饭 / 数学练习册）", text: $noteText)
                        .font(DS.Typography.caption)
                        .padding(.horizontal, 10).frame(height: 38)
                        .background(DS.Palette.card3)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                    Button {
                        submitEntry()
                    } label: {
                        Text("入账")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 18).frame(height: 38)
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
        let cleaned = amountText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let val = Double(cleaned), val > 0 else {
            feedbackMsg = "请输入大于 0 的金额"
            return
        }
        if kind == "move" && selectedPlatformID == toPlatformID {
            feedbackMsg = "转出与转入账户不能相同"
            return
        }
        let cents = Int((val * 100.0).rounded())
        DSHaptics.success()
        ledger.addTransaction(
            spaceID: store.spaceID,
            kind: kind,
            amountCents: cents,
            platformID: selectedPlatformID,
            toPlatformID: kind == "move" ? toPlatformID : nil,
            category: selectedCategory,
            note: noteText
        )
        amountText = ""
        noteText = ""
        feedbackMsg = "已实时入账，当前总余额 \(PersonalLedgerSummaryStore.formatYuan(ledger.totalCents))"
        Task { await syncLedgerWithDesktop(silent: true) }
    }

    private func syncLedgerWithDesktop(silent: Bool = false) async {
        let pass = E2EEKeychain.load(user: auth.effectiveUser)
        guard !pass.isEmpty else {
            if !silent { feedbackMsg = "请先在「我的 → 设置与设备 → 账号与加密同步」设置同账号密钥即可同步电脑。" }
            return
        }
        guard let client = await sync.activeClient() else {
            if !silent { feedbackMsg = "当前未连上电脑服务端，账目已双写保存在本机。" }
            return
        }
        syncingDesktop = true
        defer { syncingDesktop = false }
        do {
            let total = try await ledger.syncWithDesktop(client: client, passphrase: pass, spaceID: store.spaceID)
            if !silent { feedbackMsg = "已与电脑端加密双向同步（共 \(total) 笔账目）。" }
        } catch {
            if !silent { feedbackMsg = "同步电脑失败：\(error.localizedDescription)" }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                filterChip("all", title: "全部")
                filterChip("out", title: "支出")
                filterChip("in", title: "收入")
                filterChip("move", title: "互转")
            }

            if filteredRows.isEmpty {
                DSCard(padding: 18) {
                    VStack(spacing: 6) {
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
                DSCard(padding: 10) {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredRows.prefix(60).enumerated()), id: \.element.id) { idx, row in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(row.kind == "in" ? DS.Palette.success : (row.kind == "move" ? DS.Palette.cold : DS.Palette.danger))
                                    .frame(width: 7, height: 7)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(row.category)
                                            .font(DS.Typography.bodyStrong)
                                            .foregroundStyle(DS.Palette.text1)
                                        Text(row.kind == "move"
                                             ? "\(ledger.platformName(for: row.platform)) → \(ledger.platformName(for: row.to ?? ""))"
                                             : ledger.platformName(for: row.platform))
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(DS.Palette.text3)
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(DS.Palette.card3)
                                    }
                                    HStack(spacing: 6) {
                                        Text(row.day)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(DS.Palette.text4)
                                        if !row.note.isEmpty {
                                            Text("· \(row.note)")
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(DS.Palette.text3)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                Spacer(minLength: 4)
                                Text((row.kind == "in" ? "+" : (row.kind == "move" ? "⇄ " : "-")) + PersonalLedgerSummaryStore.formatYuan(row.amount))
                                    .font(.system(size: 13, weight: .bold, design: .monospaced).monospacedDigit())
                                    .foregroundStyle(row.kind == "in" ? DS.Palette.success : (row.kind == "move" ? DS.Palette.cold : DS.Palette.text1))

                                Button(role: .destructive) {
                                    DSHaptics.tap()
                                    ledger.deleteTransaction(spaceID: store.spaceID, id: row.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(DS.Palette.text4)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 9)

                            if idx < min(filteredRows.count, 60) - 1 {
                                Rectangle().fill(DS.Palette.separator).frame(height: 0.5)
                            }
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
                .padding(.horizontal, 11).padding(.vertical, 6)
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
                VStack(spacing: 12) {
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
                        .font(.system(size: 11, weight: .black, design: .monospaced))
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
                    .padding(.top, 4)
                }
                .padding(22)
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
