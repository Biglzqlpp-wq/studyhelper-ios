import Foundation

// MARK: - StudyHelper 2.0 P0 跨端核心契约
//
// 对齐 `StudyHelper/2.0/contracts.mjs` 与 `today-review-bridge.ps1`：
// 1. TaskIdentity：持久 UUID + legacyRefs（兼容旧 `"日期|时段|名称"` 复合键）；
// 2. LearningEventV1：严格区分独立答题证据与看答案/辅助证据，防止非独立作答污染掌握度与间隔调度；
// 3. TodayReviewEvidence：对应 `POST /api/today/review-evidence` 的幂等回执与终端状态。

enum TaskIdentityHelper {
    static func normalizedUUID(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard UUID(uuidString: trimmed) != nil else { return nil }
        return trimmed
    }

    static func makeUUID() -> String {
        UUID().uuidString.lowercased()
    }

    static func mergedLegacyRefs(_ existing: [String], currentKey: String) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for item in existing + [currentKey] {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            out.append(trimmed)
        }
        return out
    }
}

enum LearningEventType: String, Codable, Equatable {
    case answer
    case actionStarted = "action_started"
    case actionEnded = "action_ended"
}

enum LearningEvidenceType: String, Codable, Equatable {
    case independentCorrect = "independent_correct"
    case independentIncorrect = "independent_incorrect"
    case spacedIndependentCorrect = "spaced_independent_correct"
    case assisted
    case afterAnswer = "after_answer"
    case oral
    case selfReport = "self_report"
    case explanationRead = "explanation_read"

    var isIndependent: Bool {
        switch self {
        case .independentCorrect, .independentIncorrect, .spacedIndependentCorrect:
            return true
        case .assisted, .afterAnswer, .oral, .selfReport, .explanationRead:
            return false
        }
    }

    var expectedResult: String? {
        switch self {
        case .independentCorrect, .spacedIndependentCorrect:
            return "correct"
        case .independentIncorrect:
            return "incorrect"
        case .assisted, .afterAnswer, .oral, .selfReport, .explanationRead:
            return nil
        }
    }
}

enum LearningActionResult: String, Codable, Equatable {
    case completed
    case endedEarly = "ended_early"
    case rest
}

struct LearningEventV1: Codable, Equatable, Identifiable {
    var eventId: String
    var timestamp: String
    var source: String
    var type: String
    var subject: String?
    var knowledgeIds: [String]
    var questionId: String?
    var result: String?
    var durationSec: Int?
    var assisted: Bool
    var taskId: String?
    var evidenceType: String?
    var schemaVersion: Int

    var id: String { eventId }

    var isIndependentAnswerEvidence: Bool {
        type == LearningEventType.answer.rawValue
            && !assisted
            && (evidenceType == LearningEvidenceType.independentCorrect.rawValue
                || evidenceType == LearningEvidenceType.independentIncorrect.rawValue)
    }

    static func isoTimestamp(_ date: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone.current
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func answer(questionId: String,
                       subject: String?,
                       knowledgeIds: [String],
                       evidence: LearningEvidenceType,
                       result: String?,
                       durationSec: Int? = nil,
                       taskId: String? = nil,
                       at date: Date = Date()) -> LearningEventV1? {
        let qid = questionId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !qid.isEmpty else { return nil }

        let assisted = !evidence.isIndependent
        let normalizedResult: String?
        if let expected = evidence.expectedResult {
            normalizedResult = expected
        } else {
            normalizedResult = result
        }
        if evidence.isIndependent && normalizedResult != evidence.expectedResult {
            return nil
        }

        let cleanPoints = Array(Set(knowledgeIds.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })).sorted()

        let cleanSubject = subject?.trimmingCharacters(in: .whitespacesAndNewlines)
        return LearningEventV1(
            eventId: TaskIdentityHelper.makeUUID(),
            timestamp: isoTimestamp(date),
            source: "ios",
            type: LearningEventType.answer.rawValue,
            subject: (cleanSubject?.isEmpty == false) ? cleanSubject : nil,
            knowledgeIds: cleanPoints,
            questionId: qid,
            result: normalizedResult,
            durationSec: durationSec.map { max(0, $0) },
            assisted: assisted,
            taskId: TaskIdentityHelper.normalizedUUID(taskId),
            evidenceType: evidence.rawValue,
            schemaVersion: 1
        )
    }

    static func actionEnded(taskId: String,
                            subject: String?,
                            result: LearningActionResult,
                            durationSec: Int,
                            at date: Date = Date()) -> LearningEventV1? {
        guard let uuid = TaskIdentityHelper.normalizedUUID(taskId) else { return nil }
        let cleanSubject = subject?.trimmingCharacters(in: .whitespacesAndNewlines)
        return LearningEventV1(
            eventId: TaskIdentityHelper.makeUUID(),
            timestamp: isoTimestamp(date),
            source: "ios",
            type: LearningEventType.actionEnded.rawValue,
            subject: (cleanSubject?.isEmpty == false) ? cleanSubject : nil,
            knowledgeIds: [],
            questionId: nil,
            result: result.rawValue,
            durationSec: max(0, durationSec),
            assisted: false,
            taskId: uuid,
            evidenceType: nil,
            schemaVersion: 1
        )
    }
}

struct TodayReviewReceipt: Codable, Equatable {
    var eventId: String
    var questionId: String
    var disposition: String       // scheduled | history_only | rejected
    var nextDue: String?
    var reviewDate: String?
    var code: String?
    var recordedAt: String
}

struct PendingLegacyReviewGrade: Codable, Equatable, Identifiable {
    var id: String
    var key: String
    var grade: String
    var minutes: Int
    var createdAt: String
}

enum TodayReviewEvidenceOutcome: Equatable {
    case saved(disposition: String, nextDue: String?, reviewDate: String?)
    case authRequired
    case unsupported
    case retryable
    case rejected(code: String)
}
