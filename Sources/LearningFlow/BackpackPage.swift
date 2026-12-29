import SwiftUI

// MARK: - 2 明日书包清单
//
// 按「明天的课、明天到期的任务、明天的考试」自动列书本文具，
// 再叠加用户自己维护的长期固定物品（水杯、校牌、雨伞等）。
// 勾选状态按天存主存档 `ios.backpack.<yyyy-MM-dd>`，固定物品存 `ios.backpack.fixed`。

struct BackpackFixedItem: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var note: String = ""
}

struct BackpackItem: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var category: String        // 固定 / 课程 / 任务 / 考试
    var detail: String
    var checked: Bool
}

enum BackpackPlanner {
    static let fixedKey = "ios.backpack.fixed"
    static let dayPrefix = "ios.backpack."

    static func plan(dayKey: String,
                     courses: [TimetableCourse],
                     tasks: [PlanTask],
                     exams: [CalendarEvent],
                     fixed: [BackpackFixedItem], calendarSubjects: [String] = []) -> [BackpackItem] {
        var items: [BackpackItem] = []
        var index: [String: Int] = [:]

        func add(_ name: String, category: String, detail: String) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if let existing = index[trimmed] {
                if !detail.isEmpty, !items[existing].detail.contains(detail) {
                    items[existing].detail = items[existing].detail.isEmpty
                        ? detail
                        : items[existing].detail + " · " + detail
                }
                return
            }
            index[trimmed] = items.count
            items.append(BackpackItem(id: UUID().uuidString,
                                      name: trimmed,
                                      category: category,
                                      detail: detail,
                                      checked: false))
        }

        for item in fixed {
            add(item.name, category: "固定", detail: item.note)
        }

        for subject in Set(calendarSubjects).sorted() where !subject.isEmpty {
            add(subject + "教材", category: "课程", detail: "日历课表")
        }
        let weekday = LFDate.weekday(ofDayKey: dayKey)
        for course in courses.filter({ $0.weekday == weekday }).sorted(by: { $0.startMinute < $1.startMinute }) {
            let detail = "\(course.timeText)" + (course.room.isEmpty ? "" : " · \(course.room)")
            add("\(course.subject)教材", category: "课程", detail: detail)
            add("\(course.subject)练习册", category: "课程", detail: detail)
            add("\(course.subject)笔记本", category: "课程", detail: detail)
        }

        for task in tasks {
            let type = task.type ?? ""
            let detail = "\(task.slot) · \(type.isEmpty ? "作业" : type)"
            if task.name.contains("卷") || task.name.contains("试卷") {
                add("试卷与答题卡", category: "任务", detail: detail)
            } else if task.name.contains("默写") || task.name.contains("听写") {
                add("默写本", category: "任务", detail: detail)
            } else if task.name.contains("单词") || task.name.contains("词汇") {
                add("单词本", category: "任务", detail: detail)
            } else {
                add("\(task.name)（书本 / 作业本）", category: "任务", detail: detail)
            }
        }

        if !exams.isEmpty {
            let names = exams.map(\.title).joined(separator: "、")
            add("准考证 / 学生证", category: "考试", detail: names)
            add("2B 铅笔", category: "考试", detail: names)
            add("黑色签字笔", category: "考试", detail: names)
            add("橡皮", category: "考试", detail: names)
            add("直尺 / 圆规", category: "考试", detail: names)
        }

        return items
    }

    /// 重新生成时保留同名物品的勾选状态。
    static func mergeChecked(new items: [BackpackItem],
                             previous: [BackpackItem]) -> [BackpackItem] {
        let old = Dictionary(previous.map { ($0.name, $0) }, uniquingKeysWith: { a, b in a.checked ? a : b })
        return items.map { item in
            var copy = item
            if let same = old[item.name] { copy.id = same.id }
            copy.checked = old[item.name]?.checked ?? false
            return copy
        }
    }
}

