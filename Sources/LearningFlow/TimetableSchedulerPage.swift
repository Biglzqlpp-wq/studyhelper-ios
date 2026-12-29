import SwiftUI

// MARK: - 1 空课表与碎片时间调度器
//
// 课表按周一到周日存在主存档 `ios.timetable`；页面支持粘贴导入与手动添加。
// 调度器只做一件事：把今天的课表切成空档，再把今天的待办按 10 / 20 / 30 分钟
// 塞进空档；空档还有余量时给一条碎片建议（午休前优先背词或一道小题）。

struct TimetableCourse: Codable, Identifiable, Hashable {
    var id: String
    var weekday: Int          // 1 周一 … 7 周日
    var startMinute: Int
    var endMinute: Int
    var subject: String
    var title: String
    var room: String

    init(id: String = UUID().uuidString,
         weekday: Int,
         startMinute: Int,
         endMinute: Int,
         subject: String,
         title: String = "",
         room: String = "") {
        self.id = id
        self.weekday = weekday
        self.startMinute = startMinute
        self.endMinute = max(startMinute + 5, endMinute)
        self.subject = subject
        self.title = title
        self.room = room
    }

    enum CodingKeys: String, CodingKey {
        case id, weekday, startMinute, endMinute, subject, title, room
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        weekday = min(7, max(1, (try? c.decodeIfPresent(Int.self, forKey: .weekday)) ?? 1))
        startMinute = (try? c.decodeIfPresent(Int.self, forKey: .startMinute)) ?? 8 * 60
        endMinute = max(startMinute + 5,
                        (try? c.decodeIfPresent(Int.self, forKey: .endMinute)) ?? startMinute + 45)
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? "课程"
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        room = (try? c.decodeIfPresent(String.self, forKey: .room)) ?? ""
    }

    var timeText: String {
        "\(LFDate.timeText(startMinute))–\(LFDate.timeText(endMinute))"
    }

    var displayTitle: String {
        title.isEmpty ? subject : title
    }
}

enum TimetableParser {
    private static let subjects = ["语文", "数学", "英语", "物理", "化学", "生物", "地理", "政治", "历史"]

    private static let weekdayMap: [String: Int] = [
        "周一": 1, "星期一": 1, "礼拜一": 1, "mon": 1,
        "周二": 2, "星期二": 2, "礼拜二": 2, "tue": 2,
        "周三": 3, "星期三": 3, "礼拜三": 3, "wed": 3,
        "周四": 4, "星期四": 4, "礼拜四": 4, "thu": 4,
        "周五": 5, "星期五": 5, "礼拜五": 5, "fri": 5,
        "周六": 6, "星期六": 6, "礼拜六": 6, "sat": 6,
        "周日": 7, "周天": 7, "星期日": 7, "星期天": 7, "礼拜日": 7, "sun": 7
    ]

