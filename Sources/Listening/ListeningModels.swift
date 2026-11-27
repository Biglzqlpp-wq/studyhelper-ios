import Foundation

// MARK: - 随包素材与服务端响应

struct ListeningBook: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    var publisher: String = ""
    var stage: String = ""
}

struct ListeningBank: Codable {
    var ver: Int = 0
    var books: [ListeningBook] = []
    var items: [ListeningMaterial] = []

    static let bundled: ListeningBank? = {
        guard let url = Bundle.main.url(forResource: "listening-bank",
                                        withExtension: "json",
                                        subdirectory: "Listening"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ListeningBank.self, from: data)
    }()
}

/// `ans` 只在随包素材里下发；服务端列表故意不返回答案。
struct ListeningMaterial: Identifiable, Codable, Equatable {
    var id: String
    var book: String = ""
    var unit: String = ""
    var text: String = ""
    var zh: String = ""
    var q: String = ""
    var opts: [String] = []
    var ans: Int?
    var heard: Bool = false
    var heardAt: String?
    var answered: Bool = false
    var lastCorrect: Bool?

    var sentences: [ListeningSentence] { ListeningSentence.split(text) }

    init(id: String, book: String = "", unit: String = "", text: String = "",
         zh: String = "", q: String = "", opts: [String] = [], ans: Int? = nil,
         heard: Bool = false, heardAt: String? = nil, answered: Bool = false,
         lastCorrect: Bool? = nil) {
        self.id = id
        self.book = book
        self.unit = unit
        self.text = text
        self.zh = zh
        self.q = q
        self.opts = opts
        self.ans = ans
        self.heard = heard
        self.heardAt = heardAt
        self.answered = answered
        self.lastCorrect = lastCorrect
    }

    enum CodingKeys: String, CodingKey {
        case id, book, unit, text, zh, q, opts, ans, heard, heardAt, answered, lastCorrect
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        book = try c.decodeIfPresent(String.self, forKey: .book) ?? ""
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? ""
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        zh = try c.decodeIfPresent(String.self, forKey: .zh) ?? ""
        q = try c.decodeIfPresent(String.self, forKey: .q) ?? ""
        opts = try c.decodeIfPresent([String].self, forKey: .opts) ?? []
        ans = try c.decodeIfPresent(Int.self, forKey: .ans)
        heard = try c.decodeIfPresent(Bool.self, forKey: .heard) ?? false
        heardAt = try c.decodeIfPresent(String.self, forKey: .heardAt)
        answered = try c.decodeIfPresent(Bool.self, forKey: .answered) ?? false
        lastCorrect = try c.decodeIfPresent(Bool.self, forKey: .lastCorrect)
    }
}

struct ListeningServerBook: Codable {
    var id: String = ""
    var name: String = ""
    var publisher: String = ""
    var stage: String = ""
    var count: Int = 0
}

struct ListeningAnswerResult: Codable, Equatable {
    var id: String = ""
    var correct: Bool = false
    var ans: Int = 0
    var choice: Int = 0
    var zh: String = ""
    var text: String = ""
}

struct ListeningAPIResponse: Decodable {
    var ok: Bool = false
    var book: String?
    var books: [ListeningServerBook] = []
    var items: [ListeningMaterial] = []
    var unheard: Int?
    var target: Int?
    var total: Int?
    var today: Int?
    var right: Int?
    var lastAnswer: ListeningAnswerResult?
    var error: String?
}

// MARK: - 句子与点词

struct ListeningSentence: Equatable, Identifiable {
    let text: String
    let tokens: [ListeningWordToken]
    var id: String { text }

    static func split(_ text: String) -> [ListeningSentence] {
        let pattern = #"(?<=[.!?])\s+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return text.isEmpty ? [] : [make(text)]
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var result: [ListeningSentence] = []
        var cursor = 0
        for match in matches {
            let end = match.range.location
            let part = ns.substring(with: NSRange(location: cursor, length: end - cursor))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !part.isEmpty { result.append(make(part)) }
            cursor = match.range.location + match.range.length
        }
        let tail = ns.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { result.append(make(tail)) }
        return result
    }

