import Foundation

// MARK: - 每日问卷题目与存档

/// 单题形态。choice 单选、number 数字、text 多行文本。
enum SurveyQuestionKind: String {
    case choice
    case number
    case text
}

struct SurveyQuestion: Identifiable, Equatable {
    let id: String
    let kind: SurveyQuestionKind
    let title: String
    var hint: String? = nil
    var options: [String] = []
    var unit: String? = nil
    var placeholder: String? = nil
    /// 必答题没填时不允许前进（会给出明确提示，不会静默无反应）。
    var required: Bool = true
}

/// 一次打卡的完整作答。
struct SurveyAnswer: Identifiable, Equatable {
    let id: String          // 题目 id
    let title: String       // 题干快照，方便日后题干改了也能读懂旧存档
    let value: String

    var summary: String { value.isEmpty ? "—" : value }
}

struct SurveyRecord: Identifiable, Equatable {
    let date: String        // yyyy-MM-dd
    let at: String          // 提交时间 yyyy/MM/dd HH:mm:ss
    let answers: [SurveyAnswer]

    var id: String { date }

    func value(for qid: String) -> String {
        answers.first { $0.id == qid }?.value ?? ""
    }

    /// 存档里一眼能看懂的摘要。
    var summary: String {
        var parts: [String] = []
        let sleep = value(for: "sleep_hours")
        if !sleep.isEmpty { parts.append("睡眠 \(sleep) h") }
        let mood = value(for: "mood")
        if !mood.isEmpty { parts.append(mood) }
        let focus = value(for: "focus_minutes")
        if !focus.isEmpty { parts.append("专注 \(focus) 分钟") }
        let stuck = value(for: "stuck_subject")
        if !stuck.isEmpty && stuck != "都不卡" { parts.append("卡在\(stuck)") }
        return parts.isEmpty ? "已提交 \(answers.count) 题" : parts.joined(separator: " · ")
    }
}

/// 每日 8 题。题号、选项与网页端每日打卡口径保持一致（睡眠 / 状态 / 任务 / 专注 / 卡点）。
enum SurveyCatalog {
    static let questions: [SurveyQuestion] = [
        SurveyQuestion(id: "sleep_hours", kind: .number,
                       title: "昨晚睡了多久？",
                       hint: "按小时填，例如 7.5。",
                       unit: "小时"),
        SurveyQuestion(id: "mood", kind: .choice,
                       title: "今天的状态怎么样？",
                       hint: "如实选就好，只用来生成明天的建议。",
                       options: ["精神不错", "一般", "有点累", "很疲惫"]),
        SurveyQuestion(id: "task_progress", kind: .choice,
                       title: "今天的计划任务完成到什么程度？",
                       options: ["全部完成", "完成大半", "完成一半", "基本没动", "今天没排任务"]),
        SurveyQuestion(id: "focus_minutes", kind: .number,
                       title: "今天有效学习（专注）了多久？",
                       hint: "按分钟填，估算即可。",
                       unit: "分钟"),
        SurveyQuestion(id: "blocker", kind: .choice,
                       title: "今天最影响你状态的是？",
                       options: ["睡眠不足，注意力涣散", "任务排太满，一直赶进度", "某科卡住，情绪受影响", "状态不错，按计划推进"]),
        SurveyQuestion(id: "stuck_subject", kind: .choice,
                       title: "哪一科最卡？",
                       options: ["语文", "数学", "英语", "物理", "化学", "地理", "都不卡"]),
        SurveyQuestion(id: "mistake", kind: .choice,
                       title: "今天的错题整理了吗？",
                       options: ["全部整理", "整理了一部分", "还没整理", "今天没错题"]),
        SurveyQuestion(id: "tomorrow", kind: .text,
                       title: "明天最重要的一件事 / 补充说明",
                       hint: "选填，一两句就行。",
                       placeholder: "例：数学导数部分还是不稳，明天想先做基础题。",
                       required: false)
    ]
}

/// 问卷存档：主存档 `ios.survey`，一天一条，按日期倒序。
/// 结构与 `ios.sleep` 同构（键 = 日期），桌面端未接入前不参与解析。
@MainActor
enum SurveyData {
    static let storageKey = "ios.survey"

    static func load(_ store: LocalStore) -> [SurveyRecord] {
        guard let dict = store.rawValue(forKey: storageKey) as? [String: Any] else { return [] }
        return dict.compactMap { date, raw -> SurveyRecord? in
            guard let row = raw as? [String: Any] else { return nil }
            let answers = (row["answers"] as? [[String: Any]] ?? []).compactMap { item -> SurveyAnswer? in
                guard let qid = item["qid"] as? String else { return nil }
                return SurveyAnswer(id: qid,
                                    title: item["title"] as? String ?? qid,
                                    value: item["value"] as? String ?? "")
            }
            return SurveyRecord(date: date,
                                at: row["at"] as? String ?? "",
                                answers: answers)
        }
        .sorted { $0.date > $1.date }
    }

    static func record(on date: String, in store: LocalStore) -> SurveyRecord? {
        load(store).first { $0.date == date }
    }

    static func todayKey(_ date: Date = Date()) -> String {
        TaskDate.dayKey(for: date)
    }

    /// 写入/覆盖当天记录。覆盖是产品既定行为（网页端同样会覆盖并提示）。
    static func save(_ record: SurveyRecord, to store: LocalStore) {
        let rows: [[String: Any]] = record.answers.map { answer in
            ["qid": answer.id, "title": answer.title, "value": answer.value]
        }
        store.mutate { root in
            var dict = root[storageKey] as? [String: Any] ?? [:]
            dict[record.date] = ["at": record.at, "answers": rows]
            // 只保留最近 400 天，避免存档无限膨胀。
            if dict.count > 400 {
                for key in dict.keys.sorted().prefix(dict.count - 400) {
                    dict.removeValue(forKey: key)
                }
            }
            root[storageKey] = dict
        }
    }
}
