import Foundation
import SwiftUI

// MARK: - 五类错因
//
// 只用固定枚举与文本规则推断，不接入任何生成式模型。
// 错因标签既可以在错题详情里手动改，也会在试卷判错时按题目类型给默认值。

enum MistakeReasonTag: String, CaseIterable, Identifiable, Codable {
    case concept
    case calculation
    case reading
    case expression
    case time

    var id: String { rawValue }

    var title: String {
        switch self {
        case .concept: return "概念不清"
        case .calculation: return "计算失误"
        case .reading: return "审题"
        case .expression: return "表达"
        case .time: return "时间分配"
        }
    }

    var shortTitle: String {
        switch self {
        case .concept: return "概念"
        case .calculation: return "计算"
        case .reading: return "审题"
        case .expression: return "表达"
        case .time: return "时间"
        }
    }

    var icon: String {
        switch self {
        case .concept: return "book.closed"
        case .calculation: return "function"
        case .reading: return "eye"
        case .expression: return "text.alignleft"
        case .time: return "clock"
        }
    }

    var color: Color {
        switch self {
        case .concept: return DS.Palette.cold
        case .calculation: return DS.Palette.warning
        case .reading: return DS.Palette.rust
        case .expression: return DS.Palette.success
        case .time: return DS.Palette.accent
        }
    }

    /// 错因 → 下一次怎么练。周报直接用这句话给建议。
    var advice: String {
        switch self {
        case .concept:
            return "回到课本定义与例题，先用自己的话复述概念，再做 2 道同考点基础题。"
        case .calculation:
            return "把每一步写在纸上，先算符号与单位，再代数字；错题旁边标出算错的那一步。"
        case .reading:
            return "读题时圈出条件、限定词与问法，答完后逐条回勾，确认没有漏条件。"
        case .expression:
            return "先列要点再成句；主观题按「结论—依据—总结」写，避免口语化。"
        case .time:
            return "按分值分配时间，超过 2 分钟没有思路就先标记跳过，最后统一回看。"
        }
    }

    /// 老数据没有标签时，从自由文本 reason 推断；推断不出按「概念不清」兜底。
    static func infer(from reason: String) -> String {
        let text = reason.lowercased()
        if text.isEmpty { return MistakeReasonTag.concept.rawValue }
        if text.contains("未作答") || text.contains("没做完") || text.contains("来不及")
            || text.contains("超时") || text.contains("时间") {
            return MistakeReasonTag.time.rawValue
        }
        if text.contains("计算") || text.contains("算错") || text.contains("符号")
            || text.contains("单位") || text.contains("运算") {
            return MistakeReasonTag.calculation.rawValue
        }
        if text.contains("审题") || text.contains("看错") || text.contains("漏看")
            || text.contains("条件") || text.contains("问法") || text.contains("粗心") {
            return MistakeReasonTag.reading.rawValue
        }
        if text.contains("表达") || text.contains("表述") || text.contains("书写")
            || text.contains("语言") || text.contains("步骤") || text.contains("答案不完整") {
            return MistakeReasonTag.expression.rawValue
        }
        return MistakeReasonTag.concept.rawValue
    }

    static func resolve(_ raw: String) -> MistakeReasonTag {
        MistakeReasonTag(rawValue: raw) ?? .concept
    }
}

// MARK: - 每周错因汇总

struct MistakeReasonCount: Identifiable, Equatable {
    let tag: MistakeReasonTag
    let count: Int
    var id: String { tag.rawValue }
}

struct MistakeWeeklySummary: Equatable {
    let start: String
    let end: String
    let total: Int
    let top: [MistakeReasonCount]
    let subjectCounts: [String: Int]

