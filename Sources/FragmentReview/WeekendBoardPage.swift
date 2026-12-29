import SwiftUI

// MARK: - 4 周末学习日程看板
//
// 全部复用现有数据：
// - 今天要打印的卷子：计划里名称 / 类型带「卷 / 试卷 / 真题 / 模拟」的任务；
// - 薄弱专题：知识掌握度 v=1，加上未掌握错题的考点；
// - 周末日程：本周六、周日的计划任务与完成状态。
// 勾选状态写本机主存档，桌面小组件读同一份 WidgetSnapshot。

struct WeekendPrintSheet: Identifiable, Hashable {
    let id: String
    let title: String
    let type: String
    let time: String
    var done: Bool
}

struct WeekendWeakTopic: Identifiable, Hashable {
    let id: String
    let subject: String
    let name: String
    let chapter: String
    let source: String
    /// 0 = 掌握度薄弱，1 = 错题未清。
    let level: Int
    var done: Bool
}

struct WeekendTaskRow: Identifiable, Hashable {
    let id: String
    let dayLabel: String
    let slot: String
    let name: String
    let time: String
    let minutes: Int?
    var done: Bool
}

struct WeekendBoardModel {
    var printSheets: [WeekendPrintSheet] = []
    var weakTopics: [WeekendWeakTopic] = []
    var weekendTasks: [WeekendTaskRow] = []
    var weekendLabel: String = ""
    var todayLabel: String = ""

    var pendingPrintCount: Int { printSheets.filter { !$0.done }.count }
    var pendingWeakCount: Int { weakTopics.filter { !$0.done }.count }
    var weekendDoneCount: Int { weekendTasks.filter(\.done).count }

    static let empty = WeekendBoardModel()
}

struct WeekendBoardMarks: Codable {
    var printed: [String] = []
    var weakDone: [String] = []
}

@MainActor
enum WeekendBoardMarksStore {
    static let key = "ios.weekend.board.v1"

    static func load(store: LocalStore) -> WeekendBoardMarks {
        LFStorage.value(WeekendBoardMarks.self, key: key, store: store) ?? WeekendBoardMarks()
    }

    static func save(_ marks: WeekendBoardMarks, store: LocalStore) {
        var next = marks
        if next.printed.count > 200 { next.printed = Array(next.printed.suffix(200)) }
        if next.weakDone.count > 200 { next.weakDone = Array(next.weakDone.suffix(200)) }
        LFStorage.save(next, key: key, store: store)
    }

    static func togglePrinted(_ id: String, store: LocalStore) {
        var marks = load(store: store)
        if let index = marks.printed.firstIndex(of: id) {
            marks.printed.remove(at: index)
        } else {
            marks.printed.append(id)
        }
        save(marks, store: store)
    }

    static func toggleWeak(_ id: String, store: LocalStore) {
        var marks = load(store: store)
        if let index = marks.weakDone.firstIndex(of: id) {
            marks.weakDone.remove(at: index)
        } else {
            marks.weakDone.append(id)
        }
        save(marks, store: store)
    }
}

@MainActor
enum WeekendBoardBuilder {
    static func build(store: LocalStore) -> WeekendBoardModel {
        let marks = WeekendBoardMarksStore.load(store: store)
        let todayTasks = store.todayTasks()
        let printSheets = todayTasks
            .filter(isPaper)
            .map { task in
                WeekendPrintSheet(id: task.id,
                                  title: task.name,
                                  type: task.type ?? "试卷",
                                  time: task.time ?? task.slot,
                                  done: store.status(for: task.id) == "done"
                                      || marks.printed.contains(task.id))
            }

        let weekendStart = FragmentDay.weekendStart()
        let saturday = TaskDate.taskKey(for: weekendStart)
        let sunday = TaskDate.taskKey(for: FragmentDay.offset(1, from: weekendStart))
        let slots = ["上午", "下午", "晚上"]
        var rows: [WeekendTaskRow] = []
        for (key, label) in [(saturday, "周六"), (sunday, "周日")] {
            let tasks = store.tasks(onTaskDate: key).sorted { left, right in
                let l = slots.firstIndex(of: left.slot) ?? 99
                let r = slots.firstIndex(of: right.slot) ?? 99
                if l == r { return (left.time ?? "") < (right.time ?? "") }
                return l < r
            }
            rows.append(contentsOf: tasks.map { task in
                WeekendTaskRow(id: task.id,
                               dayLabel: label,
                               slot: task.slot,
                               name: task.name,
                               time: task.time ?? "",
                               minutes: task.plannedMinutes,
                               done: store.status(for: task.id) == "done")
            })
        }

        let weak = weakTopics(store: store, marks: marks)
        return WeekendBoardModel(printSheets: printSheets,
                                 weakTopics: weak,
                                 weekendTasks: rows,
                                 weekendLabel: "\(saturday) - \(sunday)",
                                 todayLabel: todayKey())
    }

