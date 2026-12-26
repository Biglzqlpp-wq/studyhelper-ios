import Foundation
import SwiftUI
#if canImport(HealthKit)
import HealthKit
#endif

// =========================================================================
// StudyHelper iOS 2.1 — 全量离线优先引擎层（与 Win FocusLock 3.0 对齐）
// 涵盖：State Engine / Decision Engine(+审计) / Action Engine / Learning Engine /
//       多科成绩(校次/班次) / Growth Timeline / Life Center(私人隔离) /
//       AI 五角色+Router成本 / Data Integrity / 14-Day Self-Eval / Watch 协同
// =========================================================================

enum TodayWorkstyle: String, CaseIterable, Codable, Identifiable {
    case guide = "guide"
    case suggest = "suggest"
    case assist = "assist"
    case workbench = "workbench"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .guide: return "① 照着做"
        case .suggest: return "② 给建议我挑"
        case .assist: return "③ 私人助理"
        case .workbench: return "④ 专业工作台"
        }
    }
}

enum StudyModeKind: String, CaseIterable, Codable, Identifiable {
    case auto = "auto"
    case normal = "normal"
    case light = "light"
    case recovery = "recovery"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "跟随推荐"
        case .normal: return "正常模式"
        case .light: return "轻量模式"
        case .recovery: return "恢复模式"
        }
    }
}

enum StudySceneKind: String, CaseIterable, Codable, Identifiable {
    case auto = "auto"
    case home = "home"
    case school = "school"
    case weekend = "weekend"
    case examPrep = "exam_prep"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "自动感应"
        case .home: return "Home·回家"
        case .school: return "School·在校"
        case .weekend: return "周末"
        case .examPrep: return "考前"
        }
    }
}

enum AIRoleKind: String, CaseIterable, Codable, Identifiable {
    case tutor, planner, analyst, companion, architect
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tutor: return "AI Tutor·讲题"
        case .planner: return "AI Planner·排程"
        case .analyst: return "AI Analyst·分析"
        case .companion: return "AI Companion·支持"
        case .architect: return "AI Architect·架构(隔离)"
        }
    }
    var systemPrefix: String {
        switch self {
        case .tutor: return "[角色:AI Tutor｜引导独立思考，不直接替做，区分事实与推测]"
        case .planner: return "[角色:AI Planner｜客观解释计划与低负荷调整，不得绕过时间/睡眠/学校纪律硬约束]"
        case .analyst: return "[角色:AI Analyst｜区分事实、关联与建议，样本不足标数据不足]"
        case .companion: return "[角色:AI Companion｜温和支持与小步行动；不做心理诊断，不利用家庭责任施压]"
        case .architect: return "[角色:AI Architect｜工程架构评审，已隔离个人学习数据]"
        }
    }
}

struct StateSnapshot: Codable {
    var date: String
    var ruleVersion: String = "1.0"
    var energy: Int? = nil       // 1-5，可跳过
    var mood: Int? = nil         // 1-5，可跳过
    var sleepHours: Double? = nil
    var env: String = ""         // school_quiet / home_quiet / noisy / poor / ""
    var availMin: Int? = nil
    var manualMode: StudyModeKind = .auto
}

struct DecisionItem: Identifiable, Codable {
    var id: String
    var name: String
    var subject: String
    var slot: String
    var planMin: Int
    var schoolRequired: Bool
    var source: String
    var priority: Double
    var confidence: String
    var reason: String
    var factorsText: String
}

struct DecisionAuditEntry: Identifiable, Codable {
    var id: String = UUID().uuidString
    var at: String
    var kind: String // RECOMMEND / USER_OVERRIDE / CONSTRAINT_BLOCK / OFFLINE_SYNC
    var summary: String
}

struct LearningEventRecord: Identifiable, Codable {
    var eventId: String
    var timestamp: String
    var source: String
    var type: String // spaced_correct / independent_correct / independent_wrong / redo_after_answer / oral_explain / ai_assisted / self_eval / read_solution
    var subject: String
    var knowledgeIds: [String]
    var questionId: String
    var result: String
    var durationSec: Int
    var assisted: Bool
    var taskId: String
    var schemaVersion: String = "1.0"
    var id: String { eventId }
}

