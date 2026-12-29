import Foundation
import JavaScriptCore

/// Pure bundled code only. No web view, script downloads or credentials.
@MainActor
enum QuickWeekEngine {
    struct DayWindow: Decodable {
        let slots: [[Int]]
        let start: Int
        let end: Int
        let busy: [[Int]]
        let total: Int
        let live: Int
    }
    static func window(_ options: Options, date: String, now: Int, limit: Int) throws -> DayWindow {
        try StudyRuntime.shared.run("dayWindow",
            ["date":date,"now":now,"limit":limit,"options":try StudyRuntime.shared.json(options)],as:DayWindow.self)
    }
    static func savedRoutine(_ scope: String) throws -> Any {
        guard UserDefaults.standard.data(forKey:"sh.week.1." + scope) != nil else { return NSNull() }
        return try StudyRuntime.shared.json(Options.read(scope))
    }

    struct Options: Codable, Equatable {
        var saturday: String?
        var sunday: String?
        var specialDate: String?
        var special: String?
        var separateSchool = false
        var start = 1170
        var end = 1290
        var schoolStart = 1320
        var schoolEnd = 1365
        var reserve = 10
        var later = 90
        var split = false
        var carry: Bool?
        var pressure = false
        var valid: Bool {
            start >= 0 && start < end && end < 1440 &&
            (!separateSchool || (schoolStart >= 0 && schoolStart < schoolEnd && schoolEnd < 1440)) &&
            (0...120).contains(reserve) && (0...600).contains(later)
        }
        static func read(_ scope: String) -> Self {
            guard let data = UserDefaults.standard.data(forKey: "sh.week.1." + scope),
                  let value = try? JSONDecoder().decode(Self.self, from: data), value.valid else { return Self() }
            return value
        }
        func save(_ scope: String) {
            guard valid, let data = try? JSONEncoder().encode(self) else { return }
            UserDefaults.standard.set(data, forKey: "sh.week.1." + scope)
        }
    }
    struct Block: Decodable {
        let id: String
        let name: String
        let start: Int
        let end: Int
        let minutes: Int
        let originalDate: String
        let locked: Bool
        let estimateHint: String?
        let segmentCount: Int?
        let segment: Int?
    }
    struct Day: Decodable {
        let date: String
        let used: Int
        let capacity: Int
        let plan: [Block]
        let held: [Block]?
    }
    struct Pending: Decodable {
        let id: String
        let name: String
        let reason: String
    }
    struct Week: Decodable {
        let days: [Day]
        let unplaced: [Pending]
    }
    struct Preview {
        let week: Week
        let tasks: [PlanTask]
        let version: Int
        let owner: String
        let minute: Int
        func task(_ block: Block) -> PlanTask? {
            guard let i = Int(block.id), tasks.indices.contains(i) else { return nil }
            return tasks[i]
        }
    }

    private static let context: JSContext? = {
        guard let url = Bundle.main.url(forResource: "week-engine", withExtension: "js", subdirectory: "StudyFlow"),
              let source = try? String(contentsOf: url, encoding: .utf8), let context = JSContext() else { return nil }
        context.evaluateScript("var window = this;\n" + source)
        return context.exception == nil ? context : nil
    }()

    static func workload(_ method:String,_ input:[String:Any]) -> [String:Any]? {
        guard let context,let api=context.objectForKeyedSubscript("SHWorkload"), !api.isUndefined else {return nil}
        context.exception=nil
        let response=api.invokeMethod(method,withArguments:[input])
        guard context.exception == nil else {return nil}
        return response?.toDictionary() as? [String:Any]
    }

    static func clock(_ n: Int) -> String { String(format: "%02d:%02d", n / 60, n % 60) }
    static let knownSubjects = ["语文", "数学", "英语", "物理", "化学", "地理", "生物", "历史", "政治"]

