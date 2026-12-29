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
    @State private var checkpoint = ""
    @State private var editingNote = false
    @State private var resetID: String?
    @State private var doneID: String?
    var initialTaskID: String? = nil
    var initialMode: String = "task"
    var preset: StudioPreset? = nil
    @ObservedObject private var studio = StudyStudioStore.shared
    @State private var section = "task"
    @State private var showWeek = false
    @State private var firstOpen = true

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var tasks: [PlanTask] {
        var list = store.todayTasks()
        if let id = initialTaskID, !list.contains(where: { $0.id == id }), let linked = store.allTasks().first(where: { $0.id == id }) { list.append(linked) }
        // 跨过午夜也要能暂停昨天开始的任务。
        if let active = store.allTasks().first(where: { store.timer(for: $0.id).isRunning || $0.id == focus.snapshot?.taskID }),
           !list.contains(where: { $0.id == active.id }) { list.insert(active, at: 0) }
        return list
    }
    private var task: PlanTask? {
        let list = tasks
        if let id = selectedID, let hit = list.first(where: { $0.id == id }) { return hit }
        return list.first { store.timer(for: $0.id).isRunning }
            ?? list.first { store.timer(for: $0.id).status == "paused" }
            ?? list.first { store.status(for: $0.id) == "todo" }
            ?? list.first
    }
    private var stats: [LSStatStrip.Item] {
        let today = store.todayTasks()
        let school = store.schoolSummary()
        let ms = today.reduce(0.0) { $0 + Double(store.timer(for: $1.id).elapsedMs(now: now)) }
        return [
            .init(value: "\(today.filter { store.status(for: $0.id) == "done" }.count)", label: "今日完成", hot: true),
            .init(value: "\(school.merged + Int(ms / 60_000))", label: school.merged > 0 ? "含在校分钟" : "累计分钟"),
            .init(value: "\(today.count)", label: "计划任务")
        ]
    }

    private func selectNext(excluding id: String? = nil) {
        let list = tasks.filter { $0.id != id }
        let budget = LocalPlannerV3Store.shared.budgetMinutes
        let best = TodayButlerPlanner.next(tasks: list, in: store, budget: budget).recommendation
        selectedID = list.first { store.timer(for: $0.id).isRunning }?.id
            ?? list.first { $0.stableId == best?.candidate.id }?.id
            ?? list.first { !["done","stopped"].contains(store.status(for: $0.id)) }?.id
    }

    var body: some View {
        LSPage(no: "02", en: "TIMER", title: "计时器",
               subtitle: "",
               sideTop: section == "task" ? (task.map { statusLabel(store.timer(for: $0.id)) } ?? "IDLE") : (studio.active == nil ? "READY" : "FOCUS"),
               sideBottom: "今日") {

            Picker("计时方式", selection: $section) {
                Text("任务").tag("task")
                Text("自由").tag("free")
                Text("逐题").tag("drill")
                Text("晚自习").tag("evening")
            }.pickerStyle(.segmented)
            HStack {
                Text(StudyStudioStore.modes[section] ?? "任务").font(.headline)
                Spacer()
                Button("本周速览  ›") { showWeek = true }.buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
            }
            if section != "task" {
                StudyStudioPage(mode: $section, now: now, preset: preset)
            } else if let s = studio.active {
                Button("返回" + (StudyStudioStore.modes[s.mode] ?? "当前计时")) { section = s.mode }
                    .buttonStyle(LSButtonStyle())
            } else if let task {
                clockCard(task)
                roundPicker(task)
                if store.timer(for:task.id).timerDevice == "windows" && store.timer(for:task.id).isRunning {
                    Text("电脑正在计时。先在电脑暂停并同步，再在这里继续。").font(.footnote)
                } else { controls(task) }

                LSStatStrip(items: stats)
                NavigationLink { CompletionReviewPage() } label: {
                    Label("完成照片与 AI 辅助标注",systemImage:"photo.badge.plus")
                }.buttonStyle(LSButtonStyle(kind:.ghost))

                if !store.schoolSummary().rows.isEmpty {
                    Text(store.schoolSummary().label).font(.footnote).foregroundStyle(DS.Palette.text3)
                }
                LSSection(index: "01", title: "今日记录",
                          trailing: String(format: "%02d", history.count))
                DSCard(padding: DS.Spacing.md) {
                    if history.isEmpty {
                        EmptyStateView(icon: "timer",
                                       title: "还没有计时记录",
                                       message: "点上面的「开始专注」，第一段记录会出现在这里。")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(history) { item in
                                Button { selectedID = item.id } label: { historyRow(item) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }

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
            StudioDashboard { showWeek = true }
        }
        .sheet(isPresented: $showWeek) { StudyWeekPeek() }
        .onAppear {
            studio.activate(store)
            studio.presentedCount += 1
            if firstOpen {
                section = studio.active?.mode ?? (initialMode == "task" && tasks.isEmpty ? "free" : initialMode)
                firstOpen = false
            }
            focus.reconcile(store: store)
            if selectedID == nil {
                if let id = initialTaskID, tasks.contains(where: { $0.id == id }) { selectedID = id }
                else { selectNext() }
            }
        }
        .onDisappear { studio.presentedCount = max(0,studio.presentedCount - 1) }
        .confirmationDialog("重置会清除本次计时、断点和教辅进度，历史完成记录保留。",
                            isPresented: Binding(get: { resetID != nil }, set: { if !$0 { resetID = nil } }),
                            titleVisibility: .visible, presenting: resetID) { id in
            Button("重置计时和进度", role: .destructive) {
                if let task, task.id == id, ["done","stopped"].contains(store.status(for: id)) { reset(task) }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("将「\(task?.name ?? "")」记为完成？",
                            isPresented: Binding(get: { doneID != nil }, set: { if !$0 { doneID = nil } }),
                            titleVisibility: .visible, presenting: doneID) { id in
            CompletionChoices { mode in
                if let task, task.id == id { finish(task,assisted:mode) }
            }
        }
        .alert("下次从哪里继续？", isPresented: $editingNote) {
            TextField("如 第 42 页第 6 题，补辅助线", text: $checkpoint)
            Button("保存") {
                if let task {
                    let t = store.timer(for: task.id)
                    guard t.status == "paused", !t.isRunning else { hint = "计时已变化，请暂停后再记。"; return }
                    store.writeTimer(id: task.id, status: "paused", elapsedMs: t.elapsedMs, lastStart: nil,
                                     note: String(checkpoint.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)))
                }
            }
            Button("取消", role: .cancel) {}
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
        .onChange(of:store.spaceID) { _, _ in studio.activate(store); section = studio.active?.mode ?? "task"; selectedID = nil; mode = 0; hint = ""; materialTask = nil; resetID = nil; doneID = nil; editingNote = false; checkpoint = "" }
        .onChange(of:selectedID) { _, _ in hint = ""; mode = 0; editingNote = false }
    }

    // MARK: - 计时盘

    @ViewBuilder
    private func clockCard(_ task: PlanTask) -> some View {
        let timer = store.timer(for: task.id)
        let elapsedMS = timer.elapsedMs(now: now)
        let plannedMS = task.plannedMinutes.flatMap { (1...1440).contains($0) ? $0 * 60_000 : nil } ?? 0
        let plannedProgress = plannedMS > 0 ? min(1, Double(elapsedMS) / Double(plannedMS)) : 0
        let target = max(0, timer.roundTargetMs ?? 0)
        let length = timer.roundLengthMs ?? 0
        let left = max(0, target - max(0, elapsedMS))
        let timed = target > 0 && length > 0
        let progress = timed ? max(0, 1 - Double(left) / Double(length)) : plannedProgress

        DSCard(padding: DS.Layout.gutter) {
            VStack(spacing: DS.Spacing.md) {
                ZStack {
                    Circle()
                        .stroke(DS.Palette.separator, lineWidth: 5)
                        .frame(width: 226, height: 226)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(DS.Palette.accent,
                                style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .frame(width: 226, height: 226)
                        .rotationEffect(.degrees(-90))
                        .shadow(color: DS.Palette.accent.opacity(0.45), radius: 6)
                    Circle()
                        .stroke(Color.white.opacity(0.045), lineWidth: 1)
                        .frame(width: 190, height: 190)
                    VStack(spacing: DS.Spacing.tight) {
                        HStack(spacing: DS.Spacing.tight) {
                            Rectangle()
                                .fill(timer.isRunning ? DS.Palette.accent : DS.Palette.text4)
                                .frame(width: 5, height: 5)
                                .rotationEffect(.degrees(45))
                            Text(timed ? "本轮剩余" : statusText(timer.status))
                                .font(DS.Typography.label)
                                .tracking(2)
                                .foregroundStyle(timer.isRunning ? DS.Palette.accent : DS.Palette.text4)
                        }
                        Text(elapsedText(timed ? (left + 999) / 1000 * 1000 : elapsedMS))
                            .monospacedDigit().minimumScaleFactor(0.65).lineLimit(1).frame(maxWidth: 182)
                            .font(DS.Typography.numericLarge)
                            .foregroundStyle(DS.Palette.text1)
                        Text(timed ? "已用 " + elapsedText(elapsedMS) : "任务累计")
                            .font(DS.Typography.label)
                            .tracking(1.6)
                            .foregroundStyle(DS.Palette.text4)
                    }
                }

                if timed {
                    VStack(spacing: DS.Spacing.xs) {
                        LSProgressMeta(left: "本轮 \(length / 60_000) 分钟",
                                       right: timer.isRunning ? "预计 " + now.addingTimeInterval(Double(left) / 1000).formatted(date: .omitted, time: .shortened) + " 到点" : "已暂停")
                        LSProgressBar(value: progress)
                    }
                }
                if plannedMS > 0 {
                    VStack(spacing: DS.Spacing.xs) {
                        LSProgressMeta(left: "累计 \(elapsedText(elapsedMS)) / 预计 \(plannedMS / 60_000) 分钟",
                                       right: elapsedMS > plannedMS ? "超出 " + elapsedText(elapsedMS - plannedMS) : "\(Int(plannedProgress * 100))%")
                        LSProgressBar(value: plannedProgress)
                    }
                } else {
                    Text("未设预计时长 · 只记录实际用时").font(.caption).foregroundStyle(DS.Palette.text3)
                }
                Menu {
                    ForEach(tasks) { item in
                        Button {
                            selectedID = item.id
                        } label: {
                            Text(statusText(store.status(for: item.id)) + " · " + item.name)
                        }
                    }
                } label: {
                    HStack(spacing: DS.Spacing.sm) {
                        Text("任务")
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
                    .padding(.horizontal, DS.Spacing.control)
                    .padding(.vertical, DS.Spacing.sm)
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
        return VStack(alignment:.leading,spacing:DS.Spacing.sm) {
            if !timer.note.isEmpty {
                Label(timer.note, systemImage: "bookmark").font(.footnote).foregroundStyle(DS.Palette.text2)
            }
            if let snap = focus.snapshot, snap.taskID == task.id {
                Button("仅结束本轮，保留累计") {
                    focus.finish(store: store, completed: false, reason: "本轮结束，保留进度")
                    hint = "已暂停，可以换任务或开始新一轮。"
                }
            } else if timer.pendingRoundMs != nil {
                Button("结束上轮，重新选时长") {
                    let current = store.timer(for: task.id)
                    guard current.pendingRoundMs != nil else { return }
                    store.writeTimer(id: task.id, status: "paused", elapsedMs: current.elapsedMs, lastStart: nil, roundMinutes: 0)
                }
            } else if !timer.isRunning && !["done","stopped"].contains(timer.status) {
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
                HStack {
                    Button("教辅与进度") { materialTask = task }
                    if timer.status == "paused" {
                        Spacer()
                        Button(timer.note.isEmpty ? "记下断点" : "修改断点") { checkpoint = timer.note; editingNote = true }
                    }
                }.font(.subheadline)
            }
            if !hint.isEmpty { Text(hint).font(.footnote).foregroundStyle(DS.Palette.brass) }
        }
    }

    @ViewBuilder
    private func controls(_ task: PlanTask) -> some View {
        let timer = store.timer(for: task.id)

        HStack(spacing: DS.Spacing.sm) {
            if timer.isRunning {
                Button {
                    pause(task)
                } label: {
                    HStack(spacing: DS.Spacing.tight) {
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
                    HStack(spacing: DS.Spacing.tight) {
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
                    doneID = task.id
                } label: {
                    Text("完成任务")
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }

        if timer.status == "paused", timer.pendingRoundMs == nil, !focus.hasSession {
            Button("再做 5 分钟") { startOrResume(task, override: 5) }
                .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
        }
        if timer.status == "done" || timer.status == "stopped" {
            if tasks.contains(where: { $0.id != task.id && !["done","stopped"].contains(store.status(for: $0.id)) }) {
                Button("下一项") { selectNext(excluding: task.id) }.buttonStyle(LSButtonStyle())
            }
            Button {
                resetID = task.id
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
                  tail: task.id == selectedID ? "当前" : "查看 ›")
    }

    // MARK: - 动作

    private func startOrResume(_ task: PlanTask, override: Int? = nil) {
        hint = ""
        if !focus.begin(task, store: store, minutes: override ?? mode) {
            hint = "请先暂停正在计时的任务，或结束上一轮。"
        }
    }

    private func pause(_ task: PlanTask) {
        let timer = store.timer(for: task.id)
        guard timer.isRunning, timer.timerDevice != "windows" else { return }
        if focus.snapshot?.taskID == task.id { focus.pause(store:store); return }
        let ms = store.timer(for:task.id).elapsedMs(now:Date())
        store.writeTimer(id:task.id,status:"paused",elapsedMs:ms,lastStart:nil)
    }

    private func finish(_ task: PlanTask, assisted: Bool?) {
        let current = store.timer(for: task.id)
        guard ["running","paused"].contains(current.status), !(current.isRunning && current.timerDevice == "windows") else { return }
        if focus.snapshot?.taskID == task.id { focus.finish(store:store,completed:true,reason:"完成任务") }
        let ms = store.timer(for:task.id).elapsedMs(now:Date())
        let saved = store.finishTask(task,status:"done",elapsedMs:ms,assisted:assisted)
        hint = saved ? "" : "未完成保存，请在计划里核对任务状态。"
    }

    private func reset(_ task: PlanTask) {
        store.writeTimer(id: task.id, status: "todo", elapsedMs: 0, lastStart: nil, note: "")
    }

    // MARK: - 展示

    private func elapsedText(_ ms: Int) -> String {
        let total = max(0, ms) / 1000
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