    /// 支持三类常见写法：
    /// - 周一 08:00-08:45 数学
    /// - 周一|08:00|08:45|数学|教室
    /// - 1 08:00 08:45 数学
    static func parse(_ text: String) -> [TimetableCourse] {
        var result: [TimetableCourse] = []
        var seen: Set<String> = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine
                .replacingOccurrences(of: "，", with: ",")
                .replacingOccurrences(of: "；", with: ";")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard let times = timeRange(in: line) else { continue }
            guard let weekday = weekday(in: line) else { continue }

            let subject = subjects.first { line.contains($0) } ?? "课程"
            var tail = line
            for token in weekdayTokens(weekday) {
                tail = tail.replacingOccurrences(of: token, with: " ")
            }
            tail = tail.replacingOccurrences(of: times.raw, with: " ")
            tail = tail.replacingOccurrences(of: subject, with: " ")
            let pieces = tail
                .split(whereSeparator: { "|,;、 \t".contains($0) })
                .map(String.init)
                .filter { !$0.isEmpty }
            let roomParts = pieces.filter {
                $0.contains("楼") || $0.contains("室") || $0.contains("教室")
                    || $0.allSatisfy(\.isNumber)
            }
            let room = roomParts.joined(separator: " ")
            let title = pieces.first { !roomParts.contains($0) } ?? ""

            let course = TimetableCourse(weekday: weekday,
                                         startMinute: times.start,
                                         endMinute: times.end,
                                         subject: subject,
                                         title: title,
                                         room: room)
            let key = "\(weekday)|\(times.start)|\(subject)"
            if seen.insert(key).inserted { result.append(course) }
        }
        return result
    }

    private static func weekdayTokens(_ weekday: Int) -> [String] {
        weekdayMap.filter { $0.value == weekday }.map(\.key)
    }

    private static func weekday(in line: String) -> Int? {
        let lower = line.lowercased()
        for (token, value) in weekdayMap where lower.contains(token) {
            return value
        }
        // 纯数字开头：1 08:00 08:45 数学
        let first = line.split(whereSeparator: { "|,; \t".contains($0) }).first.map(String.init) ?? ""
        if let value = Int(first), (1...7).contains(value) { return value }
        return nil
    }

    private static func timeRange(in line: String) -> (start: Int, end: Int, raw: String)? {
        let pattern = #"(\d{1,2}\s*[:：]\s*\d{2})\s*(?:-|~|—|–|至|到)\s*(\d{1,2}\s*[:：]\s*\d{2})"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let aRange = Range(match.range(at: 1), in: line),
              let bRange = Range(match.range(at: 2), in: line),
              let start = LFDate.parseTime(String(line[aRange])),
              let end = LFDate.parseTime(String(line[bRange])),
              end > start else { return nil }
        let raw = String(line[Range(match.range, in: line) ?? aRange])
        return (start, end, raw)
    }
}

// MARK: - 空档调度

struct FreeSlot: Identifiable, Hashable {
    let startMinute: Int
    let endMinute: Int

    var id: String { "\(startMinute)-\(endMinute)" }
    var minutes: Int { max(0, endMinute - startMinute) }
    var timeText: String { "\(LFDate.timeText(startMinute))–\(LFDate.timeText(endMinute))" }
}

struct GapPlacement: Identifiable, Hashable {
    let id: String
    let slot: FreeSlot
    let title: String
    let minutes: Int
    let kind: String            // task / fragment
    let taskID: String?
    let detail: String
}

enum GapPlanner {
    static let dayStart = 6 * 60 + 30
    static let dayEnd = 22 * 60 + 30
    static let minimumSlot = 10

    static func slots(courses: [TimetableCourse], weekday: Int,
                      buffer: Int = 5,
                      start: Int = dayStart, end: Int = dayEnd) -> [FreeSlot] {
        let busy = courses
            .filter { $0.weekday == weekday }
            .map { (max(start, $0.startMinute - buffer), min(end, $0.endMinute + buffer)) }
            .filter { $0.1 > $0.0 }
            .sorted { $0.0 < $1.0 }

        var merged: [(Int, Int)] = []
        for range in busy {
            if let last = merged.last, range.0 <= last.1 {
                merged[merged.count - 1].1 = max(last.1, range.1)
            } else {
                merged.append(range)
            }
        }

        var result: [FreeSlot] = []
        var cursor = start
        for range in merged {
            if range.0 - cursor >= minimumSlot {
                result.append(FreeSlot(startMinute: cursor, endMinute: range.0))
            }
            cursor = max(cursor, range.1)
        }
        if end - cursor >= minimumSlot {
            result.append(FreeSlot(startMinute: cursor, endMinute: end))
        }
        return result
    }

