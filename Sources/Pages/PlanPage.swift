import SwiftUI
import UIKit

struct PlanPage: View {
    @EnvironmentObject private var store: LocalStore
    @StateObject private var scheduleActivity = PlanScheduleActivity.shared
    @State private var selectedTaskID: String?
    @State private var showAddSheet = false
    @State private var showAutoPlanSheet = false
    @State private var schoolOpen = false
    @State private var weekOpen = false
    @State private var selectedDate: String = TaskDate.dayKey(for: Date())
    @State private var hideDone = false
    @State private var pendingDelete: PlanTask?
    @State private var reminderEdit: PlanTask?

    @State private var completing: PlanTask?
    @State private var addingOwner = ""

    private var dates: [String] {
        let now = Date()
        var days = Set<String>()
        for offset in -6...6 {
            if let day = Calendar.current.date(byAdding:.day,value:offset,to:now) { days.insert(TaskDate.dayKey(for:day)) }
        }
        for task in store.allTasks() {
            if let date = dateValue(task.fullDate ?? task.date) { days.insert(TaskDate.dayKey(for:date)) }
            for part in task.studySegments { days.insert(part.date) }
        }
        return days.sorted()
    }

    private var items: [PlanTask] {
        guard let date = dateValue(selectedDate) else { return [] }
        return store.todayTasks(on:date)
    }

    private func selectDay(_ raw: String) {
        if let value = dateValue(raw) { selectedDate = TaskDate.dayKey(for:value) }
    }

    /// 工具条「筛选」打开后只保留未完成任务。
    private var visibleItems: [PlanTask] {
        hideDone ? items.filter { store.status(for: $0.id) != "done" } : items
    }

    private var pendingCount: Int {
        items.filter { store.status(for: $0.id) != "done" }.count
    }

    private var isToday: Bool {
        selectedDate == TaskDate.dayKey(for: Date())
    }

    private var selectedTask: PlanTask? {
        guard let selectedTaskID else { return nil }
        return items.first { $0.id == selectedTaskID }
    }

    private var dateLabel: String {
        isToday ? "今天" : String(selectedDate.suffix(5)).replacingOccurrences(of: "-", with: " / ")
    }

    private let slotOrder = ["上午", "下午", "晚上"]

