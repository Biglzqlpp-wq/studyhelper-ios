import SwiftUI
import UIKit

/// 完整日历：月视图默认，任务、事件与学习记录叠加在同一天。
/// 事件会同步到系统日历的「学习助手」日历；未授权时降级为 App 内可见。
struct CalendarPage: View {
    @EnvironmentObject private var store: LocalStore
    @StateObject private var systemCalendar = SystemCalendarBridge()

    @Environment(\.studyAllowsMotion) private var allowsMotion
    @State private var selectedDay = Date()
    @State private var editorPresented = false
    @State private var actionOwner: String?
    @State private var editingEvent: CalendarEvent?
    @State private var pendingDelete: CalendarEvent?
    @State private var syncNote: String?

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "zh_CN")
        c.firstWeekday = 2
        return c
    }

    private var events: [CalendarEvent] { CalendarData.load(store) }
    private var monthTitle: String {
        let comps = calendar.dateComponents([.year, .month], from: selectedDay)
        return String(format: "%04d / %02d", comps.year ?? 0, comps.month ?? 0)
    }

    private enum Mode: String, CaseIterable {
        case month = "月历", week = "周视图", timeline = "时间轴"
    }

    @Environment(\.scenePhase) private var phase
    @Environment(\.studyUIStyle) private var uiStyle
    @State private var mode = Mode.month
    @State private var book = DiaryBook(spaceID: "")
    @State private var mask = true
    @State private var reveal = false
    private var maskKey: String { "diary.cover." + store.spaceFileToken }
    private var hidden: Bool { mask && !reveal }
    private var nextDay: Date { calendar.date(byAdding:.day,value:1,to:selectedDay) ?? selectedDay }

    private var diaryPanel: some View {
        VStack(spacing:DS.Spacing.md) {
            HStack {
                Button(mask ? "取消自动遮罩" : "自动遮罩") {
                    mask.toggle()
                    reveal = false
                    UserDefaults.standard.set(mask,forKey:maskKey)
                }
                Spacer()
                if mask { Button(hidden ? "查看这一天" : "立即遮住") { reveal.toggle() } }
            }
            if !hidden {
                DiarySection(book:$book,selected:selectedDay,calendar:calendar,
                             snapshot:info.snapshot,select:selectDay)
                    .id(store.spaceID)
                if let reflection {
                    DSCard(padding:DS.Layout.gutter) { Text(reflection).font(.subheadline) }
                }
            }
        }
    }
    private var reflection: String? {
        guard calendar.isDateInWeekend(selectedDay), selectedDay <= Date() else { return nil }
        var energies: [Int] = []
        var times: [Double] = []
        var mood = ""
        for i in 0..<7 {
            guard let d = calendar.date(byAdding:.day,value: -i,to:selectedDay) else { continue }
            let k = EventDate.dayKey(d)
            guard let note = book.entries[k], let energy = note.energy, let min = study.days[k]?.minutes else { continue }
            if mood.isEmpty { mood = note.moods.first ?? "" }
            energies.append(energy)
            times.append(min)
        }
        guard energies.count >= 2 else { return "周末回看 · 再积累几天同时记录精力和专注的日子。" }
        let avg = Double(energies.reduce(0,+)) / Double(energies.count)
        let mins = Int((times.reduce(0,+) / Double(times.count)).rounded())
        let label = mood.isEmpty ? "" : "最近标记了「"+mood+"」。"
        return "近七天有 \(times.count) 天配对记录，平均精力 "+String(format:"%.1f",avg)+" / 10，日均专注 \(mins) 分钟。"+label+(avg <= 4 ? "下周可以从短一点的任务开始。" : "想想哪次开始最轻松，下周可以沿用。")
    }
    @State private var study = CalendarStudyIndex()
    @State private var followToday = true
    private var selectedKey: String { EventDate.dayKey(selectedDay) }
    private var info: CalendarDayInfo { study.days[selectedKey] ?? CalendarDayInfo() }

    var body: some View {
        LSPage(no: "16", en: "CALENDAR", title: "日历", sideTop: monthTitle) {
            metrics
            Picker("日历视图", selection: $mode) {
                ForEach(Mode.allCases, id: \.rawValue) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            monthCard
            agendaCard
            NavigationLink {
                BackpackPage().id(store.spaceID)
            } label: {
                Label("06:35 出门自检与饮水",systemImage:"backpack")
            }
            .buttonStyle(LSButtonStyle(kind:.ghost,compact:true))
            SchoolSheetCard(date:nextDay,info:study.days[EventDate.dayKey(nextDay)] ?? CalendarDayInfo())
            diaryPanel
            systemCalendarCard
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of:selectedDay) { _,_ in reveal = false }
        .onDisappear { reveal = false }
        .onReceive(NotificationCenter.default.publisher(for: WristData.willImportDiary)) { event in
            if event.object as? String == store.spaceID { book.persist() }
        }
        .onReceive(NotificationCenter.default.publisher(for: WristData.received)) { event in
            guard event.object as? String == store.spaceID, !book.dirty else {return}
            book = DiaryBook(spaceID: store.spaceID)
            rebuild()
        }
        .onChange(of: store.spaceID, initial: true) { _, space in
            systemCalendar.select(space)
            actionOwner = nil
            book.persist()
            book = DiaryBook(spaceID: space)
            mask = UserDefaults.standard.object(forKey:maskKey) as? Bool ?? true
            reveal = false
            editingEvent = nil
            pendingDelete = nil
            editorPresented = false
            syncNote = nil
            selectDay(Date())
            rebuild()
        }
        .onChange(of: store.dataVersion) { _, _ in rebuild() }
        .onChange(of: monthTitle) { _, _ in rebuild() }
        .onChange(of: phase) { _, next in
            if next != .active { reveal = false }
            book.persist()
            if next == .active {
                systemCalendar.select(store.spaceID)
                if followToday { selectDay(Date()) }
                rebuild()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            if followToday { selectDay(Date()) }
            rebuild()
        }
        .task(id: book.revision) {
            guard book.dirty else { return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard !Task.isCancelled, book.spaceID == store.spaceID else { return }
            book.persist()
        }
        .onDisappear { book.persist() }
        .sheet(isPresented: $editorPresented) {
            EventEditorSheet(day: selectedDay) { event in
                guard actionOwner == store.spaceID else { return }
                saveEvent(event)
            }
        }
        .sheet(item: $editingEvent) { event in
            EventEditorSheet(day: event.start, existing: event) { updated in
                guard actionOwner == store.spaceID, events.contains(event) else { return }
                saveEvent(updated)
            }
        }
        .alert("删除这个事件？", isPresented: Binding(get: { pendingDelete != nil },
                                                   set: { if !$0 { pendingDelete = nil } })) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let target = pendingDelete, actionOwner == store.spaceID, events.contains(target) { deleteEvent(target) }
                pendingDelete = nil
            }
        } message: {
            Text(pendingDelete?.title ?? "")
        }
        .task(id: store.spaceID) { await syncOnAppear() }
    }

    // MARK: - 系统日历

    private var systemCalendarCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.tight) {
                    Image(systemName: "calendar.badge.clock")
                        .font(DS.Typography.micro)
                        .foregroundStyle(DS.Palette.text3)
                    Text("系统日历")
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                    Spacer()
                    Chip(text: systemCalendar.access == .granted && systemCalendar.connectedTitle == nil ? "未连接" : systemCalendar.access.label, tint: accessTint)
                }

                Text(accessMessage)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                    .lineSpacing(3)

                if systemCalendar.access == .granted && systemCalendar.connectedTitle != nil {
                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            Task { await runSync() }
                        } label: {
                            Text(systemCalendar.isBusy ? "同步中…" : "立即同步").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost))
                        .disabled(systemCalendar.isBusy)
                    }
                } else if systemCalendar.access == .notDetermined || systemCalendar.access == .granted {
                    Button {
                        Task { await connectSystemCalendar() }
                    } label: {
                        Text("连接本账号的日历").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(systemCalendar.isBusy)
                } else if systemCalendar.access == .denied || systemCalendar.access == .restricted {
                    Button {
                        openSystemSettings()
                    } label: {
                        Text("去设置开启日历权限").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }

                if let syncNote {
                    Text(syncNote)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                }
                if let error = systemCalendar.lastError {
                    Text(error)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.danger)
                }
            }
        }
    }

    private var accessTint: Color {
        switch systemCalendar.access {
        case .granted: return systemCalendar.connectedTitle == nil ? DS.Palette.text3 : DS.Palette.success
        case .notDetermined: return DS.Palette.text3
        case .denied, .restricted: return DS.Palette.danger
        }
    }

    private var accessMessage: String {
        switch systemCalendar.access {
        case .granted:
            if let title=systemCalendar.connectedTitle {
                return "本账号仅与「\(title)」同步。旧共享日历保持原样。"
            }
            return "连接后会新建本账号的专属日历。旧共享日历不会迁移或删除。"
        case .notDetermined:
            return "连接后会在系统日历中新建本账号的专属日历。"
        case .denied:
            return "日历权限被拒绝：事件只在 App 内可见，不会写入系统日历。可在系统设置里重新开启。"
        case .restricted:
            return "系统限制了日历访问（如屏幕使用时间/描述文件）：事件只在 App 内可见。"
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func connectSystemCalendar() async {
        let owner=store.spaceID
        systemCalendar.select(owner)
        let access = await systemCalendar.requestAccess()
        guard !Task.isCancelled, owner==store.spaceID else { return }
        guard access == .granted else {
            syncNote = "未获得日历权限：事件只保存在 App 内，可在系统设置里重新开启。"
            return
        }
        guard systemCalendar.connect(to:owner) else { return }
        await runSync()
    }

    private func syncOnAppear() async {
        guard !Task.isCancelled else { return }
        systemCalendar.select(store.spaceID)
        guard systemCalendar.connectedTitle != nil else { return }
        await runSync()
    }

    /// 读回系统改动 + 把还没有系统标识的本地事件补推上去。
    private func runSync() async {
        guard !Task.isCancelled,systemCalendar.connected(to:store.spaceID) else { return }
        if let result = systemCalendar.pullIntoStore(store) {
            guard pushMissingToSystem() else {
                syncNote="有日程尚未写入系统，请稍后重试。"
                return
            }
            syncNote = result.isEmpty
                ? "系统日历已是最新"
                : "读回：新增 \(result.imported) · 更新 \(result.updated) · 移除 \(result.removed)"
        } else {
            syncNote = "读回失败，稍后再试"
        }
    }

    private func pushMissingToSystem() -> Bool {
        let owner = store.spaceID
        guard systemCalendar.connected(to:owner) else { return false }
        var list = events
        var changed=false,complete=true
        for index in list.indices where list[index].ekIdentifier == nil {
            if let identifier=systemCalendar.upsert(list[index],for:owner) {
                list[index].ekIdentifier=identifier
                changed=true
            } else { complete=false }
        }
        if changed && !CalendarData.save(list,to:store) { return false }
        return complete
    }

    private func saveEvent(_ event: CalendarEvent) {
        var list = events.filter { $0.id != event.id }
        list.append(event)
        guard CalendarData.save(list,to:store) else { syncNote = "未写入日历，请检查本机空间。"; return }
        guard systemCalendar.connected(to:store.spaceID) else { syncNote = "已保存到 App 内。"; return }
        guard let identifier = systemCalendar.upsert(event,for:store.spaceID) else {
            syncNote = "已保存在本机，系统日历写入失败。"
            return
        }
        guard event.ekIdentifier != identifier else { syncNote = "已更新日历。"; return }
        list[list.count-1].ekIdentifier = identifier
        if CalendarData.save(list,to:store) { syncNote = "已保存并写入系统日历。" }
        else { syncNote = "系统日历关联未保存，请核对后再同步。" }
    }

    private func deleteEvent(_ event: CalendarEvent) {
        guard CalendarData.save(events.filter { $0.id != event.id },to:store) else {
            syncNote = "删除未保存，请检查本机空间。"; return
        }
        if let identifier=event.ekIdentifier, !systemCalendar.delete(identifier:identifier,for:store.spaceID) {
            syncNote="已从本机移除，原系统日历未更改。"
        }
    }

    // MARK: - 日历与学习快照

    private func rebuild() {
        study = CalendarStudyIndex(store: store, anchor: selectedDay, calendar: calendar)
    }

    private func selectDay(_ date: Date) {
        book.persist()
        selectedDay = date
        followToday = calendar.isDateInToday(date)
    }

    private var metrics: some View {
        HStack(spacing: DS.Spacing.sm) {
            metric("本月专注", study.minutes.map { "\(Int($0.rounded())) 分" } ?? "—",
                   "本月已记录专注")
            metric("本月完成", study.total > 0 ? "\(study.done) / \(study.total)" : "—",
                   "本月计划与日程完成数")
            metric("连续日记", "\(book.streak(now: Date(), calendar: calendar)) 天", "连续日记")
        }
    }

    private func metric(_ title: String, _ value: String, _ label: String) -> some View {
        DSCard(padding: DS.Spacing.control) {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                Text(title).font(.caption).foregroundStyle(DS.Palette.text3)
                Text(value)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(DS.Palette.text1)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    private var monthCard: some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(spacing: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.tight) {
                    moveButton(-1)
                    Text(monthTitle)
                        .contentTransition(allowsMotion ? .numericText() : .identity)
                        .animation(allowsMotion ? .easeOut(duration: 0.16) : nil, value: monthTitle)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(DS.Palette.text1)
                        .frame(maxWidth: .infinity)
                    moveButton(1)
                    Button("今天") { selectDay(Date()) }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                }
                if mode == .timeline {
                    timeline
                } else {
                    calendarGrid
                }
                HStack(spacing: DS.Spacing.control) {
                    Label("专注", systemImage: "circle.fill").foregroundStyle(DS.Palette.active)
                    Label("考试", systemImage: "flag.fill").foregroundStyle(CalendarKind.exam.color)
                    Label("心情", systemImage: "heart.fill").foregroundStyle(DS.Palette.rust)
                    Label("日记", systemImage: "pencil").foregroundStyle(DS.Palette.accent)
                }
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
    }

    private func moveButton(_ delta: Int) -> some View {
        Button {
            let unit: Calendar.Component = mode == .week ? .weekOfYear : .month
            if let next = calendar.date(byAdding: unit, value: delta, to: selectedDay) { selectDay(next) }
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.weight(.semibold))
                .frame(width: 38, height: 38)
                .background(DS.Palette.raised, in: Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(DS.Palette.text2)
        .accessibilityLabel((delta < 0 ? "上" : "下") + (mode == .week ? "一周" : "个月"))
    }

    private var gridDates: [Date?] {
        if mode == .week, let start = calendar.dateInterval(of: .weekOfYear, for: selectedDay)?.start {
            return (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start) }
        }
        return monthCells
    }

    private var calendarGrid: some View {
        let cells = gridDates
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xxs), count: 7), spacing: DS.Spacing.xs) {
            ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { day in
                Text(day).font(.caption).foregroundStyle(DS.Palette.text3)
            }
            ForEach(cells.indices, id: \.self) { i in
                if let day = cells[i] { dayCell(day) }
                else { Color.clear.frame(height: 46) }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let key = EventDate.dayKey(day)
        let data = study.days[key] ?? CalendarDayInfo()
        let note = hidden ? nil : book.entries[key]
        let selected = key == selectedKey
        let exam = !data.exams.isEmpty || data.events.contains { $0.kind == "exam" }
        let shape = RoundedRectangle(cornerRadius: uiStyle == .bento ? 11 : 2, style: .continuous)
        let ink = selected ? DS.Palette.onAccent : DS.Palette.text1
        let heat = min(1, (data.minutes ?? 0) / 90)
        return Button {
            selectDay(day)
        } label: {
            VStack(spacing: DS.Spacing.xs) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.subheadline.monospacedDigit().weight(selected ? .bold : .medium))
                    .foregroundStyle(ink)
                HStack(spacing: DS.Spacing.xxs) {
                    if data.minutes != nil {
                        Circle().fill(selected ? ink : DS.Palette.active).frame(width: 5, height: 5)
                    }
                    if exam { Image(systemName: "flag.fill").foregroundStyle(selected ? ink : CalendarKind.exam.color) }
                    if data.reviews > 0 { Text(data.reviews > 9 ? "9+" : String(data.reviews)).foregroundStyle(selected ? ink : DS.Palette.danger) }
                    if data.events.contains(where:{ !$0.done && ($0.memoLevel ?? 0) > 0 }) {
                        Image(systemName:"bell.fill").foregroundStyle(selected ? ink : DS.Palette.brass)
                    }
                    if let mood = note?.moods.first {
                        let low = DiaryDay.choices.suffix(4).contains(mood)
                        Image(systemName: "heart.fill").foregroundStyle(selected ? ink : (low ? DS.Palette.rust : DS.Palette.success))
                    }
                    if note?.written == true { Image(systemName: "pencil").foregroundStyle(selected ? ink : DS.Palette.accent) }
                    if data.minutes == nil && !exam && data.total > 0 {
                        Circle().fill(selected ? ink : DS.Palette.text3).frame(width: 4, height: 4)
                    }
                }
                .font(.system(size: 7, weight: .bold))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .frame(height: 8)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(selected ? DS.Palette.accent : DS.Palette.active.opacity(0.025 + heat * 0.16), in: shape)
            .overlay {
                if !selected && calendar.isDateInToday(day) { shape.stroke(DS.Palette.accent, lineWidth: 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(key + (exam ? "，考试" : "") + (note?.written == true ? "，已写日记" : ""))
        .accessibilityValue(data.snapshot)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var timeline: some View {
        let dates = monthCells.compactMap { $0 }.filter { day in
            let key = EventDate.dayKey(day)
            return key == selectedKey || study.days[key]?.hasContent == true || book.entries[key] != nil
        }
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.sm) {
                    ForEach(dates, id: \.self) { date in
                        let key = EventDate.dayKey(date)
                        let data = study.days[key] ?? CalendarDayInfo()
                        let selected = selectedKey == key
                        Button { selectDay(date) } label: {
                            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                                Text(String(key.suffix(5))).font(.headline.monospacedDigit())
                                Text(data.exams.first ?? data.events.first?.title ?? data.tasks.first?.name ??
                                     (book.entries[key]?.written == true ? "日记" : "学习记录"))
                                    .font(.subheadline).lineLimit(1)
                                Text(data.snapshot).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(selected ? DS.Palette.onAccent : DS.Palette.text2)
                            .padding(DS.Spacing.md)
                            .frame(width: 174, alignment: .leading)
                            .background(selected ? DS.Palette.accent : DS.Palette.raised,
                                        in: RoundedRectangle(cornerRadius: DS.Layout.tile, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .id(key)
                    }
                }
            }
            .onChange(of: selectedKey, initial: true) { _, key in proxy.scrollTo(key, anchor: .center) }
        }
    }

    private var agendaCard: some View {
        DSCard(padding: DS.Layout.gutter) {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    Text(calendar.isDateInToday(selectedDay) ? "今天" : String(selectedKey.suffix(5)))
                        .font(.headline.monospacedDigit())
                    Text("\(info.total) 项").font(.caption).foregroundStyle(DS.Palette.text3)
                    Spacer()
                    Button("＋ 日程") { actionOwner = store.spaceID; editorPresented = true }
                        .buttonStyle(LSButtonStyle(compact: true))
                }
                if !info.hasContent {
                    Text("这天还没有安排").font(.subheadline).foregroundStyle(DS.Palette.text3)
                }
                ForEach(info.exams, id: \.self) { subject in
                    agendaRow("考试", subject, color: CalendarKind.exam.color, subtitle: "期末冲刺")
                }
                ForEach(info.events) { event in
                    eventRow(event)
                }
                ForEach(info.tasks, id: \.stableId) { task in
                    let done = store.status(for: task.id) == "done" || task.markedComplete
                    agendaRow("任务", task.name, color: DS.Palette.accent,
                              subtitle: [task.slot, task.time ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), done: done)
                }
                ForEach(info.records) { record in
                    agendaRow("记录", record.task, color: DS.Palette.active,
                              subtitle: String(format: "%.0f 分钟", record.minutes))
                }
                if info.minutes != nil { Text(info.snapshot).font(.caption).foregroundStyle(DS.Palette.text3) }
            }
            .foregroundStyle(DS.Palette.text1)
        }
    }

    private func agendaRow(_ kind: String, _ title: String, color: Color, subtitle: String, done: Bool = false) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Text(kind)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(color)
                .padding(.horizontal, DS.Spacing.tight)
                .padding(.vertical, DS.Spacing.xs)
                .background(color.opacity(0.12), in: Capsule())
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(title).font(.subheadline.weight(.medium)).strikethrough(done).lineLimit(2)
                if !subtitle.isEmpty { Text(subtitle).font(.caption).foregroundStyle(DS.Palette.text3) }
            }
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.control)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(DS.Palette.raised, in: RoundedRectangle(cornerRadius: uiStyle == .bento ? 14 : 2))
        .contentShape(Rectangle())
    }

    private func eventRow(_ event: CalendarEvent) -> some View {
        let kind = CalendarKind.of(event.kind)
        return HStack(spacing: DS.Spacing.xs) {
            Button { actionOwner = store.spaceID; editingEvent = event } label: {
                agendaRow(kind.title, event.title, color: kind.color,
                          subtitle: [event.timeText, event.subject].filter { !$0.isEmpty }.joined(separator: " · "),
                          done: event.done)
            }
            .accessibilityHint("编辑日程")
            Button { toggleDone(event) } label: {
                Image(systemName: event.done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(event.done ? DS.Palette.success : DS.Palette.text3)
                    .frame(width: 38, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(event.done ? "标为未完成" : "标为已完成")
            Button(role: .destructive) { actionOwner = store.spaceID; pendingDelete = event } label: {
                Image(systemName: "trash")
                    .foregroundStyle(DS.Palette.text3)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("删除日程")
        }
        .buttonStyle(.plain)
    }

    private var monthCells: [Date?] {
        let cal = calendar
        guard let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: selectedDay)),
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

    private func toggleDone(_ event: CalendarEvent) {
        var list = events
        guard let index = list.firstIndex(where: { $0.id == event.id }) else { return }
        list[index].done.toggle()
        if !CalendarData.save(list,to:store) { syncNote = "完成状态未保存，请重试。" }
    }
}

// MARK: - 新建 / 编辑

struct EventEditorSheet: View {
    let day: Date
    /// 传入已有事件时为编辑；为空是新建。
    let existing: CalendarEvent?
    var onSave: (CalendarEvent) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var kind: CalendarKind
    @State private var subject: String
    @State private var date: Date
    @State private var allDay: Bool
    @State private var time: Date
    @State private var remindMinutes: Int
    @State private var note: String

    private let subjects = ["语文", "数学", "英语", "物理", "化学", "地理", "其他"]
    private let remindOptions = [0, 10, 60, 1440]

    init(day: Date, existing: CalendarEvent? = nil, onSave: @escaping (CalendarEvent) -> Void) {
        self.day = day
        self.existing = existing
        self.onSave = onSave

        let baseDay = existing?.start ?? day
        let base = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: baseDay) ?? baseDay
        let subjectList = ["语文", "数学", "英语", "物理", "化学", "地理", "其他"]
        let subject = existing?.subject ?? ""
        _title = State(initialValue: existing?.title ?? "")
        _kind = State(initialValue: CalendarKind.of(existing?.kind ?? CalendarKind.task.rawValue))
        _subject = State(initialValue: subjectList.contains(subject) ? subject : "数学")
        _date = State(initialValue: baseDay)
        _allDay = State(initialValue: existing?.allDay ?? false)
        _time = State(initialValue: existing?.start ?? base)
        _remindMinutes = State(initialValue: existing?.remind.first ?? 10)
        _note = State(initialValue: existing?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    field("标题") {
                        TextField("例如：数学错题重做", text: $title)
                            .textFieldStyle(.plain)
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text1)
                            .padding(DS.Spacing.control)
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
                        .font(DS.Typography.caption)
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
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text2)
                            .padding(DS.Spacing.control)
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
                    .padding(.top, DS.Spacing.xs)
                }
                .padding(DS.Spacing.lg)
            }
            .background(DS.Palette.canvas)
            .scrollIndicators(.hidden)
            .navigationTitle(existing == nil ? "新建事件" : "编辑事件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .studyToneColorScheme()
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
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

        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let subjectValue = subject == "其他" ? "" : subject

        if var updated = existing {
            updated.title = trimmed
            updated.kind = kind.rawValue
            updated.subject = subjectValue
            updated.start = start
            updated.end = allDay ? nil : start.addingTimeInterval(3600)
            updated.allDay = allDay
            updated.remind = remindMinutes > 0 ? [remindMinutes] : []
            updated.note = trimmedNote
            onSave(updated)
        } else {
            let event = CalendarEvent.make(title: trimmed,
                                           kind: kind,
                                           subject: subjectValue,
                                           start: start,
                                           end: allDay ? nil : start.addingTimeInterval(3600),
                                           allDay: allDay,
                                           remind: remindMinutes > 0 ? [remindMinutes] : [],
                                           note: trimmedNote)
            onSave(event)
        }
        dismiss()
    }
}