    static func build(records: [ExamMistakeRecord], reference: Date = Date()) -> MistakeWeeklySummary {
        let calendar = Calendar.current
        let endDate = calendar.startOfDay(for: reference)
        let startDate = calendar.date(byAdding: .day, value: -6, to: endDate) ?? endDate
        let startKey = TaskDate.dayFormatter.string(from: startDate)
        let endKey = TaskDate.dayFormatter.string(from: endDate)

        var tagCounts: [MistakeReasonTag: Int] = [:]
        var subjectCounts: [String: Int] = [:]
        var total = 0

        for record in records {
            guard let date = MistakeDate.parse(record.lastWrongAt.isEmpty ? record.firstWrongAt : record.lastWrongAt) else {
                continue
            }
            let key = TaskDate.dayFormatter.string(from: date)
            guard key >= startKey, key <= endKey else { continue }
            total += 1
            let tag = MistakeReasonTag.resolve(record.reasonTag)
            tagCounts[tag, default: 0] += 1
            subjectCounts[record.subjectText, default: 0] += 1
        }

        let top = tagCounts
            .map { MistakeReasonCount(tag: $0.key, count: $0.value) }
            .sorted { left, right in
                if left.count == right.count { return left.tag.rawValue < right.tag.rawValue }
                return left.count > right.count
            }
            .prefix(3)

        return MistakeWeeklySummary(start: startKey, end: endKey, total: total,
                                    top: Array(top), subjectCounts: subjectCounts)
    }

    var isEmpty: Bool { total == 0 }
}

// MARK: - 变式题缓存与训练

/// 题库变式题的最小副本。答案只来自现有题库，不做任何生成。
struct VariantQuestion: Codable, Identifiable, Equatable {
    var id: String
    var subject: String
    var point: String
    var type: String
    var stem: String
    var options: [MistakeOption]
    var answer: String
    var analysis: String
    var difficulty: Int

    var isObjective: Bool {
        ["single", "multiple", "judge", "fill"].contains(type)
    }
}

enum VariantBankCache {
    private static var directory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs
            .appendingPathComponent("StudyHelper", isDirectory: true)
            .appendingPathComponent("QuestionCache", isDirectory: true)
    }

    private static func token(_ text: String) -> String {
        let data = Data(text.utf8)
        let hash = data.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1) }
        return String(hash, radix: 16)
    }

    private static func fileURL(subject: String, point: String) -> URL {
        directory.appendingPathComponent("variant-\(token(subject + "|" + point)).json")
    }

    static func load(subject: String, point: String) -> [VariantQuestion] {
        let url = fileURL(subject: subject, point: point)
        guard let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([VariantQuestion].self, from: data) else {
            return []
        }
        return rows
    }

    static func save(_ rows: [VariantQuestion], subject: String, point: String) {
        guard !rows.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Array(rows.prefix(200)))
            try data.write(to: fileURL(subject: subject, point: point), options: .atomic)
        } catch {
            // 缓存失败不影响本次训练，下次联网再写。
        }
    }

    static func store(questions: [ExamQuestion], subject: String, point: String) {
        let rows = questions.compactMap { question -> VariantQuestion? in
            guard let answer = question.answer, !answer.isEmpty else { return nil }
            return VariantQuestion(id: question.id,
                                   subject: question.subject ?? subject,
                                   point: question.knowledge.first ?? point,
                                   type: question.type ?? "single",
                                   stem: question.stem,
                                   options: question.options.map { MistakeOption(k: $0.k, v: $0.v) },
                                   answer: answer,
                                   analysis: question.analysis ?? "",
                                   difficulty: question.difficulty ?? 0)
        }
        guard !rows.isEmpty else { return }
        var merged = load(subject: subject, point: point)
        var ids = Set(merged.map(\.id))
        for row in rows where ids.insert(row.id).inserted {
            merged.append(row)
        }
        save(merged, subject: subject, point: point)
    }
}

@MainActor
final class VariantPracticeStore: ObservableObject {
    struct StepResult: Equatable {
        let correct: Bool
        let expected: String
        let given: String
        let analysis: String
    }

    let record: ExamMistakeRecord
    /// 计划做两轮：第一轮同类变式，第二轮二次复盘。
    let totalRounds = 2