struct ActionLogEntry: Identifiable, Codable {
    var id: String = UUID().uuidString
    var at: String
    var mode: String // 5min / 20min / custom / rest / recovery
    var task: String
    var durationMin: Int
    var outcome: String // started / done / early_stop / extended / rest
    var restarted: Bool
}

struct MultiScoreRecord: Identifiable, Codable {
    var id: String = UUID().uuidString
    var date: String
    var examName: String
    var examType: String // 正式月考 / 摸底 / 模拟卷 / 日常练习
    var subject: String
    var score: Double
    var scaled: Double?
    var full: Double
    var gradeRank: Int?
    var classRank: Int?
    var cohort: Int?
    var subGradeRank: Int?
    var subClassRank: Int?
}

struct GrowthMilestone: Identifiable, Codable {
    var id: String = UUID().uuidString
    var date: String
    var kind: String
    var text: String
    var isObjective: Bool
}

struct HealthBridgeSnapshot: Codable {
    var date: String
    var sleepHours: Double?
    var restingHr: Double?
    var hr: Double?
    var hrv: Double?
    var source: String
    var syncedAt: String
}

struct AIMetricsDaily: Codable {
    var date: String
    var calls: Int = 0
    var tokens: Int = 0
    var costYuan: Double = 0
    var fallbacks: Int = 0
    var up: Int = 0
    var down: Int = 0
    var route: String = "auto" // auto / deepseek / local_only
}

struct AIGenConfig: Codable, Equatable {
    var model: String = "deepseek-chat"
    var reasoningEffort: String? = nil
    var maxTokens: Int = 4096
    var temperature: Double = 0.8
    var topP: Double = 0.95
    var presetName: String = "默认学习"
    var customSystemPrompt: String = ""
    var overrideDefaultPrompt: Bool = false
}

@MainActor
final class TodayOSStore: ObservableObject {
    static let shared = TodayOSStore()

    @Published var workstyle: TodayWorkstyle = .guide
    @Published var stateSnap: StateSnapshot
    @Published var scenePref: StudySceneKind = .auto
    @Published var taskOverrides: [String: String] = [:]
    @Published var auditLogs: [DecisionAuditEntry] = []
    @Published var learningEvents: [LearningEventRecord] = []
    @Published var actionLogs: [ActionLogEntry] = []
    @Published var scores: [MultiScoreRecord] = []
    @Published var milestones: [GrowthMilestone] = []
    @Published var lifePublic: [String: String] = [:]
    @Published var lifePrivate: String = "" // 严格独立存储 fx.ios.life_private.v1
    @Published var healthSnap: HealthBridgeSnapshot? = nil
    @Published var aiMetrics: AIMetricsDaily
    @Published var aiGenConfig: AIGenConfig = AIGenConfig()
    @Published var pageUsage: [String: Int] = [:]
    @Published var daysSinceLastVisit: Int = 0
    @Published var showReturnBanner: Bool = false

    private let ud = UserDefaults.standard
    private let kWorkstyle = "fx.ios.workstyle.v1"
    private let kState = "fx.ios.state_engine.v1"
    private let kScene = "fx.ios.scene.v1"
    private let kOverrides = "fx.ios.de_overrides.v1"
    private let kAudit = "fx.ios.de_audit.v1"
    private let kEvents = "fx.ios.learning_events.v1"
    private let kActions = "fx.ios.action_logs.v1"
    private let kScores = "fx.ios.scores_multi.v1"
    private let kMilestones = "fx.ios.growth_timeline.v1"
    private let kLifePub = "fx.ios.life_center.v1"
    private let kLifePriv = "fx.ios.life_private.v1"
    private let kHealth = "fx.ios.health_bridge.v1"
    private let kAIMetrics = "fx.ios.ai_metrics.v1"
    private let kAIGenConfig = "fx.ios.ai_gen_config.v1"
    private let kTaskIdMap = "fx.ios.task_id_map.v1"
    private let kUsage = "fx.ios.page_usage.v1"
    private let kLastVisit = "fx.ios.last_visit.v1"