    private static func make(_ text: String) -> ListeningSentence {
        ListeningSentence(text: text, tokens: ListeningWordToken.split(text))
    }
}

struct ListeningWordToken: Equatable {
    let prefix: String
    let word: String
    let suffix: String

    var key: String {
        word.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "'’"))
    }

    static func split(_ text: String) -> [ListeningWordToken] {
        guard let regex = try? NSRegularExpression(pattern: #"[A-Za-z]+(?:['’][A-Za-z]+)?"#) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var result: [ListeningWordToken] = []
        var cursor = 0
        for (index, match) in matches.enumerated() {
            let next = index + 1 < matches.count ? matches[index + 1].range.location : ns.length
            let prefix = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let word = ns.substring(with: match.range)
            let suffix = ns.substring(with: NSRange(location: match.range.location + match.range.length,
                                                   length: next - match.range.location - match.range.length))
            result.append(ListeningWordToken(prefix: prefix, word: word, suffix: suffix))
            cursor = next
        }
        return result
    }
}

// MARK: - 本地进度

/// `ios.listening`：只保存进度，不把 70 条素材重复写进主存档。
/// 离线听过/答过的操作进入待补报队列，联网后通过原接口补报。
struct ListeningProgress: Codable, Equatable {
    var version: Int = 1
    var selectedBook: String = "rjb1"
    var lastMaterialID: String = ""
    var heard: [String: String] = [:]
    var answers: [String: Int] = [:]
    var answerResults: [String: ListeningAnswerResult] = [:]
    var secondsByDay: [String: Int] = [:]
    var pendingHeard: [String] = []
    var pendingAnswers: [String: Int] = [:]
    var updatedAt: String = ""

    static let targetSeconds = 600

    init() {}

    init(raw: Any?) {
        guard let data = try? JSONSerialization.data(withJSONObject: raw ?? [:]),
              let saved = try? JSONDecoder().decode(ListeningProgress.self, from: data) else { return }
        self = saved
        if version == 0 { version = 1 }
        if selectedBook.isEmpty { selectedBook = "rjb1" }
    }

    var payload: [String: Any] {
        let cutoff = VocabDate.days(-180, from: VocabDate.key())
        let days = secondsByDay.filter { $0.key >= cutoff && $0.value > 0 }
        return [
            "version": 1,
            "selectedBook": selectedBook,
            "lastMaterialID": lastMaterialID,
            "heard": heard,
            "answers": answers,
            "answerResults": answerResults.mapValues { result -> [String: Any] in
                ["id": result.id, "correct": result.correct, "ans": result.ans,
                 "choice": result.choice, "zh": result.zh, "text": result.text]
            },
            "secondsByDay": days,
            "pendingHeard": pendingHeard,
            "pendingAnswers": pendingAnswers,
            "updatedAt": updatedAt
        ]
    }

    func seconds(on day: String) -> Int { secondsByDay[day] ?? 0 }

    mutating func touch() { updatedAt = Self.stamp() }

    mutating func addSecond(on day: String) {
        secondsByDay[day, default: 0] += 1
        touch()
    }

    mutating func markHeard(_ id: String, at: String = ListeningProgress.stamp()) {
        heard[id] = at
        if !pendingHeard.contains(id) { pendingHeard.append(id) }
        touch()
    }

    mutating func answer(_ id: String, choice: Int) {
        answers[id] = choice
        pendingAnswers[id] = choice
        touch()
    }

    mutating func prunePending() {
        pendingHeard = Array(Set(pendingHeard)).sorted()
        if pendingHeard.count > 200 { pendingHeard = Array(pendingHeard.suffix(200)) }
        if pendingAnswers.count > 200 {
            pendingAnswers = Dictionary(uniqueKeysWithValues: pendingAnswers.sorted { $0.key < $1.key }.suffix(200))
        }
    }

    static func stamp() -> String {
        let f = ISO8601DateFormatter()
        return f.string(from: Date())
    }
}