    private static let subjectPatterns: [(String, String)] = [
        ("语文", "文言文|古诗|古诗词|古文|名句|现代文|小说阅读|散文阅读|论述类|实用类|议论文|作文素材|病句|成语|语用|名著|红楼梦|乡土中国"),
        ("英语", "单词|词汇|选必[一二三四]?\\s*unit|unit\\s*\\d|完形|七选五|读后续写|应用文|听力|长难句|短文改错|语法填空|默写|english|vocab|dictation"),
        ("数学", "函数|导数|求导|立体几何|解析几何|圆锥曲线|数列|三角函数|三角公式|解三角形|向量|不等式|概率统计|复数|二项式|微积分|椭圆|双曲线|抛物线|空间几何"),
        ("物理", "受力|牛顿|力学|运动学|加速度|斜面|动能|势能|动量|冲量|机械能|电场|磁场|电磁|电路|欧姆|安培|洛伦兹|楞次|法拉第|光学|折射|干涉|衍射|波动|热力学|天体|万有引力|弹簧|滑块"),
        ("化学", "化学式|方程式|氧化还原|离子|摩尔|物质的量|元素周期|有机化学|无机化学|烷烃|烯烃|羧酸|电解|原电池|电化学|沉淀|酸碱|盐类水解|平衡常数|滴定"),
        ("地理", "经纬|地方时|区时|日界线|气压|风带|季风|洋流|气候|地形|地貌|岩石圈|板块|水循环|土壤|植被|城市化|区位|等高线|等压线|等温线|地球运动|正午太阳"),
        ("生物", "细胞|有丝分裂|减数分裂|遗传|基因|dna|rna|蛋白质|光合作用|呼吸作用|神经调节|体液调节|免疫|生态系统|种群|群落|基因工程"),
        ("历史", "朝代|纲要|辛亥|洋务|戊戌|改革开放|工业革命|文艺复兴|启蒙运动|殖民|条约|变法|宗法|分封|史料"),
        ("政治", "哲学|唯物|辩证|矛盾观|经济生活|政治生活|文化生活|法律与生活|逻辑与思维|当代国际|人大|政协|宪法|思政")
    ]

    static func normalizeExplicitSubject(_ raw: String?) -> String? {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s != "其他", s != "综合", s != "自动", s != "自动识别" else { return nil }
        if s.contains("思政") || s.contains("思想政治") { return "政治" }
        if let hit = knownSubjects.first(where: { s.contains($0) }) { return hit }
        if s.contains("信息技术") { return "信息技术" }
        if s.contains("通用技术") { return "通用技术" }
        return nil
    }

    static func subject(_ name: String, explicit: String? = nil, kind: String? = nil) -> String {
        if let norm = normalizeExplicitSubject(explicit) { return norm }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKind = (kind ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let hit = knownSubjects.first(where: { trimmedName.contains($0) }) { return hit }
        if let hit = knownSubjects.first(where: { trimmedKind.contains($0) }) { return hit }
        let combined = "\(trimmedName) \(trimmedKind)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !combined.isEmpty else { return "其他" }
        for (sub, pattern) in subjectPatterns {
            if combined.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return sub
            }
        }
        return "其他"
    }

    static func subject(for task: PlanTask) -> String {
        task.subjectLocked ? (task.subject ?? "其他") : subject(task.name, explicit: task.subject, kind: task.type)
    }
    static func isRest() -> Bool {
        AppFlowCoordinator.shared.selectedTab == 2
    }
    static func advice(_ input: [String: Any], samples: [[String: Any]]) -> StudyDurationAdvice {
        guard let context, let fn = context.objectForKeyedSubscript("SHMaterialAdvice"), !fn.isUndefined else { return .empty }
        context.exception = nil
        guard let result = fn.call(withArguments: [input,samples])?.toDictionary(), context.exception == nil,
              let minutes = result["minutes"] as? Int, let count = result["samples"] as? Int else { return .empty }
        return StudyDurationAdvice(minutes: minutes, samples: count, period: result["period"] as? String ?? "")
    }

