import Foundation

/// Siri / 快捷指令 / 灵动岛按钮在 App 进程内执行时的统一入口。
/// 这里不依赖界面，只操作主存档与专注引擎。
@MainActor
enum SystemIntentRuntime {
    static func makeStore() -> LocalStore {
        let store = LocalStore()
        let space = UserDefaults.standard.string(forKey: SystemSharedKey.lastSpace)
            ?? LocalStore.anonymousSpace
        if store.spaceID != space {
            _ = store.activateSpace(space)
        }
        store.bootstrap()
        return store
    }

    static func pauseFocus() {
        let store = makeStore()
        adopt(store: store)
        guard FocusSessionEngine.shared.hasSession else { return }
        FocusSessionEngine.shared.pause(store: store)
        WidgetSnapshotPublisher.publish(store: store)
    }

    static func resumeFocus() {
        let store = makeStore()
        adopt(store: store)
        guard FocusSessionEngine.shared.isPaused else { return }
        FocusSessionEngine.shared.resume(store: store)
        WidgetSnapshotPublisher.publish(store: store)
    }

    static func finishFocus() {
        let store = makeStore()
        adopt(store: store)
        guard FocusSessionEngine.shared.hasSession else { return }
        FocusSessionEngine.shared.finish(store: store, completed: true, reason: "灵动岛结算")
        WidgetSnapshotPublisher.publish(store: store)
    }

    static func startFocus(title: String, subject: String, minutes: Int, taskID: String = "") {
        let store = makeStore()
        adopt(store: store)
        if FocusSessionEngine.shared.hasSession {
            FocusSessionEngine.shared.finish(store: store, completed: false, reason: "开始新的专注")
        }
        if !taskID.isEmpty, let task = store.allTasks().first(where: { $0.id == taskID }) {
            let timer = store.timer(for: taskID)
            store.writeTimer(id: task.id,
                             status: "running",
                             elapsedMs: timer.elapsedMs,
                             lastStart: Int(Date().timeIntervalSince1970 * 1000))
        }
        FocusSessionEngine.shared.start(title: title,
                                        subject: subject,
                                        minutes: minutes,
                                        taskID: taskID.isEmpty ? nil : taskID)
        WidgetSnapshotPublisher.publish(store: store)
    }

    static func startMathFocus() {
        startFocus(title: "数学 · 25 分钟", subject: "数学", minutes: 25)
    }

    static func completeNextTask() {
        let store = makeStore()
        guard let task = store.todayTasks().first(where: { store.status(for: $0.id) != "done" }) else { return }
        let elapsed = store.timer(for: task.id).elapsedMs(now: Date())
        store.finishTask(task, status: "done", elapsedMs: elapsed, from: "widget")
        WidgetSnapshotPublisher.publish(store: store)
    }

    private static func adopt(store: LocalStore) {
        FocusSessionEngine.shared.activateSpace(store.spaceID)
    }
}