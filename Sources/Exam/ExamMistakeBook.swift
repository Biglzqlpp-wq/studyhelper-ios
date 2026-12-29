import SwiftUI
import PhotosUI
import UIKit

// 统计用的临时结构：Swift 不支持对元组做 keyPath，统一转成 Identifiable。
private struct MistakePointStat: Identifiable {
    let id: String
    let count: Int
}

private struct MistakeDayStat: Identifiable {
    let id: String
    let count: Int
    var label: String { String(id.suffix(5)) }
}

// MARK: - 错题数据模型

struct MistakeOption: Codable, Hashable {
    let k: String
    let v: String
}

/// 错题本的一条记录。试卷判错与拍照导入共用同一份结构，存在主存档 `ios.exam.mistakes`。
struct ExamMistakeRecord: Codable, Identifiable {
    var id: String
    var subject: String
    var point: String
    var type: String
    var source: String          // exam / photo / daily
    var reason: String
    /// 五类错因标签：concept / calculation / reading / expression / time。
    /// 老数据没有标签时按 reason 文本规则推断，见 `MistakeReasonTag.infer`。
    var reasonTag: String
    var stem: String
    var given: String
    var answer: String
    var analysis: String
    var options: [MistakeOption]
    var questionId: String
    var paperId: String
    var paperTitle: String
    var firstWrongAt: String
    var lastWrongAt: String
    var repeatCount: Int
    var mastered: Bool
    var masteredAt: String
    /// 间隔复习调度。老数据缺字段时按“首次错题次日再见”兼容。
    var nextReview: String
    var reviewCount: Int
    var reviewStage: Int
    var lastReviewResult: String

    init(id: String = "m-" + UUID().uuidString,
         subject: String = "未分类",
         point: String = "未归类",
         type: String = "solve",
         source: String = "photo",
         reason: String = "",
         reasonTag: String = "",
         stem: String = "",
         given: String = "",
         answer: String = "",
         analysis: String = "",
         options: [MistakeOption] = [],
         questionId: String = "",
         paperId: String = "",
         paperTitle: String = "",
         firstWrongAt: String = "",
         lastWrongAt: String = "",
         repeatCount: Int = 1,
         mastered: Bool = false,
         masteredAt: String = "",
         nextReview: String = "",
         reviewCount: Int = 0,
         reviewStage: Int = 0,
         lastReviewResult: String = "") {
        self.id = id
        self.subject = subject
        self.point = point
        self.type = type
        self.source = source
        self.reason = reason
        self.reasonTag = reasonTag.isEmpty ? MistakeReasonTag.infer(from: reason) : reasonTag
        self.stem = stem
        self.given = given
        self.answer = answer
        self.analysis = analysis
        self.options = options
        self.questionId = questionId
        self.paperId = paperId
        self.paperTitle = paperTitle
        self.firstWrongAt = firstWrongAt
        self.lastWrongAt = lastWrongAt
        self.repeatCount = repeatCount
        self.mastered = mastered
        self.masteredAt = masteredAt
        self.nextReview = nextReview
        self.reviewCount = reviewCount
        self.reviewStage = reviewStage
        self.lastReviewResult = lastReviewResult
        self.nextReview = nextReview.isEmpty
            ? Self.defaultNextReview(from: lastWrongAt.isEmpty ? firstWrongAt : lastWrongAt)
            : nextReview
    }

    enum CodingKeys: String, CodingKey {
        case id, subject, point, type, source, reason, stem, given, answer, analysis
        case reasonTag
        case options, questionId, paperId, paperTitle
        case firstWrongAt, lastWrongAt, repeatCount, mastered, masteredAt
        case nextReview, reviewCount, reviewStage, lastReviewResult
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(subject, forKey: .subject)
        try c.encode(point, forKey: .point)
        try c.encode(type, forKey: .type)
        try c.encode(source, forKey: .source)
        try c.encode(reason, forKey: .reason)
        try c.encode(reasonTag, forKey: .reasonTag)
        try c.encode(stem, forKey: .stem)
        try c.encode(given, forKey: .given)
        try c.encode(answer, forKey: .answer)
        try c.encode(analysis, forKey: .analysis)
        try c.encode(options, forKey: .options)
        try c.encode(questionId, forKey: .questionId)
        try c.encode(paperId, forKey: .paperId)
        try c.encode(paperTitle, forKey: .paperTitle)
        try c.encode(firstWrongAt, forKey: .firstWrongAt)
        try c.encode(lastWrongAt, forKey: .lastWrongAt)
        try c.encode(repeatCount, forKey: .repeatCount)
        try c.encode(mastered, forKey: .mastered)
        try c.encode(masteredAt, forKey: .masteredAt)
        try c.encode(nextReview, forKey: .nextReview)
        try c.encode(reviewCount, forKey: .reviewCount)
        try c.encode(reviewStage, forKey: .reviewStage)
        try c.encode(lastReviewResult, forKey: .lastReviewResult)
    }

