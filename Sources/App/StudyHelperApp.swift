import SwiftUI

@main
@MainActor
struct StudyHelperApp: App {
    @StateObject private var store: LocalStore
    @StateObject private var sync: SyncEngine
    @StateObject private var health: HealthStore
    @StateObject private var content: ContentStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var launched = false

    init() {
        let store = LocalStore()
        let sync = SyncEngine(store: store)
        _store = StateObject(wrappedValue: store)
        _sync = StateObject(wrappedValue: sync)
        _health = StateObject(wrappedValue: HealthStore(store: store))
        _content = StateObject(wrappedValue: ContentStore(sync: sync))
        NotificationRouter.shared.configure(store: store)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                // 主页先渲染，保证 2.72s 硬切当帧就有内容，不出现黑帧。
                RootTabView()
                    .environmentObject(store)
                    .environmentObject(sync)
                    .environmentObject(health)
                    .environmentObject(content)
                    .task {
                        store.bootstrap()
                        await sync.bootstrap()
                        // 内容热更新：只拉纯数据，失败自动回退内置内容，不阻塞启动。
                        await content.bootstrap()
                        // 冷启动：恢复计时会话并按最新任务重排提醒。
                        FocusSessionEngine.shared.reconcile(store: store)
                        await ReminderScheduler.shared.reschedule(store: store)
                        ScheduledTaskActivity.shared.reschedule(store: store)
                    }

                if !launched {
                    PRTSLaunchView(onFinish: { launched = true })
                        .ignoresSafeArea()
                        .zIndex(1)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // 回到前台：按时间戳补齐计时，并重排任务提醒（改期/完成后旧提醒不残留）。
            FocusSessionEngine.shared.reconcile(store: store)
            Task {
                await ReminderScheduler.shared.reschedule(store: store)
                ScheduledTaskActivity.shared.reschedule(store: store)
            }
        }
    }
}
