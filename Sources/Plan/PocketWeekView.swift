import SwiftUI

@MainActor
struct PocketWeekView: View {
    @EnvironmentObject private var store: LocalStore
    @ObservedObject private var planner = LocalPlannerV3Store.shared
    @State private var budget: Int
    @State private var light: Bool
    @State private var options = QuickWeekEngine.Options()
    @State private var preview: QuickWeekEngine.Preview?
    @State private var receipt: LocalStore.StudyEditReceipt?
    @State private var status = ""
    @State private var confirm = false

    init(minutes: Int, light: Bool) {
        _budget = State(initialValue: minutes)
        _light = State(initialValue: light)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Layout.gutter) {
                controls
                if !status.isEmpty { Text(status).font(.callout).foregroundStyle(DS.Palette.brass) }
                if let value = preview {
                    let week = value.week
                    if let today = week.days.first {
                        Text("今天 \(today.used) / \(today.capacity) 分钟 · 待处理 \(week.unplaced.count) 项").font(.headline)
                    }
                    if QuickWeekEngine.isRest() {
                        Text("恢复模式中，今天留给休息。").foregroundStyle(DS.Palette.success)
                    }
                    ForEach(week.days, id: \.date) { day in
                        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                            HStack {
                                Text(day.date).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(day.used) / \(day.capacity) 分钟").font(.caption).monospacedDigit()
                            }.foregroundStyle(DS.Palette.brass)
                            ForEach(day.held ?? [], id: \.start) { block in
                                Text("\(QuickWeekEngine.clock(block.start))–\(QuickWeekEngine.clock(block.end))　\(block.name) · 保留分段")
                                    .font(.caption).foregroundStyle(DS.Palette.text2)
                            }
                            ForEach(day.plan, id: \.start) { block in
                                HStack(alignment: .firstTextBaseline) {
                                    Text("\(QuickWeekEngine.clock(block.start))–\(QuickWeekEngine.clock(block.end))")
                                        .font(.caption.monospacedDigit())
                                    VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                        Text(block.name).font(.subheadline)
                                        if let hint = block.estimateHint {
                                            Text("估时 \(block.minutes) 分 · " + hint)
                                                .font(.caption).foregroundStyle(DS.Palette.text3)
                                        }
                                        if let count = block.segmentCount, count > 1 {
                                            Text("第 \(block.segment ?? 1) / \(count) 段").font(.caption)
                                        }
                                        if block.originalDate < (week.days.first?.date ?? "") { Text("积压").font(.caption) }
                                    }
                                    if block.locked { Image(systemName: "lock").font(.caption) }
                                }
                            }
                            if day.plan.isEmpty && (day.held ?? []).isEmpty { Text("留白").font(.caption).foregroundStyle(DS.Palette.text3) }
                        }.padding(DS.Spacing.md).background(DS.Palette.card)
                    }
                    ForEach(week.unplaced, id: \.id) { item in
                        Text("\(item.name) · \(reason(item.reason))").font(.footnote)
                    }
                    Text("保留锁定和已开始的任务。应用前请核对日期与时段，继续编辑或退出后本次撤销失效。")
                        .font(.footnote).foregroundStyle(DS.Palette.text2)
                    Button("应用到计划") { confirm = true }
                        .buttonStyle(PocketActionStyle())
                        .disabled(!week.unplaced.isEmpty || !week.days.contains(where: { $0.plan.contains { !$0.locked } }) || QuickWeekEngine.isRest())
                }
                if let receipt {
                    Button("撤销刚才调整") {
                        do {
                            try store.undoStudyEdit(receipt)
                            self.receipt = nil
                            reload()
                            status = "已恢复原计划。"
                        } catch { status = error.localizedDescription }
                    }.disabled(receipt.version != store.dataVersion || receipt.owner != store.spaceID)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(DS.Spacing.lg)
        }
        .navigationTitle("七天排程")
        .navigationBarTitleDisplayMode(.inline)
        .background(DS.Palette.canvas.ignoresSafeArea())
        .onAppear { options = .read(store.spaceFileToken); reload() }
        .onChange(of: options) { _, _ in reload() }
        .onChange(of: budget) { _, _ in reload() }
        .onChange(of: light) { _, _ in reload() }
        .confirmationDialog("按预览更新未开始的任务日期与时间？", isPresented: $confirm, titleVisibility: .visible) {
            Button("确认应用") { apply() }
            Button("取消", role: .cancel) {}
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Stepper("今天可用 \(budget) 分钟", value: $budget, in: 0...600, step: 5)
            HStack(spacing: DS.Spacing.lg) {
                Button("少 15 分钟") { budget = max(0, budget - 15) }
                Button("今天收工") { budget = 0 }
                Button("重新预览") { reload() }
            }.font(.subheadline)
            Toggle("低负荷", isOn: $light)
            DisclosureGroup("作息和预留时间") {
                VStack(spacing: DS.Spacing.md) {
                    Toggle("区分上学日与周末", isOn: $options.separateSchool)
                    time(options.separateSchool ? "周末开始" : "每天开始", $options.start)
                    time(options.separateSchool ? "周末收工" : "最晚收工", $options.end)
                    if options.separateSchool {
                        time("周一至周五开始", $options.schoolStart)
                        time("上学日收工", $options.schoolEnd)
                        slotField("周六空档", $options.saturday, "09:00-11:00，14:30-16:30")
                        slotField("周日空档", $options.sunday, "留空沿用周末作息")
                        Button("填入周末示例") {
                            if options.saturday?.isEmpty != false { options.saturday = "09:00-11:00，14:30-16:30" }
                            if options.sunday?.isEmpty != false { options.sunday = "09:00-10:30，14:00-15:30" }
                        }
                    }
                    slotField("临时调课日期", $options.specialDate, "YYYY-MM-DD")
                    slotField("当天空档", $options.special, "18:00-19:30 或 休息")
                    Text("多段用逗号隔开。临时安排优先，保存后用于首页、计时和长期分段。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Stepper("每天预留 \(options.reserve) 分钟", value: $options.reserve, in: 0...120, step: 5)
                    Stepper("后六天每日 \(options.later) 分钟", value: $options.later, in: 0...600, step: 5)
                    Toggle("压力较大，每段最多 20 分钟", isOn: $options.pressure)
                    Toggle("允许练习跨天拆分，保留整卷", isOn: $options.split)
                Toggle("带入近 7 天未开始的积压任务", isOn: Binding(
                    get: { options.carry == true }, set: { options.carry = $0 }
                ))
                    Button("记住本机作息和预算") {
                        do {
                            _ = try QuickWeekEngine.window(options, date:TaskDate.dayKey(for: Date()), now:0, limit:1440)
                        } catch { status = error.localizedDescription; return }
                        var preferences = options
                        preferences.carry = nil
                        preferences.save(store.spaceFileToken)
                        Task { await ReminderScheduler.shared.reschedule(store: store) }
                        planner.budgetMinutes = budget
                        status = "已保存，不会自动更改任务。"
                    }.disabled(!options.valid)
                }.padding(.top, DS.Spacing.control)
            }
        }
        .font(.subheadline)
    }

    private func slotField(_ label: String, _ value: Binding<String?>, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(label).font(.caption)
            TextField(hint, text: Binding(get: { value.wrappedValue ?? "" }, set: {
                value.wrappedValue = $0.isEmpty ? nil : $0
            }))
            .textFieldStyle(.roundedBorder).autocorrectionDisabled().textInputAutocapitalization(.never)
        }
    }

    private func time(_ label: String, _ minutes: Binding<Int>) -> some View {
        let value = Binding<Date>(get: {
            Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60,
                                  second: 0, of: Date()) ?? Date()
        }, set: { date in
            minutes.wrappedValue = Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
        })
        return DatePicker(label, selection: value, displayedComponents: .hourAndMinute)
    }
    private func reason(_ code: String) -> String {
        ["NO_SLOT":"剩余时间不足","LOCK_CONFLICT":"固定时段冲突","DATE_CONFLICT":"日期冲突",
         "ENERGY_LIMIT":"精力限制","PAST_DUE":"超过截止时间","NOT_OPEN":"尚未开放"][code] ?? "请检查设置"
    }
    private func reload() {
        preview = QuickWeekEngine.run(store: store, minutes: budget, light: light, options: options)
        status = preview == nil ? "请检查起止时间和计划数据。原计划未改动。" : ""
    }
    private func apply() {
        guard let value = preview, value.minute == Int(Date().timeIntervalSince1970 / 60),
              value.week.unplaced.isEmpty, !QuickWeekEngine.isRest() else {
            reload(); status = "时间或状态有变化，请重新核对。"; return
        }
        do {
            receipt = try store.applyPocketWeek(value)
            reload(); status = "已应用到本机计划，等待同步。"
        } catch { status = error.localizedDescription }
    }
}

