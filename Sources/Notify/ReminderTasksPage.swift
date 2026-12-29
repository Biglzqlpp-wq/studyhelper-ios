import SwiftUI

struct ReminderDestination: Identifiable {
    let id = UUID()
    let keys: [String]
}

struct NextReminderLink: View {
    @ObservedObject private var scheduler = ReminderScheduler.shared
    @AppStorage(ReminderSettingsKey.enabled) private var enabled = true
    var compact = false

    var body: some View {
        NavigationLink { ReminderCenterPage() } label: {
            HStack(spacing:DS.Spacing.control) {
                Image(systemName:enabled && scheduler.authorized ? "bell.badge" : "bell.slash")
                    .foregroundStyle(DS.Palette.brass)
                Text("计划提醒").foregroundStyle(DS.Palette.text1)
                Spacer()
                if !enabled { Text("已暂停") }
                else if !scheduler.authorized { Text("开启通知") }
                else if let first = scheduler.queue.first {
                    Text("下次 " + first.fire.formatted(.dateTime.month().day().hour().minute()))
                        .monospacedDigit()
                } else { Text(compact ? "未排程" : "暂无待发 · 查看设置") }
                Image(systemName:"chevron.right")
            }
            .font(DS.Typography.label)
            .foregroundStyle(DS.Palette.text3)
            .padding(.horizontal,DS.Spacing.md).padding(.vertical,DS.Spacing.md)
            .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
        }.buttonStyle(.plain)
    }
}

struct ReminderTasksPage: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var confirming: PlanTask?
    let target: ReminderDestination

    private var matches: [PlanTask] {
        let keys = Set(target.keys)
        let all = store.allTasks()
        let counts = Dictionary(grouping:all, by:\.id)
        return all.filter {
            counts[$0.id]?.count == 1 && $0.reminderEnabled && !$0.markedComplete &&
            keys.contains(ReminderLogic.key($0, owner:store.spaceFileToken)) &&
            !["done","stopped"].contains(store.status(for:$0.id))
        }
    }

    var body: some View {
        let tasks = matches
        LSPage(no:"08", en:"AGENDA", title:"计划提醒",
               sideTop:"\(tasks.count)", sideBottom:"待办", back:true) {
            if !message.isEmpty { Text(message).foregroundStyle(DS.Palette.brass) }
            if tasks.isEmpty && message.isEmpty {
                EmptyStateView(icon:"calendar.badge.checkmark", title:"这条提醒已失效",
                               message:"任务可能已完成、改期或属于另一个账号。请核对当前计划。")
            }
            ForEach(tasks) { task in
                DSCard {
                    VStack(alignment:.leading,spacing:DS.Spacing.control) {
                        Text(task.name).font(DS.Typography.body).foregroundStyle(DS.Palette.text1)
                        Text([task.fullDate ?? task.date, task.slot, task.time ?? "", task.type ?? "",
                              task.plannedMinutes.map { "\($0) 分钟" } ?? ""].filter { !$0.isEmpty }.joined(separator:" · "))
                            .font(DS.Typography.label).foregroundStyle(DS.Palette.text3)
                        if let floor = task.floor, !floor.isEmpty {
                            Text("保底  " + floor).font(DS.Typography.small).foregroundStyle(DS.Palette.brass)
                        }
                        let state = store.timer(for:task.id)
                        NavigationLink { TimerPage(initialTaskID:task.id) } label: {
                            Label(state.isRunning ? "查看正在进行的计时" : "进入计时",systemImage:"timer").frame(maxWidth:.infinity)
                        }.buttonStyle(LSButtonStyle())
                        if !state.isRunning {
                            Button("标记完成") { confirming = task }
                                .buttonStyle(LSButtonStyle(kind:.ghost))
                        }
                    }
                }
            }
            NavigationLink { PlanPage() } label: {
                Label("查看全部计划",systemImage:"calendar").frame(maxWidth:.infinity)
            }.buttonStyle(LSButtonStyle(kind:.ghost))
        }
        .confirmationDialog("这项任务是否用了 AI 辅助？",
                            isPresented:Binding(get:{ confirming != nil },set:{ if !$0 { confirming=nil } }),
                            titleVisibility:.visible,presenting:confirming) { task in
            CompletionChoices { mode in finish(task,assisted:mode) }
        }
        .onChange(of:store.spaceID) { _,_ in message = ""; confirming = nil }
    }

    private func finish(_ task: PlanTask, assisted: Bool?) {
        let current = store.timer(for:task.id)
        guard matches.contains(task), ReminderLogic.eligible(task,status:current.status) else {
            message = "任务状态有变化，请返回计划核对。"
            return
        }
        let saved = store.finishTask(task,status:"done",elapsedMs:current.elapsedMs(now:Date()),from:"notification",assisted:assisted)
        message = saved ? "已完成 · " + task.name : "请回计划检查保存状态。"
        Task { await ReminderScheduler.shared.reschedule(store:store) }
    }
}

struct EditTaskReminder: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss
    let task: PlanTask
    let owner: String
    @State private var enabled = true
    @State private var time = ""
    @State private var errorText = ""

    var body: some View {
        NavigationStack {
            LSPage(no:"04", en:"NOTIFY", title:"调整提醒",sideTop:task.date,sideBottom:task.slot,back:true) {
                DSCard {
                    VStack(alignment:.leading,spacing:DS.Spacing.md) {
                        Toggle(task.name,isOn:$enabled).tint(DS.Palette.accent)
                        if enabled {
                            TextField("HH:mm，留空跟随任务或作息",text:$time)
                                .padding(DS.Spacing.md).overlay(Rectangle().stroke(DS.Palette.separator,lineWidth:1))
                            if !task.studySegments.isEmpty { Text("自定时间只改第一段，其余按各段开始时间提醒。").font(DS.Typography.label) }
                        }
                        if !errorText.isEmpty { Text(errorText).foregroundStyle(DS.Palette.accent) }
                    }
                }
                Button { save() } label: { Text("保存提醒").frame(maxWidth:.infinity) }.buttonStyle(LSButtonStyle())
            }
        }.onAppear { enabled = task.reminderEnabled; time = task.reminderTime ?? "" }
    }

    private func save() {
        guard owner == store.spaceFileToken else { errorText = "账号已变更，请重新打开任务。"; return }
        let raw = time.trimmingCharacters(in:.whitespacesAndNewlines)
        let m = ReminderLogic.minute(raw)
        guard !enabled || raw.isEmpty || m != nil else { errorText = "请填 00:00 至 23:59，或留空。"; return }
        do {
            try store.setReminder(task, enabled:enabled, at:enabled ? (m.map(ReminderLogic.time) ?? "") : "")
            Task { await ReminderScheduler.shared.reschedule(store:store) }
            dismiss()
        } catch { errorText = error.localizedDescription }
    }
}