    static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return f.string(from: Date())
    }

    static func nowStamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return f.string(from: Date())
    }

    init() {
        let today = Self.todayKey()
        self.stateSnap = StateSnapshot(date: today)
        self.aiMetrics = AIMetricsDaily(date: today)
        loadAll()
        checkReturningUser()
    }

    private func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = ud.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func encode<T: Encodable>(_ val: T, key: String) {
        if let data = try? JSONEncoder().encode(val) { ud.set(data, forKey: key) }
    }

    private func loadAll() {
        let today = Self.todayKey()
        if let raw = ud.string(forKey: kWorkstyle), let ws = TodayWorkstyle(rawValue: raw) { workstyle = ws }
        if let s = decode(StateSnapshot.self, key: kState), s.date == today { stateSnap = s }
        if let rawSc = ud.string(forKey: kScene), let sc = StudySceneKind(rawValue: rawSc) { scenePref = sc }
        if let ovPack = decode([String: String].self, key: kOverrides), ovPack["__date"] == today { taskOverrides = ovPack }
        auditLogs = decode([DecisionAuditEntry].self, key: kAudit) ?? []
        learningEvents = decode([LearningEventRecord].self, key: kEvents) ?? []
        actionLogs = decode([ActionLogEntry].self, key: kActions) ?? []
        scores = decode([MultiScoreRecord].self, key: kScores) ?? []
        milestones = decode([GrowthMilestone].self, key: kMilestones) ?? []
        lifePublic = decode([String: String].self, key: kLifePub) ?? [:]
        lifePrivate = ud.string(forKey: kLifePriv) ?? ""
        healthSnap = decode(HealthBridgeSnapshot.self, key: kHealth)
        if let am = decode(AIMetricsDaily.self, key: kAIMetrics), am.date == today { aiMetrics = am }
        if let cfg = decode(AIGenConfig.self, key: kAIGenConfig) { aiGenConfig = cfg }
        try? DeepSeekKeychain.migrateLegacy()
        pageUsage = decode([String: Int].self, key: kUsage) ?? [:]
    }

    private func checkReturningUser() {
        let today = Self.todayKey()
        let last = ud.string(forKey: kLastVisit) ?? ""
        if !last.isEmpty && last != today {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            if let d1 = f.date(from: last), let d2 = f.date(from: today) {
                let days = Calendar.current.dateComponents([.day], from: d1, to: d2).day ?? 0
                if days >= 2 {
                    daysSinceLastVisit = days
                    showReturnBanner = true
                }
            }
        }
        ud.set(today, forKey: kLastVisit)
    }

    // MARK: - 16.3 稳定任务 UUID 映射
    func stableTaskId(legacyKey: String) -> String {
        var map = decode([String: String].self, key: kTaskIdMap) ?? [:]
        if let existing = map[legacyKey] { return existing }
        let id = UUID().uuidString
        map[legacyKey] = id
        encode(map, key: kTaskIdMap)
        return id
    }

    func setWorkstyle(_ ws: TodayWorkstyle) {
        workstyle = ws
        ud.set(ws.rawValue, forKey: kWorkstyle)
    }

    func saveState(_ mutate: (inout StateSnapshot) -> Void) {
        mutate(&stateSnap)
        stateSnap.date = Self.todayKey()
        encode(stateSnap, key: kState)
    }

    func recordPageVisit(_ key: String) {
        pageUsage[key] = (pageUsage[key] ?? 0) + 1
        encode(pageUsage, key: kUsage)
    }

    // MARK: - State Engine 评估（多维综合、缺省不视作差、非临床）
    func evaluateState() -> (recommended: StudyModeKind, active: StudyModeKind, why: String) {
        var signals: [String] = []
        var low = 0, veryLow = 0
        if let e = stateSnap.energy {
            signals.append("精力 \(e)/5")
            if e <= 2 { low += 1 }
            if e == 1 { veryLow += 1 }
        }
        if let m = stateSnap.mood {
            signals.append("心情 \(m)/5")
            if m <= 2 { low += 1 }
            if m == 1 { veryLow += 1 }
        }
        if let s = stateSnap.sleepHours {
            signals.append("睡眠 \(String(format: "%.1f", s))h")
            if s < 6.5 { low += 1 }
            if s < 5.0 { veryLow += 1 }
        }
        if stateSnap.env == "poor" { signals.append("家庭环境干扰较多"); low += 1 }
        else if stateSnap.env == "noisy" { signals.append("环境有一定干扰") }
        else if stateSnap.env == "school_quiet" { signals.append("在校高效率环境") }
        if let hb = healthSnap, hb.date == Self.todayKey() {
            if let hr = hb.hr { signals.append("心率 \(Int(hr))bpm"); if hr >= 105 { low += 1 } }
            else if let rhr = hb.restingHr { signals.append("静息心率 \(Int(rhr))bpm"); if rhr >= 88 { low += 1 } }
        }
        let rec: StudyModeKind
        let why: String
        if signals.isEmpty {
            rec = .normal
            why = "今日尚未填写主观状态（数据缺失不视为状态差），默认保持正常模式，可随时手动切换。"
        } else if veryLow >= 2 || low >= 3 || (stateSnap.env == "poor" && low >= 2 && (stateSnap.energy ?? 3) <= 2) {
            rec = .recovery
            why = "综合 \(signals.joined(separator: "、"))：建议进入恢复模式，暂停强制任务、充分休息，不扣分不欠账。"
        } else if low >= 2 || (low >= 1 && (stateSnap.env == "poor" || stateSnap.env == "noisy")) || (stateSnap.availMin ?? 99) <= 20 {
            rec = .light
            why = "综合 \(signals.joined(separator: "、"))：建议轻量模式，优先 5–15 分钟短任务并保留休息。"
        } else {
            rec = .normal
            why = "综合 \(signals.joined(separator: "、"))：整体平稳，推荐正常模式推进核心任务。"
        }
        let active = (stateSnap.manualMode == .auto) ? rec : stateSnap.manualMode
        return (rec, active, why)
    }

    // MARK: - 场景自动感应
    func resolvedScene() -> (scene: StudySceneKind, why: String) {
        if scenePref != .auto { return (scenePref, "手动选择") }
        let ev = evaluateState()
        if ev.active == .recovery { return (.home, "恢复模式自动低负荷保护") }
        let cal = Calendar.current
        let now = Date()
        let wd = cal.component(.weekday, from: now) // 1=Sun, 7=Sat
        let h = cal.component(.hour, from: now)
        let m = cal.component(.minute, from: now)
        let mins = h * 60 + m
        if h >= 23 || h < 5 { return (.home, "深夜睡眠保护时段") }
        if wd == 1 || wd == 7 { return (.weekend, "周末自动感应") }
        if mins >= 450 && mins < 1290 { return (.school, "工作日白天 07:30–21:30 在校模式") }
        return (.home, "工作日 21:30 后回家轻量模式")
    }

    // MARK: - Decision Engine（P = 0.30W + 0.25U + 0.20R + 0.15G + 0.10F 缺失重归一）
    func computeDecision(tasks: [PlanTask]) -> (core: [DecisionItem], optional: [DecisionItem], budget: Int, scene: StudySceneKind, sceneWhy: String, mode: StudyModeKind) {
        let ev = evaluateState()
        let scInfo = resolvedScene()
        let defaultBudget = scInfo.scene == .home ? 45 : (ev.active == .light ? 45 : (ev.active == .recovery ? 20 : 120))
        let budget = stateSnap.availMin ?? defaultBudget

        var candidates: [DecisionItem] = []
        for tk in tasks {
            let key = tk.taskUUID ?? stableTaskId(legacyKey: tk.id)
            if let ov = taskOverrides[key], ["deferred", "skipped", "cancelled", "done"].contains(ov) { continue }
            let isReq = tk.name.contains("作业") || tk.name.contains("必做") || tk.name.contains("考试") || tk.name.contains("老师")
            let min = tk.plannedMinutes ?? 20
            let sub = guessSubject(tk.name)
            let w: Double? = nil
            let u: Double? = isReq ? 0.95 : 0.55
            let r: Double? = (tk.name.contains("错题") || tk.name.contains("复习")) ? 0.8 : nil
            let g: Double? = nil
            let f: Double = {
                switch scInfo.scene {
                case .school: return (sub == "物理" || sub == "化学" || sub == "地理" || sub == "数学") ? 0.95 : 0.55
                case .home: return (min <= 20 || tk.name.contains("错题") || tk.name.contains("英语")) ? 0.95 : 0.50
                default: return 0.70
                }
            }()
            let (p, conf, ftxt) = scorePriority(w: w, u: u, r: r, g: g, f: f)
            candidates.append(DecisionItem(
                id: key, name: tk.name, subject: sub, slot: tk.slot.isEmpty ? "今日" : tk.slot,
                planMin: min, schoolRequired: isReq, source: "今日计划",
                priority: p, confidence: conf,
                reason: isReq ? "学校必做硬约束优先" : "优先级 P=\(String(format: "%.2f", p))",
                factorsText: ftxt
            ))
        }

        // 零空白保底生成（无今日任务时不留空白）
        if candidates.isEmpty {
            let defaults: [(String, String, Int, String)] = [
                ("数学 / 理化：先做 3 道基础题（5 分钟轻量启动）", "数学", 5, "保守推荐"),
                ("英语：复习今日到期词汇或 1 篇短文", "英语", 10, "保守推荐"),
                ("保底任务：独立重做 1 道旧错题（完成即进步）", "综合", 5, "保底")
            ]
            for (idx, d) in defaults.enumerated() {
                let k = "fallback_\(idx)"
                if taskOverrides[k] != nil { continue }
                candidates.append(DecisionItem(
                    id: k, name: d.0, subject: d.1, slot: scInfo.scene.label,
                    planMin: d.2, schoolRequired: false, source: d.3,
                    priority: 0.70 - Double(idx) * 0.08, confidence: "低",
                    reason: "无排程时的保守启动建议", factorsText: "保守规则"
                ))
            }
        }

        candidates.sort {
            if $0.schoolRequired != $1.schoolRequired { return $0.schoolRequired }
            return $0.priority > $1.priority
        }

        var used = 0, core: [DecisionItem] = [], opt: [DecisionItem] = []
        for var it in candidates {
            if it.schoolRequired {
                core.append(it); used += it.planMin; continue
            }
            if ev.active == .recovery {
                it.reason = "恢复模式暂停强制推荐"
                opt.append(it); continue
            }
            let fitBudget = (used + it.planMin <= budget) || core.isEmpty
            let fitLight = ev.active != .light || it.planMin <= 20
            let fitCap = core.count < (ev.active == .light ? 2 : 3)
            if fitBudget && fitLight && fitCap {
                core.append(it); used += it.planMin
            } else {
                it.reason = !fitLight ? "轻量模式优先 ≤20 分短任务" : (!fitBudget ? "超出当前时间预算" : "核心槽位已满")
                opt.append(it)
            }
        }
        return (core, opt, budget, scInfo.scene, scInfo.why, ev.active)
    }

    private func scorePriority(w: Double?, u: Double?, r: Double?, g: Double?, f: Double?) -> (Double, String, String) {
        let pairs: [(String, Double, Double?)] = [("W", 0.30, w), ("U", 0.25, u), ("R", 0.20, r), ("G", 0.15, g), ("F", 0.10, f)]
        var sumW = 0.0, acc = 0.0, used = 0
        var parts: [String] = []
        for (k, wt, val) in pairs {
            if let v = val {
                let c = max(0, min(1, v))
                acc += wt * c; sumW += wt; used += 1
                parts.append("\(k):\(String(format: "%.2f", c))")
            } else {
                parts.append("\(k):—")
            }
        }
        let p = sumW > 0 ? acc / sumW : 0.5
        let conf = used >= 4 ? "高" : (used >= 2 ? "中" : "低")
        return (p, conf, parts.joined(separator: " "))
    }

    private func guessSubject(_ name: String) -> String {
        for s in ["数学", "物理", "化学", "英语", "语文", "地理", "生物", "历史", "政治"] {
            if name.contains(s) { return s }
        }
        return "综合"
    }

    func overrideTask(id: String, action: String, name: String) {
        taskOverrides["__date"] = Self.todayKey()
        taskOverrides[id] = action
        encode(taskOverrides, key: kOverrides)
        pushAudit(kind: "USER_OVERRIDE", summary: "手动调整「\(name)」→ \(action)")
    }

    func pushAudit(kind: String, summary: String) {
        if let first = auditLogs.first, first.kind == kind && first.summary == summary { return }
        auditLogs.insert(DecisionAuditEntry(at: Self.nowStamp(), kind: kind, summary: summary), at: 0)
        if auditLogs.count > 30 { auditLogs = Array(auditLogs.prefix(30)) }
        encode(auditLogs, key: kAudit)
    }

    // MARK: - LearningEvent 幂等写入 & ActionLog
    func recordLearningEvent(type: String, subject: String, result: String, assisted: Bool, source: String = "ios_offline") {
        let ev = LearningEventRecord(
            eventId: "le_\(Int(Date().timeIntervalSince1970 * 1000))_\(Int.random(in: 100...999))",
            timestamp: Self.nowStamp(), source: source, type: type, subject: subject,
            knowledgeIds: [], questionId: "", result: result, durationSec: 0, assisted: assisted, taskId: ""
        )
        if learningEvents.contains(where: { $0.eventId == ev.eventId }) { return }
        learningEvents.append(ev)
        if learningEvents.count > 500 { learningEvents = Array(learningEvents.suffix(500)) }
        encode(learningEvents, key: kEvents)
    }

    func logAction(mode: String, task: String, durationMin: Int, outcome: String, restarted: Bool = false) {
        actionLogs.append(ActionLogEntry(at: Self.nowStamp(), mode: mode, task: task, durationMin: durationMin, outcome: outcome, restarted: restarted))
        if actionLogs.count > 200 { actionLogs = Array(actionLogs.suffix(200)) }
        encode(actionLogs, key: kActions)
    }

    // MARK: - 多科批量成绩（含校次/班次，离线落盘）
    func addScores(_ batch: [MultiScoreRecord]) {
        scores.insert(contentsOf: batch, at: 0)
        encode(scores, key: kScores)
        for s in batch {
            recordLearningEvent(type: "self_eval", subject: s.subject, result: (s.score / max(1, s.full)) >= 0.75 ? "good" : "review", assisted: false, source: "ios_score_\(s.examType)")
        }
    }

    func deleteScore(id: String) {
        scores.removeAll { $0.id == id }
        encode(scores, key: kScores)
    }

    // MARK: - 长期成长档案 & Life Center（私人日记严格隔离）
    func addMilestone(kind: String, text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        milestones.insert(GrowthMilestone(date: Self.todayKey(), kind: kind, text: clean, isObjective: false), at: 0)
        encode(milestones, key: kMilestones)
    }

    func saveLife(tab: String, text: String) {
        if tab == "private" {
            lifePrivate = text
            ud.set(text, forKey: kLifePriv)
        } else {
            lifePublic[tab] = text
            encode(lifePublic, key: kLifePub)
        }
    }

    // MARK: - AI 脱敏 & 成本/质量统计
    static func redactSensitive(_ text: String) -> String {
        var s = text
        let patterns = [
            ("1[3-9]\\d{9}", "[已脱敏手机号]"),
            ("\\b\\d{17}[\\dXx]\\b", "[已脱敏证件号]"),
            ("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}", "[已脱敏邮箱]")
        ]
        for (p, rep) in patterns {
            if let rx = try? NSRegularExpression(pattern: p) {
                s = rx.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: rep)
            }
        }
        return s
    }

    func recordAICall(tokens: Int, isLocalFallback: Bool) {
        aiMetrics.calls += 1
        if isLocalFallback { aiMetrics.fallbacks += 1 }
        else {
            aiMetrics.tokens += tokens
            aiMetrics.costYuan += (Double(tokens) / 1000.0) * 0.002
        }
        encode(aiMetrics, key: kAIMetrics)
    }

    func recordAIFeedback(up: Bool) {
        if up { aiMetrics.up += 1 } else { aiMetrics.down += 1 }
        encode(aiMetrics, key: kAIMetrics)
    }

    func setAIRoute(_ route: String) {
        aiMetrics.route = route
        encode(aiMetrics, key: kAIMetrics)
    }

    func updateAIGenConfig(_ mutate: (inout AIGenConfig) -> Void) {
        var cfg = aiGenConfig
        mutate(&cfg)
        aiGenConfig = cfg
        encode(cfg, key: kAIGenConfig)
    }

    func applyAIPreset(_ name: String) {
        updateAIGenConfig { cfg in
            cfg.presetName = name
            switch name {
            case "长文创作":
                cfg.model = "deepseek-chat"
                cfg.maxTokens = 8192
                cfg.temperature = 1.1
                cfg.topP = 0.95
                cfg.overrideDefaultPrompt = true
                cfg.customSystemPrompt = "请用简体中文直接输出完整、连贯、细节丰富的正文内容，不截断、不省略，减少不必要的开场寒暄和重复总结。"
            case "极简直答":
                cfg.model = "deepseek-chat"
                cfg.maxTokens = 2048
                cfg.temperature = 0.3
                cfg.topP = 0.9
                cfg.overrideDefaultPrompt = false
                cfg.customSystemPrompt = "请省去寒暄和套话，直接给出核心结论、关键依据和可执行步骤。"
            case "默认学习":
                cfg.model = "deepseek-chat"
                cfg.maxTokens = 4096
                cfg.temperature = 0.7
                cfg.topP = 0.95
                cfg.overrideDefaultPrompt = false
                cfg.customSystemPrompt = ""
            default:
                break
            }
        }
    }

    func resetAIGenConfig() {
        aiGenConfig = AIGenConfig()
        encode(aiGenConfig, key: kAIGenConfig)
    }

    /// iOS 独立直连 DeepSeek 官方 API（不依赖电脑 8000 服务；无 Key 或 local_only 时优雅回退本机 ¥0 模式）
    func askDeepSeekDirect(space: String, role: AIRoleKind, question: String, fallbackHint: String = "") async -> (text: String, isOnline: Bool) {
        let cleanQ = Self.redactSensitive(question).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQ.isEmpty else { return ("请先输入问题。", false) }
        let directKey: String
        do {
            directKey = try DeepSeekKeychain.key(for: space) ?? ""
        } catch { return (error.localizedDescription, false) }
        if aiMetrics.route == "local_only" || directKey.isEmpty {
            recordAICall(tokens: max(20, cleanQ.count), isLocalFallback: true)
            let reason = aiMetrics.route == "local_only" ? "当前为 ¥0 离线模式" : "尚未在本机填写 DeepSeek API Key（可在「05 AI/成本」填入后独立直连）"
            let extra = fallbackHint.isEmpty ? "" : "\n\(fallbackHint)"
            return ("\(role.systemPrefix)\n[\(reason)] 已记录并脱敏处理：「\(cleanQ)」。\(extra)", false)
        }
        guard let url = URL(string: "https://api.deepseek.com/chat/completions") else {
            return ("接口地址无效。", false)
        }
        let cfg = aiGenConfig
        let baseSys = "你是 StudyHelper 的高中学习辅助 AI，用简体中文回答。遵守支持性原则：区分事实、推测与建议；不羞辱用户、不制造失败恐惧、不利用家庭责任施压、不做临床心理诊断；引导独立思考与小步行动。\(role.systemPrefix)"
        let customTrim = cfg.customSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let sysPrompt: String
        if cfg.overrideDefaultPrompt && !customTrim.isEmpty {
            sysPrompt = customTrim
        } else if !customTrim.isEmpty {
            sysPrompt = baseSys + "\n补充规则：" + customTrim
        } else {
            sysPrompt = baseSys
        }
        var payload: [String: Any] = [
            "model": cfg.model,
            "max_tokens": max(256, min(8192, cfg.maxTokens)),
            "messages": [
                ["role": "system", "content": sysPrompt],
                ["role": "user", "content": cleanQ]
            ]
        ]
        StudyChatOptions.configureDirect(&payload, choice: cfg.model, strength: cfg.reasoningEffort)
        if cfg.model == StudyChatOptions.quick {
            payload["temperature"] = cfg.temperature
            payload["top_p"] = cfg.topP
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 90
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(directKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        do {
            let session = URLSession(configuration: .ephemeral, delegate: PocketNoRedirect(), delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let choices = obj["choices"] as? [[String: Any]],
               let first = choices.first,
               let msg = first["message"] as? [String: Any],
               let content = msg["content"] as? String {
                let ans = content.trimmingCharacters(in: .whitespacesAndNewlines)
                let estTok = max(20, Int(Double(cleanQ.count + ans.count) * 0.75))
                recordAICall(tokens: estTok, isLocalFallback: false)
                return (ans.isEmpty ? "（模型返回为空）" : ans, true)
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            recordAICall(tokens: max(20, cleanQ.count), isLocalFallback: true)
            return ("云端暂不可用（HTTP \(code)），已自动降级为本机离线模式。\(fallbackHint)", false)
        } catch {
            recordAICall(tokens: max(20, cleanQ.count), isLocalFallback: true)
            return ("网络连接失败（\(error.localizedDescription)），已自动降级为本机离线模式。\(fallbackHint)", false)
        }
    }

    // MARK: - Apple Watch / HealthKit 读取与局域网/IPv6 协同推送
    func syncHealthToServer(endpointBase: String, sleepHours: Double?, restingHr: Double?, hr: Double?, hrv: Double?) async -> String {
        let snap = HealthBridgeSnapshot(
            date: Self.todayKey(), sleepHours: sleepHours, restingHr: restingHr,
            hr: hr, hrv: hrv, source: "apple_watch_ios", syncedAt: Self.nowStamp()
        )
        healthSnap = snap
        encode(snap, key: kHealth)
        if let sh = sleepHours, stateSnap.sleepHours == nil {
            saveState { $0.sleepHours = sh }
        }
        let base = endpointBase.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)/api/health/sync") else { return "已本地协同（未配置有效服务端地址）" }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(snap)
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                return "已同步至本机与 Win 服务端（HTTP \(http.statusCode)）"
            }
            return "已本机离线协同（服务端暂不可达）"
        } catch {
            return "已本机离线协同（离线模式，待回局域网后重试）"
        }
    }

    func fetchHealthKitAndSync(endpointBase: String) async -> String {
        #if canImport(HealthKit)
        guard HKHealthStore.isHealthDataAvailable() else {
            return "当前设备不支持 HealthKit，可使用下方手动录入协同"
        }
        let hk = HKHealthStore()
        var readTypes: Set<HKObjectType> = []
        if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) { readTypes.insert(hrType) }
        if let rhrType = HKQuantityType.quantityType(forIdentifier: .restingHeartRate) { readTypes.insert(rhrType) }
        if let hrvType = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN) { readTypes.insert(hrvType) }
        if let slType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) { readTypes.insert(slType) }
        do {
            try await hk.requestAuthorization(toShare: [], read: readTypes)
        } catch {
            return "HealthKit 授权未通过：\(error.localizedDescription)"
        }
        let hr = await queryLatestQuantity(hk: hk, id: .heartRate, unit: HKUnit.count().unitDivided(by: .minute()))
        let rhr = await queryLatestQuantity(hk: hk, id: .restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()))
        let hrv = await queryLatestQuantity(hk: hk, id: .heartRateVariabilitySDNN, unit: HKUnit.secondUnit(with: .milli))
        return await syncHealthToServer(endpointBase: endpointBase, sleepHours: stateSnap.sleepHours, restingHr: rhr, hr: hr, hrv: hrv)
        #else
        return "非 HealthKit 环境，请使用手动录入"
        #endif
    }

    #if canImport(HealthKit)
    private func queryLatestQuantity(hk: HKHealthStore, id: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        guard let qt = HKQuantityType.quantityType(forIdentifier: id) else { return nil }
        return await withCheckedContinuation { cont in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let q = HKSampleQuery(sampleType: qt, predicate: nil, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
                if let s = samples?.first as? HKQuantitySample {
                    cont.resume(returning: s.quantity.doubleValue(for: unit))
                } else {
                    cont.resume(returning: nil)
                }
            }
            hk.execute(q)
        }
    }
    #endif
}