    /// 容错解码：早期版本只存了 id / stem / answer 等少数字段，缺字段一律补默认值。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys, _ fallback: String = "") -> String {
            (try? c.decodeIfPresent(String.self, forKey: key)) ?? fallback
        }
        id = text(.id, UUID().uuidString)
        subject = text(.subject, "未分类")
        point = text(.point, "未归类")
        type = text(.type, "solve")
        source = text(.source, "exam")
        reason = text(.reason)
        reasonTag = text(.reasonTag)
        if reasonTag.isEmpty { reasonTag = MistakeReasonTag.infer(from: reason) }
        stem = text(.stem)
        given = text(.given)
        answer = text(.answer)
        analysis = text(.analysis)
        options = (try? c.decodeIfPresent([MistakeOption].self, forKey: .options)) ?? []
        questionId = text(.questionId)
        paperId = text(.paperId)
        paperTitle = text(.paperTitle)
        firstWrongAt = text(.firstWrongAt, text(.lastWrongAt))
        lastWrongAt = text(.lastWrongAt, firstWrongAt)
        repeatCount = max(1, (try? c.decodeIfPresent(Int.self, forKey: .repeatCount)) ?? 1)
        mastered = (try? c.decodeIfPresent(Bool.self, forKey: .mastered)) ?? false
        masteredAt = text(.masteredAt)
        nextReview = text(.nextReview)
        reviewCount = max(0, (try? c.decodeIfPresent(Int.self, forKey: .reviewCount)) ?? 0)
        reviewStage = max(0, (try? c.decodeIfPresent(Int.self, forKey: .reviewStage)) ?? 0)
        lastReviewResult = text(.lastReviewResult)
        if nextReview.isEmpty, !mastered {
            nextReview = Self.defaultNextReview(from: firstWrongAt)
        }
    }

    var subjectText: String { subject.isEmpty ? "未分类" : subject }
    var pointText: String { point.isEmpty ? "未归类" : point }
    var sourceText: String {
        switch source {
        case "exam": return "试卷"
        case "daily": return "每日三题"
        default: return "拍照"
        }
    }
    var typeText: String { ExamMistakeRecord.typeLabel(type) }

    static func typeLabel(_ type: String) -> String {
        switch type {
        case "single": return "单选"
        case "multiple": return "多选"
        case "judge": return "判断"
        case "fill": return "填空"
        case "solve", "solution": return "解答"
        default: return type.isEmpty ? "试题" : type
        }
    }

    func isDue(today: String = TaskDate.dayKey(for: Date())) -> Bool {
        !mastered && !nextReview.isEmpty && nextReview <= today
    }

    static func defaultNextReview(from stamp: String) -> String {
        let base = MistakeDate.parse(stamp) ?? Date()
        let next = Calendar.current.date(byAdding: .day, value: 1, to: base) ?? base
        return TaskDate.dayFormatter.string(from: next)
    }
}

// MARK: - 错题存储

@MainActor
enum ExamMistakeStore {
    static let key = "ios.exam.mistakes"
    private static let limit = 300

    private static func now() -> String {
        TaskDate.stampFormatter.string(from: Date())
    }

    static func records(from store: LocalStore) -> [ExamMistakeRecord] {
        guard let raw = store.rawValue(forKey: key),
              JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let rows = try? JSONDecoder().decode([ExamMistakeRecord].self, from: data) else {
            return []
        }
        return rows
    }

    static func dueRecords(from store: LocalStore, today: String = TaskDate.dayKey(for: Date())) -> [ExamMistakeRecord] {
        records(from: store).filter { $0.isDue(today: today) }
    }

