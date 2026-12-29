import Foundation
import SwiftUI

// MARK: - Today OS 3.0 预算制今日战情与可撤销动态重排引擎（双轨：Node Core 优先 + iOS 本地同口径兜底）

enum EnergyLevelV3: String, CaseIterable, Identifiable {
    case low
    case medium
    case high

    var id: String { rawValue }

    var label: String {
        switch self {
        case .low: return "低精力"
        case .medium: return "中精力"
        case .high: return "高精力"
        }
    }

    var shortLabel: String {
        switch self {
        case .low: return "低 · 护航"
        case .medium: return "中 · 稳步"
        case .high: return "高 · 冲刺"
        }
    }

    var defaultBudget: Int {
        switch self {
        case .low: return 50
        case .medium: return 100
        case .high: return 160
        }
    }

    var tint: Color {
        switch self {
        case .low: return DS.Palette.success
        case .medium: return DS.Palette.brass
        case .high: return DS.Palette.accent
        }
    }
}

struct RescheduleDiffItem: Identifiable, Equatable {
    let id: String
    let taskName: String
    let minutes: Int
    let action: String // "keep" | "defer" | "compress"
    let reason: String
    let targetDate: String
}

struct ReschedulePreviewV3: Equatable {
    let owner: String
    let version: Int
    let day: String
    let locks: Set<String>
    let source: String // "node-core" | "ios-local"
    let budgetMinutes: Int
    let beforeMinutes: Int
    let afterMinutes: Int
    let targetTomorrowKey: String
    let diffs: [RescheduleDiffItem]

    var deferredCount: Int {
        diffs.filter { $0.action == "defer" }.count
    }
}

private struct PlannerUndoRecord {
    let receipt: LocalStore.StudyEditReceipt
    let count: Int
    let createdEventIDs: [String]
}

@MainActor
final class LocalPlannerV3Store: ObservableObject {
    static let shared = LocalPlannerV3Store()

    private enum Keys {
        static let energy = "todayos.planner.energy.v3"
        static let budget = "todayos.planner.budget.v3"
        static let locks = "todayos.planner.locks.v3"
        static let syncCalendar = "todayos.planner.syncCalendar.v3"
    }