    static func run(store: LocalStore, minutes: Int, light: Bool, options: Options, now: Date = Date()) -> Preview? {
        guard options.valid, let context, let fn = context.objectForKeyedSubscript("SHWeekPreview"),
              !fn.isUndefined else { return nil }
        let planner = LocalPlannerV3Store.shared
        let calendar = Calendar.current
        var days = [[String: Any]]()
        var tasks = [PlanTask]()
        var inputs = [[String: Any]]()
        let raw = (store.rawValue(forKey: "计划") as? [String: Any])?["任务"] as? [[String: Any]] ?? []
        let byKey = Dictionary(grouping: raw) { row in
            (row["日期"] as? String ?? "") + "|" + (row["时段"] as? String ?? "") + "|" + (row["名称"] as? String ?? "")
        }
        let all = store.allTasks()
        let prior = (1...7).compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }
        let today = TaskDate.dayKey(for: now)
        let last = TaskDate.dayKey(for: calendar.date(byAdding: .day, value: 6, to: now) ?? now)
        for offset in 0..<7 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { return nil }
            let iso = TaskDate.dayKey(for: date)
            let current = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
            let budget = offset == 0 ? (isRest() ? 0 : min(600, max(0, minutes))) : options.later
            guard let slot = try? window(options, date:iso, now:offset == 0 ? current : 0, limit:budget) else { return nil }
            days.append(["date":iso,"start":slot.start,"end":slot.end,"busy":slot.busy,"reserve":0])
            for task in all {
                var origin = iso
                let old = !task.matchesDay(date)
                if old {
                    guard offset == 0 else { continue }
                    if task.studySegments.count > 1, let first = task.studySegments.first, first.date < today,
                       task.studySegments.contains(where: { $0.date >= today && $0.date <= last }) {
                        origin = first.date
                    } else if options.carry == true, task.studySegments.count <= 1, let prev = prior.first(where: { task.matchesDay($0) }) {
                        origin = TaskDate.dayKey(for: prev)
                    } else { continue }
                }
                guard let rows = byKey[task.id], rows.count == 1, let row = rows.first else { continue }
                let timer = store.timer(for: task.id)
                guard !["done", "已完成"].contains(timer.status) else { continue }
                let elapsed = max(0, timer.elapsedMs(now: now))
                let started = elapsed > 0 || ["running","paused","doing"].contains(timer.status)
                let kind = task.type ?? ""
                let fixed = planner.isLocked(task.id) || row["locked"] as? Bool == true || row["fixed"] as? Bool == true ||
                    (task.name + kind).range(of: "课表|上课|班会|必交|考试|周测|月考|固定", options: .regularExpression) != nil
                guard row["completed"] as? Bool != true, !["done","已完成"].contains(store.status(for: task.id)) else { continue }
                if old && task.studySegments.count <= 1 && (started || fixed) { continue }
                let expected = max(1, min(1440, row["remainingMin"] as? Int ?? task.plannedMinutes ?? 30))
                let anchor = max(0, row["remainingAtMs"] as? Int ?? 0)
                let left = row["remainingMin"] == nil ? max(1,expected - elapsed / 60000)
                    : max(1,expected - max(0,elapsed - anchor) / 60000)
                var data: [String: Any] = [
                    "id": String(tasks.count), "date": origin, "name": task.name, "subject": subject(for: task),
                    "kind": "practice", "fixed": fixed, "started": started, "minutes": left,
                    "slot": task.slot, "subjectLocked": task.subjectLocked,
                    "needsEstimate": !fixed && !started && row["remainingMin"] == nil && (task.plannedMinutes ?? 0) <= 0,
                    "required": kind.contains("作业") || row["required"] as? Bool == true,
                    "wholePaper": row["wholePaper"] as? Bool == true || ["考试","试卷","整卷"].contains(where: { kind.contains($0) }),
                    "splittable": options.split && (row["splittable"] as? Bool ?? (kind == "练习" || (row["questions"] as? Int ?? 0) > 1))
                ]
                if task.studySegments.count > 1 {
                    data["weekSegments"] = task.studySegments.map { part -> [String: Any] in
                        ["date": part.date, "start": part.start, "end": part.end]
                    }
                }
                if fixed && !started, let t = task.time {
                    let parts = t.split(separator: ":")
                    if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0..<24).contains(h), (0..<60).contains(m) {
                        data["fixedStart"] = h * 60 + m
                    }
                }
                for key in ["purpose","earliestStart","dueDate","dueTime"] {
                    if let v = row[key] as? String, !v.isEmpty { data[key] = v }
                }
                tasks.append(task)
                inputs.append(data)
            }
        }
        let needsHistory = inputs.contains { $0["needsEstimate"] as? Bool == true }
        let records = needsHistory ? (store.rawValue(forKey:"完成记录") as? [[String:Any]] ?? []) : []
        let input: [String: Any] = ["days": days, "tasks": inputs, "workloadRecords": records, "energy": light ? "low" : planner.energy.rawValue,
                                   "pressure": options.pressure ? "high" : "normal", "switchMin": 3, "breakMin": 5]
        context.exception = nil
        guard let result = fn.call(withArguments: [input])?.toDictionary(), context.exception == nil,
              let data = try? JSONSerialization.data(withJSONObject: result),
              let value = try? JSONDecoder().decode(Week.self, from: data), value.days.count == 7 else { return nil }
        return Preview(week: value, tasks: tasks, version: store.dataVersion, owner: store.spaceID,
                       minute: Int(now.timeIntervalSince1970 / 60))
    }
}