    var body: some View {
        LSPage(no: "08", en: "PLAN", title: "计划",
               subtitle: "今天只推进今天的事。",
               sideTop: String(selectedDate.suffix(5)).replacingOccurrences(of: "-", with: " / "),
               sideBottom: "\(items.count) 项") {

            NextReminderLink()
            NavigationLink { CompletionReviewPage() } label: {
                HStack {
                    Text("本周完成与照片")
                    Spacer()
                    Text(store.completionHistory().summary).multilineTextAlignment(.trailing)
                    Image(systemName:"chevron.right")
                }.font(DS.Typography.label).foregroundStyle(DS.Palette.brass).padding(.vertical,DS.Spacing.tight)
            }.buttonStyle(.plain)
            StageProgress()
            planActions
            dateStrip

            if let selectedTask {
                PlanScheduleCountdownCard(task: selectedTask, manager: scheduleActivity) {
                    scheduleActivity.clear(store: store)
                    selectedTaskID = nil
                }
                .padding(.bottom, DS.Spacing.xs)
            }

            if visibleItems.isEmpty {
                EmptyStateView(icon: hideDone ? "line.3.horizontal.decrease" : "calendar",
                               title: hideDone ? "没有未完成的任务" : "这一天还没有任务",
                               message: hideDone
                                   ? "关闭「筛选」即可查看已完成任务。"
                                   : "点上方的「添加任务」，或用「智能排」根据本机待办生成时间块。")
            } else {
                ForEach(slotOrder, id: \.self) { slot in
                    let slotItems = visibleItems.filter { $0.slot == slot }
                    if !slotItems.isEmpty {
                        LSSection(index: slotIndex(slot), title: slot, trailing: "\(slotItems.count) 项")
                        ForEach(slotItems) { task in
                            taskCard(task)
                        }
                    }
                }

                let other = visibleItems.filter { !slotOrder.contains($0.slot) }
                if !other.isEmpty {
                    LSSection(index: "04", title: "其他", trailing: "\(other.count) 项")
                    ForEach(other) { task in
                        taskCard(task)
                    }
                }
            }
        }
        .confirmationDialog("这项任务是否用了 AI 辅助？",
                            isPresented:Binding(get:{ completing != nil },set:{ if !$0 { completing = nil } }),
                            titleVisibility:.visible,presenting:completing) { task in
            CompletionChoices { mode in
                guard addingOwner == store.spaceFileToken,
                      !["done","stopped"].contains(store.status(for:task.id)) else { return }
                if store.finishTask(task,status:"done",elapsedMs:store.timer(for:task.id).elapsedMs(now:Date()),assisted:mode) {
                    scheduleActivity.reconcile(store:store)
                }
            }
        }
        .onChange(of:store.spaceID) { _,_ in
            completing=nil; pendingDelete=nil; reminderEdit=nil; selectedTaskID=nil
            showAddSheet=false; showAutoPlanSheet=false; selectedDate=TaskDate.dayKey(for:Date())
        }
        .confirmationDialog("删除这个任务？",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("删除任务", role: .destructive) {
                if let task = pendingDelete {
                    store.removeTask(id: task.id)
                    if selectedTaskID == task.id {
                        selectedTaskID = nil
                        scheduleActivity.clear(store: store)
                    }
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text(pendingDelete?.name ?? "")
        }
        .sheet(isPresented: $schoolOpen) { SchoolCheckInView() }
        .sheet(isPresented: $weekOpen) {
            NavigationStack {
                PocketWeekView(minutes: LocalPlannerV3Store.shared.budgetMinutes, light: false)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { weekOpen = false } } }
            }
        }
        .sheet(item:$reminderEdit) { task in
            EditTaskReminder(task:task, owner:store.spaceFileToken).environmentObject(store)
        }
        .sheet(isPresented: $showAddSheet) {
            AddTaskSheet(defaultDate: selectedDate, onSaved: { selectDay($0) })
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .sheet(isPresented: $showAutoPlanSheet) {
            AutoPlanSheet(onSaved: { date in selectDay(date) })
                .environmentObject(store)
                .studyToneColorScheme()
        }
        .onAppear {
            scheduleActivity.restore(store: store)
            selectedTaskID = scheduleActivity.selectedID
        }
        .onChange(of: scheduleActivity.selectedID) { _, value in
            selectedTaskID = value
        }
    }

    private var planActions: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(spacing: DS.Spacing.sm) {
                Button {
                    showAutoPlanSheet = true
                } label: {
                    Label("智能排", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .primary))

                Button {
                    showAddSheet = true
                } label: {
                    Label("添加任务", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }

            HStack(spacing: DS.Spacing.control) {
                Button { schoolOpen = true } label: {
                    Label("在校完成与打印", systemImage: "checklist").frame(minHeight: 40)
                }
                Spacer()
                Button { weekOpen = true } label: {
                    Label("七天排程", systemImage: "calendar").frame(minHeight: 40)
                }
            }.font(.subheadline).foregroundStyle(DS.Palette.brass)
            if !store.schoolSummary().rows.isEmpty {
                Text(store.schoolSummary().label).font(.footnote).foregroundStyle(DS.Palette.text3)
            }
            HStack {
                LSToolbarInfo(
                    text: "\(dateLabel) · \(pendingCount) 项待办",
                    note: hideDone ? "筛选：只看未完成" : nil,
                    hot: pendingCount > 0
                )
                Spacer(minLength: 8)
                LSToolbarIconButton(icon: "line.3.horizontal.decrease",
                                    title: "筛选", active: hideDone) {
                    withAnimation(.easeOut(duration: 0.18)) { hideDone.toggle() }
                }
            }
        }
    }

    // MARK: - 周历

    private var dateStrip: some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: DS.Spacing.xs) {
                ForEach(dates, id: \.self) { key in
                    let active = key == selectedDate
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) { selectedDate = key }
                    } label: {
                        VStack(spacing: DS.Spacing.xs) {
                            Text(weekday(of: key))
                                .font(.system(size: 7, weight: .medium, design: .monospaced))
                                .tracking(1)
                                .foregroundStyle(active ? DS.Palette.accent : DS.Palette.text5)
                            Text(dayNumber(of: key))
                                .font(DS.Typography.small.monospaced().weight(.semibold))
                                .foregroundStyle(active ? .white : DS.Palette.text3)
                            Rectangle()
                                .fill(active ? DS.Palette.accent : DS.Palette.text5)
                                .frame(width: 3, height: 3)
                                .rotationEffect(.degrees(45))
                        }
                        .frame(width: 40)
                        .padding(.vertical, DS.Spacing.sm)
                        .background(active ? DS.Palette.accentSoft : Color.white.opacity(0.015))
                        .overlay {
                            Rectangle()
                                .stroke(active ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain).id(key)
                    .accessibilityLabel(key)
                }
            }
        }
        .onAppear { proxy.scrollTo(selectedDate,anchor:.center) }
        .onChange(of:selectedDate) { _, day in proxy.scrollTo(day,anchor:.center) }
        .padding(.bottom, DS.Spacing.xxs)
        }
    }

    // MARK: - 任务卡

    @ViewBuilder
    private func taskCard(_ task: PlanTask) -> some View {
        let status = store.status(for: task.id)
        let timer = store.timer(for: task.id)
        DSCard(padding: DS.Spacing.control) {
            HStack(alignment: .top, spacing: DS.Spacing.sm) {
                Button {
                    toggleDone(task)
                } label: {
                    LSTaskTick(state: state(of: status))
                        .frame(width: 32, height: 32, alignment: .topLeading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(status == "done" ? "取消完成 \(task.name)" : "标记完成 \(task.name)")

                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    TaskSubjectMenu(task:task,owner:store.spaceID)
                    if task.vocabBatch != nil {
                        NavigationLink { VocabDrillPage(task:task,owner:store.spaceID) } label: {
                            Label("按原题号复练",systemImage:"text.book.closed")
                                .font(.caption.bold()).foregroundStyle(DS.Palette.brass)
                        }.buttonStyle(.plain)
                    }
                    Text(task.name)
                        .font(DS.Typography.body)
                        .foregroundStyle(status == "done" ? DS.Palette.text4 : DS.Palette.text1)
                        .strikethrough(status == "done")
                        .lineLimit(2)
                    if let day = task.dueDate {
                        Text("截止 " + day + " " + (task.dueTime ?? "")).font(DS.Typography.label).foregroundStyle(DS.Palette.brass)
                    }
                    HStack(spacing: DS.Spacing.xs) {
                        if let time = task.time, !time.isEmpty { Chip(text: time) }
                        if let minutes = task.plannedMinutes { Chip(text: "\(minutes)m") }
                        Chip(text: statusText(status), tint: statusColor(status))
                        if !task.reminderEnabled {
                            Chip(text: "不提醒", tint: DS.Palette.text5)
                        } else if let remind = task.reminderTime, !remind.isEmpty {
                            Chip(text: "提醒 \(remind)", tint: DS.Palette.brass)
                        }
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: DS.Spacing.tight) {
                    if timer.elapsedMs > 0 {
                        Text("\(timer.elapsedMs / 60_000)m")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.brass)
                    }
                    Button {
                        selectedTaskID = task.id
                        scheduleActivity.select(task, store: store)
                    } label: {
                        Label(selectedTaskID == task.id ? "已选定" : "日程倒计时",
                              systemImage: selectedTaskID == task.id ? "timer.fill" : "timer")
                            .font(DS.Typography.label)
                            .foregroundStyle(selectedTaskID == task.id ? DS.Palette.brass : DS.Palette.text4)
                            .padding(.horizontal, DS.Spacing.tight)
                            .padding(.vertical, DS.Spacing.tight)
                            .background(selectedTaskID == task.id ? DS.Palette.accentSoft : Color.white.opacity(0.02))
                            .overlay(Rectangle().stroke(selectedTaskID == task.id ? DS.Palette.brass : DS.Palette.separator,
                                                         lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(selectedTaskID == task.id ? "已选定 \(task.name) 的日程倒计时" : "选定 \(task.name) 的日程倒计时")
                }
            }
        }
        .overlay(Rectangle().stroke(selectedTaskID == task.id ? DS.Palette.brass : Color.clear,
                                    lineWidth: 1))
        .contextMenu {
            Button {
                toggleDone(task)
            } label: {
                Label(status == "done" ? "恢复待办" : "标记完成",
                      systemImage: status == "done" ? "arrow.uturn.backward" : "checkmark")
            }
            Button { reminderEdit = task } label: {
                Label("调整提醒", systemImage:"bell")
            }
            Button(role: .destructive) {
                pendingDelete = task
            } label: {
                Label("删除任务", systemImage: "trash")
            }
        }
    }

    private func toggleDone(_ task: PlanTask) {
        let timer = store.timer(for:task.id)
        if timer.status == "done" { store.toggleTaskDone(task); return }
        if timer.status == "stopped" { GlobalToastCenter.shared.show("请先到计时器恢复这项任务"); return }
        if timer.isRunning { GlobalToastCenter.shared.show("请从正在计时的设备完成任务"); return }
        addingOwner = store.spaceFileToken
        completing = task
    }

    // MARK: - 工具

    private func slotIndex(_ slot: String) -> String {
        switch slot {
        case "上午": return "01"
        case "下午": return "02"
        case "晚上": return "03"
        default: return "04"
        }
    }

    private func state(of status: String) -> LSTaskState {
        switch status {
        case "done": return .done
        case "running", "paused": return .running
        case "stopped": return .locked
        default: return .todo
        }
    }

    private func statusText(_ status: String) -> String {
        switch status {
        case "done": return "已完成"
        case "stopped": return "已终止"
        case "running": return "进行中"
        case "paused": return "已暂停"
        default: return "待办"
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "done": return DS.Palette.success
        case "stopped": return DS.Palette.danger
        case "running": return DS.Palette.accent
        case "paused": return DS.Palette.warning
        default: return DS.Palette.text3
        }
    }

    private func dateValue(_ key: String) -> Date? {
        ReminderLogic.date(key,"12:00",now:Date())
    }

    private func weekday(of key: String) -> String {
        guard let date = dateValue(key) else { return "—" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEEE"
        return f.string(from: date)
    }

    private func dayNumber(of key: String) -> String {
        String(key.suffix(2))
    }
}

// MARK: - 新增任务

struct AddTaskSheet: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss

    let defaultDate: String
    var onSaved: ((String) -> Void)? = nil
    var taskTitle: String = ""
    @State private var mode = "短期任务"
    @State private var start = Date()
    @State private var due = Calendar.current.date(byAdding: .day, value: 6, to: Date()) ?? Date()
    @State private var daily = "60"
    @State private var total = "120"
    @State private var goalDays = "7"
    @State private var splitGoal = false
    private var validDays: Int? {
        guard let days = Int(goalDays), StudyDayRules.durations.contains(days) else { return nil }
        return days
    }
    private func setGoalDays(_ value: String) {
        goalDays = value
        if let count = Int(value), let end = StudyDayRules.deadline(start: start, days: count) {
            due = end
        }
    }
    @State private var draftOwner: String?
    @State private var issue = ""
    private var isGoal: Bool { mode == "长期目标" }
    private var preview: Result<[StagePlan],Error> {
        Result { try StagePlan.preview(store, name:name, start:start, due:due, total:Int(total) ?? 0, daily:Int(daily) ?? 0) }
    }
    @ViewBuilder private var goalEditor: some View {
        HStack(spacing: DS.Spacing.sm) {
            Text("持续").font(.subheadline)
            TextField("天数", text: Binding(get: { goalDays }, set: setGoalDays))
                .keyboardType(.numberPad).multilineTextAlignment(.center).monospacedDigit()
                .padding(.vertical, DS.Spacing.sm).frame(width: 56).background(DS.Palette.card)
                .overlay(Rectangle().stroke(DS.Palette.separator))
                .accessibilityLabel("持续天数")
            Text("天").font(.subheadline)
            Spacer(minLength: 0)
            ForEach([7, 14, 28], id: \.self) { n in
                Button("\(n) 天") { setGoalDays(String(n)) }
                    .font(.caption.weight(.semibold)).buttonStyle(.plain)
                    .foregroundStyle(validDays == n ? DS.Palette.accent : DS.Palette.text3)
                    .padding(.horizontal, DS.Spacing.tight).frame(minHeight: 36)
                    .overlay(Rectangle().stroke(validDays == n ? DS.Palette.accent : DS.Palette.separator))
            }
        }
        if validDays == nil {
            Text("请填写 1 至 365 天。").font(.caption).foregroundStyle(DS.Palette.warning)
        }
        DatePicker("截止", selection: Binding(get: { due }, set: { day in
            guard let count = StudyDayRules.duration(start: start, due: day) else { return }
            due = day
            goalDays = String(count)
        }), in: Calendar.current.startOfDay(for: start)...(StudyDayRules.deadline(start: start, days: 365) ?? start),
                   displayedComponents: .date)
        Toggle("自动按天拆分", isOn: $splitGoal).tint(DS.Palette.accent)
        TaskDurationHint(name:name,kind:"长期阶段",subject:selectedSubject,slot:slot,
                         day:TaskDate.dayKey(for:start),minutes:$total,longGoal:true)
        HStack {
            field("总计分钟",text:$total,placeholder:"120",keyboard:.numberPad)
            if splitGoal { field("每天可用分钟",text:$daily,placeholder:"60",keyboard:.numberPad) }
        }
        if splitGoal, validDays != nil {
            switch preview {
            case .success(let parts):
                Text("扣除已有任务后分成 \(parts.count) 段").font(.subheadline)
                ForEach(parts.indices,id:\.self) { i in
                    let p = parts[i]
                    HStack { Text(p.date); if let time = p.time { Text(time) }; Text(p.label); Spacer(); Text("\(p.minutes) 分") }.font(.footnote.monospacedDigit())
                }
            case .failure(let error): Text(error.localizedDescription).foregroundStyle(DS.Palette.accent)
            }
        }
    }

    @State private var date: String = ""
    @State private var slot: String = "晚上"
    @State private var name: String = ""
    @State private var selectedSubject: String = ""
    @State private var type: String = "自主学习"
    @State private var minutes: String = "25"
    @State private var floor: String = ""
    @State private var time: String = ""
    @State private var reminderEnabled = true
    @State private var reminderTime = ""
    @State private var hasDeadline = false
    @State private var deadline = Date()

    private let slots = ["上午", "下午", "晚上"]

    var body: some View {
        ZStack {
            LSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Layout.gutter) {
                    HStack {
                        Button("取消") { dismiss() }
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text3)
                        Spacer()
                        Text("NEW TASK")
                            .font(DS.Typography.label)
                            .tracking(2)
                            .foregroundStyle(DS.Palette.accent)
                        Spacer()
                        Button("保存") { save() }
                            .font(DS.Typography.small.weight(.semibold))
                            .foregroundStyle(isValid ? DS.Palette.accent : DS.Palette.text5)
                            .disabled(!isValid)
                    }
                    .padding(.top, DS.Spacing.sm)

                    Text("新增任务")
                        .font(DS.Typography.display.weight(.bold))
                        .foregroundStyle(DS.Palette.text1)

                    Rectangle().fill(DS.Palette.separator).frame(height: 1)

                    field("名称", text: $name, placeholder: "例：数学 · 导数压轴题整理")
                    subjectSelectorView
                    Picker("任务种类",selection:$mode) {
                        ForEach(["短期任务","长期目标","作业"],id:\.self) { Text($0) }
                    }.pickerStyle(.segmented)
                    DatePicker(isGoal ? "从哪天开始" : "日期",selection:$start,displayedComponents:.date)
                    if isGoal { goalEditor }

                    VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                        Text("时段")
                            .font(DS.Typography.label)
                            .tracking(1.4)
                            .foregroundStyle(DS.Palette.text4)
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(slots, id: \.self) { value in
                                Button {
                                    slot = value
                                } label: {
                                    Text(value)
                                        .font(DS.Typography.label)
                                        .tracking(1)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, DS.Spacing.sm)
                                        .foregroundStyle(slot == value ? .white : DS.Palette.text3)
                                        .background(slot == value ? DS.Palette.accent : Color.white.opacity(0.02))
                                        .overlay {
                                            Rectangle().stroke(slot == value ? DS.Palette.accent : DS.Palette.separator,
                                                               lineWidth: 1)
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !isGoal {
                    if mode == "短期任务" { field("类型", text: $type, placeholder: "自主学习 / 教辅 / 生活") }
                    TaskDurationHint(name:name,kind:mode=="作业" ? "作业" : type,subject:selectedSubject,slot:slot,
                                     day:TaskDate.dayKey(for:start),minutes:$minutes)
                    HStack(spacing: DS.Spacing.control) {
                        field("预计分钟", text: $minutes, placeholder: "45", keyboard: .numberPad)
                        field("时间（HH:mm）", text: $time, placeholder: "18:30")
                    }
                    }
                    if !isGoal {
                        Toggle("另设截止时间",isOn:$hasDeadline)
                            .tint(DS.Palette.accent)
                            .onChange(of:hasDeadline) { _, active in
                                if active {
                                    deadline = Calendar.current.date(bySettingHour:21, minute:0, second:0, of:start) ?? start
                                }
                            }
                        if hasDeadline { DatePicker("截止",selection:$deadline,displayedComponents:[.date,.hourAndMinute]) }
                    }
                    field(isGoal && splitGoal ? "每段验收标准" : "保底", text: $floor, placeholder: "至少独立做完 5 题")
                    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                        Toggle(isOn: $reminderEnabled) {
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(isGoal && splitGoal ? "每个阶段按计划提醒" : "到点提醒")
                                    .font(DS.Typography.body)
                                    .foregroundStyle(DS.Palette.text1)
                                Text(isGoal && splitGoal ? "按阶段日期和可用时段分别安排" : "留空跟随任务时间，无时间的待办按当天作息安排")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                        }
                        .tint(DS.Palette.accent)

                        if reminderEnabled && !isGoal {
                            field("单独提醒时间（可选）", text:$reminderTime, placeholder:time.isEmpty ? "跟随作息" : time)
                        }
                    }
                    .padding(DS.Spacing.control)
                    .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

                    if !issue.isEmpty { Text(issue).foregroundStyle(DS.Palette.accent) }
                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            dismiss()
                        } label: {
                            Text("取消").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))

                        Button {
                            save()
                        } label: {
                            Text(isGoal ? (splitGoal ? "保存各阶段" : "保存弹性目标") : "保存任务").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                        .disabled(!isValid)
                        .opacity(isValid ? 1 : 0.4)
                    }
                    .padding(.top, DS.Spacing.xs)
                }
                .padding(.horizontal, DS.Layout.gutter)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
        }
        .onChange(of: start) { _, day in
            due = StudyDayRules.deadline(start: day, days: validDays ?? 7) ?? day
        }
        .onChange(of: store.spaceID) { _, _ in dismiss() }
        .onAppear {
            if draftOwner == nil { draftOwner = store.spaceID }
            if date.isEmpty {
                date = defaultDate
                if name.isEmpty { name = taskTitle }
                let bits = defaultDate.split(separator:".").compactMap { Int($0) }
                if bits.count == 2 {
                    start = Calendar.current.date(from: DateComponents(year:Calendar.current.component(.year,from:Date()),month:bits[0],day:bits[1])) ?? start
                } else { start = TaskDate.dayFormatter.date(from: defaultDate) ?? start }
                due = StudyDayRules.deadline(start: start, days: validDays ?? 7) ?? start
            }
        }
    }

    /// 把 "20:3" / "8:05" 之类收敛成 "HH:mm"；非法返回 nil。
    private static func normalizedTime(_ raw: String) -> String? {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return String(format: "%02d:%02d", hour, minute)
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private func field(_ label: String, text: Binding<String>, placeholder: String,
                       keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            Text(label)
                .font(DS.Typography.label)
                .tracking(1.4)
                .foregroundStyle(DS.Palette.text4)
            TextField(placeholder, text: text)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.text1)
                .keyboardType(keyboard)
                .padding(DS.Spacing.control)
                .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
        }
    }

    private func save() {
        guard draftOwner == store.spaceID else { issue = "账号已变化，请在当前账号重新添加。"; return }
        let title = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.contains("|"), title.utf16.count <= (isGoal ? 96 : 120), !title.isEmpty,
              title.rangeOfCharacter(from:.controlCharacters) == nil else { issue = "请缩短名称，并去掉竖线和换行。"; return }
        if isGoal {
            guard let days = validDays, StudyDayRules.duration(start: start, due: due) == days else {
                issue = "持续天数应为 1 至 365 天，请核对截止日期。"; return
            }
            guard let count = Int(total), (2...5400).contains(count) else {
                issue = "总时长请填 2 至 5400 分钟。"; return
            }
            if !splitGoal {
                let finalName = StudyDayRules.flexibleTitle(title, days: days)
                guard !store.allTasks().contains(where: { $0.matchesDay(start) && $0.slot == slot && $0.name == finalName }) else {
                    issue = "当天同一时段已有这项目标。"; return
                }
                let date = Calendar.current.isDate(start, equalTo: Date(), toGranularity: .year)
                    ? TaskDate.taskKey(for: start) : TaskDate.dayKey(for: start)
                guard store.addTask(date: date, slot: slot, name: finalName, type: "长期目标",
                                    subject: selectedSubject, minutes: count, floor: floor,
                                    reminderEnabled: reminderEnabled, dueDate: TaskDate.dayKey(for: due), dueTime: "23:59") else {
                    issue = "目标未保存，请核对计划后重试。"; return
                }
                onSaved?(date)
                dismiss()
                return
            }
            do {
                let first = try StagePlan.save(store,parts:preview.get(),name:title,subject:selectedSubject,slot:slot,due:due,floor:floor,reminder:reminderEnabled)
                onSaved?(first)
                dismiss()
            } catch { issue = error.localizedDescription }
            return
        }
        let key = TaskDate.dayKey(for:start)
        let localDate = Calendar.current.isDate(start,equalTo:Date(),toGranularity:.year) ? TaskDate.taskKey(for:start) : key
        guard !store.allTasks().contains(where:{ $0.matchesDay(start) && $0.slot == slot && $0.name == title }) else {
            issue = "当天同一时段已有这项任务。"; return
        }
        guard (1...1440).contains(Int(minutes) ?? 0), time.isEmpty || Self.normalizedTime(time) != nil else { issue = "填入 1 到 1440 分钟，时间使用 24 小时制。"; return }
        let normalized = Self.normalizedTime(reminderTime)
        if reminderEnabled && !reminderTime.isEmpty && normalized == nil {
            issue = "提醒时间请填 00:00 到 23:59，或留空跟随任务。"
            return
        }
        let dueMinute = Calendar.current.component(.hour,from:deadline) * 60 + Calendar.current.component(.minute,from:deadline)
        if hasDeadline {
            let day = TaskDate.dayKey(for:deadline)
            if day < key || (day == key && dueMinute < (ReminderLogic.minute(time) ?? 0)) {
                issue = "截止时间不能早于任务开始。"
                return
            }
        }
        guard store.addTask(date: localDate,
                      slot: slot,
                      name: title,
                      type: mode == "作业" ? "作业" : type,
                      subject: selectedSubject,
                      minutes: Int(minutes),
                      floor: floor,
                      time: Self.normalizedTime(time) ?? "",
                      reminderEnabled: reminderEnabled,
                      reminderTime: normalized ?? "",
                      dueDate:hasDeadline ? TaskDate.dayKey(for:deadline) : nil,
                      dueTime:hasDeadline ? ReminderLogic.time(dueMinute) : nil) else {
            issue=store.lastError ?? "任务未保存，请检查是否重复或设备空间不足。"
            return
        }
        onSaved?(localDate)
        dismiss()
    }

    private var detectedSubject: String {
        selectedSubject.isEmpty ? QuickWeekEngine.subject(name, kind: isGoal ? "长期阶段" : mode == "作业" ? "作业" : type) : selectedSubject
    }

    private var subjectSelectorView: some View {
        let options = [""] + QuickWeekEngine.knownSubjects + ["其他"]
        return VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack {
                Text("科目")
                    .font(DS.Typography.label)
                    .tracking(1.4)
                    .foregroundStyle(DS.Palette.text4)
                Spacer()
                Text(selectedSubject.isEmpty ? "自动识别 · \(detectedSubject)" : "已指定 · \(selectedSubject)")
                    .font(DS.Typography.micro.weight(.semibold))
                    .foregroundStyle(detectedSubject == "其他" && selectedSubject.isEmpty ? DS.Palette.text4 : DS.Palette.accent)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.tight) {
                    ForEach(options, id: \.self) { opt in
                        let isSelected = selectedSubject == opt
                        let label = opt.isEmpty ? "自动" : opt
                        Button {
                            selectedSubject = opt
                        } label: {
                            Text(label)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                .padding(.horizontal, DS.Spacing.control)
                                .padding(.vertical, DS.Spacing.tight)
                                .foregroundStyle(isSelected ? .white : DS.Palette.text3)
                                .background(isSelected ? DS.Palette.accent : Color.white.opacity(0.02))
                                .overlay {
                                    Rectangle().stroke(isSelected ? DS.Palette.accent : DS.Palette.separator, lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
