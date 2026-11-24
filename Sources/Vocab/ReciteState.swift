import Foundation

// MARK: - 默写判定
//
// 高考情景默写只看“句子对不对”，标点、空格、全半角都不参与比对；
// 允许少量错字判为“接近”，避免因为一个同音字把整句判死。

enum ReciteVerdict: String, Equatable {
    case right
    case close
    case wrong

    var title: String {
        switch self {
        case .right: return "正确"
        case .close: return "接近"
        case .wrong: return "再对照"
        }
    }
}

enum ReciteGrader {
    private static let ignored = CharacterSet.punctuationCharacters
        .union(.symbols)
        .union(.whitespacesAndNewlines)

    private static let cjkMarks = Set("，。；：？！“”‘’、（）《》〈〉…—·「」『』")

    static func normalize(_ text: String) -> String {
        let scalars = text.unicodeScalars.filter { scalar in
            !ignored.contains(scalar) && !cjkMarks.contains(Character(scalar))
        }
        return String(String.UnicodeScalarView(scalars))
    }

    static func grade(_ input: String, answer: String) -> ReciteVerdict {
        let a = normalize(input)
        let b = normalize(answer)
        guard !a.isEmpty else { return .wrong }
        if a == b { return .right }
        // 把两句分开逐句比对：允许只写半句时判“接近”。
        let partsA = splitClauses(input)
        let partsB = splitClauses(answer)
        if partsA.count > 1, partsA.count == partsB.count {
            var allRight = true
            var anyRight = false
            for (lhs, rhs) in zip(partsA, partsB) {
                if lhs == rhs { anyRight = true } else { allRight = false }
            }
            if allRight { return .right }
            if anyRight { return .close }
        }
        let distance = levenshtein(a, b)
        let length = max(a.count, b.count)
        guard length > 0 else { return .wrong }
        let ratio = 1.0 - Double(distance) / Double(length)
        if ratio >= 0.88 { return .close }
        if a.count >= 4, b.contains(a) { return .close }
        return .wrong
    }

    private static func splitClauses(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: "，,；;。！!？?"))
            .map { normalize($0) }
            .filter { !$0.isEmpty }
    }

    private static func levenshtein(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}

// MARK: - 背诵存档

struct ReciteEssay: Identifiable, Equatable {
    let id: String
    var title: String
    var text: String
    var createdAt: String
}

/// `ios.recite` 存档：篇目选择、每日篇数、英语范文、每日完成与默写结果。
///
/// 设计成纯值类型，页面用 `@State` 持有，改动后由页面统一写回 LocalStore；
/// 每日完成只保留最近 120 天，避免长期使用后存档无限增长。
struct ReciteStore: Equatable {
    var selected: Set<String> = Set(ReciteLibrary.defaultSelection)
    var dailyCount: Int = 2
    var essays: [ReciteEssay] = []
    var done: [String: Set<String>] = [:]
    var quiz: [String: String] = [:]

    init(raw: Any?) {
        guard let dict = raw as? [String: Any] else { return }

        if let list = dict["selected"] as? [String] {
            selected = Set(list.filter { ReciteLibrary.byID[$0] != nil })
        }
        if let value = dict["dailyCount"] as? NSNumber {
            dailyCount = min(6, max(1, value.intValue))
        }
        if let rows = dict["essays"] as? [[String: Any]] {
            essays = rows.compactMap { row in
                guard let id = row["id"] as? String,
                      let title = row["title"] as? String,
                      let text = row["text"] as? String else { return nil }
                return ReciteEssay(id: id,
                                   title: title,
                                   text: text,
                                   createdAt: row["createdAt"] as? String ?? "")
            }
        }
        if let rows = dict["done"] as? [String: [String]] {
            var result: [String: Set<String>] = [:]
            for (day, list) in rows { result[day] = Set(list) }
            done = result
        }
        if let rows = dict["quiz"] as? [String: String] {
            quiz = rows
        }
    }

    var payload: [String: Any] {
        var doneOut: [String: [String]] = [:]
        let cutoff = VocabDate.days(-120, from: VocabDate.key())
        for (day, list) in done where day >= cutoff {
            doneOut[day] = Array(list).sorted()
        }
        return [
            "version": 1,
            "selected": Array(selected).sorted(),
            "dailyCount": dailyCount,
            "essays": essays.map {
                ["id": $0.id, "title": $0.title, "text": $0.text, "createdAt": $0.createdAt]
            },
            "done": doneOut,
            "quiz": quiz
        ]
    }