    /// 记录一次间隔复习。答对拉长间隔，答错退回次日。
    @discardableResult
    static func recordReview(id: String, correct: Bool, in store: LocalStore) -> ExamMistakeRecord? {
        var rows = records(from: store)
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return nil }
        rows[index].reviewCount += 1
        rows[index].lastReviewResult = correct ? "correct" : "wrong"
        rows[index].mastered = false
        rows[index].masteredAt = ""
        if correct {
            rows[index].reviewStage += 1
            let intervals = [1, 3, 7, 14, 30]
            let stage = min(max(rows[index].reviewStage - 1, 0), intervals.count - 1)
            rows[index].nextReview = VocabDate.days(intervals[stage], from: TaskDate.dayKey(for: Date()))
        } else {
            rows[index].reviewStage = 0
            rows[index].nextReview = VocabDate.days(1, from: TaskDate.dayKey(for: Date()))
        }
        write(rows, to: store)
        return rows[index]
    }

    static func setMastered(_ mastered: Bool, id: String, in store: LocalStore) {
        var rows = records(from: store)
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].mastered = mastered
        rows[index].masteredAt = mastered ? now() : ""
        rows[index].nextReview = mastered ? "" : TaskDate.dayKey(for: Date())
        write(rows, to: store)
    }

    private static func write(_ rows: [ExamMistakeRecord], to store: LocalStore) {
        guard let data = try? JSONEncoder().encode(Array(rows.prefix(limit))),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return
        }
        store.setRawValue(object, forKey: key)
    }

    static func update(_ row: ExamMistakeRecord, in store: LocalStore) {
        var rows = records(from: store)
        if let index = rows.firstIndex(where: { $0.id == row.id }) {
            rows[index] = row
        } else {
            rows.insert(row, at: 0)
        }
        write(rows, to: store)
    }

    static func delete(id: String, from store: LocalStore) {
        write(records(from: store).filter { $0.id != id }, to: store)
    }

    /// 交卷后调用：判错的客观题入库；同题再次做错只累加重错次数，不重复建条。
    @discardableResult
    static func recordExam(_ result: ExamSubmitResult,
                           paper: ExamPaper,
                           in store: LocalStore) -> Int {
        let wrong = result.items.filter { $0.ok == false && !$0.answerMissing }
        guard !wrong.isEmpty else { return 0 }

        var rows = records(from: store)
        let questions = Dictionary(uniqueKeysWithValues: paper.allQuestions.map { ($0.id, $0) })
        let stamp = now()

        for item in wrong {
            let question = questions[item.id]
            let options = (question?.options ?? []).map { MistakeOption(k: $0.k, v: $0.v) }
            let subject = result.subject.isEmpty ? paper.subject : result.subject
            let point = item.point.isEmpty ? "未归类" : item.point
            let reason = defaultReason(for: item)

            if let index = rows.firstIndex(where: { $0.questionId == item.id && !$0.questionId.isEmpty }) {
                rows[index].repeatCount += 1
                rows[index].lastWrongAt = stamp
                rows[index].mastered = false
                rows[index].masteredAt = ""
                rows[index].reviewStage = 0
                rows[index].lastReviewResult = "wrong"
                rows[index].nextReview = VocabDate.days(1, from: TaskDate.dayKey(for: Date()))
                rows[index].given = item.given
                rows[index].answer = item.correct
                rows[index].analysis = item.analysis
                rows[index].stem = item.stem
                rows[index].subject = subject.isEmpty ? rows[index].subject : subject
                rows[index].point = point
                rows[index].paperId = result.paperId
                rows[index].paperTitle = result.title
                rows[index].reason = reason
                if rows[index].reasonTag.isEmpty {
                    rows[index].reasonTag = MistakeReasonTag.infer(from: reason)
                }
                if rows[index].options.isEmpty { rows[index].options = options }
            } else {
                rows.append(ExamMistakeRecord(subject: subject.isEmpty ? "未分类" : subject,
                                              point: point,
                                              type: item.type,
                                              source: "exam",
                                              reason: reason,
                                              reasonTag: MistakeReasonTag.infer(from: reason),
                                              stem: item.stem,
                                              given: item.given,
                                              answer: item.correct,
                                              analysis: item.analysis,
                                              options: options,
                                              questionId: item.id,
                                              paperId: result.paperId,
                                              paperTitle: result.title,
                                              firstWrongAt: stamp,
                                              lastWrongAt: stamp,
                                              repeatCount: 1))
            }
        }

        rows.sort { $0.lastWrongAt > $1.lastWrongAt }
        write(rows, to: store)
        return wrong.count
    }

    /// 每日三题判错：同题复用已有错题记录，重错时重置间隔复习，不重复建条。
    @discardableResult
    static func recordDaily(_ question: DailyThreeQuestion,
                            given: String,
                            in store: LocalStore) -> ExamMistakeRecord {
        var rows = records(from: store)
        let stamp = now()
        let options = question.options.map { MistakeOption(k: $0.k, v: $0.v) }
        let subject = question.subject.isEmpty ? "未分类" : question.subject
        let point = question.pointLabel
        let reason: String
        if given.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            reason = "未作答"
        } else {
            switch question.type {
            case "multiple": reason = "多选组合错误"
            case "fill": reason = "填空答案不一致"
            case "judge": reason = "判断错误"
            default: reason = "选项判断错误"
            }
        }

        if let index = rows.firstIndex(where: { $0.questionId == question.id && !question.id.isEmpty }) {
            rows[index].repeatCount += 1
            rows[index].lastWrongAt = stamp
            rows[index].mastered = false
            rows[index].masteredAt = ""
            rows[index].reviewStage = 0
            rows[index].lastReviewResult = "wrong"
            rows[index].nextReview = VocabDate.days(1, from: TaskDate.dayKey(for: Date()))
            rows[index].given = given
            rows[index].answer = question.answer
            rows[index].analysis = question.analysis
            rows[index].stem = question.stem
            rows[index].subject = subject
            rows[index].point = point
            rows[index].paperTitle = "每日三题"
            rows[index].source = "daily"
            rows[index].reason = reason
            if rows[index].reasonTag.isEmpty {
                rows[index].reasonTag = MistakeReasonTag.infer(from: reason)
            }
            if rows[index].options.isEmpty { rows[index].options = options }
            write(rows, to: store)
            return rows[index]
        }

        let row = ExamMistakeRecord(subject: subject,
                                    point: point,
                                    type: question.type,
                                    source: "daily",
                                    reason: reason,
                                    reasonTag: MistakeReasonTag.infer(from: reason),
                                    stem: question.stem,
                                    given: given,
                                    answer: question.answer,
                                    analysis: question.analysis,
                                    options: options,
                                    questionId: question.id,
                                    paperTitle: "每日三题",
                                    firstWrongAt: stamp,
                                    lastWrongAt: stamp)
        rows.insert(row, at: 0)
        write(rows, to: store)
        return row
    }

    static func addPhoto(subject: String,
                         point: String,
                         type: String,
                         stem: String,
                         given: String,
                         answer: String,
                         analysis: String,
                         reason: String,
                         in store: LocalStore) {
        var rows = records(from: store)
        let stamp = now()
        rows.insert(ExamMistakeRecord(subject: subject.isEmpty ? "未分类" : subject,
                                      point: point.isEmpty ? "未归类" : point,
                                      type: type,
                                      source: "photo",
                                      reason: reason,
                                      reasonTag: MistakeReasonTag.infer(from: reason),
                                      stem: stem,
                                      given: given,
                                      answer: answer,
                                      analysis: analysis,
                                      paperTitle: "拍照导入",
                                      firstWrongAt: stamp,
                                      lastWrongAt: stamp), at: 0)
        write(rows, to: store)
    }

    private static func defaultReason(for item: ExamSubmitResult.Item) -> String {
        if item.given.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "未作答" }
        switch item.type {
        case "multiple": return "多选组合错误"
        case "fill": return "填空答案不一致"
        case "judge": return "判断错误"
        default: return "选项判断错误"
        }
    }
}

// MARK: - 日期

enum MistakeDate {
    static func parse(_ text: String) -> Date? {
        if let date = TaskDate.stampFormatter.date(from: text) { return date }
        if let date = ISO8601DateFormatter().date(from: text) { return date }
        if text.count >= 10, let date = TaskDate.dayFormatter.date(from: String(text.prefix(10))) {
            return date
        }
        return nil
    }

    static func short(_ text: String) -> String {
        guard let date = parse(text) else {
            return text.isEmpty ? "—" : String(text.prefix(10))
        }
        return TaskDate.dayFormatter.string(from: date)
    }
}

// MARK: - 错题本

struct MistakeBookPage: View {
    @EnvironmentObject private var store: LocalStore
    @State private var status: StatusFilter = .open
    @State private var subject = ""
    @State private var point = ""
    @State private var detail: ExamMistakeRecord?
    @State private var offlineRedo: ExamMistakeRecord?
    @State private var showImport = false

    private enum StatusFilter: String, CaseIterable {
        case all, open, due, mastered, repeated

        var title: String {
            switch self {
            case .all: return "全部"
            case .open: return "未掌握"
            case .due: return "今日到期"
            case .mastered: return "已归档"
            case .repeated: return "重错多次"
            }
        }

        func matches(_ row: ExamMistakeRecord) -> Bool {
            switch self {
            case .all: return true
            case .open: return !row.mastered
            case .due: return row.isDue()
            case .mastered: return row.mastered
            case .repeated: return row.repeatCount >= 2
            }
        }
    }

