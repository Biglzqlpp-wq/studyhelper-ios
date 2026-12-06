import SwiftUI
import Combine
import UserNotifications

/// 专注锁（原生）：今日任务 + 大号倒计时 + 到点本地通知。
/// 与计时器共用同一份 `任务计时`，不再出现 WebView 与专注锁双写。
struct FocusView: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var engine = FocusSessionEngine.shared

    @State private var runningID: String?
    @State private var durationMinutes = SystemIntegrationSettings.initialFocusMinutes
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var tasks: [PlanTask] { store.todayTasks() }
    private var runningTask: PlanTask? { tasks.first { $0.id == runningID } }

    var body: some View {
        LSPage(no: "02", en: "FOCUS", title: "专注锁",
               subtitle: "一次只做一件事，到点再抬头。",
               sideTop: runningTask == nil ? "STANDBY" : "LOCKED",
               sideBottom: "\(durationMinutes) MIN") {

            durationSelector

            FocusSessionCard()

            FocusAmbienceCard()

            if let task = runningTask {
                countdownCard(task)
            }

            LSSection(index: "01", title: "今日任务", trailing: "\(tasks.count) 项")

            DSCard(padding: 12) {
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
                            .disabled(runningID != nil && runningID != task.id)
                            .opacity(runningID != nil && runningID != task.id ? 0.4 : 1)
                        }
                    }
                }
            }

            Text("计时与定时通知都走本地：切到后台或锁屏不会中断，到点会发一条本地通知。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
                .padding(.horizontal, 2)
        }
        .onAppear {
            restoreRunning()
            engine.reconcile(store: store)
        }
        .onDisappear {
            FocusAmbiencePlayer.shared.stop()
        }
        .onReceive(ticker) { value in
            now = value
            // 到点后台拉起或前台走过结束时刻：先让引擎按时间戳结算。
            if engine.hasSession {
                engine.reconcile(store: store)
            }
            // 会话结束后把对应任务的计时一并收尾，避免任务一直停在 running。
            if let id = runningID, engine.snapshot == nil,
               let task = tasks.first(where: { $0.id == id }) {
                let elapsed = store.timer(for: id).elapsedMs(now: now)
                store.finishTask(task, status: "done", elapsedMs: elapsed, from: "focuslock-ios")
                runningID = nil
            }
        }
    }

    // MARK: - 时长

    private var durationSelector: some View {
        HStack(spacing: 6) {
            ForEach([15, 25, 45, 60], id: \.self) { minutes in
                let active = durationMinutes == minutes
                Button {
                    durationMinutes = minutes
                } label: {
                    VStack(spacing: 3) {
                        Text("\(minutes)")
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .foregroundStyle(active ? .white : DS.Palette.text3)
                        Text("MIN")
                            .font(.system(size: 6.5, weight: .semibold, design: .monospaced))
                            .tracking(1.2)
                            .foregroundStyle(active ? .white.opacity(0.62) : DS.Palette.text5)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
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

    // MARK: - 倒计时

    @ViewBuilder
    private func countdownCard(_ task: PlanTask) -> some View {
        let remaining = remainingSeconds(for: task)
        let progress = 1 - Double(remaining) / Double(max(1, durationMinutes * 60))

        DSHeroCard(accent: DS.Palette.accent) {
            VStack(alignment: .leading, spacing: 12) {
                LSCardHeader(kicker: "FOCUS LOCK · 战术专注中", tag: "\(durationMinutes) MIN")

                Text(task.name)
                    .font(DS.Typography.heroTitle)
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(2)

                Text(timeText(remaining))
                    .font(DS.Typography.numericLarge)
                    .foregroundStyle(DS.Palette.brass)
                    .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 6) {
                    LSProgressBar(value: progress)
                    LSProgressMeta(left: "本轮 \(durationMinutes) 分钟", right: "\(Int(progress * 100))%")
                }

                HStack(spacing: 10) {
                    Button {
                        DSHaptics.success()
                        finish(task, status: "done")
                    } label: {
                        Text("结束并结算").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(LSButtonStyle(kind: .primary))

                    Button {
                        DSHaptics.tap()
                        finish(task, status: "stopped")
                    } label: {
                        Text("暂缓")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(LSButtonStyle(kind: .danger))
                }

                Text("锁屏与灵动岛同步计时 · 私人记录与健康数据严格本地隔离")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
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
        guard runningID == nil else { return }
        let timer = store.timer(for: task.id)
        store.writeTimer(id: task.id,
                         status: "running",
                         elapsedMs: timer.elapsedMs,
                         lastStart: Int(Date().timeIntervalSince1970 * 1000))
        runningID = task.id
        engine.start(title: task.name,
                     subject: subjectName(task),
                     minutes: durationMinutes,
                     taskID: task.id)
        GeminiPetStore.shared.setPose(.focus)
        GeminiPetStore.shared.say("进入专注模式啦！我会乖乖在屏幕角落陪你冲刺~", seconds: 3.6)
    }

    private func finish(_ task: PlanTask, status: String) {
        let elapsed = store.timer(for: task.id).elapsedMs(now: now)
        store.finishTask(task, status: status, elapsedMs: elapsed, from: "focuslock-ios")
        runningID = nil
        engine.finish(store: store, completed: status == "done", reason: status == "done" ? "专注完成" : "放弃")
        if status == "done" {
            let mins = max(5, Int((Double(elapsed) / 60000.0).rounded()))
            GeminiPetStore.shared.rewardFocus(minutes: mins)
        } else {
            GeminiPetStore.shared.setPose(.idle)
        }
    }

    private func restoreRunning() {
        guard runningID == nil else { return }
        runningID = tasks.first { store.timer(for: $0.id).isRunning }?.id
    }

    /// 任务名一般是「数学 · 导数专项」，取第一段当科目；否则退回类型或“专注”。
    private func subjectName(_ task: PlanTask) -> String {
        let head = task.name
            .split(separator: "·")
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if !head.isEmpty { return head }
        if let type = task.type, !type.isEmpty { return type }
        return "专注"
    }

    // MARK: - 展示

    private func remainingSeconds(for task: PlanTask) -> Int {
        let elapsed = TimeInterval(store.timer(for: task.id).elapsedMs(now: now)) / 1000
        return max(0, durationMinutes * 60 - Int(elapsed))
    }

    private func timeText(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

}