    /// 把今天未完成的任务按 10 / 20 / 30 分钟塞入空档；塞不下的任务留在待办里。
    static func schedule(slots: [FreeSlot],
                         tasks: [PlanTask],
                         isDone: (String) -> Bool,
                         nowMinute: Int,
                         maxItemsPerSlot: Int = 2) -> [GapPlacement] {
        var pending = tasks
            .filter { !isDone($0.id) }
            .sorted { bucket(for: $0) > bucket(for: $1) }
        var placements: [GapPlacement] = []

        for slot in slots where slot.endMinute > nowMinute && slot.minutes >= minimumSlot {
            var remaining = slot.minutes
            var used = 0
            while used < maxItemsPerSlot {
                guard let index = pending.firstIndex(where: { bucket(for: $0) <= remaining }) else { break }
                let task = pending.remove(at: index)
                let minutes = bucket(for: task)
                remaining -= minutes
                used += 1
                placements.append(GapPlacement(
                    id: "\(slot.id)|\(task.id)",
                    slot: slot,
                    title: task.name,
                    minutes: minutes,
                    kind: "task",
                    taskID: task.id,
                    detail: "\(task.slot) · \(task.type ?? "作业")"
                ))
                if remaining < minimumSlot { break }
            }

            if used < maxItemsPerSlot, remaining >= minimumSlot {
                let fragment = suggestion(for: slot.startMinute, remaining: remaining)
                placements.append(GapPlacement(
                    id: "\(slot.id)|fragment",
                    slot: slot,
                    title: fragment,
                    minutes: min(30, remaining),
                    kind: "fragment",
                    taskID: nil,
                    detail: "碎片时间建议"
                ))
            }
        }
        return placements
    }

    static func bucket(for task: PlanTask) -> Int {
        if let minutes = task.plannedMinutes, minutes > 0 {
            if minutes <= 10 { return 10 }
            if minutes <= 20 { return 20 }
            return 30
        }
        let type = task.type ?? ""
        let name = task.name
        if type.contains("背") || name.contains("单词") || name.contains("背诵") { return 10 }
        if type.contains("作业") || name.contains("练习") { return 20 }
        return 30
    }

    static func suggestion(for startMinute: Int, remaining: Int) -> String {
        if (11 * 60 + 20)...(13 * 60) ~= startMinute {
            return "午休前：优先背单词或做一道小题"
        }
        if startMinute < 9 * 60 {
            return "早读碎片：背单词 / 古诗文一句"
        }
        if startMinute >= 21 * 60 {
            return "睡前碎片：回看今日错题一道"
        }
        return remaining >= 20 ? "公式速记 + 错题回顾" : "公式速记"
    }
}

// MARK: - 页面

struct TimetableSchedulerPage: View {
    @EnvironmentObject private var store: LocalStore

    @State private var courses: [TimetableCourse] = []
    @State private var weekday: Int = LFDate.weekday()
    @State private var loaded = false
    @State private var showEditor = false
    @State private var showImport = false
    @State private var importText = ""
    @State private var importNotice: String?

    private var dayCourses: [TimetableCourse] {
        courses.filter { $0.weekday == weekday }.sorted { $0.startMinute < $1.startMinute }
    }

    private var slots: [FreeSlot] {
        GapPlanner.slots(courses: courses, weekday: weekday)
    }

    private var placements: [GapPlacement] {
        let tasks = weekday == LFDate.weekday()
            ? store.tasks(onTaskDate: TaskDate.taskKey(for: Date()))
            : []
        return GapPlanner.schedule(
            slots: slots,
            tasks: tasks,
            isDone: { store.status(for: $0) == "done" },
            nowMinute: weekday == LFDate.weekday() ? LFDate.minuteOfDay() : 0
        )
    }

    private var todayTasks: [PlanTask] {
        store.tasks(onTaskDate: TaskDate.taskKey(for: Date()))
    }