    private var rows: [ExamMistakeRecord] {
        ExamMistakeStore.records(from: store)
    }

    private var subjects: [String] {
        let order = ["语文", "数学", "英语", "物理", "化学", "生物", "地理", "政治", "历史"]
        let names = Set(rows.map { $0.subjectText })
        let known = order.filter { names.contains($0) }
        let rest = names.subtracting(known).sorted()
        return known + rest
    }

    private var points: [String] {
        Set(rows.filter { subject.isEmpty || $0.subjectText == subject }.map { $0.pointText })
            .sorted()
    }

    private var scopeRows: [ExamMistakeRecord] {
        rows.filter { subject.isEmpty || $0.subjectText == subject }
            .filter { point.isEmpty || $0.pointText == point }
    }

    private var visibleRows: [ExamMistakeRecord] {
        scopeRows.filter { status.matches($0) }
            .sorted { $0.lastWrongAt > $1.lastWrongAt }
    }

    var body: some View {
        LSPage(no: "05", en: "MISTAKE", title: "错题本",
               subtitle: "先独立复做，再核对答案和错因。",
               sideTop: "TO REVIEW", sideBottom: "\(rows.filter { !$0.mastered }.count)") {

            statsCard
            VocabMistakeList()
            recallLane
            weeklyCard

            LSSection(index: "01", title: "筛选", trailing: "\(visibleRows.count)/\(rows.count)")
            statusChips
            subjectChips
            if !points.isEmpty {
                pointChips
            }

            LSSection(index: "02", title: "错题", trailing: "\(visibleRows.count)")
            if visibleRows.isEmpty {
                EmptyStateView(icon: "checkmark.seal",
                               title: rows.isEmpty ? "错题本还是空的" : "当前筛选没有错题",
                               message: rows.isEmpty
                                    ? "交卷后判错的客观题会自动进来，也可以拍照导入。"
                                    : "换一个科目、考点或状态再试。")
                importCard
            } else {
                ForEach(visibleRows) { record in
                    Button {
                        detail = record
                    } label: {
                        mistakeRow(record)
                    }
                    .buttonStyle(.plain)
                }
                importCard
            }
        }
        .sheet(item: $offlineRedo) { record in
            MistakeRedoSheet(record: record)
        }
        .sheet(item: $detail) { record in
            MistakeDetailSheet(record: record)
        }
        .sheet(isPresented: $showImport) {
            MistakeImportSheet()
        }
    }

    // MARK: 统计