    @Published var energy: EnergyLevelV3 {
        didSet {
            UserDefaults.standard.set(energy.rawValue, forKey: scoped(Keys.energy))
        }
    }
    @Published var budgetMinutes: Int {
        didSet {
            UserDefaults.standard.set(budgetMinutes, forKey: scoped(Keys.budget))
        }
    }
    @Published var lockedTaskIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(lockedTaskIDs), forKey: scoped(Keys.locks))
        }
    }
    @Published var syncCalendarOnReschedule: Bool {
        didSet {
            UserDefaults.standard.set(syncCalendarOnReschedule, forKey: scoped(Keys.syncCalendar))
        }
    }
    @Published private var lastUndo: PlannerUndoRecord?
    private var scope = ""
    private func scoped(_ key: String) -> String { key + "." + scope }
    private init() {
        energy = .medium
        budgetMinutes = 120
        lockedTaskIDs = []
        syncCalendarOnReschedule = false
    }

    func activate(store: LocalStore) {
        let next = store.spaceFileToken
        guard next != scope else { return }
        scope = next
        let d = UserDefaults.standard
        let same = d.string(forKey: "sh.planner.v3.original") ?? next
        if d.string(forKey: "sh.planner.v3.original") == nil && store.spaceID != LocalStore.anonymousSpace {
            d.set(next, forKey: "sh.planner.v3.original")
        }
        func key(_ k: String) -> String {
            let current = scoped(k)
            if d.object(forKey: current) == nil && same == next && store.spaceID != LocalStore.anonymousSpace { return k }
            return current
        }
        energy = EnergyLevelV3(rawValue: d.string(forKey: key(Keys.energy)) ?? "") ?? .medium
        budgetMinutes = max(0, min(600, d.object(forKey: key(Keys.budget)) as? Int ?? 120))
        lockedTaskIDs = Set(d.stringArray(forKey: key(Keys.locks)) ?? [])
        syncCalendarOnReschedule = d.bool(forKey: key(Keys.syncCalendar))
        lastUndo = nil
    }

    func selectEnergy(_ level: EnergyLevelV3) {
        energy = level
    }

    func toggleLock(_ taskID: String) {
        if lockedTaskIDs.contains(taskID) {
            lockedTaskIDs.remove(taskID)
        } else {
            lockedTaskIDs.insert(taskID)
        }
    }

    func isLocked(_ taskID: String) -> Bool {
        lockedTaskIDs.contains(taskID)
    }

    func estimatedMinutes(for task: PlanTask) -> Int {
        if let m = task.plannedMinutes, m > 0 { return m }
        return 25
    }

    func totalPendingMinutes(tasks: [PlanTask], store: LocalStore) -> Int {
        tasks.filter { !$0.markedComplete && store.status(for: $0.id) != "done" }
            .reduce(0) { $0 + estimatedMinutes(for: $1) }
    }

    private func canMove(_ task: PlanTask, to day: String, store: LocalStore) -> Bool {
        let timer = store.timer(for: task.id)
        guard !lockedTaskIDs.contains(task.id), !task.markedComplete, task.studySegments.isEmpty,
              task.matchesDay(Date()), timer.status == "todo", timer.elapsedMs == 0, timer.lastStart == nil
        else { return false }
        if let due = task.dueDate, !due.isEmpty {
            guard due > day || (due == day && (task.dueTime ?? "").isEmpty) else { return false }
        }
        let text = task.name + (task.type ?? "")
        return !["课表","上课","班会","必交","考试","周测","月考","固定"].contains { text.contains($0) }
    }

    func isCurrent(_ preview: ReschedulePreviewV3, in store: LocalStore) -> Bool {
        preview.owner == store.spaceID && preview.version == store.dataVersion &&
        scope == store.spaceFileToken && preview.day == TaskDate.dayKey(for: Date()) &&
        preview.budgetMinutes == budgetMinutes && preview.locks == lockedTaskIDs
    }

    /// 电脑预览可能跨多天。只有目标确为明天且与本机逐项匹配时，才用于“顺延到明日”。
    func previewReschedule(tasks: [PlanTask], store: LocalStore, sync: SyncEngine) async -> ReschedulePreviewV3? {
        activate(store: store)
        let owner = store.spaceID, version = store.dataVersion, now = Date()
        let day = TaskDate.dayKey(for: now), budget = budgetMinutes, locks = lockedTaskIDs
        let pending = tasks.filter { !$0.markedComplete && store.status(for: $0.id) != "done" }
        guard !pending.isEmpty, Set(pending.map(\.id)).count == pending.count,
              let tomorrow = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: now)
        else { return nil }
        let target = TaskDate.dayKey(for: tomorrow), short = TaskDate.taskKey(for: tomorrow)
        let rows = (store.rawValue(forKey: "计划") as? [String: Any])?["任务"] as? [[String: Any]] ?? []
        let pinned = Set(rows.compactMap { row -> String? in
            guard row["locked"] as? Bool == true || row["fixed"] as? Bool == true || row["weekSegments"] != nil else { return nil }
            return "\(row["日期"] as? String ?? "")|\(row["时段"] as? String ?? "")|\(row["名称"] as? String ?? "")"
        })
        let occupied = Set(store.allTasks().map(\.id))
        let movable = pending.filter {
            !pinned.contains($0.id) && canMove($0, to: target, store: store) &&
            !occupied.contains("\(short)|\($0.slot)|\($0.name)")
        }
        let allowed = Set(movable.map(\.id))
        let fixed = pending.filter { !allowed.contains($0.id) }
        var used = fixed.reduce(0) { $0 + estimatedMinutes(for: $1) }
        let before = pending.reduce(0) { $0 + estimatedMinutes(for: $1) }
        var deferred = Set<String>()
        var source = "ios-local"
        if before > budget, !movable.isEmpty {
            // 只请求建议。任务内容留在已有存档，不在请求体里再发标题或备注。
            let body: [String: Any] = ["today": day, "energy": energy.rawValue, "budgetMin": budget,
                                       "lockedKeys": fixed.compactMap(\.taskUUID)]
            if let response = await TodayOSCoreMonitor.postJSON(path: "api/v3/planner/reschedule/preview", body: body, sync: sync, timeout: 4),
               response["ok"] as? Bool == true, response["today"] as? String == day,
               let moves = response["moves"] as? [[String: Any]], !moves.isEmpty {
                let keys = Set(moves.compactMap { $0["key"] as? String })
                if keys.count == moves.count, keys.isSubset(of: allowed),
                   moves.allSatisfy({ ($0["fromDate"] as? String) == day && ($0["toDate"] as? String) == target }),
                   keys.count < pending.count {
                    deferred = keys
                    source = "node-core"
                }
            }
            if source == "ios-local" {
                let ordered = movable.sorted { a, b in
                    let af = !(a.floor ?? "").isEmpty, bf = !(b.floor ?? "").isEmpty
                    return af != bf ? af : estimatedMinutes(for: a) < estimatedMinutes(for: b)
                }
                for t in ordered {
                    let minutes = estimatedMinutes(for: t)
                    if used == 0 || used + minutes <= budget { used += minutes }
                    else { deferred.insert(t.id) }
                }
            }
        }
        let diffs = pending.map { task -> RescheduleDiffItem in
            let move = deferred.contains(task.id)
            let reason = move ? "顺延至明日 \(short)" : (allowed.contains(task.id) ? "保留在今天" : "已锁定或不宜移动")
            return RescheduleDiffItem(id: task.id, taskName: task.name, minutes: estimatedMinutes(for: task),
                                      action: move ? "defer" : "keep", reason: reason, targetDate: move ? short : task.date)
        }
        let after = diffs.filter { $0.action == "keep" }.reduce(0) { $0 + $1.minutes }
        let preview = ReschedulePreviewV3(owner: owner, version: version, day: day, locks: locks,
                                          source: source, budgetMinutes: budget, beforeMinutes: before, afterMinutes: after,
                                          targetTomorrowKey: short, diffs: diffs)
        return isCurrent(preview, in: store) ? preview : nil
    }

    /// 只提交本机一次。SyncEngine 和 SyncV2Engine 已监听 dataVersion，额外请求 apply 会导致双写。
    @discardableResult
    func applyReschedule(_ preview: ReschedulePreviewV3, store: LocalStore) -> Bool {
        guard isCurrent(preview, in: store),
              let tomorrow = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: Date()),
              preview.targetTomorrowKey == TaskDate.taskKey(for: tomorrow) else {
            GlobalToastCenter.shared.show("日期或计划已变更，请重新预览。", isError: true)
            return false
        }
        let owner = preview.owner, target = TaskDate.dayKey(for: tomorrow)
        let deferred = Set(preview.diffs.filter { $0.action == "defer" }.map(\.id))
        let all = store.allTasks(), moved = all.filter { deferred.contains($0.id) }
        let receipt: LocalStore.StudyEditReceipt
        typealias Row = [String: Any]
        do {
            guard !deferred.isEmpty, moved.count == deferred.count, Set(moved.map(\.id)) == deferred,
                  moved.allSatisfy({ canMove($0, to: target, store: store) }) else { throw LocalStore.StudyChangeError.invalid }
            receipt = try store.commitStudyEdit(owner: owner, version: preview.version, keys: ["计划","任务状态","任务计时"]) { data in
                guard var plan = data["计划"] as? Row, var rows = plan["任务"] as? [Row], rows.count == all.count,
                      data["任务状态"] == nil || data["任务状态"] is Row, data["任务计时"] == nil || data["任务计时"] is Row
                else { throw LocalStore.StudyChangeError.invalid }
                var states = data["任务状态"] as? Row ?? [:], timers = data["任务计时"] as? Row ?? [:]
                var occupied = Set(all.map(\.id))
                for (i, task) in all.enumerated() where deferred.contains(task.id) {
                    let key = "\(preview.targetTomorrowKey)|\(task.slot)|\(task.name)"
                    guard rows[i]["locked"] as? Bool != true, rows[i]["fixed"] as? Bool != true,
                          rows[i]["weekSegments"] == nil, occupied.insert(key).inserted,
                          timers[key] == nil, states[key] == nil else { throw LocalStore.StudyChangeError.invalid }
                    states[key] = states.removeValue(forKey: task.id)
                    timers[key] = timers.removeValue(forKey: task.id)
                    rows[i]["日期"] = preview.targetTomorrowKey
                    rows[i]["fullDate"] = target
                    for k in ["date", "dateKey"] where rows[i][k] != nil { rows[i][k] = target }
                    rows[i]["legacyRefs"] = Array(Set(task.legacyRefs + [task.id, key])).sorted()
                }
                plan["任务"] = rows
                plan.removeValue(forKey: "weekUndoV1")
                data["计划"] = plan
                if data["任务状态"] != nil { data["任务状态"] = states }
                if data["任务计时"] != nil { data["任务计时"] = timers }
            }
        } catch {
            GlobalToastCenter.shared.show(error.localizedDescription, isError: true)
            return false
        }
        let ids = syncCalendarOnReschedule ? writeTomorrowCalendarBlocks(taskNames: moved.map(\.name), owner: owner) : []
        lastUndo = PlannerUndoRecord(receipt: receipt, count: moved.count, createdEventIDs: ids)
        let note = syncCalendarOnReschedule && ids.count < min(4, moved.count) ? "。日历未全部写入，请检查连接。" : ""
        let appliedVersion = receipt.version
        GlobalToastCenter.shared.show("已顺延 \(moved.count) 项至 \(preview.targetTomorrowKey)\(note)", undoTitle: "撤销", duration: 5.5) { [weak self] in
            guard let self, store.spaceID == owner, self.lastUndo?.receipt.version == appliedVersion else { return }
            self.undoLastReschedule(store: store)
        }
        return true
    }

    func canUndo(in store: LocalStore) -> Bool {
        lastUndo?.receipt.owner == store.spaceID && lastUndo?.receipt.version == store.dataVersion
    }

    @discardableResult
    func undoLastReschedule(store: LocalStore) -> Bool {
        guard let last = lastUndo, canUndo(in: store) else {
            GlobalToastCenter.shared.show("计划已变更，请在计划页核对。", isError: true)
            return false
        }
        do { try store.undoStudyEdit(last.receipt) }
        catch {
            GlobalToastCenter.shared.show(error.localizedDescription, isError: true)
            return false
        }
        lastUndo = nil
        var note = ""
        if !last.createdEventIDs.isEmpty {
            let bridge = SystemCalendarBridge()
            bridge.select(store.spaceID)
            for id in last.createdEventIDs where !bridge.delete(identifier: id, for: store.spaceID) {
                note = "。有系统日程未移除，请在日历中核对。"
            }
        }
        GlobalToastCenter.shared.show("已撤销 \(last.count) 项顺延\(note)")
        return true
    }

    // MARK: - 只联动当前账号显式连接的日历
    private func writeTomorrowCalendarBlocks(taskNames:[String],owner:String) -> [String] {
        let bridge=SystemCalendarBridge()
        bridge.select(owner)
        guard bridge.connected(to:owner) else { return [] }
        let calendar=Calendar(identifier:.gregorian)
        guard let tomorrow=calendar.date(byAdding:.day,value:1,to:Date()),
              let base=calendar.date(bySettingHour:19,minute:0,second:0,of:tomorrow) else { return [] }
        var ids=[String]()
        for (index,name) in taskNames.prefix(4).enumerated() {
            let start=base.addingTimeInterval(TimeInterval(index*1800))
            let event=CalendarEvent.make(title:"【重排顺延】\(name)",kind:.task,subject:"",
                start:start,end:start.addingTimeInterval(1500),allDay:false,remind:[],
                note:"由 Today OS 动态重排顺延，可在本账号内撤销。")
            if let id=bridge.upsert(event,for:owner) { ids.append(id) }
        }
        return ids
    }
}

