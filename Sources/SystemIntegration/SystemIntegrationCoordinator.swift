import Combine
import Foundation
import UserNotifications

/// 系统集成总协调：消费 Widget 命令、跟随系统专注、排简报、发布快照。
@MainActor
final class SystemIntegrationCoordinator: ObservableObject {
    static let shared = SystemIntegrationCoordinator()

    private weak var store: LocalStore?
    private weak var review: ReviewStore?
    private var cancellables = Set<AnyCancellable>()
    private var configured = false
    private var dndApplied = SystemDND.isSystemActive
    private var pollTask: Task<Void, Never>?
    private var commandTask: Task<Void, Never>?

    private init() {}

    func activate(store: LocalStore, review: ReviewStore?) {
        self.store = store
        self.review = review
        if !configured {
            configure(store: store)
        }
        SystemFocusBridge.shared.startIfNeeded()
        applyFocusMode(SystemFocusBridge.shared.isSystemFocused)
        drainCommands(store: store)
        _ = DailyCardBuilder.today(store: store)
        WidgetSnapshotPublisher.publish(store: store)
        StudyBriefScheduler.shared.reschedule(store: store, review: review)
    }

    /// 手动免打扰：拿不到 focus-status entitlement 时的降级开关。
    func setManualDND(_ enabled: Bool) {
        SystemDND.setManual(enabled)
        refreshNotificationPolicy()
        WidgetSnapshotPublisher.publishIfPossible(store: store)
    }

    /// 用户改了「专注时筛选通知」时立即重新应用，不必等下一次专注开关。
    func refreshNotificationPolicy() {
        guard let store else { return }
        if SystemDND.isActive && SystemIntegrationSettings.filterNotifications {
            removeNonFocusNotifications()
        } else {
            Task {
                await ReminderScheduler.shared.reschedule(store: store)
                StudyBriefScheduler.shared.reschedule(store: store, review: review)
            }
        }
    }

    func startMathFocus() {
        guard let store else { return }
        if !FocusSessionEngine.shared.hasSession {
            FocusSessionEngine.shared.start(title: "数学 · 25 分钟",
                                            subject: "数学",
                                            minutes: 25,
                                            taskID: nil)
        }
        WidgetSnapshotPublisher.publish(store: store)
    }

    // MARK: - Widget 命令

    private func drainCommands(store: LocalStore) {
        let commands = WidgetCommandCenter.drain()
        guard !commands.isEmpty else { return }

        for command in commands {
            switch command.kind {
            case .startFocus:
                guard !FocusSessionEngine.shared.hasSession else { continue }
                let minutes = max(1, min(command.minutes > 0 ? command.minutes : 25, 480))
                if !command.taskID.isEmpty,
                   let task = store.allTasks().first(where: { $0.id == command.taskID }) {
                    let timer = store.timer(for: task.id)
                    store.writeTimer(id: task.id,
                                     status: "running",
                                     elapsedMs: timer.elapsedMs,
                                     lastStart: Int(Date().timeIntervalSince1970 * 1000))
                }
                FocusSessionEngine.shared.start(title: command.title.isEmpty ? "专注" : command.title,
                                                subject: command.subject.isEmpty ? "专注" : command.subject,
                                                minutes: minutes,
                                                taskID: command.taskID.isEmpty ? nil : command.taskID)
            case .pauseFocus:
                FocusSessionEngine.shared.pause(store: store)
            case .resumeFocus:
                FocusSessionEngine.shared.resume(store: store)
            case .endFocus:
                FocusSessionEngine.shared.finish(store: store, completed: true, reason: "小组件结束")
            case .completeTask:
                guard !command.taskID.isEmpty,
                      let task = store.allTasks().first(where: { $0.id == command.taskID }),
                      store.status(for: task.id) != "done" else { continue }
                let elapsed = store.timer(for: task.id).elapsedMs(now: Date())
                store.finishTask(task, status: "done", elapsedMs: elapsed, from: "widget")
            case .openRoute:
                if let link = SystemDeepLink(rawValue: command.route) {
                    AppRouter.shared.present(link)
                }
            case .quickNote:
                AppRouter.shared.present(.quickNote)
            }
        }

        WidgetSnapshotPublisher.publish(store: store)
        StudyBriefScheduler.shared.reschedule(store: store, review: review)
    }

    // MARK: - 系统专注模式

    private func configure(store: LocalStore) {
        configured = true
        self.store = store

        FocusSessionEngine.shared.objectWillChange
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self, let store = self.store else { return }
                    WidgetSnapshotPublisher.publish(store: store)
                }
            }
            .store(in: &cancellables)

        SystemFocusBridge.shared.$isSystemFocused
            .removeDuplicates()
            .sink { [weak self] focused in
                Task { @MainActor in self?.applyFocusMode(focused) }
            }
            .store(in: &cancellables)

        startFocusPolling()
        startCommandPolling()
    }

    private func applyFocusMode(_ focused: Bool) {
        let active = focused && SystemIntegrationSettings.followSystemFocus
        guard active != dndApplied else { return }
        dndApplied = active
        SystemDND.setActive(active)

        if active {
            if SystemIntegrationSettings.filterNotifications {
                removeNonFocusNotifications()
            }
        } else {
            guard let store else { return }
            Task {
                await ReminderScheduler.shared.reschedule(store: store)
                StudyBriefScheduler.shared.reschedule(store: store, review: review)
            }
        }
        WidgetSnapshotPublisher.publishIfPossible(store: store)
    }

    private func removeNonFocusNotifications() {
        let center = UNUserNotificationCenter.current()
        Task {
            let pending = await center.pendingNotificationRequests()
            let stale = pending.map(\.identifier).filter {
                $0.hasPrefix(ReminderScheduler.identifierPrefix) || $0.hasPrefix("brief.")
            }
            if !stale.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: stale)
            }
        }
    }

    private func startFocusPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled, self != nil else { break }
                SystemFocusBridge.shared.refresh()
            }
        }
    }

    /// App 已经在前台时，从控制中心点按钮不会触发 scenePhase 变化；
    /// 用低频轮询兜住命令队列，保证动作最终结算。
    private func startCommandPolling() {
        guard commandTask == nil else { return }
        commandTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { break }
                guard let self, let store = self.store,
                      WidgetCommandCenter.pendingCount() > 0 else { continue }
                self.drainCommands(store: store)
            }
        }
    }
}

extension WidgetSnapshotPublisher {
    /// 系统专注切换时 store 可能还没注入，安全处理。
    @MainActor
    static func publishIfPossible(store: LocalStore?) {
        guard let store else { return }
        publish(store: store)
    }
}