    /// 最近 7 天错因 Top3 的紧凑入口；详细周报在单独页面。
    private var recallLane: some View {
        let desktop = store.desktopRecallItems()
        let due = rows.filter { store.recall("ios:" + $0.id).ready }
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                Text("独立作答 · 变式 · 延迟复测").font(DS.Typography.bodyStrong)
                Text("原题独立答对后做同考点变式，至少隔 24 小时再验证。手动归档不提供独立证据。")
                    .font(DS.Typography.caption).foregroundStyle(DS.Palette.text3)
                if let first = due.first {
                    Button("到期复测 \(due.count) 道 · \(first.pointText)") { offlineRedo = first }
                }
                if !desktop.isEmpty {
                    DisclosureGroup("来自电脑 · \(desktop.count) 道") {
                        ForEach(desktop) { task in
                            Button {
                                offlineRedo = task
                            } label: {
                                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                    Text(task.subjectText + " · " + task.pointText).font(.subheadline)
                                    Text(store.recall("win:" + task.id).summary).font(.caption).foregroundStyle(DS.Palette.text3)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, DS.Spacing.tight)
                            }
                        }
                    }
                }
            }
        }
    }

    private var weeklyCard: some View {
        let summary = MistakeWeeklySummary.build(records: rows)
        return NavigationLink {
            MistakeWeeklyPage()
        } label: {
            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack {
                        LSCardHeader(kicker: "WEEKLY / 错因周报", tag: summary.isEmpty ? "本周无错题" : "\(summary.total) 次")
                        Spacer(minLength: 4)
                        Text("›")
                            .font(DS.Typography.caption)
                            .foregroundStyle(DS.Palette.text5)
                    }
                    if summary.isEmpty {
                        Text("本周还没有判错记录。")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    } else {
                        HStack(spacing: DS.Spacing.tight) {
                            ForEach(summary.top) { item in
                                Chip(text: "\(item.tag.shortTitle) \(item.count)",
                                     tint: item.tag.color)
                            }
                            Spacer(minLength: 0)
                        }
                        Text("点开看完整周报与下周改法")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var statsCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                LSCardHeader(kicker: "MISTAKE MAP / 错题分布", tag: "\(rows.count)")
                LSStatStrip(items: [
                    .init(value: "\(rows.count)", label: "错题总数", hot: true),
                    .init(value: "\(rows.filter { $0.isDue() }.count)", label: "今日到期", hot: true),
                    .init(value: "\(rows.filter { !$0.mastered }.count)", label: "未掌握"),
                    .init(value: "\(rows.filter { $0.repeatCount >= 2 }.count)", label: "重错多次")
                ])
                pointStats
                Rectangle()
                    .fill(DS.Palette.hairline)
                    .frame(height: 1)
                trendStats
            }
        }
    }

    private var pointStats: some View {
        let grouped = Dictionary(grouping: rows, by: { $0.pointText })
            .map { MistakePointStat(id: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
            .prefix(5)
        let maxCount = max(1, grouped.map(\.count).max() ?? 1)
        return VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            Text("按考点分布")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text5)
            if grouped.isEmpty {
                Text("还没有错题，暂无分布。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
            } else {
                ForEach(Array(grouped)) { item in
                    HStack(spacing: DS.Spacing.sm) {
                        Text(item.id)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text3)
                            .lineLimit(1)
                            .frame(width: 88, alignment: .leading)
                        GeometryReader { geo in
                            Rectangle()
                                .fill(DS.Palette.accent)
                                .frame(width: max(3, geo.size.width * CGFloat(item.count) / CGFloat(maxCount)),
                                       height: 8)
                                .frame(maxHeight: .infinity, alignment: .center)
                        }
                        .frame(height: 10)
                        Text("\(item.count)")
                            .font(DS.Typography.numericSmall)
                            .foregroundStyle(DS.Palette.text3)
                            .frame(width: 22, alignment: .trailing)
                    }
                }
            }
        }
    }

    private var trendStats: some View {
        let days = lastSevenDays()
        let maxCount = max(1, days.map(\.count).max() ?? 1)
        return VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            Text("最近 7 天错题趋势")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text5)
            HStack(alignment: .bottom, spacing: DS.Spacing.tight) {
                ForEach(days) { day in
                    VStack(spacing: DS.Spacing.xs) {
                        Text(day.count == 0 ? "" : "\(day.count)")
                            .font(DS.Typography.micro.monospaced().weight(.semibold))
                            .foregroundStyle(DS.Palette.text4)
                        ZStack(alignment: .bottom) {
                            Rectangle()
                                .fill(DS.Palette.accent.opacity(0.10))
                            Rectangle()
                                .fill(DS.Palette.accent)
                                .frame(height: max(2, 38 * CGFloat(day.count) / CGFloat(maxCount)))
                        }
                        .frame(height: 40)
                        Text(day.label)
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(DS.Palette.text5)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func lastSevenDays() -> [MistakeDayStat] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).reversed().map { offset in
            let date = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            let key = TaskDate.dayFormatter.string(from: date)
            let count = rows.filter {
                MistakeDate.parse($0.lastWrongAt).map { TaskDate.dayFormatter.string(from: $0) } == key
            }.count
            return MistakeDayStat(id: key, count: count)
        }
    }

    // MARK: 筛选

    private var statusChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                ForEach(StatusFilter.allCases, id: \.rawValue) { item in
                    chip(item.title,
                         selected: status == item,
                         tint: item == .mastered ? DS.Palette.success : DS.Palette.accent) {
                        status = item
                    }
                }
            }
        }
    }

    private var subjectChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                chip("全部科目", selected: subject.isEmpty, tint: DS.Palette.accent) {
                    subject = ""
                    point = ""
                }
                ForEach(subjects, id: \.self) { name in
                    chip(name, selected: subject == name, tint: DS.Palette.subject(name)) {
                        subject = subject == name ? "" : name
                        point = ""
                    }
                }
            }
        }
    }

    private var pointChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.tight) {
                chip("全部考点", selected: point.isEmpty, tint: DS.Palette.cold) {
                    point = ""
                }
                ForEach(points, id: \.self) { name in
                    chip(name, selected: point == name, tint: DS.Palette.cold) {
                        point = point == name ? "" : name
                    }
                }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, tint: Color,
                      action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) { action() }
        } label: {
            Text(title)
                .font(DS.Typography.label)
                .tracking(0.5)
                .foregroundStyle(selected ? .white : DS.Palette.text3)
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.vertical, DS.Spacing.xs)
                .background(selected ? tint : .clear)
                .overlay {
                    Rectangle().stroke(selected ? tint : DS.Palette.separator, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: 列表

    private func mistakeRow(_ record: ExamMistakeRecord) -> some View {
        DSCard(padding: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                HStack(spacing: DS.Spacing.xs) {
                    Chip(text: record.subjectText, tint: DS.Palette.subject(record.subjectText))
                    if record.pointText != "未归类" {
                        Chip(text: record.pointText)
                    }
                    Chip(text: record.typeText)
                    Chip(text: record.sourceText)
                    Spacer(minLength: 0)
                    if record.mastered {
                        Text("已归档")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.success)
                    } else if record.repeatCount >= 2 {
                        Text("重错 \(record.repeatCount) 次")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.warning)
                    }
                }
                Text(record.stem)
                    .font(DS.Typography.body)
                    .foregroundStyle(record.mastered ? DS.Palette.text4 : DS.Palette.text1)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                HStack(spacing: DS.Spacing.tight) {
                    Text("错因：\(record.reason.isEmpty ? "未标注" : record.reason)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text4)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(MistakeDate.short(record.lastWrongAt))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(record.mastered ? DS.Palette.text5 : DS.Palette.accent)
                .frame(width: 2)
        }
        .opacity(record.mastered ? 0.7 : 1)
    }

    private var importCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "IMPORT / 补充来源", tag: "拍照")
                Text("拍照或从相册选图，识别题干后手动补齐科目、考点与答案，直接入错题本。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                    .lineSpacing(3)
                Button {
                    showImport = true
                } label: {
                    Text("拍照导入错题")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .ghost))
            }
        }
    }
}

// MARK: - 错题详情