// MARK: - 动态重排 Diff 预览确认面板

struct ReschedulePreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var planner = LocalPlannerV3Store.shared

    let preview: ReschedulePreviewV3
    let onApply: () -> Void

    var body: some View {
        NavigationStack {
            LSPage(no: "DIFF", en: "RESCHEDULE", title: "动态重排预览",
                   subtitle: "只移动未开始的任务。再次修改计划前可撤销。",
                   sideTop: "\(preview.afterMinutes)m", sideBottom: preview.source == "node-core" ? "PC V3" : "LOCAL", back: false) {

                FlowStepHeader(
                    steps: ["评估预算", "核对任务", "应用 / 撤销"],
                    currentIndex: 1,
                    accent: DS.Palette.brass
                )

                DSCard(padding: DS.Layout.gutter) {
                    HStack {
                        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                            Text("重排前 \(preview.beforeMinutes)m → 重排后 \(preview.afterMinutes)m")
                                .font(DS.Typography.cardTitle)
                                .foregroundStyle(DS.Palette.text1)
                            Text("目标预算 \(preview.budgetMinutes)m · 将顺延 \(preview.deferredCount) 项至明日 \(preview.targetTomorrowKey)")
                                .font(DS.Typography.caption)
                                .foregroundStyle(DS.Palette.text3)
                        }
                        Spacer()
                    }
                }

                Toggle(isOn: $planner.syncCalendarOnReschedule) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                        Text("同步更新系统「学习助手」日历")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                        Text("在日历页连接后，最多写入前 4 项，撤销时一并移除。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
                .tint(DS.Palette.brass)
                .padding(DS.Spacing.md)
                .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

                LSSection(index: "01", title: "任务去向", trailing: "\(preview.diffs.count)")

                VStack(spacing: DS.Spacing.sm) {
                    ForEach(preview.diffs) { item in
                        let isDefer = item.action == "defer"
                        HStack(alignment: .top, spacing: DS.Spacing.control) {
                            Text(isDefer ? "顺延" : "保留")
                                .font(DS.Typography.tag)
                                .foregroundStyle(isDefer ? Color.black : DS.Palette.success)
                                .padding(.horizontal, DS.Spacing.tight)
                                .padding(.vertical, DS.Spacing.xs)
                                .background(isDefer ? DS.Palette.warning : DS.Palette.success.opacity(0.16))
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(item.taskName)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                                Text("\(item.minutes) 分钟 · \(item.reason)")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text3)
                            }
                            Spacer()
                        }
                        .padding(DS.Spacing.md)
                        .background(DS.Palette.card)
                        .overlay(Rectangle().stroke(isDefer ? DS.Palette.warning.opacity(0.45) : DS.Palette.separator, lineWidth: 1))
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                StickyBottomActionBar(
                    primaryTitle: preview.deferredCount > 0 ? "确认顺延 \(preview.deferredCount) 项（可撤销）" : "无需顺延",
                    primaryIcon: "checkmark.circle.fill",
                    primaryDisabled: preview.deferredCount == 0,
                    primaryAction: onApply,
                    secondaryTitle: "取消",
                    secondaryAction: { dismiss() }
                )
            }
        }
        .studyToneColorScheme()
    }
}
