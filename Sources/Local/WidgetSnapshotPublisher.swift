import BackgroundTasks
import Foundation

/// 把主存档转换成小组件摘要，并负责前台 / 后台刷新。
@MainActor
enum WidgetSnapshotPublisher {
    static let refreshTaskID = "group.asia.fxerly.studyhelper.widget-refresh"
    private static let lastSpaceKey = "studyhelper.widget.last-space"
    private static var didRegister = false

    static func registerBackgroundTask() {
        guard !didRegister else { return }
        didRegister = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            Task { @MainActor in
                handleBackgroundRefresh(task)
            }
        }
    }

    static func publish(store: LocalStore) {
        UserDefaults.standard.set(store.spaceID, forKey: lastSpaceKey)
        let tasks = store.todayTasks()
        let done = tasks.filter { store.status(for: $0.id) == "done" }.count
        let pending = tasks.filter { store.status(for: $0.id) != "done" }
        let next = pending.sorted {
            let left = $0.time ?? "99:99"
            let right = $1.time ?? "99:99"
            if left == right { return $0.id < $1.id }
            return left < right
        }.first

        let snapshot = WidgetSnapshot(
            generatedAt: Date(),
            dateKey: TaskDate.dayKey(for: Date()),
            hasData: store.hasData,
            todayDone: done,
            todayTotal: tasks.count,
            dueVocabCount: VocabState(raw: store.rawValue(forKey: "ios.vocab")).dueWords().count,
            dueMistakeCount: ExamMistakeStore.dueRecords(from: store).count,
            gaokaoDays: WidgetSnapshot.daysUntilGaokao(),
            nextTaskName: next?.name ?? "",
            nextTaskTime: next?.time ?? ""
        )
        WidgetSnapshotStore.save(snapshot)
    }

    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // 后台刷新由系统调度，提交失败不影响前台和小组件最近一次快照。
        }
    }

    private static func handleBackgroundRefresh(_ task: BGTask) {
        scheduleBackgroundRefresh()
        let store = LocalStore()
        let space = UserDefaults.standard.string(forKey: lastSpaceKey) ?? LocalStore.anonymousSpace
        if store.spaceID != space {
            _ = store.activateSpace(space)
        }
        store.bootstrap()
        publish(store: store)
        task.setTaskCompleted(success: true)
    }
}