struct MistakeDetailSheet: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss

    @State private var record: ExamMistakeRecord
    @State private var reason: String
    @State private var tag: MistakeReasonTag
    @State private var showRedo = false
    @State private var showSolution = false
    @State private var sawSolution = false
    @State private var showVariant = false
    @State private var inkDocument: InkDocumentMeta?
    @State private var confirmDelete = false

    init(record: ExamMistakeRecord) {
        _record = State(initialValue: record)
        _reason = State(initialValue: record.reason)
        _tag = State(initialValue: MistakeReasonTag.resolve(record.reasonTag))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    metaCard
                    stemCard
                    Text(store.recall("ios:" + record.id).summary)
                        .font(.footnote).foregroundStyle(DS.Palette.brass)
                    actions
                    DisclosureGroup("核对原答案、解析与错因", isExpanded: $showSolution) {
                        answerCard
                        reasonCard
                    }.onChange(of: showSolution) { _, visible in if visible { sawSolution = true } }
                }
                .padding(DS.Layout.gutter)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("错题详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .sheet(isPresented: $showRedo) {
            MistakeRedoSheet(record: record, previouslySeen: sawSolution)
        }
        .sheet(isPresented: $showVariant) {
            VariantPracticeSheet(record: record)
        }
        .fullScreenCover(item: $inkDocument) { meta in
            NavigationStack {
                InkEditorPage(documentID: meta.id)
            }
        }
        .onChange(of: showVariant) { _, showing in
            guard !showing,
                  let latest = ExamMistakeStore.records(from: store).first(where: { $0.id == record.id }) else {
                return
            }
            record = latest
            reason = latest.reason
            tag = MistakeReasonTag.resolve(latest.reasonTag)
        }
        .onChange(of: showRedo) { _, showing in
            guard !showing,
                  let latest = ExamMistakeStore.records(from: store).first(where: { $0.id == record.id }) else {
                return
            }
            record = latest
            reason = latest.reason
        }
        .confirmationDialog("删除这道错题？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                ExamMistakeStore.delete(id: record.id, from: store)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后不会出现在错题本，也不会影响题库和已交试卷。")
        }
    }

    private var metaCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.xs) {
                    Chip(text: record.subjectText, tint: DS.Palette.subject(record.subjectText))
                    Chip(text: record.pointText)
                    Chip(text: record.typeText)
                    Chip(text: record.sourceText)
                    Spacer(minLength: 0)
                    if record.mastered {
                        Chip(text: "已归档", tint: DS.Palette.success)
                    }
                }
                Text("首次错 \(MistakeDate.short(record.firstWrongAt)) · 最近 \(MistakeDate.short(record.lastWrongAt)) · 重错 \(record.repeatCount) 次")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text5)
                Text(record.mastered
                     ? "已归档，独立证据另行记录"
                     : "下次复习 \(record.nextReview.isEmpty ? "待安排" : record.nextReview) · 已复习 \(record.reviewCount) 次")
                    .font(DS.Typography.label)
                    .foregroundStyle(record.isDue() ? DS.Palette.warning : DS.Palette.text5)
                if !record.paperTitle.isEmpty {
                    Text("来源：\(record.paperTitle)")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
            }
        }
    }

    private var stemCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "QUESTION / 原题")
                Text(record.stem)
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text1)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                ForEach(record.options, id: \.k) { option in
                    HStack(alignment: .top, spacing: DS.Spacing.tight) {
                        Text(option.k.uppercased())
                            .font(DS.Typography.micro.monospaced().weight(.semibold))
                            .foregroundStyle(DS.Palette.text4)
                        Text(option.v)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                    }
                }
            }
        }
    }

    private var answerCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    Text("我的答案")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .frame(width: 64, alignment: .leading)
                    Text(record.given.isEmpty ? "未作答" : record.given)
                        .font(DS.Typography.small)
                        .foregroundStyle(record.given.isEmpty ? DS.Palette.text5 : DS.Palette.danger)
                }
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    Text("正确答案")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .frame(width: 64, alignment: .leading)
                    Text(record.answer.isEmpty ? "题库暂缺答案" : record.answer)
                        .font(DS.Typography.small)
                        .foregroundStyle(record.answer.isEmpty ? DS.Palette.warning : DS.Palette.success)
                }
                if !record.analysis.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text("解析")
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text5)
                        Text(record.analysis)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text3)
                            .lineSpacing(3)
                    }
                }
            }
        }
    }

    private var reasonCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "REASON / 错因")
                Text("先选一类错因，周报会按这里汇总；自由文本只作补充。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(MistakeReasonTag.allCases) { item in
                            Button {
                                tag = item
                            } label: {
                                HStack(spacing: DS.Spacing.xs) {
                                    Image(systemName: item.icon)
                                        .font(DS.Typography.micro.weight(.semibold))
                                    Text(item.title)
                                        .font(DS.Typography.micro.weight(.medium))
                                }
                                .foregroundStyle(tag == item ? DS.Palette.text1 : DS.Palette.text4)
                                .padding(.horizontal, DS.Spacing.sm)
                                .padding(.vertical, DS.Spacing.tight)
                                .background {
                                    Rectangle().fill(tag == item ? item.color.opacity(0.18) : DS.Palette.card3)
                                }
                                .overlay {
                                    Rectangle().stroke(tag == item ? item.color.opacity(0.6) : DS.Palette.separator,
                                                       lineWidth: 1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                TextField("写一句错因，例如：忽略定义域", text: $reason, axis: .vertical)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text1)
                    .lineLimit(1...3)
                    .padding(DS.Spacing.sm)
                    .background(DS.Palette.accent.opacity(0.03))
                    .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
                HStack(spacing: DS.Spacing.tight) {
                    ForEach(["概念不清", "计算失误", "审题不清", "思路缺失"], id: \.self) { preset in
                        Button {
                            reason = preset
                            tag = MistakeReasonTag.resolve(MistakeReasonTag.infer(from: preset))
                        } label: {
                            Chip(text: preset, tint: reason == preset ? DS.Palette.accent : DS.Palette.text4)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                    Button("保存") {
                        record.reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
                        record.reasonTag = tag.rawValue
                        ExamMistakeStore.update(record, in: store)
                    }
                    .buttonStyle(LSButtonStyle(compact: true))
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: DS.Spacing.sm) {
            Button {
                showRedo = true
            } label: {
                Text("重做这道题")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle())

            Button {
                showVariant = true
            } label: {
                HStack(spacing: DS.Spacing.tight) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text("同类变式 + 二次复盘")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .dark))

            Button {
                openInkAnnotation()
            } label: {
                HStack(spacing: DS.Spacing.tight) {
                    Image(systemName: "pencil.tip.crop.circle")
                    Text("圈画这道题（Apple Pencil）")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .ghost))

            Button {
                ExamMistakeStore.setMastered(!record.mastered, id: record.id, in: store)
                if let latest = ExamMistakeStore.records(from: store).first(where: { $0.id == record.id }) {
                    record = latest
                }
            } label: {
                Text(record.mastered ? "取消归档" : "手动归档（不增加掌握证据）")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: record.mastered ? .ghost : .dark))

            Button {
                confirmDelete = true
            } label: {
                Text("删除这道错题")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .danger))
        }
    }

    private func openInkAnnotation() {
        let image = MistakeInkPage.image(record: record)
        guard let doc = InkDocumentStore.shared.create(title: "错题批注 · \(record.subjectText)",
                                                       images: [image]) else { return }
        inkDocument = InkDocumentMeta(id: doc.id,
                                       title: doc.title,
                                       createdAt: doc.createdAt,
                                       updatedAt: doc.updatedAt,
                                       pageCount: doc.pages.count,
                                       strokeCount: doc.strokeCount)
    }

    private func applyReview(correct: Bool) {
        guard let latest = ExamMistakeStore.recordReview(id: record.id, correct: correct, in: store) else { return }
        record = latest
    }
}

