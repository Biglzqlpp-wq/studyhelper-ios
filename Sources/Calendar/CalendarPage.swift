import SwiftUI

/// 完整日历：月视图默认，任务、事件与学习记录叠加在同一天。
struct CalendarPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var monthAnchor = Date()
    @State private var selectedDay = Date()
    @State private var editorPresented = false
    @State private var pendingDelete: CalendarEvent?

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "zh_CN")
        c.firstWeekday = 2
        return c
    }

    private var events: [CalendarEvent] { CalendarData.load(store) }
    private var records: [StudyRecord] { StudyRecord.load(store) }
    private var monthTitle: String {
        let comps = calendar.dateComponents([.year, .month], from: monthAnchor)
        return String(format: "%04d / %02d", comps.year ?? 0, comps.month ?? 0)
    }

    private var selectedKey: String { EventDate.dayKey(selectedDay) }
    private var dayEvents: [CalendarEvent] { events.filter { $0.dayKey == selectedKey } }
    private var dayTasks: [PlanTask] { store.tasks(onTaskDate: TaskDate.taskKey(for: selectedDay)) }
    private var dayRecords: [StudyRecord] { records.filter { $0.dayKey == selectedKey } }

    var body: some View {
        LSPage(no: "16", en: "CALENDAR", title: "日历",
               subtitle: "任务、专注与试卷复习，放在同一条时间轴上。",
               sideTop: monthTitle,
               sideBottom: "\(events.count) EVENTS") {

            monthCard

            LSSection(index: "01", title: "当天安排",
                      trailing: "\(dayEvents.count + dayTasks.count + dayRecords.count) 项")

            if dayEvents.isEmpty && dayTasks.isEmpty && dayRecords.isEmpty {
                DSCard {
                    VStack(alignment: .leading, spacing: 10) {
                        EmptyStateView(icon: "calendar.badge.plus",
                                       title: "今天还没有安排",
                                       message: "点下面的「新建事件」加一个，或在计划页补任务。")
                        Button {
                            editorPresented = true
                        } label: {
                            Text("新建事件").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    }
                }
            } else {
                agendaCard
            }

            Button {
                editorPresented = true
            } label: {
                Text("＋ 新建事件").frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())

            LSSection(index: "02", title: "图例", trailing: "颜色即类型")

            DSCard {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(CalendarKind.allCases) { kind in
                        HStack(spacing: 8) {
                            Rectangle()
                                .fill(kind.color)
                                .frame(width: 8, height: 8)
                            Text(kind.title)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text2)
                            Spacer()
                        }
                    }
                    Text("红点=未完成任务；青点=当天有专注记录。删除事件需要二次确认。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .padding(.top, 4)
                }
            }
        }
        .sheet(isPresented: $editorPresented) {
            EventEditorSheet(day: selectedDay) { event in
                var list = events
                list.append(event)
                CalendarData.save(list, to: store)
            }
        }
        .alert("删除这个事件？", isPresented: Binding(get: { pendingDelete != nil },
                                                   set: { if !$0 { pendingDelete = nil } })) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let target = pendingDelete {
                    CalendarData.save(events.filter { $0.id != target.id }, to: store)
                }
                pendingDelete = nil
            }
        } message: {
            Text(pendingDelete?.title ?? "")
        }
    }

    // MARK: - 月视图

    private var monthCard: some View {
        DSCard {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Button { shiftMonth(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.Palette.text3)
                            .frame(width: 30, height: 30)
                            .background(DS.Palette.card3)
                    }
                    .buttonStyle(.plain)

                    Text(monthTitle)
                        .font(DS.Typography.numericSmall)
                        .foregroundStyle(DS.Palette.text1)
                        .frame(maxWidth: .infinity)

                    Button { shiftMonth(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.Palette.text3)
                            .frame(width: 30, height: 30)
                            .background(DS.Palette.card3)
                    }
                    .buttonStyle(.plain)

                    Button {
                        monthAnchor = Date()
                        selectedDay = Date()
                    } label: {
                        Text("今天")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 8)
                            .overlay(Rectangle().stroke(DS.Palette.accent.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 0) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { text in
                        Text(text)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                            .frame(maxWidth: .infinity)
                    }
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7),
                          spacing: 3) {
                    ForEach(monthCells.indices, id: \.self) { index in
                        if let date = monthCells[index] {
                            dayCell(date, marks: markerMap[EventDate.dayKey(date)] ?? [])
                        } else {
                            Color.clear.frame(height: 46)
                        }
                    }
                }
            }
        }
    }

    private func dayCell(_ date: Date, marks: [Color]) -> some View {
        let key = EventDate.dayKey(date)
        let isToday = calendar.isDateInToday(date)
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDay)
        let day = calendar.component(.day, from: date)

        return Button {
            withAnimation(.easeOut(duration: 0.15)) { selectedDay = date }
        } label: {
            VStack(spacing: 4) {
                Text("\(day)")
                    .font(.system(size: 12, weight: isToday ? .bold : .regular, design: .monospaced))
                    .foregroundStyle(isSelected ? .white : (isToday ? DS.Palette.accent : DS.Palette.text3))
                HStack(spacing: 2) {
                    ForEach(0..<min(3, marks.count), id: \.self) { index in
                        Rectangle()
                            .fill(marks[index])
                            .frame(width: 3, height: 3)
                    }
                    if marks.count > 3 {
                        Text("+")
                            .font(.system(size: 6))
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(isSelected ? DS.Palette.accent.opacity(0.22) : (isToday ? DS.Palette.card3 : Color.clear))
            .overlay {
                Rectangle().stroke(isSelected ? DS.Palette.accent.opacity(0.65) : DS.Palette.separator,
                                   lineWidth: isSelected ? 1 : 0.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 每个月格要显示的圆点：事件按类型配色，未完成任务用强调色，学习记录用青色。
    /// 每次刷新只算一遍，避免 42 个格子各自重复读存档。
    private var markerMap: [String: [Color]] {
        var map: [String: [Color]] = [:]

        for event in events {
            map[event.dayKey, default: []].append(CalendarKind.of(event.kind).color)
        }
        for record in records {
            map[record.dayKey, default: []].append(Color(hex: 0x3FB3A6))
        }
        for task in store.allTasks() where store.status(for: task.id) != "done" {
            map[fullKey(fromTaskDate: task.date), default: []].append(DS.Palette.accent)
        }

        // 同一天同色只留一个，避免小圆点被挤没。
        var deduped: [String: [Color]] = [:]
        for (key, colors) in map {
            var unique: [Color] = []
            for color in colors where !unique.contains(color) {
                unique.append(color)
            }
            deduped[key] = unique
        }
        return deduped
    }

    private func fullKey(fromTaskDate date: String) -> String {
        let parts = date.split(separator: ".")
        guard parts.count == 2, let month = Int(parts[0]), let day = Int(parts[1]) else { return date }
        let year = Calendar.current.component(.year, from: Date())
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    // MARK: - 当天清单

    private var agendaCard: some View {
        DSCard(padding: 12) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(dayEvents) { event in
                    HStack(alignment: .top, spacing: 9) {
                        Rectangle()
                            .fill(CalendarKind.of(event.kind).color)
                            .frame(width: 2)
                            .frame(maxHeight: .infinity)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(event.timeText)
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text4)
                                Text(event.title)
                                    .font(DS.Typography.bodyStrong)
                                    .foregroundStyle(event.done ? DS.Palette.text4 : DS.Palette.text1)
                                    .strikethrough(event.done)
                                    .lineLimit(1)
                            }
                            HStack(spacing: 5) {
                                Chip(text: CalendarKind.of(event.kind).title,
                                     tint: CalendarKind.of(event.kind).color)
                                if !event.subject.isEmpty {
                                    Chip(text: event.subject, tint: DS.Palette.text3)
                                }
                            }
                        }

                        Spacer(minLength: 0)

                        Button {
                            toggleDone(event)
                        } label: {
                            Image(systemName: event.done ? "checkmark.square.fill" : "square")
                                .font(.system(size: 13))
                                .foregroundStyle(event.done ? DS.Palette.success : DS.Palette.text4)
                        }
                        .buttonStyle(.plain)

                        Button {
                            pendingDelete = event
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundStyle(DS.Palette.text5)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    }
                }

                ForEach(dayTasks) { task in
                    let done = store.status(for: task.id) == "done"
                    HStack(spacing: 8) {
                        Rectangle()
                            .fill(done ? DS.Palette.success : DS.Palette.accent)
                            .frame(width: 2)
                            .frame(maxHeight: .infinity)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(task.name)
                                .font(DS.Typography.body)
                                .foregroundStyle(done ? DS.Palette.text4 : DS.Palette.text2)
                                .strikethrough(done)
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                if !task.slot.isEmpty { Chip(text: task.slot) }
                                if let time = task.time, !time.isEmpty { Chip(text: time) }
                                Chip(text: "任务", tint: DS.Palette.accent)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    }
                }

                ForEach(dayRecords) { record in
                    HStack(spacing: 8) {
                        Rectangle()
                            .fill(Color(hex: 0x3FB3A6))
                            .frame(width: 2)
                            .frame(maxHeight: .infinity)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(record.task)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                Chip(text: "学习记录", tint: Color(hex: 0x3FB3A6))
                                Chip(text: String(format: "%.0f 分钟", record.minutes))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(DS.Palette.separator).frame(height: 1)
                    }
                }
            }
            .clipShape(Rectangle())
        }
    }

    // MARK: - 行为

    private var monthCells: [Date?] {
        let cal = calendar
        guard let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: monthAnchor)),
              let range = cal.range(of: .day, in: .month, for: monthStart) else { return [] }

        let firstWeekday = cal.component(.weekday, from: monthStart)
        let leading = (firstWeekday - cal.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for day in range {
            cells.append(cal.date(byAdding: .day, value: day - 1, to: monthStart))
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    private func shiftMonth(_ delta: Int) {
        guard let next = calendar.date(byAdding: .month, value: delta, to: monthAnchor) else { return }
        monthAnchor = next
        selectedDay = next
    }

    private func toggleDone(_ event: CalendarEvent) {
        var list = events
        guard let index = list.firstIndex(where: { $0.id == event.id }) else { return }
        list[index].done.toggle()
        CalendarData.save(list, to: store)
    }
}

// MARK: - 新建 / 编辑

struct EventEditorSheet: View {
    let day: Date
    var onSave: (CalendarEvent) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var kind: CalendarKind = .task
    @State private var subject = "数学"
    @State private var date: Date
    @State private var allDay = false
    @State private var time: Date
    @State private var remindMinutes = 10
    @State private var note = ""

    private let subjects = ["语文", "数学", "英语", "物理", "化学", "地理", "其他"]
    private let remindOptions = [0, 10, 60, 1440]

    init(day: Date, onSave: @escaping (CalendarEvent) -> Void) {
        self.day = day
        self.onSave = onSave
        let base = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: day) ?? day
        _date = State(initialValue: day)
        _time = State(initialValue: base)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    field("标题") {
                        TextField("例如：数学错题重做", text: $title)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14))
                            .foregroundStyle(DS.Palette.text1)
                            .padding(10)
                            .background(DS.Palette.card3)
                    }

                    field("类型") {
                        Picker("类型", selection: $kind) {
                            ForEach(CalendarKind.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    field("科目") {
                        Picker("科目", selection: $subject) {
                            ForEach(subjects, id: \.self) { item in
                                Text(item).tag(item)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(DS.Palette.text2)
                    }

                    field("日期") {
                        DatePicker("日期", selection: $date, displayedComponents: .date)
                            .labelsHidden()
                            .tint(DS.Palette.accent)
                    }

                    Toggle("全天", isOn: $allDay)
                        .font(.system(size: 13))
                        .tint(DS.Palette.accent)

                    if !allDay {
                        field("时间") {
                            DatePicker("时间", selection: $time, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                                .tint(DS.Palette.accent)
                        }
                    }

                    field("提醒") {
                        Picker("提醒", selection: $remindMinutes) {
                            ForEach(remindOptions, id: \.self) { minutes in
                                Text(remindLabel(minutes)).tag(minutes)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(DS.Palette.text2)
                    }

                    field("备注（选填）") {
                        TextField("补充说明", text: $note, axis: .vertical)
                            .lineLimit(2...4)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundStyle(DS.Palette.text2)
                            .padding(10)
                            .background(DS.Palette.card3)
                    }

                    Button {
                        save()
                    } label: {
                        Text("保存事件").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
                    .padding(.top, 4)
                }
                .padding(18)
            }
            .background(DS.Palette.canvas)
            .scrollIndicators(.hidden)
            .navigationTitle("新建事件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(DS.Typography.label)
                .tracking(1.2)
                .foregroundStyle(DS.Palette.text4)
            content()
        }
    }

    private func remindLabel(_ minutes: Int) -> String {
        switch minutes {
        case 0: return "不提醒"
        case 10: return "提前 10 分钟"
        case 60: return "提前 1 小时"
        default: return "提前 1 天"
        }
    }

    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let cal = Calendar.current
        let start: Date
        if allDay {
            start = cal.startOfDay(for: date)
        } else {
            let comps = cal.dateComponents([.hour, .minute], from: time)
            start = cal.date(bySettingHour: comps.hour ?? 20,
                             minute: comps.minute ?? 0,
                             second: 0,
                             of: date) ?? date
        }
        let event = CalendarEvent.make(title: trimmed,
                                       kind: kind,
                                       subject: subject == "其他" ? "" : subject,
                                       start: start,
                                       end: allDay ? nil : start.addingTimeInterval(3600),
                                       allDay: allDay,
                                       remind: remindMinutes > 0 ? [remindMinutes] : [],
                                       note: note)
        onSave(event)
        dismiss()
    }
}
