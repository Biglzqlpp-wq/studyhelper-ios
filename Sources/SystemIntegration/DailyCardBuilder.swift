import Foundation

/// 锁屏每日一卡：按天轮换「公式 / 易错点 / 单词」，内容只取自本机错题、
/// 笔记与词表；没有素材时给一条明确的内置兜底，不编造用户数据。
@MainActor
enum DailyCardBuilder {
    static let historyKey = "studyhelper.daily-card.history.v1"
    private static let historyLimit = 14
    private static var defaults: UserDefaults { .standard }

    static func today(store: LocalStore, date: Date = Date()) -> DailyCardContent {
        let key = TaskDate.dayKey(for: date)
        if let cached = cached(store: store, dateKey: key) { return cached }

        let card = build(store: store, date: date)
        save(card, to: store)
        return card
    }

    static func cached(store: LocalStore, dateKey: String) -> DailyCardContent? {
        history(store: store).first { $0.dateKey == dateKey }
    }

    static func history(store _: LocalStore, limit: Int = 14) -> [DailyCardContent] {
        guard let data = defaults.data(forKey: historyKey),
              let rows = try? JSONDecoder().decode([DailyCardContent].self, from: data) else {
            return []
        }
        return Array(rows.prefix(max(1, limit)))
    }

    // MARK: - 生成

    private static func build(store: LocalStore, date: Date) -> DailyCardContent {
        let key = TaskDate.dayKey(for: date)
        let day = Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 1
        let order: [DailyCardKind] = [.formula, .tip, .word]
        let first = order[day % order.count]

        let mistakes = ExamMistakeStore.records(from: store)
            .filter { !$0.mastered }
            .sorted { $0.lastWrongAt > $1.lastWrongAt }
        let notes = noteTexts(store: store)
        let vocab = VocabState(raw: store.rawValue(forKey: "ios.vocab"))
        var words = vocab.dueWords()
        if words.isEmpty { words = Array(vocab.freshWords().prefix(20)) }

        for kind in rotated(order, start: first) {
            switch kind {
            case .formula:
                if let card = formulaCard(mistakes: mistakes, notes: notes, dateKey: key, day: day) {
                    return card
                }
            case .tip:
                if let card = tipCard(mistakes: mistakes, notes: notes, dateKey: key, day: day) {
                    return card
                }
            case .word:
                if let card = wordCard(words: words, dateKey: key, day: day) {
                    return card
                }
            }
        }

        return DailyCardContent(
            dateKey: key,
            kind: .tip,
            title: "先记一条，再谈复习",
            body: "错题本与笔记还是空的；今天先把一道错题或一句笔记记下来，明天这张卡就有你自己的内容了。",
            detail: "这张卡每天从你的错题、笔记和到期单词里轮换一条。\n\n去「练习 → 错题本」记一道题，或在「学习 → 语音速记」说一句，都会成为后面的卡片素材。",
            source: "内置兜底 · 尚未积累素材"
        )
    }

    private static func formulaCard(mistakes: [ExamMistakeRecord],
                                    notes: [String],
                                    dateKey: String,
                                    day: Int) -> DailyCardContent? {
        let candidates = mistakes.filter { row in
            let text = row.analysis + row.answer
            return text.contains("=") || text.contains("公式") || text.contains("定理") || text.contains("法则")
        }
        if let row = pick(candidates, day: day) {
            let formula = firstLine(containing: ["=", "公式", "定理", "法则"], in: row.analysis)
                ?? firstLine(of: row.analysis)
                ?? row.answer
            let body = formula.isEmpty ? row.stem : formula
            let detail = [
                row.stem.isEmpty ? "" : "题目：\n" + row.stem,
                row.answer.isEmpty ? "" : "答案：\n" + row.answer,
                row.analysis.isEmpty ? "" : "解析：\n" + row.analysis
            ].filter { !$0.isEmpty }.joined(separator: "\n\n")
            return DailyCardContent(dateKey: dateKey, kind: .formula,
                                    title: row.pointText,
                                    body: clamp(body, 80),
                                    detail: detail.isEmpty ? body : detail,
                                    source: "错题本 · \(row.subjectText)")
        }
        if let note = pick(notes.filter { $0.contains("=") || $0.contains("公式") }, day: day) {
            return DailyCardContent(dateKey: dateKey, kind: .formula,
                                    title: "笔记里的公式",
                                    body: clamp(note, 80),
                                    detail: note,
                                    source: "笔记")
        }
        return nil
    }

