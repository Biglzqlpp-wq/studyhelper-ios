import Foundation

// MARK: - 离线包数据模型
//
// 离线包只存「题面 + 本地答案副本」：
// - 题面来自 /api/exam/paper（考试时服务端本来就不下发答案）；
// - 答案来自现有题库 /api/exam/bank 或 /api/exam/by-knowledge。
// 判分完全按题库答案做字符串比对，不调用任何生成式模型。

struct OfflineAnswerKey: Codable, Equatable {
    var answer: String
    var analysis: String = ""
    var point: String = ""
    var type: String = ""
}

struct OfflineExamPaper: Codable, Identifiable {
    var paper: ExamPaper
    var answers: [String: OfflineAnswerKey]

    var id: String { paper.id }
}

enum OfflinePackKind: String, Codable {
    case paper
    case subject
    case unit

    var title: String {
        switch self {
        case .paper: return "整卷"
        case .subject: return "科目"
        case .unit: return "单元"
        }
    }
}

struct OfflineExamPack: Codable, Identifiable {
    var id: String
    var kind: OfflinePackKind
    var title: String
    var subject: String
    var createdAt: String
    var papers: [OfflineExamPaper]
    /// 单元包是本地拼出的试卷号，服务端不认识，只在本机判分与复盘。
    var submittable: Bool

    var questionCount: Int { papers.reduce(0) { $0 + $1.paper.questionCount } }
    var totalScore: Int {
        papers.reduce(0) { $0 + ($1.paper.totalScore ?? $1.paper.allQuestions.reduce(0) { $0 + $1.score }) }
    }
    var answeredCount: Int { papers.reduce(0) { $0 + $1.answers.count } }
}

/// 离线交卷后待补报的作答。联网时按原试卷 id 重新提交，服务端重新判分并落库。
struct OfflinePendingSubmission: Codable, Identifiable {
    var id: String
    var paperID: String
    var paperTitle: String
    var subject: String
    var answers: [String: String]
    var submittedAt: String
    var packID: String

    var answeredCount: Int {
        answers.values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }
}

enum OfflineSubmissionStore {
    static func fileURL(spaceID: String) -> URL {
        let name = spaceID
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return OfflineExamPaths.base
            .appendingPathComponent(name, isDirectory: true)
            .appendingPathComponent("pending.json")
    }

    static func load(spaceID: String) -> [OfflinePendingSubmission] {
        let url = fileURL(spaceID: spaceID)
        guard let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([OfflinePendingSubmission].self, from: data) else {
            return []
        }
        return rows.sorted { $0.submittedAt > $1.submittedAt }
    }

    static func save(_ rows: [OfflinePendingSubmission], spaceID: String) {
        let url = fileURL(spaceID: spaceID)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(rows)
            try data.write(to: url, options: .atomic)
        } catch {
            // 补报队列失败不阻断作答，下一次交卷会再尝试写入。
        }
    }

    static func enqueue(spaceID: String,
                        paper: ExamPaper,
                        answers: [String: String],
                        packID: String) {
        var rows = load(spaceID: spaceID)
        let row = OfflinePendingSubmission(id: "pending-" + UUID().uuidString,
                                           paperID: paper.id,
                                           paperTitle: paper.title,
                                           subject: paper.subject,
                                           answers: answers,
                                           submittedAt: TaskDate.stampFormatter.string(from: Date()),
                                           packID: packID)
        rows.removeAll { $0.paperID == paper.id }
        rows.insert(row, at: 0)
        if rows.count > 60 { rows.removeLast(rows.count - 60) }
        save(rows, spaceID: spaceID)
    }

    static func remove(id: String, spaceID: String) {
        save(load(spaceID: spaceID).filter { $0.id != id }, spaceID: spaceID)
    }
}

enum OfflineExamPaths {
    /// 离线包与补报队列放在 Documents/StudyHelper/OfflineExam 下，随 iTunes 文件共享可见。
    static var base: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs
            .appendingPathComponent("StudyHelper", isDirectory: true)
            .appendingPathComponent("OfflineExam", isDirectory: true)
    }

    static func directory(spaceID: String) -> URL {
        let name = spaceID
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return base.appendingPathComponent(name, isDirectory: true)
    }

    static func packURL(spaceID: String, packID: String) -> URL {
        directory(spaceID: spaceID).appendingPathComponent(packID + ".json")
    }
}