// MARK: - 升级版多维本地任务推荐引擎（结合 DDL/必交 + 身体状况精力系数 + 学科提分权重 + 时间窗匹配）

@MainActor
enum SmartTaskRecommender {
    struct Recommendation {
        let task: PlanTask
        let score: Double
        let reason: String
    }

    static func rank(
        tasks: [PlanTask],
        store: LocalStore,
        budgetMinutes: Int,
        energyFactor: Double? = nil,
        now: Date = Date()
    ) -> [Recommendation] {
        let pending = tasks.filter { !["done", "已完成", "stopped", "已终止"].contains(store.status(for: $0.id)) }
        guard !pending.isEmpty else { return [] }

        let deepEngine = TodayDeepIntelligenceEngine.shared
        let factor = energyFactor ?? (BodyConditionStore.shared.recommendationEnergyFactor * 0.5 + deepEngine.readiness.energyMultiplier * 0.5)
        let isLowEnergy = factor < 0.88
        let isHighEnergy = factor > 1.04
        let weakSubjects = deepEngine.weakSubjectKeywords
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let doneCount = tasks.count - pending.count
        let countdown = ExamCountdownStore.shared
        let examDays = countdown.daysRemaining
        let examTitle = countdown.examName

        return pending.map { task -> Recommendation in
            var score = 50.0
            var reasons: [String] = []

            let timer = store.timer(for: task.id)
            let elapsedMin = max(0, timer.elapsedMs(now: now)) / 60000
            let estMin = max(5, task.plannedMinutes ?? 30)
            let remainMin = max(5, estMin - elapsedMin)
            let kind = task.type ?? ""
            let name = task.name
            let taskSubject = QuickWeekEngine.subject(for: task)

            // 1. 进行中/已启动延续加权，防止半途而废
            if timer.isRunning || ["running", "paused", "doing"].contains(timer.status) || elapsedMin > 0 {
                score += 44
                reasons.append("已启动优先收尾")
            }

            // 2. 必交/作业/考试紧急度加权
            if kind.contains("作业") || name.range(of: "必交|考试|周测|月考|联考|明天交", options: .regularExpression) != nil {
                score += 30
                reasons.append("必交/考试紧急")
            }

            // 3. 临近大考倒计时联动加权（≤14天冲刺加权）
            if (0...14).contains(examDays) {
                let urgencyBoost = examDays <= 3 ? 22.0 : 14.0
                if (!examTitle.isEmpty && name.contains(examTitle)) || kind.contains("套卷") || name.range(of: "模拟|真题|押题|核心|压轴", options: .regularExpression) != nil {
                    score += urgencyBoost
                    reasons.append("距\(examTitle)仅\(examDays)天")
                }
            }

            // 4. 艾宾浩斯隔夜错题/复盘黄金窗口加权 + 成绩薄弱科知识图谱加权
            if name.range(of: "错题|复盘|回顾|二刷|订正", options: .regularExpression) != nil {
                score += 13
                reasons.append("错题黄金巩固期")
            }
            if let hitWeak = weakSubjects.first(where: { $0 == taskSubject || name.contains($0) }) {
                score += 16
                reasons.append("薄弱科「\(hitWeak)」重点提分")
            }

            // 5. 防拖延破冰：今日0完成且已入夜时，优先推荐≤20分钟微任务启动心流
            if doneCount == 0 && hour >= 19 && remainMin <= 20 {
                score += 18
                reasons.append("20分钟快速破冰")
            }

            // 6. 身体状况与精力自适应匹配（三端联动）
            let isHeavy = remainMin >= 45 || kind.contains("整卷") || name.range(of: "压轴|套卷|模拟卷", options: .regularExpression) != nil
            let isLight = remainMin <= 25 || name.range(of: "背诵|词汇|听写|古诗|错题|复习|整理", options: .regularExpression) != nil

            if isLowEnergy {
                if isLight {
                    score += 26
                    reasons.append("契合当前低精力短启动")
                } else if isHeavy {
                    score -= 22
                }
            } else if isHighEnergy {
                if isHeavy || ["数学", "物理", "化学"].contains(taskSubject) || name.range(of: "数学|物理|化学|压轴|专题", options: .regularExpression) != nil {
                    score += 20
                    reasons.append("高精力攻克核心提分项")
                }
            }

            // 4. 时段节律匹配（早读偏语英背诵，晚间黄金档偏数理攻坚）
            if hour < 10 && (["语文", "英语"].contains(taskSubject) || name.range(of: "语文|英语|背诵|古诗|单词|听力", options: .regularExpression) != nil) {
                score += 14
                reasons.append("晨间记忆黄金档")
            } else if (19...22).contains(hour) && (["数学", "物理", "化学"].contains(taskSubject) || name.range(of: "数学|物理|化学", options: .regularExpression) != nil) && !isLowEnergy {
                score += 10
                reasons.append("晚间数理专注档")
            }

            // 5. 剩余时间窗完整性匹配（能在当前预算内做完，避免烂尾）
            if budgetMinutes > 0 {
                if remainMin <= budgetMinutes {
                    score += 15
                    if reasons.isEmpty { reasons.append("可在当前 \(budgetMinutes) 分钟内完成") }
                } else if remainMin > budgetMinutes * 2 {
                    score -= 12
                }
            }

            if reasons.isEmpty { reasons.append("综合优先级最优") }
            return Recommendation(task: task, score: score, reason: reasons.prefix(2).joined(separator: " · "))
        }
        .sorted { a, b in
            if abs(a.score - b.score) > 0.1 { return a.score > b.score }
            if a.task.plannedMinutes == b.task.plannedMinutes { return a.task.id < b.task.id }
            return (a.task.plannedMinutes ?? 30) < (b.task.plannedMinutes ?? 30)
        }
    }

