import SwiftUI

@main
@MainActor
struct StudyHelperApp: App {
    @AppStorage("todayos.industrial.nightTheme") private var nightPalette = IndustrialNightTheme.blackGold
    @AppStorage("todayos.ui.style") private var uiStyle = StudyUIStyle.bento
    @AppStorage(StudyMotionChoice.storageKey) private var motionChoice = StudyMotionChoice.system
    @AppStorage(AppSettingKey.studyTone) private var tone = StudyTone.night
    @UIApplicationDelegateAdaptor(StudyHelperAppDelegate.self) private var appDelegate
    @StateObject private var store: LocalStore
    @StateObject private var sync: SyncEngine
    @StateObject private var auth: AuthStore
    @StateObject private var syncV2: SyncV2Engine
    @StateObject private var health: HealthStore
    @StateObject private var content: ContentStore
    @StateObject private var review: ReviewStore
    @StateObject private var placement: PlacementStore
    @StateObject private var router = AppRouter.shared
    @StateObject private var relay = DeviceRelay.shared
    @StateObject private var privacy = PrivacyLockManager.shared
    @StateObject private var breaks = BreakReminderCenter.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var launched = false

    init() {
        let store = LocalStore()
        let sync = SyncEngine(store: store)
        let auth = AuthStore(store: store)
        // 互相注入：同步要账号 token，账号要复用同步的地址探测。
        sync.attach(auth: auth)
        auth.attach(sync: sync)
        // A background refresh may run before the first scene task.
        DeviceRelay.shared.activate(store, sync: sync)
        _store = StateObject(wrappedValue: store)
        _sync = StateObject(wrappedValue: sync)
        _auth = StateObject(wrappedValue: auth)
        // v2 实体同步：复用地址探测与账号凭据；建好后自己观察空间切换。
        _syncV2 = StateObject(wrappedValue: SyncV2Engine(store: store, sync: sync, auth: auth))
        _health = StateObject(wrappedValue: HealthStore(store: store))
        _content = StateObject(wrappedValue: ContentStore(sync: sync))
        _review = StateObject(wrappedValue: ReviewStore())
        _placement = StateObject(wrappedValue: PlacementStore())
        NotificationRouter.shared.configure(store: store)
        WidgetSnapshotPublisher.registerBackgroundTask()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                // 主页先渲染，保证 2.72s 硬切当帧就有内容，不出现黑帧。
                RootTabView()
                    .overlay(alignment: .bottom) { StudioMiniTimer() }
                    .environmentObject(store)
                    .environmentObject(sync)
                    .environmentObject(syncV2)
                    .environmentObject(auth)
                    .environmentObject(health)
                    .environmentObject(content)
                    .environmentObject(review)
                    .environmentObject(placement)
                    .environmentObject(router)
                    .privacySensitive(privacy.enabled)
                    .onOpenURL { url in
                        router.handle(url)
                    }
                    .sheet(item: $router.route) { route in
                        NavigationStack {
                            SystemRouteHost(route: route)
                                .environmentObject(router).environmentObject(content).environmentObject(health)
                        }
                            .environmentObject(store)
                            .environmentObject(sync)
                            .environmentObject(syncV2)
                            .environmentObject(auth)
                            .environmentObject(review)
                            .environmentObject(placement)
                            .privacySensitive(privacy.enabled)
                            .preferredColorScheme(tone.scheme)
                    }
                    .sheet(isPresented:$relay.presented) {
                        ProtectedDeviceMessages()
                        .environmentObject(store).environmentObject(sync).environmentObject(auth)
                        .environmentObject(review).environmentObject(placement).environmentObject(router)
                        .environmentObject(syncV2).environmentObject(content).environmentObject(health)
                        .privacySensitive(privacy.enabled)
                        .preferredColorScheme(tone.scheme)
                    }
                    .task(id:scenePhase) {
                        guard scenePhase == .active else { return }
                        while !Task.isCancelled {
                            await WristLink.shared.run("auto",store:store)
                        await relay.refresh()
                            do { try await Task.sleep(nanoseconds: 60_000_000_000) } catch { return }
                        }
                    }
                    .sheet(item:$router.reminder) { target in
                        ZStack {
                            if privacy.enabled && privacy.shieldVisible {
                                PrivacyShieldView()
                            } else {
                                NavigationStack { ReminderTasksPage(target:target) }
                            }
                        }
                        .environmentObject(store)
                        .environmentObject(sync)
                        .environmentObject(syncV2)
                        .environmentObject(auth)
                        .environmentObject(review)
                        .environmentObject(placement)
                        .environmentObject(router)
                        .environmentObject(content)
                        .privacySensitive(privacy.enabled)
                        .preferredColorScheme(tone.scheme)
                    }
                    .onChange(of: store.dataVersion) { _, _ in
                        StudyHabits.shared.schedule(store:store, sync:sync)
                        WidgetSnapshotPublisher.publish(store: store)
                    }
                    .task {
                        let boot = AppBootstrapCoordinator.shared
                        boot.update(progress: 0.14, status: "加载本地学习主档...")
                        store.bootstrap()
                    TodayOSWallpaperStore.shared.activate(store.spaceFileToken)
                        MomentsStore.shared.loadLocal(from: store)
                        boot.localCount = store.todayTasks().count
                        StudyHabits.shared.activate(store)
                        KnowledgeRaidStore.shared.activate(store.spaceFileToken)
                        IdeaSparkStore.shared.activate(store.spaceFileToken)
                        TodayHandoffManager.shared.activate(store.spaceID)
                        relay.activate(store,sync:sync)
                    WristLink.shared.activate(store)
                        MemoAlarms.refresh(store)
                        LearningEventStore.shared.prepare(spaceID: store.spaceID)
                        // 先探测 v2：可用时由它接管实体同步，并让旧引擎停写整份快照。
                        boot.update(progress: 0.30, status: "同步云端学习数据...")
                        await syncV2.bootstrap()
                        await sync.bootstrap()
                        if let client = await sync.activeClient() {
                            await LearningEventStore.shared.flushPending(using: client)
                        }
                        // 本机版本快照：每天第一次启动留一份，误删 / 考前可回退。
                        LocalBackupManager.shared.prepare(spaceID: store.spaceID)
                        LocalBackupManager.shared.autoCaptureIfNeeded(store: store)
                        // 冷启动校验登录态；只有服务端明确 401 才清，断网时保留。
                        boot.update(progress: 0.50, status: "校验账号与安全加密通道...")
                        await auth.restoreAndVerify()
                        await auth.refreshAdminStatus()
                        await auth.refreshAvatar(force: true)
                        if !syncV2.available {
                            await syncV2.retryNow()
                        }
                        boot.update(progress: 0.68, status: "同步复习日程与记账档案...")
                        review.prepare(store: store)
                        review.materialize()
                        placement.prepare(store: store, sync: sync, auth: auth)
                        await placement.bootstrap()
                        PersonalLedgerSummaryStore.shared.reload(spaceID: store.spaceID)
                        SchoolBudgetNotice.activate(store.spaceID)
                        await content.bootstrap()
                        boot.update(progress: 0.86, status: "预热快讯与首屏资源...")
                        await NewsStore.shared.refresh(NewsStore.front, manual: false)
                        FocusSessionEngine.shared.reconcile(store: store)
                        await ReminderScheduler.shared.reschedule(store: store)
                        ScheduledTaskActivity.shared.reschedule(store: store)
                        PlanScheduleActivity.shared.restore(store: store)
                        WidgetSnapshotPublisher.publish(store: store)
                        WidgetSnapshotPublisher.scheduleBackgroundRefresh()
                        SystemIntegrationCoordinator.shared.activate(store: store, review: review)
                        await TodayOSCoreMonitor.shared.refreshCoreStatus(sync: sync)
                        StudySpotlightIndexer.refreshPublicIndex()
                        boot.markReady()
                        Task { await relay.refresh() }
                        StudyHabits.shared.schedule(store:store, sync:sync)
                    }
                    // 切账号会换主存档空间：复习与成绩必须跟着换，避免串号。
                    .onChange(of: store.spaceID) { _, _ in
                    TodayOSWallpaperStore.shared.activate(store.spaceFileToken)
                        KnowledgeRaidStore.shared.activate(store.spaceFileToken)
                        PersonalLedgerSummaryStore.shared.reload(spaceID:store.spaceID)
                        SchoolBudgetNotice.activate(store.spaceID)
                        IdeaSparkStore.shared.activate(store.spaceFileToken)
                        TodayHandoffManager.shared.activate(store.spaceID)
                        relay.activate(store,sync:sync)
                    WristLink.shared.activate(store)
                        MemoAlarms.refresh(store)
                        StudyHabits.shared.schedule(store:store, sync:sync)
                        LearningEventStore.shared.prepare(spaceID: store.spaceID)
                        LocalBackupManager.shared.prepare(spaceID: store.spaceID)
                        PlanScheduleActivity.shared.restore(store: store)
                        review.prepare(store: store)
                        review.materialize()
                        placement.prepare(store: store, sync: sync, auth: auth)
                        Task { await placement.bootstrap() }
                        SystemIntegrationCoordinator.shared.activate(store: store, review: review)
                    }

                if !launched {
                    PRTSLaunchView(onFinish: { launched = true })
                        .ignoresSafeArea()
                        .zIndex(1)
                }

                if privacy.enabled && privacy.shieldVisible {
                    PrivacyShieldView()
                        .ignoresSafeArea()
                        .zIndex(3)
                }

                if let info = breaks.pending {
                    FocusBreakOverlay(info: info, onClose: { breaks.dismiss() })
                        .zIndex(4)
                }
            }
            .preferredColorScheme(tone.scheme)
            .environment(\.studyUIStyle, uiStyle)
            .environment(\.studyNightPalette, nightPalette)
                .environment(\.studyMotionChoice, motionChoice)
            .onChange(of: store.spaceID) { _, _ in
                MomentsStore.shared.loadLocal(from: store)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                StudyHabits.shared.schedule(store:store, sync:sync)
                relay.activate(store,sync:sync)
                    WristLink.shared.activate(store)
                MemoAlarms.refresh(store)
                privacy.appWillEnterForeground()
                // 回到前台：按时间戳补齐计时，并重排任务提醒（改期/完成后旧提醒不残留）。
                FocusSessionEngine.shared.reconcile(store: store)
                LocalBackupManager.shared.prepare(spaceID: store.spaceID)
                LocalBackupManager.shared.autoCaptureIfNeeded(store: store)
                WidgetSnapshotPublisher.publish(store: store)
                SystemIntegrationCoordinator.shared.activate(store: store, review: review)
                Task {
                    await ReminderScheduler.shared.reschedule(store: store)
                    ScheduledTaskActivity.shared.reschedule(store: store)
                    PlanScheduleActivity.shared.restore(store: store)
                    await placement.syncNow()
                    // 离线交卷的补报：联网后自动把作答重新提交给服务端判分。
                    await OfflineExamPackStore.shared.prepare(store: store, sync: sync)
                    await OfflineExamPackStore.shared.syncPending(store: store)
                    LearningEventStore.shared.prepare(spaceID: store.spaceID)
                    if let client = await sync.activeClient() {
                        await LearningEventStore.shared.flushPending(using: client)
                    }
                    await TodayOSCoreMonitor.shared.refreshCoreStatus(sync: sync)
                    StudySpotlightIndexer.refreshPublicIndex()
                }
            case .background:
                privacy.appDidEnterBackground()
                WidgetSnapshotPublisher.publish(store: store)
                WidgetSnapshotPublisher.scheduleBackgroundRefresh()
            default:
                break
            }
        }
    }
}