// MARK: - 重做

struct MistakeRedoSheet: View {
    @EnvironmentObject private var store: LocalStore
    @EnvironmentObject private var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss
    let record: ExamMistakeRecord
    let previouslySeen: Bool
    @State private var given = ""
    @State private var revealed = false
    @State private var hadAttemptBeforeReveal = false
    @State private var openedAt = Date()
    @State private var owner = ""
    @State private var version = 0
    @State private var ticket = UUID().uuidString
    @State private var message = ""
    @State private var committed = false
    @State private var paperVariant = false
    @State private var reference = ""
    @State private var cause = ""
    @State private var kind = RecallEvidence.Kind.original
    private var desktop: Bool { record.source == "windows" }
    private var key: String { (desktop ? "win:" : "ios:") + record.id }
    private var progress: RecallEvidence { store.recall(key) }

    init(record: ExamMistakeRecord, previouslySeen: Bool = false) {
        self.record = record
        self.previouslySeen = previouslySeen
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    Text(record.subjectText + " · " + record.pointText).font(.headline)
                    Text(progress.summary).font(.footnote).foregroundStyle(DS.Palette.brass)
                    if progress.stage >= 1 && !revealed {
                        Toggle("使用纸上另一道同考点题", isOn: $paperVariant)
                            .font(.subheadline)
                            .onChange(of: paperVariant) { _, _ in given = ""; reference = "" }
                    }
                    if paperVariant {
                        Text("在原卷或教辅中选一道不同的题，写出关键步骤。")
                        TextField("教辅、卷号和题号", text: $reference).disabled(revealed)
                            .padding(DS.Spacing.control).background(DS.Palette.card)
                    } else {
                        Text(record.stem.isEmpty ? "请对照原卷作答，再写一条关键步骤。" : record.stem)
                            .font(.body).fixedSize(horizontal: false, vertical: true)
                        ForEach(record.options, id: \.k) { option in
                            Text(option.k + "　" + option.v).font(.subheadline)
                        }
                    }
                    response
                    if revealed { resultCard }
                    if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(DS.Palette.brass) }
                }.padding(DS.Spacing.lg).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle(progress.ready ? "延迟复测" : "独立复做")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
        }
        .onAppear { owner = store.spaceID; version = store.dataVersion }
        .onChange(of: store.spaceID) { _, _ in dismiss() }
    }

    private var response: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            if record.options.isEmpty || paperVariant {
                TextField("写出答案或关键步骤", text: $given, axis: .vertical)
                    .lineLimit(2...7).disabled(revealed)
                    .padding(DS.Spacing.md).background(DS.Palette.card)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(record.options, id: \.k) { option in
                            Button(option.k) { select(option.k) }
                                .frame(minWidth: 44, minHeight: 44)
                                .background(selected(option.k) ? DS.Palette.brass : DS.Palette.card)
                                .foregroundStyle(selected(option.k) ? Color.black : DS.Palette.text1)
                                .disabled(revealed)
                        }
                    }
                }
            }
            if !revealed {
                if previouslySeen { Text("已经查看本题答案，本轮只记录辅助回顾。").font(.footnote) }
                Button(given.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "先看答案 · 仅记回顾" : "提交作答并核对") {
                    hadAttemptBeforeReveal = !previouslySeen && !given.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    kind = paperVariant ? .variant : progress.ready ? .delayed : .original
                    revealed = true
                }
                .buttonStyle(PocketActionStyle())
                .disabled(paperVariant && reference.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
            }
        }
    }
    private var choiceMismatch: Bool {
        guard !paperVariant, !record.options.isEmpty else { return false }
        let labels = Set(record.options.map { $0.k.uppercased() })
        let answer = Set(record.answer.uppercased().filter { $0.isLetter }.map { String($0) })
        let selected = Set(given.uppercased().filter { $0.isLetter }.map { String($0) })
        return !answer.isEmpty && answer.isSubset(of: labels) && answer != selected
    }

    private var resultCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                Text(paperVariant || record.answer.isEmpty ? "请核对纸上的标准答案。" : "参考答案　" + record.answer)
                    .font(.headline).foregroundStyle(DS.Palette.brass)
                if !paperVariant && !record.analysis.isEmpty { Text(record.analysis).font(.subheadline) }
                if !committed {
                    Picker("主要错因", selection: $cause) {
                        Text("选一个错因").tag("")
                        ForEach(MistakeReasonTag.allCases) { item in Text(item.title).tag(item.title) }
                        Text("其他").tag("其他")
                    }.pickerStyle(.menu)
                    if hadAttemptBeforeReveal {
                        if choiceMismatch {
                            Text("选项与参考答案不一致，请选错因或记作辅助回顾。").font(.footnote)
                        } else {
                            Button("独立做对") { submit(.correct) }.buttonStyle(PocketActionStyle())
                        }
                        Button("仍有错误") { submit(.wrong) }.disabled(cause.isEmpty)
                    }
                    Button(hadAttemptBeforeReveal ? "用过提示" : "仅记辅助回顾") { submit(.assisted) }
                } else { Button("完成核对") { dismiss() } }
            }
        }
    }
    private func submit(_ result: RecallEvidence.Result) {
        guard revealed, !committed, result != .correct || !choiceMismatch, hadAttemptBeforeReveal || result == .assisted else { return }
        do {
            let latest = try store.saveRecall(key, kind: kind, result: result, cause: cause,
                                              owner: owner, version: version, id: ticket)
            committed = true
            if result == .assisted { hadAttemptBeforeReveal = false }
            message = result == .assisted ? "已记录辅助回顾，独立证据没有增加。" : latest.summary
            if !desktop { recordRedoEvidence(correct: result == .correct) }
        } catch { message = error.localizedDescription }
    }

    private func selected(_ key: String) -> Bool {
        guard let letter = key.uppercased().first else { return false }
        return given.uppercased().contains(letter)
    }

    private func select(_ key: String) {
        guard let letter = key.uppercased().first else { return }
        if record.type == "multiple" {
            var set = Set(given.uppercased().filter { $0.isLetter })
            if set.contains(letter) {
                set.remove(letter)
            } else {
                set.insert(letter)
            }
            given = set.sorted().map { String($0) }.joined()
        } else {
            given = selected(key) ? "" : key
        }
    }

    private func recordRedoEvidence(correct: Bool) {
        let durationSec = max(0, Int(Date().timeIntervalSince(openedAt)))
        let evidence: LearningEvidenceType = hadAttemptBeforeReveal
            ? (correct ? (kind == .delayed ? .spacedIndependentCorrect : .independentCorrect) : .independentIncorrect)
            : .afterAnswer
        let targetQuestionId = record.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? record.questionId
            : record.id
        let knowledge = record.point.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? []
            : [record.point]
        guard let event = LearningEventV1.answer(
            questionId: targetQuestionId,
            subject: record.subject,
            knowledgeIds: knowledge,
            evidence: evidence,
            result: hadAttemptBeforeReveal ? (correct ? "correct" : "incorrect") : nil,
            durationSec: durationSec
        ) else { return }
        let shouldEnqueue = hadAttemptBeforeReveal
        LearningEventStore.shared.record(event, enqueueReviewEvidence: shouldEnqueue)
        if shouldEnqueue {
            Task {
                if owner == store.spaceID, let client = await sync.activeClient(), owner == store.spaceID {
                    await LearningEventStore.shared.flushPending(using: client)
                }
            }
        }
    }
}