    // MARK: - 每日轮换

    /// 同一天进入页面顺序不变，换天再往后顺延；只从已选篇目里取。
    func dailyPassages(today: String = VocabDate.key()) -> [RecitePassage] {
        let list = ReciteLibrary.passages.filter { selected.contains($0.id) }
        guard !list.isEmpty else { return [] }
        let count = min(max(dailyCount, 1), list.count)
        let start = Self.dayIndex(today) % list.count
        return (0..<count).map { list[(start + $0) % list.count] }
    }

    func isDone(_ key: String, today: String = VocabDate.key()) -> Bool {
        done[today]?.contains(key) ?? false
    }

    mutating func toggleDone(_ key: String, today: String = VocabDate.key()) {
        var list = done[today] ?? []
        if list.contains(key) { list.remove(key) } else { list.insert(key) }
        done[today] = list
    }

    // MARK: - 默写统计

    func quizStats() -> (right: Int, total: Int) {
        let ids = ReciteLibrary.passages
            .filter { selected.contains($0.id) }
            .flatMap { $0.questions.map(\.id) }
        let answered = ids.compactMap { quiz[$0] }
        return (answered.filter { $0 == ReciteVerdict.right.rawValue }.count, answered.count)
    }

    static func dayIndex(_ key: String) -> Int {
        guard let date = VocabDate.fmt.date(from: key),
              let base = VocabDate.fmt.date(from: "2001-01-01") else { return 0 }
        return Calendar.current.dateComponents([.day], from: base, to: date).day ?? 0
    }
}

// MARK: - 短期词表
//
// 「短期要求背的单词」独立存 `ios.vocabShort`，与高考词库分开：
// 高考词表来自 Resources/Vocab；短期词由用户粘贴录入，可随时删改。
// 短期词的 id 统一加 `short:` 前缀，避免和高考词共用复习进度。

enum ShortVocabStore {
    static let prefix = "short:"

    static func load(from raw: Any?) -> [VocabWord] {
        guard let dict = raw as? [String: Any],
              let rows = dict["words"] as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard let word = row["w"] as? String else { return nil }
            let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return VocabWord(word: trimmed,
                             phonetic: row["ipa"] as? String ?? "",
                             pos: row["pos"] as? String ?? "",
                             cn: row["cn"] as? String ?? "",
                             examples: row["ex"] as? [String] ?? [],
                             id: prefix + trimmed.lowercased())
        }
    }

    static func payload(_ words: [VocabWord]) -> [String: Any] {
        [
            "version": 1,
            "words": words.map { word in
                [
                    "w": word.word,
                    "ipa": word.phonetic,
                    "pos": word.pos,
                    "cn": word.cn,
                    "ex": word.examples
                ]
            }
        ]
    }

    /// 支持两种粘贴格式：
    /// 1. `word|音标|词性|中文|例句`（与词库同格式）
    /// 2. `word 中文` / `word<Tab>中文`（每行一条）
    static func parse(_ text: String) -> [VocabWord] {
        var result: [VocabWord] = []
        var seen: Set<String> = []
        for line in text.components(separatedBy: .newlines) {
            let raw = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, !raw.hasPrefix("#") else { continue }

            var word = ""
            var phonetic = ""
            var pos = ""
            var cn = ""
            var examples: [String] = []

            let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if parts.count >= 4 {
                word = parts[0]
                phonetic = parts[1]
                pos = parts[2]
                cn = parts[3]
                if parts.count >= 5, !parts[4].isEmpty { examples = [parts[4]] }
            } else {
                var comps = raw.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
                guard !comps.isEmpty else { continue }
                // 兼容 “1. abandon 放弃” 这类带序号的粘贴。
                if cleanWord(comps[0]).isEmpty, comps.count >= 2 {
                    comps.removeFirst()
                }
                guard comps.count >= 2 else { continue }
                word = comps[0]
                cn = comps.dropFirst().joined(separator: " ")
            }

            word = cleanWord(word)
            guard !word.isEmpty,
                  word.lowercased().unicodeScalars.first.map({ $0.value >= 97 && $0.value <= 122 }) == true else { continue }
            let key = word.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(VocabWord(word: word,
                                    phonetic: phonetic,
                                    pos: pos,
                                    cn: cn,
                                    examples: examples,
                                    id: prefix + key))
        }
        return result
    }

    private static func cleanWord(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: "0123456789.、)）(（•-· "))
    }
}