    private static func tipCard(mistakes: [ExamMistakeRecord],
                                notes: [String],
                                dateKey: String,
                                day: Int) -> DailyCardContent? {
        if let row = pick(mistakes, day: day) {
            let tip = row.reason.isEmpty ? row.pointText : row.reason
            let detail = [
                row.stem.isEmpty ? "" : "题目：\n" + row.stem,
                row.given.isEmpty ? "" : "你写的：\n" + row.given,
                row.answer.isEmpty ? "" : "正确：\n" + row.answer,
                row.analysis.isEmpty ? "" : "解析：\n" + row.analysis
            ].filter { !$0.isEmpty }.joined(separator: "\n\n")
            return DailyCardContent(dateKey: dateKey, kind: .tip,
                                    title: tip,
                                    body: clamp(row.stem.isEmpty ? row.analysis : row.stem, 80),
                                    detail: detail.isEmpty ? tip : detail,
                                    source: "错题本 · \(row.subjectText) · \(row.pointText)")
        }
        if let note = pick(notes, day: day) {
            return DailyCardContent(dateKey: dateKey, kind: .tip,
                                    title: "笔记摘录",
                                    body: clamp(note, 80),
                                    detail: note,
                                    source: "笔记")
        }
        return nil
    }

    private static func wordCard(words: [VocabWord], dateKey: String, day: Int) -> DailyCardContent? {
        guard let word = pick(words, day: day) else { return nil }
        let body = [word.phonetic, word.pos, word.cn]
            .filter { !$0.isEmpty }
            .joined(separator: "  ")
        let example = word.examples.first ?? ""
        let detail = [
            body,
            example.isEmpty ? "" : "例句：\n" + example
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return DailyCardContent(dateKey: dateKey, kind: .word,
                                title: word.word,
                                body: clamp(body, 80),
                                detail: detail,
                                source: "词表 · 到期复习")
    }

    // MARK: - 存储

    private static func save(_ card: DailyCardContent, to store: LocalStore) {
        var rows = history(store: store, limit: historyLimit)
        rows.removeAll { $0.dateKey == card.dateKey }
        rows.insert(card, at: 0)
        if rows.count > historyLimit { rows.removeLast(rows.count - historyLimit) }
        guard let data = try? JSONEncoder().encode(rows) else { return }
        defaults.set(data, forKey: historyKey)
    }

    // MARK: - 工具

    private static func rotated(_ list: [DailyCardKind], start: DailyCardKind) -> [DailyCardKind] {
        guard let index = list.firstIndex(of: start) else { return list }
        return Array(list[index...]) + Array(list[..<index])
    }

    private static func pick<T>(_ rows: [T], day: Int) -> T? {
        guard !rows.isEmpty else { return nil }
        return rows[day % rows.count]
    }

    private static func noteTexts(store: LocalStore) -> [String] {
        let rows = store.rawValue(forKey: "ios.notes") as? [[String: Any]] ?? []
        return rows
            .sorted { ($0["at"] as? String ?? "") > ($1["at"] as? String ?? "") }
            .compactMap { ($0["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func firstLine(containing keys: [String], in text: String) -> String? {
        text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { line in keys.contains { line.contains($0) } }
    }

    private static func firstLine(of text: String) -> String? {
        text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }

    private static func clamp(_ text: String, _ limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.prefix(limit)) + "…"
    }
}