    var body: some View {
        LSPage(no: "LF-01", en: "TIMETABLE",
               title: "空课表调度",
               subtitle: "导入课表后，按 10 / 20 / 30 分钟把任务塞进空档。",
               sideTop: "\(dayCourses.count) 节课",
               sideBottom: "GAP") {

            weekdayStrip

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "TODAY / 今日空档",
                                 tag: "\(slots.count) 段")
                    if slots.isEmpty {
                        Text("这一天没有 10 分钟以上的空档，先检查课表是否导入完整。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    } else {
                        ForEach(slots) { slot in
                            slotCard(slot)
                        }
                    }
                    HStack(spacing: DS.Spacing.tight) {
                        Chip(text: "今天 \(todayTasks.count) 项待办")
                        Chip(text: "已排 \(placements.filter { $0.kind == "task" }.count) 项",
                             tint: DS.Palette.success)
                        Spacer()
                        Text("按 10/20/30 分钟切块")
                            .font(DS.Typography.tag)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    LSCardHeader(kicker: "COURSES / \(LFDate.weekdayName(weekday)) 课表",
                                 tag: "\(dayCourses.count)")
                    if dayCourses.isEmpty {
                        Text("还没有这一天的课。可以粘贴整周课表，或手动添加一节。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                            .lineSpacing(3)
                    } else {
                        ForEach(dayCourses) { course in
                            courseRow(course)
                        }
                    }
                    HStack(spacing: DS.Spacing.sm) {
                        Button {
                            showImport = true
                        } label: {
                            Text("粘贴导入整周课表")
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        Spacer()
                        Button {
                            showEditor = true
                        } label: {
                            Text("添加一节课")
                        }
                        .buttonStyle(LSButtonStyle(kind: .primary, compact: true))
                    }
                }
            }

            if let importNotice {
                Text(importNotice)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.success)
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("怎么算空档")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("以 06:30–22:30 为可用时间，课程前后各留 5 分钟缓冲；不足 10 分钟的空隙不排任务。任务优先取今日未完成项，按预计分钟归入 10 / 20 / 30 分钟桶。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            courses = LFStorage.value([TimetableCourse].self,
                                      key: "ios.timetable",
                                      store: store) ?? []
        }
        .sheet(isPresented: $showEditor) {
            CourseEditorSheet(weekday: weekday) { course in
                courses.append(course)
                persist()
            }
        }
        .sheet(isPresented: $showImport) {
            importSheet
        }
    }

    private var weekdayStrip: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(1...7, id: \.self) { day in
                let active = day == weekday
                Button {
                    weekday = day
                } label: {
                    VStack(spacing: DS.Spacing.xxs) {
                        Text(LFDate.weekdayNames[day - 1])
                            .font(DS.Typography.micro.weight(.semibold))
                        Text(day == LFDate.weekday() ? "今天" : " ")
                            .font(.system(size: 7))
                    }
                    .foregroundStyle(active ? .white : DS.Palette.text3)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Spacing.tight)
                    .background(active ? DS.Palette.accent : DS.Palette.card)
                    .overlay(Rectangle().stroke(active ? DS.Palette.accent : DS.Palette.separator,
                                                lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func slotCard(_ slot: FreeSlot) -> some View {
        let items = placements.filter { $0.slot == slot }
        let isPast = weekday == LFDate.weekday() && slot.endMinute <= LFDate.minuteOfDay()
        return VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack(spacing: DS.Spacing.tight) {
                Text(slot.timeText)
                    .font(DS.Typography.numericSmall)
                    .foregroundStyle(isPast ? DS.Palette.text5 : DS.Palette.brass)
                Text("\(slot.minutes) 分钟")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                Spacer()
                if isPast {
                    Text("已过")
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
            if items.isEmpty {
                Text(isPast ? "这段空档已经过去。" : "这段空档暂时没有待办；可以放一组碎片复习。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
            } else {
                ForEach(items) { item in
                    HStack(alignment: .top, spacing: DS.Spacing.tight) {
                        Rectangle()
                            .fill(item.kind == "task" ? DS.Palette.accent : DS.Palette.cold)
                            .frame(width: 2, height: 14)
                            .padding(.top, DS.Spacing.xxs)
                        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                            Text(item.title)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text2)
                                .lineLimit(2)
                            Text("\(item.minutes) 分钟 · \(item.detail)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text5)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(DS.Spacing.control)
        .background(DS.Palette.card3.opacity(0.35))
        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
    }

    private func courseRow(_ course: TimetableCourse) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Text(course.timeText)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.brass)
                .frame(width: 86, alignment: .leading)
            Rectangle()
                .fill(DS.Palette.subject(course.subject))
                .frame(width: 2, height: 18)
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(course.displayTitle)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                if !course.room.isEmpty {
                    Text(course.room)
                        .font(DS.Typography.tag)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
            Spacer(minLength: 0)
            Button {
                courses.removeAll { $0.id == course.id }
                persist()
            } label: {
                Image(systemName: "xmark")
                    .font(DS.Typography.micro.weight(.bold))
                    .foregroundStyle(DS.Palette.text5)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, DS.Spacing.tight)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private var importSheet: some View {
        NavigationStack {
            ZStack {
                LSBackground()
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    Text("每行一节课，支持这些写法：")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                    Text("周一 08:00-08:45 数学\n周二|10:00|10:45|物理|实验楼 302\n3 14:00 14:45 英语")
                        .font(DS.Typography.micro.monospaced())
                        .foregroundStyle(DS.Palette.text4)
                        .padding(DS.Spacing.control)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Palette.card3.opacity(0.4))
                    TextEditor(text: $importText)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text1)
                        .scrollContentBackground(.hidden)
                        .padding(DS.Spacing.sm)
                        .frame(minHeight: 220)
                        .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                    Spacer(minLength: 0)
                    Button {
                        let parsed = TimetableParser.parse(importText)
                        let existing = Set(courses.map { "\($0.weekday)|\($0.startMinute)|\($0.subject)" })
                        let fresh = parsed.filter {
                            !existing.contains("\($0.weekday)|\($0.startMinute)|\($0.subject)")
                        }
                        courses.append(contentsOf: fresh)
                        persist()
                        importNotice = "导入 \(fresh.count) 节课，跳过重复 \(parsed.count - fresh.count) 节。"
                        importText = ""
                        showImport = false
                    } label: {
                        Text("导入并合并")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(DS.Spacing.lg)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showImport = false }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .presentationDetents([.large])
    }

    private func persist() {
        LFStorage.save(courses, key: "ios.timetable", store: store)
    }
}

private struct CourseEditorSheet: View {
    let weekday: Int
    let onSave: (TimetableCourse) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var subject = "数学"
    @State private var title = ""
    @State private var room = ""
    @State private var startText = "08:00"
    @State private var endText = "08:45"
    @State private var error: String?

    private let subjects = ["语文", "数学", "英语", "物理", "化学", "生物", "地理", "政治", "历史"]

    var body: some View {
        NavigationStack {
            ZStack {
                LSBackground()
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    Text("\(LFDate.weekdayName(weekday)) · 新增课程")
                        .font(DS.Typography.cardTitle)
                        .foregroundStyle(DS.Palette.text1)

                    HStack(spacing: DS.Spacing.sm) {
                        Text("科目")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                        Menu {
                            ForEach(subjects, id: \.self) { name in
                                Button(name) { subject = name }
                            }
                        } label: {
                            Text(subject)
                                .font(DS.Typography.bodyStrong)
                                .foregroundStyle(DS.Palette.text1)
                                .padding(.horizontal, DS.Spacing.control)
                                .padding(.vertical, DS.Spacing.tight)
                                .background(DS.Palette.card3)
                        }
                    }

                    HStack(spacing: DS.Spacing.sm) {
                        timeField("开始", text: $startText)
                        timeField("结束", text: $endText)
                    }

                    TextField("标题（可空，默认用科目）", text: $title)
                        .textFieldStyle(.plain)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.sm)
                        .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

                    TextField("教室（可空）", text: $room)
                        .textFieldStyle(.plain)
                        .font(DS.Typography.body)
                        .padding(DS.Spacing.sm)
                        .studyPanel(DS.Palette.card,radius:DS.Layout.tile)

                    if let error {
                        Text(error)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.danger)
                    }

                    Spacer(minLength: 0)

                    Button {
                        guard let start = LFDate.parseTime(startText),
                              let end = LFDate.parseTime(endText),
                              end > start else {
                            error = "时间要写成 HH:mm，且结束晚于开始。"
                            return
                        }
                        onSave(TimetableCourse(weekday: weekday,
                                               startMinute: start,
                                               endMinute: end,
                                               subject: subject,
                                               title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                               room: room.trimmingCharacters(in: .whitespacesAndNewlines)))
                        dismiss()
                    } label: {
                        Text("保存")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                }
                .padding(DS.Spacing.lg)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func timeField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(label)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text4)
            TextField("08:00", text: text)
                .textFieldStyle(.plain)
                .font(DS.Typography.body.monospaced().weight(.semibold))
                .padding(DS.Spacing.sm)
                .studyPanel(DS.Palette.card,radius:DS.Layout.tile)
                .keyboardType(.numbersAndPunctuation)
        }
    }
}