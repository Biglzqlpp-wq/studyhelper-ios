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
                     fixed: [BackpackFixedItem]) -> [BackpackItem] {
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
        let checkedNames = Set(previous.filter(\.checked).map(\.name))
        return items.map { item in
            var copy = item
            copy.checked = checkedNames.contains(item.name)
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

    private var tomorrowKey: String { LFDate.dayKey(offset: 1) }
    private var todayKey: String { LFDate.dayKey() }

    private var tomorrowCourses: [TimetableCourse] {
        let weekday = LFDate.weekday(ofDayKey: tomorrowKey)
        return (LFStorage.value([TimetableCourse].self, key: "ios.timetable", store: store) ?? [])
            .filter { $0.weekday == weekday }
    }

    private var tomorrowTasks: [PlanTask] {
        guard let date = LFDate.date(fromDayKey: tomorrowKey) else { return [] }
        return store.tasks(onTaskDate: TaskDate.taskKey(for: date))
    }

    private var tomorrowExams: [CalendarEvent] {
        CalendarData.load(store).filter {
            $0.kind == CalendarKind.exam.rawValue && EventDate.dayKey($0.start) == tomorrowKey
        }
    }

    private var packedCount: Int { items.filter(\.checked).count }

    var body: some View {
        LSPage(no: "LF-02", en: "BACKPACK",
               title: "明日书包",
               subtitle: "按明天课程、任务与考试自动列清单。",
               sideTop: shortDate(tomorrowKey),
               sideBottom: "\(packedCount)/\(items.count)") {

            progressCard

            if items.isEmpty {
                EmptyStateView(icon: "bag",
                               title: "明天还没有清单",
                               message: "先在「空课表调度」导入课表，或在计划里添加明天的任务，再回来生成。")
            } else {
                ForEach(groupedCategories, id: \.self) { category in
                    categoryCard(category)
                }
            }

            fixedCard

            HStack(spacing: 8) {
                Button {
                    generate()
                } label: {
                    Text(items.isEmpty ? "生成明日清单" : "按最新课表重新生成")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
            }

            if let notice {
                Text(notice)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.success)
            }

            DSCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("生成口径")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("明天有课的科目会带教材、练习册与笔记本；明天的任务按「卷 / 默写 / 单词 / 其它」映射到对应材料；有考试时追加准考证与标准文具。重新生成不会清掉已勾选项。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onAppear { loadIfNeeded() }
    }

    private var progressCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: 9) {
                LSCardHeader(kicker: "TOMORROW / 明天", tag: shortDate(tomorrowKey))
                HStack(alignment: .firstTextBaseline, spacing: 5) {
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
                LSProgressBar(value: items.isEmpty ? 0 : Double(packedCount) / Double(items.count))
                HStack(spacing: 6) {
                    Chip(text: "\(tomorrowCourses.count) 节课")
                    Chip(text: "\(tomorrowTasks.count) 项任务")
                    Chip(text: "\(tomorrowExams.count) 场考试",
                         tint: tomorrowExams.isEmpty ? DS.Palette.text3 : DS.Palette.warning)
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
        return DSCard(padding: 12) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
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
                .padding(.bottom, 4)

                ForEach(rows) { item in
                    Button {
                        toggle(item)
                    } label: {
                        HStack(alignment: .top, spacing: 9) {
                            LSTaskTick(state: item.checked ? .done : .todo)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 3) {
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
                        .padding(.vertical, 8)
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
            VStack(alignment: .leading, spacing: 9) {
                LSCardHeader(kicker: "FIXED / 长期固定物品", tag: "\(fixedItems.count)")
                if fixedItems.isEmpty {
                    Text("把每天都带的东西加进来，之后每次生成都会自动带上。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                } else {
                    ForEach(fixedItems) { item in
                        HStack(spacing: 8) {
                            Image(systemName: "pin")
                                .font(.system(size: 9))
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
                                fixedItems.removeAll { $0.id == item.id }
                                saveFixed()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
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

                HStack(spacing: 7) {
                    TextField("例如：水杯 / 校牌 / 雨伞", text: $newFixed)
                        .textFieldStyle(.plain)
                        .font(DS.Typography.small)
                        .padding(8)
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

                HStack(spacing: 5) {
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

    private func toggle(_ item: BackpackItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].checked.toggle()
        saveDay()
    }

    private func addFixed(_ name: String? = nil) {
        let text = (name ?? newFixed).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard !fixedItems.contains(where: { $0.name == text }) else {
            newFixed = ""
            return
        }
        fixedItems.append(BackpackFixedItem(name: text))
        newFixed = ""
        saveFixed()
        regenerateKeepingChecked()
    }

    private func saveFixed() {
        LFStorage.save(fixedItems, key: BackpackPlanner.fixedKey, store: store)
        regenerateKeepingChecked()
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        fixedItems = LFStorage.value([BackpackFixedItem].self,
                                     key: BackpackPlanner.fixedKey,
                                     store: store) ?? []
        let key = BackpackPlanner.dayPrefix + tomorrowKey
        if let saved = LFStorage.value([BackpackItem].self, key: key, store: store) {
            items = saved
        }
        if items.isEmpty {
            generate(keepChecked: false)
        }
    }

    private func generate(keepChecked: Bool = true) {
        let previous = keepChecked ? items : []
        var plan = BackpackPlanner.plan(dayKey: tomorrowKey,
                                        courses: LFStorage.value([TimetableCourse].self,
                                                                 key: "ios.timetable",
                                                                 store: store) ?? [],
                                        tasks: tomorrowTasks,
                                        exams: tomorrowExams,
                                        fixed: fixedItems)
        plan = BackpackPlanner.mergeChecked(new: plan, previous: previous)
        items = plan
        saveDay()
        notice = plan.isEmpty
            ? "明天的课表、任务与考试都是空的；先添加固定物品也能生成清单。"
            : "已生成 \(plan.count) 项，勾选状态已保留。"
    }

    private func regenerateKeepingChecked() {
        guard loaded, !items.isEmpty || !fixedItems.isEmpty else { return }
        generate(keepChecked: true)
    }

    private func saveDay() {
        LFStorage.save(items, key: BackpackPlanner.dayPrefix + tomorrowKey, store: store)
    }

    private func shortDate(_ key: String) -> String {
        guard let date = LFDate.date(fromDayKey: key) else { return key }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM.dd EEE"
        return formatter.string(from: date)
    }
}