    static func isPaper(_ task: PlanTask) -> Bool {
        let text = task.name + " " + (task.type ?? "")
        return ["试卷", "真题", "模拟", "套卷", "卷"].contains { text.contains($0) }
    }

    private static func todayKey() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M 月 d 日"
        return formatter.string(from: Date())
    }

    private static func weakTopics(store: LocalStore, marks: WeekendBoardMarks) -> [WeekendWeakTopic] {
        var rows: [WeekendWeakTopic] = []
        var seen = Set<String>()

        func append(subject: String, name: String, chapter: String, source: String, level: Int) {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty, trimmedName != "未归类" else { return }
            let key = subject + "|" + trimmedName
            guard seen.insert(key).inserted else { return }
            let id = "weak:" + key
            rows.append(WeekendWeakTopic(id: id,
                                         subject: subject,
                                         name: trimmedName,
                                         chapter: chapter,
                                         source: source,
                                         level: level,
                                         done: marks.weakDone.contains(id)))
        }

        let cache: KnowledgeCachePayload? = LFStorage.value(KnowledgeCachePayload.self,
                                                            key: "ios.knowledge.points",
                                                            store: store)
        let mastery: KnowledgeMasteryPayload? = LFStorage.value(KnowledgeMasteryPayload.self,
                                                               key: "ios.knowledge.mastery",
                                                               store: store)
        let masteryMap = mastery?.map ?? [:]
        if let cache {
            for subject in cache.subjects.keys.sorted() {
                for point in cache.subjects[subject] ?? [] {
                    let code = KnowledgeSubject(rawValue: subject)?.serverCode ?? subject
                    let key = point.id.contains(":") ? point.id : "\(code):\(point.id)"
                    guard masteryMap[key]?.v == KnowledgeMasteryLevel.weak.rawValue else { continue }
                    append(subject: subject,
                           name: point.name,
                           chapter: point.chapterName,
                           source: "掌握度薄弱",
                           level: 0)
                }
            }
        }

        for record in ExamMistakeStore.records(from: store) where !record.mastered {
            append(subject: record.subjectText,
                   name: record.pointText,
                   chapter: record.paperTitle.isEmpty ? "错题本" : record.paperTitle,
                   source: "错题未清",
                   level: 1)
        }

        return Array(rows.sorted { left, right in
            if left.level != right.level { return left.level < right.level }
            if left.subject != right.subject { return left.subject < right.subject }
            return left.name < right.name
        }.prefix(12))
    }
}