    @Published private(set) var questions: [VariantQuestion] = []
    @Published private(set) var round = 0
    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published private(set) var stepResult: StepResult?
    @Published private(set) var finished = false
    @Published private(set) var correctRounds = 0

    private weak var store: LocalStore?
    private var sourceSpace = ""
    private var sourceVersion = -1
    private var client: APIClient?
    private var usedIDs: Set<String> = []

    var current: VariantQuestion? {
        guard questions.indices.contains(round) else { return nil }
        return questions[round]
    }

    init(record: ExamMistakeRecord, store: LocalStore?, client: APIClient?) {
        self.record = record
        self.store = store
        self.sourceSpace = store?.spaceID ?? ""
        self.sourceVersion = store?.dataVersion ?? -1
        self.client = client
    }

    func configure(store: LocalStore?, client: APIClient?) {
        self.store = store
        self.client = client
    }

    func load() async {
        guard questions.isEmpty, !loading else { return }
        loading = true
        errorText = nil
        defer { loading = false }

        let point = record.point
        let subject = record.subject
        var pool = VariantBankCache.load(subject: subject, point: point)
        if pool.isEmpty, let client {
            if let response = try? await client.examByKnowledge(point: point, limit: 60) {
                VariantBankCache.store(questions: response.questions, subject: subject, point: point)
                pool = VariantBankCache.load(subject: subject, point: point)
            } else if let response = try? await client.examBank(subject: subject, point: point, limit: 60) {
                VariantBankCache.store(questions: response.rows, subject: subject, point: point)
                pool = VariantBankCache.load(subject: subject, point: point)
            }
        }

        let filtered = pool.filter { row in
            row.id != record.questionId && !row.answer.isEmpty && !row.stem.isEmpty &&
            row.stem.trimmingCharacters(in: .whitespacesAndNewlines) != record.stem.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard store?.spaceID == sourceSpace else { return }
        let samePoint = filtered.filter { !$0.point.isEmpty && $0.point == point && $0.subject == subject }
        let ordered = samePoint
            .sorted { left, right in
                if left.type == record.type && right.type != record.type { return true }
                if right.type == record.type && left.type != record.type { return false }
                return left.id < right.id
            }

        questions = Array(ordered.prefix(totalRounds))
        usedIDs = Set(questions.map(\.id))
        if questions.isEmpty {
            errorText = "本地题库还没有这个考点的变式题。联网后打开一次错题本，会自动缓存同考点题目。"
        }
    }

    func submit(_ given: String) {
        guard let current, stepResult == nil else { return }
        let normalizedGiven = Self.normalize(given, type: current.type)
        let normalizedAnswer = Self.normalize(current.answer, type: current.type)
        let correct = !normalizedGiven.isEmpty && normalizedGiven == normalizedAnswer
        stepResult = StepResult(correct: correct,
                                expected: current.answer,
                                given: given,
                                analysis: current.analysis)
        if correct { correctRounds += 1 }
        if let store {
            guard sourceSpace == store.spaceID, sourceVersion == store.dataVersion else {
                errorText = "计划已变化，请重新打开练习。"; return
            }
            let key = "ios:" + record.id
            guard store.recall(key).stage >= 1 else {
                GlobalToastCenter.shared.show("本轮作为练习。先独立通过原题再记录变式证据。")
                return
            }
            do {
                try store.saveRecall(key, kind: .variant, result: correct ? .correct : .wrong,
                                     cause: correct ? "" : "变式迁移", owner: sourceSpace, version: sourceVersion,
                                     id: UUID().uuidString)
                sourceVersion = store.dataVersion
            } catch { errorText = error.localizedDescription }
        }
    }

    func nextRound() {
        stepResult = nil
        if round + 1 < questions.count {
            round += 1
        } else {
            finished = true
        }
    }

    private static func normalize(_ text: String, type: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if type == "multiple" || type == "single" || type == "judge" {
            return trimmed.uppercased().filter { $0.isLetter }.sorted().map(String.init).joined()
        }
        return trimmed
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "。", with: ".")
            .lowercased()
    }
}