// MARK: - 拍照导入

struct MistakeImportSheet: View {
    @EnvironmentObject private var store: LocalStore
    @Environment(\.dismiss) private var dismiss

    @State private var subject = ""
    @State private var point = ""
    @State private var type = "single"
    @State private var stem = ""
    @State private var given = ""
    @State private var answer = ""
    @State private var analysis = ""
    @State private var reason = "概念不清"
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var recognizing = false
    @State private var errorText: String?

    private let subjects = ["语文", "数学", "英语", "物理", "化学", "生物", "地理", "政治", "历史"]

    private var canSave: Bool {
        !stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.control) {
                    sourceCard
                    basicCard
                    contentCard
                    Button {
                        ExamMistakeStore.addPhoto(subject: subject,
                                                  point: point,
                                                  type: type,
                                                  stem: stem.trimmingCharacters(in: .whitespacesAndNewlines),
                                                  given: given,
                                                  answer: answer.trimmingCharacters(in: .whitespacesAndNewlines),
                                                  analysis: analysis,
                                                  reason: reason,
                                                  in: store)
                        dismiss()
                    } label: {
                        Text("保存到错题本")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.5)
                }
                .padding(DS.Layout.gutter)
            }
            .background(DS.Palette.canvas.ignoresSafeArea())
            .navigationTitle("拍照导入错题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in
                Task { await recognize(image) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await recognize(image)
                }
            }
        }
    }

    private var sourceCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "PHOTO / 题目图片", tag: recognizing ? "识别中" : "可选")
                Text("拍照或选相册图片，自动识别题干；答案和考点可以手动补。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text3)
                HStack(spacing: DS.Spacing.sm) {
                    Button {
                        showCamera = true
                    } label: {
                        Text("拍照")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Text("从相册选")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost))
                }
                if let errorText {
                    Text(errorText)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.danger)
                }
            }
        }
    }

    private var basicCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "META / 分类")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(subjects, id: \.self) { name in
                            Button {
                                subject = name
                            } label: {
                                Chip(text: name, tint: subject == name ? DS.Palette.subject(name) : DS.Palette.text4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                field("科目", "例如：数学", text: $subject)
                field("考点", "例如：导数与单调性", text: $point)
                HStack(spacing: DS.Spacing.tight) {
                    Text("题型")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                        .frame(width: 44, alignment: .leading)
                    ForEach([("single", "单选"), ("multiple", "多选"), ("fill", "填空"), ("solve", "解答")], id: \.0) { item in
                        Button {
                            type = item.0
                        } label: {
                            Chip(text: item.1, tint: type == item.0 ? DS.Palette.accent : DS.Palette.text4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var contentCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "CONTENT / 题目与答案")
                field("题干", "识别后可在这里修改", text: $stem, lines: 4...12)
                field("我的答案", "当时写的答案（可空）", text: $given)
                field("正确答案", "必填", text: $answer)
                field("解析", "可空", text: $analysis, lines: 2...6)
                HStack(spacing: DS.Spacing.tight) {
                    Text("错因")
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                    ForEach(["概念不清", "计算失误", "审题不清", "思路缺失"], id: \.self) { preset in
                        Button {
                            reason = preset
                        } label: {
                            Chip(text: preset, tint: reason == preset ? DS.Palette.accent : DS.Palette.text4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func field(_ title: String, _ placeholder: String,
                       text: Binding<String>, lines: ClosedRange<Int> = 1...3) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(title)
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text5)
            TextField(placeholder, text: text, axis: .vertical)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text1)
                .lineLimit(lines)
                .padding(DS.Spacing.sm)
                .background(DS.Palette.accent.opacity(0.03))
                .overlay(Rectangle().stroke(DS.Palette.hairline, lineWidth: 1))
        }
    }

    private func recognize(_ image: UIImage) async {
        recognizing = true
        errorText = nil
        defer { recognizing = false }
        do {
            let lines = try await OCRService.recognize(image: image)
            let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                errorText = "没有识别到文字，可以手动填写题干。"
            } else {
                stem = text
            }
        } catch {
            errorText = "识别失败：\(error.localizedDescription)"
        }
    }
}