extension LocalStore {
    @MainActor
    func applyPocketWeek(_ preview: QuickWeekEngine.Preview) throws -> StudyEditReceipt {
        let all = allTasks()
        guard Set(all.map(\.id)).count == all.count, preview.week.unplaced.isEmpty else { throw StudyChangeError.invalid }
        typealias Row = [String: Any]
        let planner = LocalPlannerV3Store.shared
        var groups = [String: [Row]]()
        for day in preview.week.days {
            for block in day.plan where !block.locked {
                guard let task = preview.task(block), !planner.isLocked(task.id), status(for: task.id) == "todo",
                      timer(for: task.id).elapsedMs == 0, !timer(for: task.id).isRunning else { throw StudyChangeError.invalid }
                groups[task.id, default: []].append(["date": day.date, "start": block.start, "end": block.end])
            }
        }
        guard !groups.isEmpty else { throw StudyChangeError.invalid }
        return try commitStudyEdit(owner: preview.owner, version: preview.version, keys: ["计划","任务状态","任务计时"]) { data in
            guard var plan = data["计划"] as? Row, var rows = plan["任务"] as? [Row], rows.count == all.count else {
                throw StudyChangeError.invalid
            }
            var occupied = Set(all.map(\.id))
            let states = data["任务状态"] as? Row ?? [:]
            let timers = data["任务计时"] as? Row ?? [:]
            var stateUpdates = states, timerUpdates = timers
            for (i, task) in all.enumerated() {
                guard let parts = groups[task.id], let first = parts.first, let date = first["date"] as? String,
                      let start = first["start"] as? Int else { continue }
                guard rows.indices.contains(i), rows[i]["名称"] as? String == task.name, rows[i]["日期"] as? String == task.date,
                      (rows[i]["时段"] as? String ?? "") == task.slot, parts.count <= 144 else { throw StudyChangeError.invalid }
                let requested = max(1, min(1440, rows[i]["remainingMin"] as? Int ?? task.plannedMinutes ?? 30))
                var total = 0
                for p in parts {
                    guard let day = p["date"] as? String, day >= date, day <= (preview.week.days.last?.date ?? ""),
                          let a = p["start"] as? Int, let b = p["end"] as? Int, a >= 0, b > a, b <= 1440,
                          day <= ((rows[i]["dueDate"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) ?? "9999-12-31") else {
                        throw StudyChangeError.invalid
                    }
                    if day == rows[i]["dueDate"] as? String, let text = rows[i]["dueTime"] as? String, !text.isEmpty {
                        guard let minute = ReminderLogic.minute(text), b <= minute else { throw StudyChangeError.invalid }
                    }
                    total += b - a
                }
                guard total == requested else { throw StudyChangeError.invalid }
                let short = String(date.suffix(5)).replacingOccurrences(of: "-", with: ".")
                let day = task.fullDate == date || (task.fullDate == nil && task.date == short) ? task.date : short
                let next = "\(day)|\(task.slot)|\(task.name)"
                if next != task.id {
                    guard !occupied.contains(next), states[next] == nil, timers[next] == nil else { throw StudyChangeError.invalid }
                    occupied.insert(next)
                    let oldState = stateUpdates.removeValue(forKey: task.id)
                    let oldTimer = timerUpdates.removeValue(forKey: task.id)
                    stateUpdates[next] = oldState
                    timerUpdates[next] = oldTimer
                    rows[i]["legacyRefs"] = Array(Set(task.legacyRefs + [task.id, next])).sorted()
                }
                rows[i]["日期"] = day
                rows[i]["时间"] = QuickWeekEngine.clock(start)
                if rows[i]["date"] != nil { rows[i]["date"] = date }
                if rows[i]["time"] != nil { rows[i]["time"] = QuickWeekEngine.clock(start) }
                rows[i]["fullDate"] = date
                rows[i]["weekSegments"] = parts
            }
            plan["任务"] = rows
            plan.removeValue(forKey: "weekUndoV1")
            data["计划"] = plan
            data["任务状态"] = stateUpdates
            data["任务计时"] = timerUpdates
        }
    }
}