    static func pickBest(tasks: [PlanTask], store: LocalStore, budgetMinutes: Int, now: Date = Date()) -> Recommendation? {
        rank(tasks: tasks, store: store, budgetMinutes: budgetMinutes, now: now).first
    }
}

extension PlanTask {
    func matchesDay(_ value: Date) -> Bool {
        let full = TaskDate.dayKey(for: value)
        if let explicit = fullDate, !explicit.isEmpty { return explicit == full }
        if date.contains("-") { return date == full }
        let components = date.split(separator: ".")
        guard components.count == 2, let month = Int(components[0]), let day = Int(components[1]) else { return false }
        return String(format: "%02d.%02d", month, day) == TaskDate.taskKey(for: value)
    }
}

@MainActor
extension TodayButlerPlanner {
    /// 首页、助手和计时器共用排序，周计划仍独立校验完整时段。
    static func next(tasks: [PlanTask], in store: LocalStore, budget: Int,
                     query: String = "", now: Date = Date()) -> Snapshot {
        let pending = tasks.filter { !["done", "stopped", "已完成", "已终止"].contains(store.status(for: $0.id)) }
        let subject = QuickWeekEngine.subject(query)
        let named = pending.filter { !$0.name.isEmpty && query.contains($0.name) }
        let pool = !named.isEmpty ? named : pending.filter { subject == "其他" || QuickWeekEngine.subject(for: $0) == subject }
        let planner = LocalPlannerV3Store.shared
        let ranked = SmartTaskRecommender.rank(tasks: pool, store: store, budgetMinutes: budget, now: now)
        let recent = TopicLab.read([String:TopicTrace].self, store.rawValue(forKey:TopicLab.history)) ?? [:]
        let weak: [TopicLabItem] = recent.isEmpty ? [] : TopicLibrary.all.filter { item in
            guard let record=recent[item.id] else { return false }
            return record.known < 0.58 || record.right < 3
        }
        let candidates = ranked.map { item -> Candidate in
            let task = item.task
            let timer = store.timer(for: task.id)
            let required = ["作业", "考试", "学校", "校内", "必做"].contains(task.type ?? "")
                || task.name.range(of: "必交|必做|明天交|明早交|今晚交", options: .regularExpression) != nil
            let floor = task.floor?.trimmingCharacters(in: .whitespacesAndNewlines)
            let relevanceBonus = weak.contains(where: { $0.subject == QuickWeekEngine.subject(for: task) && $0.matches(task.name) }) ? 28 : 0
            return Candidate(id: task.stableId, title: task.name, subject: QuickWeekEngine.subject(for: task),
                             isLocked: planner.isLocked(task.id), isRequired: required,
                             scheduledMinute: scheduledMinute(task.time), estimate: task.plannedMinutes,
                             floor: floor.flatMap { $0.isEmpty ? nil : $0 }, elapsedMs: timer.elapsedMs(now: now),
                             paused: timer.status == "paused", running: timer.isRunning, relevance: Int(item.score)+relevanceBonus)
        }
        let clock = Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now)
        let original = recommend(candidates, budget: budget, nowMinute: clock, preferredSubject: subject == "其他" ? nil : subject)
        let low = query.range(of: "累|疲|低负荷|轻量|没精神|卡住|写不下去", options: .regularExpression) != nil
        guard budget > 0, !candidates.contains(where: { $0.running }), !QuickWeekEngine.isRest(),
              let plan = try? StudySchedule.plan(pool, store: store, minutes: budget,
                                                energy: low ? "low" : planner.energy.rawValue, now: now),
              let first = plan.items.first, first.kind == "task", first.offset == 0,
              let task = pool.first(where: { $0.id == first.id }),
              let selected = candidates.first(where: { $0.id == task.stableId }) else { return original }
        let reasons = first.why?.components(separatedBy: " · ") ?? []
        let next = Recommendation(candidate: selected, minutes: first.minutes, reasons: reasons, floor: selected.floor)
        return Snapshot(budget: original.budget, pending: original.pending, knownMinutes: original.knownMinutes,
                        unknownEstimates: original.unknownEstimates, recommendation: next)
    }
}