struct BackpackPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var fixedItems: [BackpackFixedItem] = []
    @State private var items: [BackpackItem] = []
    @State private var newFixed = ""
    @State private var loaded = false
    @State private var notice: String?

    @Environment(\.scenePhase) private var phase
    @State private var owner = ""
    @State private var today = WristEvent.dayKey(Date())
    @State private var selected = ""
    @State private var water = [String]()
    @State private var fixedDamaged = false
    @State private var dayDamaged = false
    @State private var fixedSource: [BackpackFixedItem]?
    @State private var daySource: [BackpackItem]?
    private var damaged: Bool { fixedDamaged || dayDamaged }
    private var matches: Bool { loaded && owner == store.spaceID && !owner.isEmpty }
    private var dayKey: String { selected.isEmpty ? today : selected }
    private var morning: String {
        let base=LFDate.date(fromDayKey:today) ?? Date()
        return WristEvent.dayKey(Calendar(identifier:.gregorian).date(byAdding:.day,value:1,to:base) ?? base)
    }
    private var waterKey: String { CampusWater.key(store.spaceFileToken,today) }
    private func readWater() {
        guard matches else { water=[];return }
        if let ids = CampusWater.list(waterKey) { water=ids }
        else { water=[]; notice="饮水记录无法读取，已保留本机数据。" }
    }
    private func drink(_ adding: Bool) {
        if today != WristEvent.dayKey(Date()) { refresh() }
        guard matches else { return }
        if !CampusWater.record(adding ? "ios."+UUID().uuidString : nil,key:waterKey) {
            notice="饮水记录未更改，请检查本机记录。"
        }
        readWater()
    }

    private var routine: some View {
        VStack(spacing:DS.Spacing.md) {
            Picker("出门日期",selection:Binding(get:{dayKey},set:{key in
                guard matches else { return }
                selected=key
                reloadDay()
            })) {
                Text("今天").tag(today)
                Text("明早").tag(morning)
            }
            .pickerStyle(.segmented)
            DSCard {
                HStack {
                    Label("今日 \(water.count) 杯",systemImage:"drop")
                    Spacer()
                    Button("撤一杯") { drink(false) }
                        .buttonStyle(LSButtonStyle(kind:.ghost,compact:true))
                        .disabled(!water.contains(where:{ $0.hasPrefix("ios.") }))
                    Button("＋ 饮水") { drink(true) }
                        .buttonStyle(LSButtonStyle(compact:true))
                }
            }
        }
        .disabled(!matches)
    }

    private var dayCourses: [TimetableCourse] {
        let weekday = LFDate.weekday(ofDayKey: dayKey)
        return (LFStorage.value([TimetableCourse].self, key: "ios.timetable", store: store) ?? [])
            .filter { $0.weekday == weekday }
    }

    private var dayTasks: [PlanTask] {
        guard let date = LFDate.date(fromDayKey: dayKey) else { return [] }
        return store.todayTasks(on: date)
    }

    private var dayExams: [CalendarEvent] {
        CalendarData.load(store).filter {
            $0.kind == CalendarKind.exam.rawValue && EventDate.dayKey($0.start) == dayKey
        }
    }

    private var packedCount: Int { items.filter(\.checked).count }

    var body: some View {
        LSPage(no: "LF-02", en: "BACKPACK",
               title: "出门自检",
               subtitle: "06:35 · 书包与饮水",
               sideTop: shortDate(dayKey),
               sideBottom: "\(packedCount)/\(items.count)") {

            routine
            if let notice {
                Text(notice)
                    .font(DS.Typography.label)
                    .foregroundStyle(notice.hasPrefix("已更新") ? DS.Palette.success : DS.Palette.warning)
            }
            progressCard

            if items.isEmpty {
                EmptyStateView(icon: "bag",
                               title: "还没有清单",
                               message: "先在「空课表调度」导入课表，或在计划里添加当天的任务，再回来生成。")
            } else {
                ForEach(groupedCategories, id: \.self) { category in
                    categoryCard(category)
                }
            }

            fixedCard.disabled(!matches || fixedDamaged)

            HStack(spacing: DS.Spacing.sm) {
                Button {
                    generate()
                } label: {
                    Text(items.isEmpty ? "生成清单" : "按最新课表重新生成")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(!matches || damaged)
            }


            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("生成口径")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("按课程、任务和考试整理材料，重新生成会保留同名物品的勾选。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onAppear { refresh() }
        .onChange(of:store.spaceID) { _,_ in refresh() }
        .onChange(of:phase) { _,p in if p == .active { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for:WristData.received)) { event in
            if event.object as? String == store.spaceID { refresh() }
        }
    }

    private var progressCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: dayKey == today ? "今天 · 06:35" : "明早 · 06:35", tag: shortDate(dayKey))
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                    Text("\(packedCount)")
                        .font(DS.Typography.numeric)
                        .foregroundStyle(DS.Palette.accent)
                    Text("/ \(items.count) 已装")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                    Spacer()
                    Text("还差 \(max(0, items.count - packedCount)) 项")
                        .font(DS.Typography.label)
                        .foregroundStyle(packedCount == items.count && !items.isEmpty
                                         ? DS.Palette.success : DS.Palette.warning)
                }
                Button("全部带齐") { checkAll() }
                .buttonStyle(LSButtonStyle(kind:.ghost,compact:true))
                .disabled(!matches || items.isEmpty || packedCount==items.count || dayDamaged)
                LSProgressBar(value: items.isEmpty ? 0 : Double(packedCount) / Double(items.count))
                HStack(spacing: DS.Spacing.tight) {
                    Chip(text: "\(dayCourses.count) 节课")
                    Chip(text: "\(dayTasks.count) 项任务")
                    Chip(text: "\(dayExams.count) 场考试",
                         tint: dayExams.isEmpty ? DS.Palette.text3 : DS.Palette.warning)
                }
            }
        }
    }

    private var groupedCategories: [String] {
        ["考试", "课程", "任务", "固定", "其它"].filter { category in
            items.contains { $0.category == category }
        }
    }

    private func categoryCard(_ category: String) -> some View {
        let rows = items.filter { $0.category == category }
        return DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DS.Spacing.tight) {
                    Text(category)
                        .font(DS.Typography.label)
                        .tracking(1.6)
                        .foregroundStyle(category == "考试" ? DS.Palette.warning : DS.Palette.text4)
                    Rectangle()
                        .fill(DS.Palette.separator)
                        .frame(height: 1)
                    Text("\(rows.count)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                .padding(.bottom, DS.Spacing.xs)

                ForEach(rows) { item in
                    Button {
                        toggle(item)
                    } label: {
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            LSTaskTick(state: item.checked ? .done : .todo)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(item.name)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(item.checked ? DS.Palette.text4 : DS.Palette.text1)
                                    .strikethrough(item.checked)
                                    .multilineTextAlignment(.leading)
                                if !item.detail.isEmpty {
                                    Text(item.detail)
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text5)
                                        .lineLimit(2)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, DS.Spacing.sm)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var fixedCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "FIXED / 长期固定物品", tag: "\(fixedItems.count)")
                if fixedItems.isEmpty {
                    Text("把每天都带的东西加进来，之后每次生成都会自动带上。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                } else {
                    ForEach(fixedItems) { item in
                        HStack(spacing: DS.Spacing.sm) {
                            Image(systemName: "pin")
                                .font(DS.Typography.micro)
                                .foregroundStyle(DS.Palette.text4)
                            Text(item.name)
                                .font(DS.Typography.body)
                                .foregroundStyle(DS.Palette.text2)
                            if !item.note.isEmpty {
                                Text(item.note)
                                    .font(DS.Typography.tag)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            Spacer()
                            Button {
                                saveFixed(fixedItems.filter { $0.id != item.id })
                            } label: {
                                Image(systemName: "xmark")
                                    .font(DS.Typography.micro.weight(.bold))
                                    .foregroundStyle(DS.Palette.text5)
                                    .frame(width: 26, height: 26)
                            }
                            .buttonStyle(.plain)
                        }
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }

                HStack(spacing: DS.Spacing.tight) {
                    TextField("例如：水杯 / 校牌 / 雨伞", text: $newFixed)
                        .textFieldStyle(.plain)
                        .font(DS.Typography.small)
                        .padding(DS.Spacing.sm)
                        .background(DS.Palette.card3.opacity(0.4))
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                    Button {
                        addFixed()
                    } label: {
                        Text("加入")
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                    .disabled(newFixed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                HStack(spacing: DS.Spacing.xs) {
                    ForEach(["水杯", "校牌", "雨伞", "纸巾"], id: \.self) { name in
                        Button {
                            addFixed(name)
                        } label: {
                            Chip(text: "+ " + name, tint: DS.Palette.text4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func dayIsCurrent() -> Bool {
        guard matches else { return false }
        guard today == WristEvent.dayKey(Date()) else {
            refresh()
            notice = "日期已更新，请核对后再操作。"
            return false
        }
        return !dayDamaged
    }

    private func toggle(_ item: BackpackItem) {
        guard dayIsCurrent(), let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var next = items
        next[index].checked.toggle()
        persist(day: next)
    }

    private func checkAll() {
        guard dayIsCurrent(), !items.isEmpty else { return }
        var next = items
        for i in next.indices { next[i].checked = true }
        persist(day: next)
    }

    private func addFixed(_ name: String? = nil) {
        guard matches && !fixedDamaged else { return }
        let text = (name ?? newFixed).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard !fixedItems.contains(where: { $0.name == text }) else {
            notice = "固定清单里已有这件物品。"
            return
        }
        if saveFixed(fixedItems + [BackpackFixedItem(name: text)]), name == nil { newFixed = "" }
    }

    @discardableResult
    private func saveFixed(_ next: [BackpackFixedItem]) -> Bool {
        guard matches && !fixedDamaged else { return false }
        if today != WristEvent.dayKey(Date()) { refresh() }
        // 当天的档案损坏时，只保存健康的固定清单。
        return persist(day: dayDamaged ? nil : plannedItems(fixed: next), fixed: next)
    }

    private func refresh() {
        let now = WristEvent.dayKey(Date())
        if !loaded || owner != store.spaceID {
            loaded = false
            owner = store.spaceID
            fixedItems=[]; items=[]; newFixed=""; notice=nil; water=[]
            fixedSource=nil; daySource=nil; fixedDamaged=false; dayDamaged=false
            guard !owner.isEmpty else { return }
            today=now
            selected=Calendar(identifier:.gregorian).component(.hour,from:Date()) >= 17 ? morning : today
            loaded=true
            loadFixed()
            reloadDay()
        } else if today != now {
            today=now
            selected=now
            reloadDay()
        }
        readWater()
    }

    private func loadFixed() {
        do {
            fixedSource = try readList(BackpackFixedItem.self, key: BackpackPlanner.fixedKey)
            fixedItems = fixedSource ?? ["校园卡","水杯","眼镜","雨伞","A4 任务单（如已打印）"].map { BackpackFixedItem(name:$0) }
            fixedDamaged = false
        } catch {
            fixedSource = nil
            fixedItems = []
            fixedDamaged = true
        }
    }

    private func reloadDay() {
        guard matches else { return }
        dayDamaged = false
        notice = fixedDamaged ? "固定清单无法读取，已保留原记录。" : nil
        do {
            daySource = try readList(BackpackItem.self, key: BackpackPlanner.dayPrefix + dayKey)
            items = daySource ?? []
        } catch {
            daySource = nil
            items = []
            dayDamaged = true
            notice = "这一天的清单无法读取，已保留原记录。"
            return
        }
        // 固定清单异常时不重建健康的当日清单，旧勾选仍可单独查看和保存。
        if !fixedDamaged { items = plannedItems(fixed: fixedItems) }
    }

    private func readList<T: Decodable & Identifiable>(_ type: T.Type, key: String) throws -> [T]? {
        guard store.rawValue(forKey: key) != nil else { return nil }
        guard let rows = LFStorage.value([T].self, key: key, store: store),
              Set(rows.map(\.id)).count == rows.count else { throw LocalStore.StudyChangeError.invalid }
        return rows
    }

    private func plannedItems(fixed: [BackpackFixedItem]) -> [BackpackItem] {
        let subjects = CalendarData.load(store).compactMap { e -> String? in
            guard e.kind == CalendarKind.course.rawValue, EventDate.dayKey(e.start) == dayKey else { return nil }
            if !e.subject.isEmpty && e.subject != "其他" { return e.subject }
            return ["语文","数学","英语","物理","化学","地理","历史","生物","政治"].first { e.title.contains($0) }
        }
        var next = BackpackPlanner.plan(dayKey: dayKey, courses: dayCourses, tasks: dayTasks,
                                        exams: dayExams, fixed: fixed, calendarSubjects: subjects)
        let extra = TopicLab.lines(store,key:TopicLab.bagKey,date:dayKey)
        for name in extra where !next.contains(where: { $0.name == name }) {
            next.append(BackpackItem(id:"carry."+name,name:name,category:"任务",detail:"出门前核对",checked:false))
        }
        return BackpackPlanner.mergeChecked(new: next, previous: items)
    }

    private func generate() {
        guard dayIsCurrent(), !fixedDamaged else { return }
        if persist(day: plannedItems(fixed: fixedItems)) {
            notice = "已更新 \(items.count) 项，保留原勾选。"
        }
    }

    // 只有持久化成功后才更新勾选和输入框。比较本页读过的两份数据，避免覆盖后台同步的更新。
    @discardableResult
    private func persist(day: [BackpackItem]?, fixed: [BackpackFixedItem]? = nil) -> Bool {
        guard matches, day == nil || !dayDamaged, fixed == nil || !fixedDamaged else { return false }
        let dateKey = BackpackPlanner.dayPrefix + dayKey
        do {
            var changes: [String: Any] = [:]
            if !fixedDamaged {
                guard try readList(BackpackFixedItem.self, key: BackpackPlanner.fixedKey) == fixedSource
                else { throw LocalStore.StudyChangeError.stale }
            }
            if let fixed { changes[BackpackPlanner.fixedKey] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(fixed)) }
            if let day {
                guard try readList(BackpackItem.self, key: dateKey) == daySource else { throw LocalStore.StudyChangeError.stale }
                changes[dateKey] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(day))
            }
            guard !changes.isEmpty else { return false }
            try store.commitStudyEdit(owner: owner, version: store.dataVersion, keys: Set(changes.keys)) { root in
                for (key, value) in changes { root[key] = value }
            }
            if let day { items = day; daySource = day }
            if let fixed { fixedItems = fixed; fixedSource = fixed }
            if !damaged { notice = nil }
            return true
        } catch LocalStore.StudyChangeError.storage {
            notice = "未保存，请检查本机可用空间后重试。"
        } catch {
            loadFixed()
            reloadDay()
            if !damaged { notice = "清单已更新，请核对后重试。" }
        }
        return false
    }

    private func shortDate(_ key: String) -> String {
        guard let date = LFDate.date(fromDayKey: key) else { return key }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM.dd EEE"
        return formatter.string(from: date)
    }
}