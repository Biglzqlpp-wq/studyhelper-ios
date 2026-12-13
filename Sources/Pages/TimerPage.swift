import SwiftUI
import Combine

/// 计时器页：与 Windows 主站同一套 `任务计时` 语义。
/// 状态：todo / running / paused / done / stopped；`lastStart` 为 epoch 毫秒。
struct TimerPage: View {
    @EnvironmentObject private var store: LocalStore
    @State private var now = Date()
    @State private var selectedID: String?
    @ObservedObject private var focus = FocusSessionEngine.shared
    @State private var mode = 0
    @State private var materialTask: PlanTask?
    @State private var hint = ""

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var tasks: [PlanTask] { store.todayTasks() }

    private var task: PlanTask? {
        if let id = selectedID, let hit = tasks.first(where: { $0.id == id }) { return hit }
        return tasks.first { store.timer(for: $0.id).isRunning } ?? tasks.first
    }

    var body: some View {
        LSPage(no: "02", en: "TIMER", title: "计时器",
               subtitle: "一个任务，一段不被打断的时间。",
               sideTop: task == nil ? "IDLE" : "RUN 01",
               sideBottom: "今日") {

            if let task {
                clockCard(task)
                roundPicker(task)
                if store.timer(for:task.id).timerDevice == "windows" && store.timer(for:task.id).isRunning {
                    Text("电脑正在计时。先在电脑暂停并同步，再在这里继续。").font(.footnote)
                } else { controls(task) }

                LSStatStrip(items: [
                    .init(value: "\(tasks.filter { store.status(for: $0.id) == "done" }.count)",
                          label: "今日完成", hot: true),
                    .init(value: "\(store.todayTasks().reduce(store.schoolSummary().merged) { $0 + store.timer(for: $1.id).elapsedMs / 60_000 })",
                          label: store.schoolSummary().merged > 0 ? "含在校分钟" : "累计分钟"),
                    .init(value: "\(tasks.count)", label: "计划任务")
                ])

                if !store.schoolSummary().rows.isEmpty {
                    Text(store.schoolSummary().label).font(.footnote).foregroundStyle(DS.Palette.text3)
                }
                LSSection(index: "01", title: "今日记录",
                          trailing: String(format: "%02d", history.count))
                DSCard(padding: 12) {
                    if history.isEmpty {
                        EmptyStateView(icon: "timer",
                                       title: "还没有计时记录",
                                       message: "点上面的「开始专注」，第一段记录会出现在这里。")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(history) { item in
                                historyRow(item)
                            }
                        }
                    }
                }

                Text("切到后台或锁屏不会中断计时；结束时需确认，避免误触丢记录。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .padding(.horizontal, 2)
            } else {
                EmptyStateView(icon: "timer",
                               title: "今天没有任务",
                               message: "先在计划页添加任务，或在电脑端同步今天的计划。")
                NavigationLink {
                    PlanPage()
                } label: {
                    Text("打开计划")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
        .onReceive(ticker) { date in
            now = date
            if let snap = focus.snapshot, !snap.isPaused, let end = snap.endAt, date >= end {
                focus.reconcile(store:store)
                hint = "本轮到点，已暂停。休息或继续都可以。"
            }
        }
        .sheet(item:$materialTask) { item in MaterialProgressSheet(task:item) }
        .onChange(of:store.dataVersion) { _, _ in focus.reconcile(store:store) }
        .onChange(of:store.spaceID) { _, _ in selectedID = nil; mode = 0; hint = ""; materialTask = nil }
        .onChange(of:selectedID) { _, _ in hint = "" }
    }

    // MARK: - 计时盘

    @ViewBuilder
    private func clockCard(_ task: PlanTask) -> some View {
        let timer = store.timer(for: task.id)
        let elapsedMS = timer.elapsedMs(now: now)
        let plannedMS = max(1, (task.plannedMinutes ?? 25)) * 60_000
        let progress = min(1, Double(elapsedMS) / Double(plannedMS))

        DSCard(padding: 13) {
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.07), lineWidth: 2)
                        .frame(width: 226, height: 226)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(DS.Palette.accent,
                                style: StrokeStyle(lineWidth: 2, lineCap: .butt))
                        .frame(width: 226, height: 226)
                        .rotationEffect(.degrees(-90))
                        .shadow(color: DS.Palette.accent.opacity(0.45), radius: 6)
                    Circle()
                        .stroke(Color.white.opacity(0.045), lineWidth: 1)
                        .frame(width: 190, height: 190)
                    VStack(spacing: 7) {
                        HStack(spacing: 6) {
                            Rectangle()
                                .fill(timer.isRunning ? DS.Palette.accent : DS.Palette.text4)
                                .frame(width: 5, height: 5)
                                .rotationEffect(.degrees(45))
                            Text(statusLabel(timer))
                                .font(DS.Typography.label)
                                .tracking(2)
                                .foregroundStyle(timer.isRunning ? DS.Palette.accent : DS.Palette.text4)
                        }
                        Text(elapsedText(elapsedMS))
                            .font(DS.Typography.numericLarge)
                            .foregroundStyle(DS.Palette.text1)
                        Text("SESSION 01 / \(String(format: "%02d", max(1, tasks.count)))")
                            .font(DS.Typography.label)
                            .tracking(1.6)
                            .foregroundStyle(DS.Palette.text4)
                    }
                }

                Menu {
                    ForEach(tasks) { item in
                        Button {
                            selectedID = item.id
                        } label: {
                            Text(item.name)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("TASK")
                            .font(DS.Typography.label)
                            .tracking(1.4)
                            .foregroundStyle(DS.Palette.text4)
                        Text(task.name)
                            .font(DS.Typography.body)
                            .foregroundStyle(DS.Palette.text1)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("切换 ›")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(Color.white.opacity(0.02))
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                }
            }
        }
    }

    // MARK: - 控制

    private func roundPicker(_ task: PlanTask) -> some View {
        let timer = store.timer(for: task.id)
        let profile = store.materialProgress(for:task)
        return VStack(alignment:.leading,spacing:9) {
            if let snap = focus.snapshot, snap.taskID == task.id {
                let remaining = snap.remaining(at:now)
                HStack {
                    Text("本轮剩余 " + elapsedText(remaining * 1000)).monospacedDigit()
                    Spacer()
                    Button("仅结束本轮") {
                        focus.finish(store:store,completed:false,reason:"本轮结束，保留进度")
                        hint = "进度已保留。"
                    }
                }
            } else if timer.status == "paused", let target = timer.roundTargetMs, target > timer.elapsedMs {
                Text("接续上轮 · 剩余 " + elapsedText(target - timer.elapsedMs)).font(.subheadline)
            } else if !timer.isRunning && timer.status != "done" {
                Picker("计时模式",selection:$mode) {
                    Text("正计时").tag(0)
                    Text("5 分钟").tag(5)
                    Text("番茄 25").tag(25)
                    Text("45 分钟").tag(45)
                }.pickerStyle(.segmented)
                Text(mode == 0 ? "按实际用时累计" : "本轮到点暂停，任务保留。").font(.caption)
            }
            if task.studySegments.count > 1 {
                Text("共 \(task.studySegments.count) 段 · 沿用同一个计时器").font(.caption)
            }
            if !profile.book.isEmpty {
                Text("\(profile.book) · 已做 \(profile.done) / \(profile.questions) · 余约 \(profile.remaining) 分钟")
                    .font(.footnote)
            }
            if !timer.isRunning && ["paused","todo"].contains(timer.status) {
                Button("教辅与进度") { materialTask = task }
            }
            if !hint.isEmpty { Text(hint).font(.footnote).foregroundStyle(DS.Palette.brass) }
        }
    }

    @ViewBuilder
    private func controls(_ task: PlanTask) -> some View {
        let timer = store.timer(for: task.id)

        HStack(spacing: 8) {
            if timer.isRunning {
                Button {
                    pause(task)
                } label: {
                    HStack(spacing: 6) {
                        Text("暂停")
                        Text("PAUSE").font(DS.Typography.tag).foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            } else {
                Button {
                    startOrResume(task)
                } label: {
                    HStack(spacing: 6) {
                        Text(timer.status == "todo" ? "开始专注" : "继续")
                        Text("START").font(DS.Typography.tag).foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(["done","stopped"].contains(timer.status))
            }

            if timer.status == "running" || timer.status == "paused" {
                Button {
                    finish(task)
                } label: {
                    Text("完成任务")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }

        if timer.status == "done" || timer.status == "stopped" {
            Button {
                reset(task)
            } label: {
                Text("重置本任务计时")
            }
            .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
        }
    }

    // MARK: - 记录

    private var history: [PlanTask] {
        tasks.filter { store.timer(for: $0.id).status != "todo" }
    }

    @ViewBuilder
    private func historyRow(_ task: PlanTask) -> some View {
        let timer = store.timer(for: task.id)
        let minutes = timer.elapsedMs(now: now) / 60_000
        LSTaskRow(title: task.name,
                  chips: [(statusText(timer.status), statusColor(timer.status)),
                          ("\(minutes) 分钟", DS.Palette.text3),
                          (task.slot, DS.Palette.text3)],
                  state: timer.status == "done" ? .done : .running,
                  tail: "+\(minutes)m")
    }

    // MARK: - 动作

    private func startOrResume(_ task: PlanTask) {
        hint = ""
        guard store.status(for:task.id) != "done",
              !store.allTasks().contains(where: { $0.id != task.id && store.timer(for:$0.id).isRunning }) else {
            hint = "已有任务计时中，或当前任务已完成。"; return
        }
        if let snap = focus.snapshot {
            guard snap.taskID == task.id, snap.isPaused else { hint = "请先核对现有专注轮次。"; return }
            focus.resume(store:store); return
        }
        let timer = store.timer(for:task.id)
        let ms = timer.elapsedMs
        if timer.status == "paused", let target = timer.roundTargetMs, ms >= 0, target > ms,
           target - ms <= 28_800_000 {
            let left = target - ms
            store.writeTimer(id:task.id,status:"running",elapsedMs:ms,lastStart:Self.epochMs(Date()))
            focus.start(title:task.name,subject:QuickWeekEngine.subject(task.name),minutes:(left+59_999)/60_000,
                        taskID:task.id,remainingMs:left)
            return
        }
        store.writeTimer(id:task.id,status:"running",elapsedMs:ms,lastStart:Self.epochMs(Date()),roundMinutes:mode)
        if mode > 0 {
            focus.start(title:task.name,subject:QuickWeekEngine.subject(task.name),minutes:mode,taskID:task.id)
        }
    }

    private func pause(_ task: PlanTask) {
        if focus.snapshot?.taskID == task.id { focus.pause(store:store); return }
        let ms = store.timer(for:task.id).elapsedMs(now:Date())
        store.writeTimer(id:task.id,status:"paused",elapsedMs:ms,lastStart:nil)
    }

    private func finish(_ task: PlanTask) {
        if focus.snapshot?.taskID == task.id { focus.finish(store:store,completed:true,reason:"完成任务") }
        let ms = store.timer(for:task.id).elapsedMs(now:Date())
        store.finishTask(task,status:"done",elapsedMs:ms)
        hint = ""
    }

    private func reset(_ task: PlanTask) {
        store.writeTimer(id: task.id, status: "todo", elapsedMs: 0, lastStart: nil)
    }

    // MARK: - 展示

    private func elapsedText(_ ms: Int) -> String {
        let total = ms / 1000
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    private func statusLabel(_ timer: TaskTimer) -> String {
        if timer.isRunning { return "FOCUS RUNNING" }
        if timer.status == "paused" { return "PAUSED" }
        if timer.status == "done" { return "COMPLETED" }
        return "READY"
    }

    private func statusText(_ status: String) -> String {
        switch status {
        case "running": return "进行中"
        case "paused": return "已暂停"
        case "done": return "已完成"
        case "stopped": return "已终止"
        default: return "未开始"
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "running": return DS.Palette.accent
        case "paused": return DS.Palette.warning
        case "done": return DS.Palette.success
        case "stopped": return DS.Palette.danger
        default: return DS.Palette.text3
        }
    }

    private static func epochMs(_ date: Date) -> Int {
        Int(date.timeIntervalSince1970 * 1000)
    }
}
