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

        let focus = FocusSessionEngine.shared.snapshot
        let card = DailyCardBuilder.today(store: store)
        let quiz = DailyThreePersistence.load(store: store)
        let quizToday = quiz?.dateKey == DailyThreeSupport.todayKey() ? quiz : nil
        let inbox = (store.rawValue(forKey: "ios.inbox") as? [[String: Any]])?.count ?? 0
        // 周末看板只从现有计划 / 掌握度 / 错题本推导，不新增服务端接口。
        let weekend = WeekendBoardBuilder.build(store: store)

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
            nextTaskTime: next?.time ?? "",
            nextTaskID: next?.id ?? "",
            dueReviewCount: ReviewWidgetReader.dueCount(store: store),
            quizSubject: quizToday?.subject ?? DailyThreeSupport.preferredSubject(store: store),
            quizDone: quizToday?.completed == true ? 3 : (quizToday?.results.count ?? 0),
            quizTotal: 3,
            inboxCount: inbox,
            focusTitle: focus?.title ?? "",
            focusSubject: focus?.subject ?? "",
            focusEndAt: focus?.endAt,
            focusPaused: focus?.isPaused ?? false,
            focusPausedRemaining: focus?.pausedRemaining,
            focusTotalMinutes: focus?.totalMinutes ?? 0,
            dailyCardKind: card.kind.rawValue,
            dailyCardTitle: card.title,
            dailyCardBody: card.body,
            dailyCardDetail: card.detail,
            dailyCardSource: card.source,
            printPaperCount: weekend.pendingPrintCount,
            printPaperTitles: weekend.printSheets.filter { !$0.done }.prefix(4).map(\.title),
            weakTopicCount: weekend.pendingWeakCount,
            weakTopicNames: weekend.weakTopics.filter { !$0.done }.prefix(5).map { "\($0.subject)·\($0.name)" },
            weekendTaskTotal: weekend.weekendTasks.count,
            weekendTaskDone: weekend.weekendDoneCount,
            weekendLabel: weekend.weekendLabel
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
        let refresh = Task { @MainActor in
            await StudyBriefScheduler.shared.schedule(store: store, review: nil)
            if !Task.isCancelled { await DeviceRelay.shared.refresh() }
            task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = { refresh.cancel() }
    }
}
