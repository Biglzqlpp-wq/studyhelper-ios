import EventKit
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
    let source: String // "node-core" | "ios-local"
    let budgetMinutes: Int
    let beforeMinutes: Int
    let afterMinutes: Int
    let targetTomorrowKey: String
    let diffs: [RescheduleDiffItem]
    let serverSnapshotId: String?

    var deferredCount: Int {
        diffs.filter { $0.action == "defer" }.count
    }
}

private struct PlannerUndoRecord {
    let movedTaskIDs: [String]
    let fromDate: String
    let toDate: String
    let serverUndoAvailable: Bool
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
    @Published private(set) var canUndo: Bool = false
    @Published private(set) var lastUndoSummary: String = ""

    private var undoStack: [PlannerUndoRecord] = []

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
        undoStack.removeAll()
        lastUndoSummary = ""
        canUndo = false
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
        tasks.filter { store.status(for: $0.id) != "done" }
            .reduce(0) { $0 + estimatedMinutes(for: $1) }
    }

    /// 预览动态重排 Diff（优先请求电脑端 /api/v3/planner/reschedule/preview，离线 0ms 本地同算法）。
    func previewReschedule(tasks: [PlanTask], store: LocalStore, sync: SyncEngine) async -> ReschedulePreviewV3 {
        let pending = tasks.filter { store.status(for: $0.id) != "done" }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let tomorrowKey = TaskDate.taskKey(for: tomorrow)
        let beforeMin = pending.reduce(0) { $0 + estimatedMinutes(for: $1) }

        // 1. 尝试电脑 Node 3.0 核心
        let payloadTasks: [[String: Any]] = pending.map { t in
            [
                "id": t.id,
                "taskId": t.taskUUID ?? t.id,
                "name": t.name,
                "minutes": estimatedMinutes(for: t),
                "locked": lockedTaskIDs.contains(t.id),
                "floor": !(t.floor ?? "").isEmpty
            ]
        }
        let body: [String: Any] = [
            "energy": energy.rawValue,
            "budgetMinutes": budgetMinutes,
            "lockedIds": Array(lockedTaskIDs),
            "tasks": payloadTasks
        ]
        if let res = await TodayOSCoreMonitor.postJSON(path: "api/v3/planner/reschedule/preview", body: body, sync: sync, timeout: 4),
           (res["ok"] as? Bool) == true,
           let rawDiffs = res["diffs"] as? [[String: Any]], !rawDiffs.isEmpty {
            let diffs: [RescheduleDiffItem] = rawDiffs.compactMap { row in
                guard let id = (row["id"] as? String) ?? (row["taskId"] as? String) else { return nil }
                return RescheduleDiffItem(
                    id: id,
                    taskName: (row["name"] as? String) ?? (row["title"] as? String) ?? "任务",
                    minutes: (row["minutes"] as? Int) ?? 25,
                    action: (row["action"] as? String) ?? "keep",
                    reason: (row["reason"] as? String) ?? "预算重排建议",
                    targetDate: (row["targetDate"] as? String) ?? tomorrowKey
                )
            }
            let afterMin = (res["afterMinutes"] as? Int)
                ?? diffs.filter { $0.action != "defer" }.reduce(0) { $0 + $1.minutes }
            return ReschedulePreviewV3(
                source: "node-core",
                budgetMinutes: budgetMinutes,
                beforeMinutes: beforeMin,
                afterMinutes: afterMin,
                targetTomorrowKey: tomorrowKey,
                diffs: diffs,
                serverSnapshotId: res["previewId"] as? String
            )
        }

        // 2. 电脑关机/无网：iOS 本地同口径确定性重排（锁定项 & 保底项优先保留，其余超预算顺延明日）
        var used = 0
        var diffs: [RescheduleDiffItem] = []

        // 先计入锁定项
        let locked = pending.filter { lockedTaskIDs.contains($0.id) }
        let unlocked = pending.filter { !lockedTaskIDs.contains($0.id) }

        for t in locked {
            let m = estimatedMinutes(for: t)
            used += m
            diffs.append(RescheduleDiffItem(
                id: t.id, taskName: t.name, minutes: m,
                action: "keep", reason: "已手动锁定（🔒）", targetDate: t.date
            ))
        }

        // 非锁定项中，带保底标签的优先
        let sortedUnlocked = unlocked.sorted { a, b in
            let af = !(a.floor ?? "").isEmpty
            let bf = !(b.floor ?? "").isEmpty
            if af != bf { return af }
            return estimatedMinutes(for: a) <= estimatedMinutes(for: b)
        }

        for t in sortedUnlocked {
            let m = estimatedMinutes(for: t)
            if used + m <= budgetMinutes || (used == 0 && diffs.isEmpty) {
                used += m
                diffs.append(RescheduleDiffItem(
                    id: t.id, taskName: t.name, minutes: m,
                    action: "keep", reason: "在今日 \(budgetMinutes) 分钟预算内", targetDate: t.date
                ))
            } else {
                diffs.append(RescheduleDiffItem(
                    id: t.id, taskName: t.name, minutes: m,
                    action: "defer", reason: "超出当前\(energy.label)预算，顺延至明日 \(tomorrowKey)", targetDate: tomorrowKey
                ))
            }
        }

        return ReschedulePreviewV3(
            source: "ios-local",
            budgetMinutes: budgetMinutes,
            beforeMinutes: beforeMin,
            afterMinutes: used,
            targetTomorrowKey: tomorrowKey,
            diffs: diffs,
            serverSnapshotId: nil
        )
    }

    /// 应用动态重排，支持一键撤销，并联动更新系统「学习助手」日历（已授权时静默生效）。
    @discardableResult
    func applyReschedule(_ preview: ReschedulePreviewV3, store: LocalStore, sync: SyncEngine) async -> Bool {
        let deferIDs = Set(preview.diffs.filter { $0.action == "defer" }.map(\.id))
        guard !deferIDs.isEmpty else {
            GlobalToastCenter.shared.show("当前任务已在预算内，无需顺延")
            return false
        }

        let todayKey = TaskDate.taskKey(for: Date())
        let toDate = preview.targetTomorrowKey
        let toFullDate: String = {
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: tomorrow)
        }()

        // 1. 先本地原子落盘，绝不丢数据
        var movedIDs: [String] = []
        var movedNames: [String] = []
        store.mutate { root in
            guard var plan = root["计划"] as? [String: Any],
                  var tasks = plan["任务"] as? [[String: Any]] else { return }
            for idx in tasks.indices {
                let row = tasks[idx]
                let legacy = "\(row["日期"] as? String ?? "")|\(row["时段"] as? String ?? "")|\(row["名称"] as? String ?? "")"
                let uid = (row["id"] as? String) ?? (row["taskId"] as? String) ?? legacy
                if deferIDs.contains(uid) || deferIDs.contains(legacy) {
                    tasks[idx]["日期"] = toDate
                    tasks[idx]["fullDate"] = toFullDate
                    movedIDs.append(uid)
                    if let name = row["名称"] as? String { movedNames.append(name) }
                }
            }
            plan["任务"] = tasks
            root["计划"] = plan
        }
        guard !movedIDs.isEmpty else { return false }

        // 2. 在线同步通知电脑 Node 核心
        var serverApplied = false
        let applyBody: [String: Any] = [
            "energy": energy.rawValue,
            "budgetMinutes": preview.budgetMinutes,
            "deferIds": movedIDs,
            "targetDate": toDate
        ]
        if let res = await TodayOSCoreMonitor.postJSON(path: "api/v3/planner/reschedule/apply", body: applyBody, sync: sync, timeout: 4),
           (res["ok"] as? Bool) == true {
            serverApplied = true
        }

        // 3. #5 若系统「学习助手」日历已授权，顺手写入明日延后日程提醒（未授权则静默跳过）
        var createdCalendarIDs: [String] = []
        if syncCalendarOnReschedule {
            createdCalendarIDs = writeTomorrowCalendarBlocks(taskNames: movedNames)
        }

        let record = PlannerUndoRecord(
            movedTaskIDs: movedIDs,
            fromDate: todayKey,
            toDate: toDate,
            serverUndoAvailable: serverApplied,
            createdEventIDs: createdCalendarIDs
        )
        undoStack.append(record)
        canUndo = true
        lastUndoSummary = "已顺延 \(movedIDs.count) 项至明日 \(toDate)"

        GlobalToastCenter.shared.show(
            lastUndoSummary,
            undoTitle: "一键撤销",
            duration: 5.5
        ) { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                _ = await self.undoLastReschedule(store: store, sync: sync)
            }
        }
        return true
    }

    @discardableResult
    func undoLastReschedule(store: LocalStore, sync: SyncEngine) async -> Bool {
        guard let last = undoStack.popLast() else {
            canUndo = false
            return false
        }
        canUndo = !undoStack.isEmpty

        let restoreSet = Set(last.movedTaskIDs)
        let todayFull: String = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: Date())
        }()

        store.mutate { root in
            guard var plan = root["计划"] as? [String: Any],
                  var tasks = plan["任务"] as? [[String: Any]] else { return }
            for idx in tasks.indices {
                let row = tasks[idx]
                let legacy = "\(row["日期"] as? String ?? "")|\(row["时段"] as? String ?? "")|\(row["名称"] as? String ?? "")"
                let uid = (row["id"] as? String) ?? (row["taskId"] as? String) ?? legacy
                if restoreSet.contains(uid) {
                    tasks[idx]["日期"] = last.fromDate
                    tasks[idx]["fullDate"] = todayFull
                }
            }
            plan["任务"] = tasks
            root["计划"] = plan
        }

        if last.serverUndoAvailable {
            _ = await TodayOSCoreMonitor.postJSON(path: "api/v3/planner/reschedule/undo", body: [:], sync: sync, timeout: 4)
        }
        if !last.createdEventIDs.isEmpty {
            removeCalendarBlocks(identifiers: last.createdEventIDs)
        }

        lastUndoSummary = ""
        GlobalToastCenter.shared.show("已撤销上次动态重排，\(last.movedTaskIDs.count) 项任务已回到今日")
        return true
    }

    // MARK: - 系统「学习助手」专属日历轻联动（仅 fullAccess 时写入，绝不越权）

    private func writeTomorrowCalendarBlocks(taskNames: [String]) -> [String] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let bridge = SystemCalendarBridge()
        guard let cal = bridge.appCalendar(createIfNeeded: true) else { return [] }
        let ek = EKEventStore()
        guard let targetCal = ek.calendar(withIdentifier: cal.calendarIdentifier) else { return [] }

        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let baseStart = Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: tomorrow) ?? tomorrow

        var ids: [String] = []
        for (idx, name) in taskNames.prefix(4).enumerated() {
            let ev = EKEvent(eventStore: ek)
            ev.calendar = targetCal
            ev.title = "【重排顺延】\(name)"
            let start = baseStart.addingTimeInterval(TimeInterval(idx * 30 * 60))
            ev.startDate = start
            ev.endDate = start.addingTimeInterval(25 * 60)
            ev.notes = "由 StudyHelper Today OS 3.0 动态重排自动顺延，可一键撤销。"
            if (try? ek.save(ev, span: .thisEvent, commit: true)) != nil {
                ids.append(ev.eventIdentifier)
            }
        }
        return ids
    }

    private func removeCalendarBlocks(identifiers: [String]) {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        let ek = EKEventStore()
        for id in identifiers {
            if let ev = ek.event(withIdentifier: id) {
                try? ek.remove(ev, span: .thisEvent, commit: true)
            }
        }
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
                   subtitle: "确认后再应用；随时可一键撤销，已锁定任务绝对保留。",
                   sideTop: "\(preview.afterMinutes)m", sideBottom: preview.source == "node-core" ? "PC V3" : "LOCAL", back: false) {

                FlowStepHeader(
                    steps: ["评估预算", "核对 Diff", "应用 / 撤销"],
                    currentIndex: 1,
                    accent: DS.Palette.brass
                )

                DSCard(padding: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text("同步更新系统「学习助手」日历")
                            .font(DS.Typography.bodyStrong)
                            .foregroundStyle(DS.Palette.text1)
                        Text("仅在已授权系统日历时写入，撤销重排时自动撤回。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
                .tint(DS.Palette.brass)
                .padding(12)
                .background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                LSSection(index: "01", title: "逐项变更 Diff", trailing: "\(preview.diffs.count)")

                VStack(spacing: 8) {
                    ForEach(preview.diffs) { item in
                        let isDefer = item.action == "defer"
                        HStack(alignment: .top, spacing: 10) {
                            Text(isDefer ? "顺延" : "保留")
                                .font(DS.Typography.tag)
                                .foregroundStyle(isDefer ? Color.black : DS.Palette.success)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(isDefer ? DS.Palette.warning : DS.Palette.success.opacity(0.16))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.taskName)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(DS.Palette.text1)
                                Text("\(item.minutes) 分钟 · \(item.reason)")
                                    .font(DS.Typography.small)
                                    .foregroundStyle(DS.Palette.text3)
                            }
                            Spacer()
                        }
                        .padding(12)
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