struct WeekendBoardPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var model = WeekendBoardModel.empty

    var body: some View {
        LSPage(no: "FR-04", en: "WEEKEND",
               title: "周末学习看板",
               subtitle: "今天要打印哪几张卷子，还有哪些薄弱专题没刷完。",
               sideTop: model.weekendLabel.isEmpty ? "本周末" : model.weekendLabel,
               sideBottom: "周末 \(model.weekendDoneCount)/\(model.weekendTasks.count)") {

            printCard
            weakCard
            scheduleCard

            DSCard {
                Text("桌面小组件读同一份摘要：待打印卷子、未刷完的薄弱专题和周末日程进度。勾选后会立即刷新小组件，不需要再进设置。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
            }
        }
        .onAppear(perform: reload)
    }

    private var printCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack {
                    LSCardHeader(kicker: "PRINT / 今日打印",
                                 tag: model.printSheets.isEmpty ? "无" : "\(model.pendingPrintCount) 张待打")
                    Spacer()
                    Text(model.todayLabel)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                if model.printSheets.isEmpty {
                    Text("今天的计划里没有带「卷 / 试卷 / 真题 / 模拟」的任务。需要打印时，先在计划里添加一条，看板会自动列出来。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    ForEach(model.printSheets) { sheet in
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            Button {
                                WeekendBoardMarksStore.togglePrinted(sheet.id, store: store)
                                reload()
                            } label: {
                                Image(systemName: sheet.done ? "checkmark.square.fill" : "square")
                                    .font(DS.Typography.body)
                                    .foregroundStyle(sheet.done ? DS.Palette.success : DS.Palette.text4)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(sheet.title)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(sheet.done ? DS.Palette.text5 : DS.Palette.text2)
                                    .strikethrough(sheet.done)
                                    .lineLimit(2)
                                Text("\(sheet.type) · \(sheet.time)")
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, DS.Spacing.tight)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private var weakCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "WEAK / 薄弱专题",
                             tag: model.weakTopics.isEmpty ? "无" : "\(model.pendingWeakCount) 个未完成")
                if model.weakTopics.isEmpty {
                    Text("还没有薄弱专题数据。连上电脑端同步一次知识掌握度，或先把错题记进错题本。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    ForEach(model.weakTopics) { topic in
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            Button {
                                WeekendBoardMarksStore.toggleWeak(topic.id, store: store)
                                reload()
                            } label: {
                                Image(systemName: topic.done ? "checkmark.circle.fill" : "circle")
                                    .font(DS.Typography.body)
                                    .foregroundStyle(topic.done ? DS.Palette.success : DS.Palette.text4)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text("\(topic.subject) · \(topic.name)")
                                    .font(DS.Typography.body)
                                    .foregroundStyle(topic.done ? DS.Palette.text5 : DS.Palette.text2)
                                    .strikethrough(topic.done)
                                    .lineLimit(2)
                                HStack(spacing: DS.Spacing.tight) {
                                    Text(topic.chapter)
                                    Text(topic.source)
                                        .foregroundStyle(topic.level == 0 ? DS.Palette.warning : DS.Palette.accent)
                                }
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, DS.Spacing.tight)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private var scheduleCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "WEEKEND / 周末日程",
                             tag: "\(model.weekendDoneCount)/\(model.weekendTasks.count)")
                if model.weekendTasks.isEmpty {
                    Text("本周末还没有排任务。去「计划」里加两天的任务，看板会按上午 / 下午 / 晚上自动排好。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                } else {
                    ForEach(model.weekendTasks) { row in
                        HStack(alignment: .top, spacing: DS.Spacing.sm) {
                            Button {
                                toggleTask(row)
                            } label: {
                                Image(systemName: row.done ? "checkmark.square.fill" : "square")
                                    .font(DS.Typography.body)
                                    .foregroundStyle(row.done ? DS.Palette.success : DS.Palette.text4)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                                Text(row.name)
                                    .font(DS.Typography.body)
                                    .foregroundStyle(row.done ? DS.Palette.text5 : DS.Palette.text2)
                                    .strikethrough(row.done)
                                    .lineLimit(2)
                                Text(metaText(row))
                                    .font(DS.Typography.label)
                                    .foregroundStyle(DS.Palette.text5)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, DS.Spacing.tight)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(DS.Palette.separator).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func metaText(_ row: WeekendTaskRow) -> String {
        var parts = [row.dayLabel, row.slot]
        if !row.time.isEmpty { parts.append(row.time) }
        if let minutes = row.minutes, minutes > 0 { parts.append("\(minutes) 分钟") }
        return parts.joined(separator: " · ")
    }

    private func toggleTask(_ row: WeekendTaskRow) {
        let timer = store.timer(for: row.id)
        store.writeTimer(id: row.id,
                         status: row.done ? "todo" : "done",
                         elapsedMs: timer.elapsedMs,
                         lastStart: nil)
        reload()
    }

    private func reload() {
        model = WeekendBoardBuilder.build(store: store)
    }
}