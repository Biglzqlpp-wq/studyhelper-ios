import SwiftUI
import Combine
import UserNotifications

/// 专注锁（原生）：今日任务 + 大号倒计时 + 到点本地通知。
/// 与计时器共用同一份 `任务计时`，不再出现 WebView 与专注锁双写。
struct FocusView: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var engine = FocusSessionEngine.shared

    @State private var completing: PlanTask?
    @State private var durationMinutes = SystemIntegrationSettings.initialFocusMinutes
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var tasks: [PlanTask] { store.todayTasks() }
    private var runningID: String? { engine.snapshot?.taskID }
    private var runningTask: PlanTask? { store.allTasks().first { $0.id == runningID } }

    var body: some View {
        LSPage(no: "02", en: "FOCUS", title: "专注锁",
               subtitle: "一次只做一件事，到点再抬头。",
               sideTop: runningTask == nil ? "STANDBY" : "LOCKED",
               sideBottom: "\(engine.snapshot?.totalMinutes ?? durationMinutes) MIN") {

            if !engine.hasSession { durationSelector }

            FocusSessionCard()

            if let task = runningTask {
                Button("完成任务") { completing = task }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
            }
            FocusAmbienceCard()

            LSSection(index: "01", title: "今日任务", trailing: "\(tasks.count) 项")

            DSCard(padding: DS.Spacing.md) {
                if tasks.isEmpty {
                    EmptyStateView(icon: "lock.shield",
                                   title: "今天没有任务",
                                   message: "先在计划页添加任务，或在电脑端同步今天的计划。")
                } else {
                    VStack(spacing: 0) {
                        ForEach(tasks) { task in
                            Button {
                                start(task)
                            } label: {
                                LSTaskRow(title: task.name,
                                          chips: chips(for: task),
                                          state: state(for: task),
                                          tail: tail(for: task))
                            }
                            .buttonStyle(.plain)
                            .disabled(engine.hasSession || ["done", "stopped"].contains(store.status(for: task.id)))
                            .opacity(runningID != nil && runningID != task.id ? 0.4 : 1)
                        }
                    }
                }
            }

            Text("计时与定时通知都走本地：切到后台或锁屏不会中断，到点会发一条本地通知。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
                .padding(.horizontal, DS.Spacing.xxs)
        }
        .onAppear {
            engine.reconcile(store: store)
        }
        .confirmationDialog("将「\(completing?.name ?? "")」记为完成？",
                            isPresented: Binding(get: { completing != nil }, set: { if !$0 { completing = nil } }),
                            titleVisibility: .visible, presenting: completing) { task in
            CompletionChoices { mode in finish(task,assisted:mode) }
        }
        .onChange(of: store.spaceID) { _, _ in completing = nil }
        .onDisappear {
            FocusAmbiencePlayer.shared.stop()
        }
        .onReceive(ticker) { value in
            now = value
            // 到点后台拉起或前台走过结束时刻：先让引擎按时间戳结算。
            if engine.hasSession {
                engine.reconcile(store: store)
            }
        }
    }

    // MARK: - 时长

    private var durationSelector: some View {
        HStack(spacing: DS.Spacing.tight) {
            ForEach([15, 25, 45, 60], id: \.self) { minutes in
                let active = durationMinutes == minutes
                Button {
                    durationMinutes = minutes
                } label: {
                    VStack(spacing: DS.Spacing.xxs) {
                        Text("\(minutes)")
                            .font(DS.Typography.body.monospaced().weight(.semibold))
                            .foregroundStyle(active ? .white : DS.Palette.text3)
                        Text("MIN")
                            .font(.system(size: 6.5, weight: .semibold, design: .monospaced))
                            .tracking(1.2)
                            .foregroundStyle(active ? .white.opacity(0.62) : DS.Palette.text5)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Spacing.sm)
                    .background(active ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                    .overlay {
                        Rectangle().stroke(active ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .disabled(runningID != nil)
                .opacity(runningID != nil && !active ? 0.35 : 1)
            }
        }
    }

    // MARK: - 行状态

    private func chips(for task: PlanTask) -> [(String, Color)] {
        var out: [(String, Color)] = []
        if !task.slot.isEmpty { out.append((task.slot, DS.Palette.text3)) }
        let timer = store.timer(for: task.id)
        if timer.elapsedMs > 0 {
            out.append(("\(timer.elapsedMs(now: now) / 60_000)m", DS.Palette.text3))
        }
        return out
    }

    private func state(for task: PlanTask) -> LSTaskState {
        let timer = store.timer(for: task.id)
        if timer.status == "done" { return .done }
        if runningID == task.id || timer.isRunning { return .running }
        if runningID != nil { return .locked }
        return .todo
    }

    private func tail(for task: PlanTask) -> String? {
        if runningID == task.id { return "LOCK" }
        if store.timer(for: task.id).status == "done" { return "DONE" }
        return nil
    }

    // MARK: - 动作

    private func start(_ task: PlanTask) {
        guard engine.begin(task, store: store, minutes: durationMinutes) else {
            GlobalToastCenter.shared.show("先暂停已有计时，再开始这项任务")
            return
        }
        GeminiPetStore.shared.setPoseForFocus(active: true)
    }

    private func finish(_ task: PlanTask, assisted: Bool?) {
        guard let snap = engine.snapshot, snap.taskID == task.id,
              store.timer(for: task.id).timerDevice != "windows",
              !["done", "stopped"].contains(store.status(for: task.id)) else { return }
        let seconds = max(0, (snap.allocatedSeconds ?? snap.totalMinutes * 60) - snap.remaining(at: Date()))
        engine.finish(store: store, completed: true, reason: "专注完成")
        guard store.finishTask(task, status:"done", elapsedMs:store.timer(for:task.id).elapsedMs, from:"focuslock-ios", assisted:assisted) else { return }
        if seconds >= 60 { GeminiPetStore.shared.rewardFocus(minutes: seconds / 60) }
        GeminiPetStore.shared.setPoseForFocus(active: false)
        DSHaptics.success()
    }

    // MARK: - 展示

    private func timeText(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

}
